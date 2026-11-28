import Foundation
import Combine

final class Store: ObservableObject {

    static let shared = Store()

    @Published var loggedIn = Prefs.loggedIn
    @Published var me = UserProfile()
    @Published var dialogs: [Dialog] = []
    @Published var friends: [Friend] = []
    @Published var messages: [Int: [Message]] = [:]
    @Published var announcement: Bootstrap.Announcement?
    @Published var loading = false
    @Published var toast: String?
    @Published var lastError: String?

    private var toastToken = 0

    private init() {
        Live.shared.onEvent = { [weak self] event in
            self?.handle(event)
        }
        NotificationCenter.default.addObserver(forName: .oldchatAuthExpired, object: nil, queue: .main) { [weak self] _ in
            self?.forceLogout()
        }
    }

    // MARK: - 启动

    func start() {
        Task {
            let cfg = await Bootstrap.load()
            if Prefs.apiHost.isEmpty {
                _ = await Server.resolve()
            }
            await MainActor.run {
                self.announcement = cfg.announcement
                Rpc.shared.setBase(Prefs.baseURL)
            }
            if Prefs.loggedIn {
                await self.refreshAll()
                Live.shared.start()
            }
        }
    }

    // MARK: - 登录

    func login(username: String, password: String, register: Bool, nickname: String,
               email: String = "", emailCode: String = "") {
        guard !username.isEmpty, !password.isEmpty else {
            show("用户名和密码都要填")
            return
        }
        loading = true
        Task {
            do {
                let profile = register
                    ? try await Api.register(username: username, password: password, nickname: nickname,
                                             email: email, emailCode: emailCode)
                    : try await Api.login(username: username, password: password)
                await MainActor.run {
                    self.me = profile
                    self.loggedIn = true
                    self.loading = false
                    self.show(register ? "注册成功" : "欢迎回来，\(profile.display)")
                }
                await self.refreshAll()
                Live.shared.start()
            } catch {
                await MainActor.run {
                    self.loading = false
                    self.lastError = error.localizedDescription
                    self.show(error.localizedDescription)
                }
            }
        }
    }

    func logout() {
        Task {
            await Api.logout()
            await MainActor.run {
                self.reset()
            }
        }
    }

    private func forceLogout() {
        Prefs.clearAccount()
        reset()
        show("登录已失效，请重新登录")
    }

    private func reset() {
        Live.shared.stop()
        loggedIn = false
        me = UserProfile()
        dialogs = []
        friends = []
        messages = [:]
    }

    // MARK: - 拉数据

    func refreshAll() async {
        guard Prefs.loggedIn else { return }
        do {
            let (profile, dialogs, friends) = try await Api.bootstrapSync()
            await MainActor.run {
                if let profile {
                    self.me = profile
                    if Prefs.uid == 0, profile.uid > 0 { Prefs.uid = profile.uid }
                }
                if !self.loggedIn, Prefs.loggedIn { self.loggedIn = true }
                self.dialogs = dialogs.sorted { $0.activity > $1.activity }
                self.friends = friends
            }
        } catch {
            await MainActor.run { self.lastError = error.localizedDescription }
        }
    }

    func loadDialogs() async {
        guard Prefs.loggedIn else { return }
        do {
            let list = try await Api.dialogs()
            await MainActor.run { self.dialogs = list.sorted { $0.activity > $1.activity } }
        } catch {
            await MainActor.run { self.lastError = error.localizedDescription }
        }
    }

    func loadFriends() async {
        guard Prefs.loggedIn else { return }
        do {
            let list = try await Api.friends()
            await MainActor.run { self.friends = list }
        } catch {
            await MainActor.run { self.lastError = error.localizedDescription }
        }
    }

    // MARK: - 会话

    func loadHistory(chatID: Int, before: Int = 0) {
        Task {
            do {
                let list = try await Api.history(chatID: chatID, before: before)
                await MainActor.run {
                    if before == 0 {
                        self.messages[chatID] = list
                    } else {
                        let existing = Set((self.messages[chatID] ?? []).map { $0.id })
                        let fresh = list.filter { !existing.contains($0.id) }
                        self.messages[chatID] = (fresh + (self.messages[chatID] ?? [])).sorted { $0.seq < $1.seq }
                    }
                }
            } catch {
                await MainActor.run { self.show(error.localizedDescription) }
            }
        }
    }

    func send(_ text: String, to chatID: Int) {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        Task {
            do {
                if let message = try await Api.send(chatID: chatID, text: body) {
                    await MainActor.run { self.append(message) }
                } else {
                    // 有的服务端只回 ok，不回声；稍后拉一次历史
                    self.loadHistory(chatID: chatID)
                }
                await MainActor.run {
                    if let idx = self.dialogs.firstIndex(where: { $0.chatID == chatID }) {
                        self.dialogs[idx].preview = body
                        self.dialogs[idx].activity = Date()
                        let item = self.dialogs.remove(at: idx)
                        self.dialogs.insert(item, at: 0)
                    }
                }
            } catch {
                await MainActor.run { self.show(error.localizedDescription) }
            }
        }
    }

    func openDirect(peer: Int, done: @escaping (Int) -> Void) {
        Task {
            do {
                if let dialog = try await Api.openDirect(peer: peer) {
                    await MainActor.run {
                        if !self.dialogs.contains(where: { $0.chatID == dialog.chatID }) {
                            self.dialogs.insert(dialog, at: 0)
                        }
                        done(dialog.chatID)
                    }
                } else {
                    await MainActor.run { self.show("无法打开会话") }
                }
            } catch {
                await MainActor.run { self.show(error.localizedDescription) }
            }
        }
    }

    // MARK: - 实时事件

    private func handle(_ event: [String: Any]) {
        let type = event["type"] as? String ?? ""
        switch type {
        case "hello_ok":
            Task { await refreshAll() }

        case "msg":
            guard let chatID = jsonInt(event["chat_id"]).flatMap({ $0 > 0 ? $0 : nil }),
                  var raw = event["message"] as? [String: Any] else { return }
            if raw["chat_id"] == nil { raw["chat_id"] = chatID }
            var sender = event["sender"] as? [String: Any]
            if sender == nil, let sid = jsonInt(raw["sender_id"]), sid > 0 {
                sender = friends.first(where: { $0.uid == sid }).map {
                    ["uid": $0.uid, "nickname": $0.nickname, "username": $0.username, "avatar_url": $0.avatar]
                }
            }
            if let sender { raw["sender"] = sender }
            if let m = Message.from(raw, chatID: chatID, myUID: Prefs.uid, type: "group") {
                append(m)
            }
            bumpDialog(chatID: chatID, preview: (raw["body"] as? String) ?? "")

        case "msg_delete":
            guard let chatID = jsonInt(event["chat_id"]),
                  let seq = jsonInt(event["seq"]) else { return }
            if var list = messages[chatID], let idx = list.firstIndex(where: { $0.seq == seq }) {
                list[idx].deleted = true
                list[idx].body = ""
                messages[chatID] = list
            }

        case "upd":
            if let pts = jsonInt(event["pts"]) { Prefs.pts = pts }
            Task { await loadDialogs() }

        case "error":
            if (event["err"] as? String) == "UNAUTHORIZED" {
                NotificationCenter.default.post(name: .oldchatAuthExpired, object: nil)
            }

        case "typing", "presence", "pong":
            break

        default:
            break
        }
    }

    private func append(_ message: Message) {
        var list = messages[message.chatID] ?? []
        guard !list.contains(where: { $0.id == message.id }) else { return }
        list.append(message)
        messages[message.chatID] = list.sorted { $0.seq < $1.seq }
    }

    private func bumpDialog(chatID: Int, preview: String) {
        guard let idx = dialogs.firstIndex(where: { $0.chatID == chatID }) else {
            Task { await loadDialogs() }
            return
        }
        dialogs[idx].preview = preview.isEmpty ? dialogs[idx].preview : preview
        dialogs[idx].activity = Date()
        let item = dialogs.remove(at: idx)
        dialogs.insert(item, at: 0)
    }

    // MARK: - 提示

    func show(_ text: String) {
        toast = text
        toastToken += 1
        let token = toastToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in
            guard let self, self.toastToken == token else { return }
            self.toast = nil
        }
    }
}
