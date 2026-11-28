import Foundation
import Combine
import UIKit

/// 全局状态：会话、消息、好友、朋友圈、轮询。
/// 实时性靠两条腿：WebSocket 推事件 + 3 秒 RPC 轮询兜底（WS 被中间设备掐断时仍然能收到）。
final class Store: ObservableObject {

    static let shared = Store()

    @Published var loggedIn = Prefs.loggedIn
    @Published var me = UserProfile()
    @Published var dialogs: [Dialog] = []
    @Published var friends: [Friend] = []
    @Published var messages: [Int: [Message]] = [:]
    @Published var friendRequests: [FriendRequest] = []
    @Published var moments: [Moment] = []
    @Published var momentsError: String = ""
    @Published var announcement: Bootstrap.Announcement?
    @Published var loading = false
    @Published var toast: String?
    @Published var lastError: String?

    /// 正在看的会话：轮询会优先拉它的新消息
    @Published var activeChatID: Int?
    /// chatID → 正在输入的人
    @Published var typing: [Int: Int] = [:]
    /// chatID → 服务端给的真实标题（会话列表里的 title 可能是空的）
    @Published var chatTitles: [Int: String] = [:]
    /// chatID → 还有没有更早的历史（nil 视为还有）
    @Published var hasMore: [Int: Bool] = [:]
    /// chatID → 是否正在向前翻历史
    @Published var loadingOlder: [Int: Bool] = [:]

    private var toastToken = 0
    private var pollTimer: Timer?
    private var polling = false
    private var tick = 0
    private var observers: [NSObjectProtocol] = []

    var unreadTotal: Int { dialogs.reduce(0) { $0 + $1.unread } }
    var pendingRequests: Int { friendRequests.filter { $0.pending && $0.incoming }.count }

    private init() {
        Live.shared.onEvent = { [weak self] event in
            self?.handle(event)
        }

        observers.append(NotificationCenter.default.addObserver(
            forName: .oldchatAuthExpired, object: nil, queue: .main) { [weak self] _ in
            self?.forceLogout()
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self, Prefs.loggedIn else { return }
            self.startPolling()
            Task { await self.pollTick() }
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.stopPolling()
        })
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    // MARK: - 启动 / 登录

    func start() {
        // 先把本地缓存的资料顶上去，界面立刻有昵称/头像/信誉分，不用等网络
        if Prefs.loggedIn {
            me = UserProfile(uid: Prefs.uid,
                             username: Prefs.username,
                             nickname: Prefs.nickname,
                             avatar: Prefs.avatar,
                             signature: Prefs.signature,
                             email: Prefs.email,
                             title: Prefs.userTitle,
                             reputation: Prefs.reputation,
                             coins: Prefs.coins)
            Rpc.shared.setBase(Prefs.baseURL)
        }
        Task {
            if Prefs.apiHost.isEmpty {
                _ = await Server.resolve()
                Rpc.shared.setBase(Prefs.baseURL)
            }
            if Prefs.loggedIn {
                await self.refreshAll()
                Live.shared.start()
                self.startPolling()
            }
            // 公告/更新检查不挡首屏
            let cfg = await Bootstrap.load()
            await MainActor.run { self.announcement = cfg.announcement }
        }
    }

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
                self.startPolling()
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
        stopPolling()
        Task {
            await Api.logout()
            await MainActor.run { self.reset() }
        }
    }

    private func forceLogout() {
        stopPolling()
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
        friendRequests = []
        moments = []
        chatTitles = [:]
        activeChatID = nil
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
            await loadRequests()
            // 头像换址放到后台，别挡着界面先渲染
            Task { await self.prefetchAvatars() }
        } catch {
            await MainActor.run { self.lastError = error.localizedDescription }
        }
    }

    /// 只刷自己的资料：进「我」页时先把这个调起来，信誉分/旧币不用等整批同步
    func refreshMe() {
        guard Prefs.loggedIn else { return }
        Task {
            guard let p = try? await Api.me() else { return }
            await MainActor.run {
                var merged = self.me
                merged.uid = p.uid > 0 ? p.uid : merged.uid
                if !p.username.isEmpty { merged.username = p.username }
                if !p.nickname.isEmpty { merged.nickname = p.nickname }
                if !p.avatar.isEmpty { merged.avatar = p.avatar }
                if !p.signature.isEmpty { merged.signature = p.signature }
                if !p.title.isEmpty { merged.title = p.title }
                if p.reputation > 0 { merged.reputation = p.reputation }
                merged.coins = p.coins
                self.me = merged
            }
        }
    }

    /// 把会话/好友/自己的头像引用一次性换成签名地址
    private func prefetchAvatars() async {
        var refs = dialogs.map { $0.avatar }
        refs += friends.map { $0.avatar }
        if !me.avatar.isEmpty { refs.append(me.avatar) }
        await MediaResolver.shared.prefetch(refs)
    }

    func loadDialogs() async {
        guard Prefs.loggedIn else { return }
        do {
            let list = try await Api.dialogs()
            await MainActor.run { self.dialogs = list.sorted { $0.activity > $1.activity } }
        } catch {
            // 轮询里的失败不打扰用户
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

    func loadRequests() async {
        guard Prefs.loggedIn else { return }
        do {
            let list = try await Api.friendRequests()
            await MainActor.run { self.friendRequests = list }
        } catch {
            // 好友申请拿不到不影响主流程
        }
    }

    // MARK: - 3 秒轮询

    func startPolling() {
        guard Prefs.loggedIn, pollTimer == nil else { return }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { await self.pollTick() }
        }
    }

    func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func pollTick() async {
        guard Prefs.loggedIn, !polling else { return }
        polling = true
        defer { polling = false }
        tick += 1

        await pollActiveChat()

        // 奇数轮拉增量事件，偶数轮刷会话列表，避免每 3 秒打两份全量
        if tick % 2 == 1 {
            await pollDifference()
        } else {
            await loadDialogs()
        }

        if tick % 5 == 0 { await loadRequests() }
        if tick % 20 == 0 { await refreshFriendPresence() }
    }

    /// 当前会话只拉 seq 之后的新消息
    private func pollActiveChat() async {
        guard let chatID = activeChatID else { return }
        let last = (messages[chatID] ?? []).map { $0.seq }.max() ?? 0
        do {
            let list = try await Api.newer(chatID: chatID, after: last)
            guard !list.isEmpty else { return }
            await MainActor.run {
                var current = self.messages[chatID] ?? []
                let known = Set(current.map { $0.seq })
                current += list.filter { !known.contains($0.seq) }
                self.messages[chatID] = current.sorted { $0.seq < $1.seq }
                if let idx = self.dialogs.firstIndex(where: { $0.chatID == chatID }) {
                    self.dialogs[idx].unread = 0
                    self.dialogs[idx].mentions = 0
                }
            }
            let maxSeq = list.map { $0.seq }.max() ?? 0
            if maxSeq > 0 { await Api.markRead(chatID: chatID, maxSeq: maxSeq) }
        } catch {
            // 下次再试
        }
    }

    private func pollDifference() async {
        do {
            let d = try await Api.syncDifference(pts: Prefs.pts)
            if d.tooLong {
                if d.serverPTS > 0 { Prefs.pts = d.serverPTS }
                await refreshAll()
                await loadMoments()
                return
            }
            if d.pts > 0 { Prefs.pts = d.pts }
            var needsDialogs = false

            for event in d.events {
                let kind = jsonInt(event["kind"]) ?? 0
                switch kind {
                case 1:
                    if let raw = event.o("payload")?.o("message") {
                        let cid = jsonInt(raw["chat_id"]) ?? jsonInt(event["chat_id"]) ?? 0
                        if cid > 0, let m = Message.from(raw, chatID: cid, myUID: Prefs.uid, type: "group") {
                            await MainActor.run { self.append(m) }
                            needsDialogs = true
                        }
                    }
                case 4:
                    needsDialogs = true
                case 8:
                    await loadRequests()
            // 头像换址放到后台，别挡着界面先渲染
            Task { await self.prefetchAvatars() }
                default:
                    needsDialogs = true
                }
            }

            for raw in d.messages {
                let cid = jsonInt(raw["chat_id"]) ?? 0
                if cid > 0, let m = Message.from(raw, chatID: cid, myUID: Prefs.uid, type: "group") {
                    await MainActor.run { self.append(m) }
                }
            }

            if needsDialogs || !d.dialogs.isEmpty {
                await loadDialogs()
            }
        } catch {
            // 轮询失败静默
        }
    }

    private func refreshFriendPresence() async {
        guard !friends.isEmpty else { return }
        do {
            let ids = friends.map { $0.uid }
            let list = try await Api.users(ids: Array(ids.prefix(100)))
            guard !list.isEmpty else { return }
            await MainActor.run {
                var map: [Int: UserProfile] = [:]
                for p in list { map[p.uid] = p }
                self.friends = self.friends.map { friend in
                    guard let p = map[friend.uid] else { return friend }
                    var f = friend
                    f.nickname = p.nickname.isEmpty ? friend.nickname : p.nickname
                    f.avatar = p.avatar.isEmpty ? friend.avatar : p.avatar
                    return f
                }
            }
        } catch {
        }
    }

    // MARK: - 会话

    /// 进入会话：重置未读、开轮询
    /// 会话标题：先看服务端详情，再看会话列表，最后兜底
    func title(for chatID: Int, fallback: String) -> String {
        if let t = chatTitles[chatID], !t.isEmpty { return t }
        if let d = dialogs.first(where: { $0.chatID == chatID }), !d.title.isEmpty { return d.title }
        return fallback
    }

    /// 拉一次会话详情，把真实标题/头像写回（群资料页、聊天页顶栏都会用到）
    func loadChatTitle(chatID: Int) {
        if let t = chatTitles[chatID], !t.isEmpty { return }
        Task {
            guard let info = try? await Api.chatInfo(chatID: chatID, withMembers: false) else { return }
            await MainActor.run {
                if !info.title.isEmpty {
                    self.chatTitles[chatID] = info.title
                    if let idx = self.dialogs.firstIndex(where: { $0.chatID == chatID }) {
                        if self.dialogs[idx].title.isEmpty { self.dialogs[idx].title = info.title }
                        if self.dialogs[idx].avatar.isEmpty { self.dialogs[idx].avatar = info.avatar }
                        if info.memberCount > 0 { self.dialogs[idx].memberCount = info.memberCount }
                    }
                }
                if !info.avatar.isEmpty, let idx = self.dialogs.firstIndex(where: { $0.chatID == chatID }) {
                    self.dialogs[idx].avatar = info.avatar
                }
            }
        }
    }

    func enter(chatID: Int) {
        activeChatID = chatID
        if let idx = dialogs.firstIndex(where: { $0.chatID == chatID }) {
            dialogs[idx].unread = 0
            dialogs[idx].mentions = 0
        }
        startPolling()
    }

    func leave(chatID: Int) {
        if activeChatID == chatID { activeChatID = nil }
    }

    func loadHistory(chatID: Int, before: Int = 0, limit: Int = 40) {
        // 先把本地缓存画出来，冷启动也不会一片空白
        if before == 0, (messages[chatID] ?? []).isEmpty {
            let cached = MessageCache.load(chatID: chatID)
            if !cached.isEmpty { messages[chatID] = cached }
        }

        Task {
            do {
                let list = try await Api.history(chatID: chatID, before: before, limit: limit)
                let avatars = list.map { $0.senderAvatar }
                await MainActor.run {
                    if before == 0 {
                        // 网络回来的“最近 N 条” + 本地更早的记录合并，不能直接覆盖
                        let older = (self.messages[chatID] ?? []).filter { old in
                            !list.contains(where: { $0.seq == old.seq })
                        }
                        let merged = (list + older).sorted { $0.seq < $1.seq }
                        self.messages[chatID] = merged
                        if self.hasMore[chatID] == nil { self.hasMore[chatID] = list.count >= limit }
                        MessageCache.save(merged, chatID: chatID)
                    } else {
                        self.mergeOlder(list, chatID: chatID)
                    }
                }
                // 先把消息画出来，头像地址在后台换
                Task { await MediaResolver.shared.prefetch(avatars) }
            } catch {
                await MainActor.run {
                    // 有缓存就别弹错误，静默用离线的
                    if (self.messages[chatID] ?? []).isEmpty {
                        self.show(error.localizedDescription)
                    }
                }
            }
        }
    }

    /// 向前翻一页历史（滚动到顶部时自动调）
    func loadOlder(chatID: Int, done: (() -> Void)? = nil) {
        if loadingOlder[chatID] == true { return }
        if hasMore[chatID] == false { done?(); return }
        let current = messages[chatID] ?? []
        let minSeq = current.map { $0.seq }.min() ?? 0
        guard minSeq > 0 else {
            // 本地还没有消息，先按最新一页拉
            loadHistory(chatID: chatID, limit: 50)
            done?()
            return
        }
        loadingOlder[chatID] = true
        Task {
            do {
                let list = try await Api.history(chatID: chatID, before: minSeq, limit: 50)
                await MainActor.run {
                    self.loadingOlder[chatID] = false
                    self.hasMore[chatID] = list.count >= 50
                    self.mergeOlder(list, chatID: chatID)
                    done?()
                }
                let avatars = list.map { $0.senderAvatar }
                Task { await MediaResolver.shared.prefetch(avatars) }
            } catch {
                await MainActor.run {
                    self.loadingOlder[chatID] = false
                    self.show(error.localizedDescription)
                    done?()
                }
            }
        }
    }

    private func mergeOlder(_ list: [Message], chatID: Int) {
        guard !list.isEmpty else { return }
        let current = messages[chatID] ?? []
        let known = Set(current.map { $0.id })
        let fresh = list.filter { !known.contains($0.id) }
        guard !fresh.isEmpty else { return }
        let merged = (fresh + current).sorted { $0.seq < $1.seq }
        messages[chatID] = merged
        MessageCache.save(merged, chatID: chatID)
    }

    func send(_ text: String, to chatID: Int, quote: QuoteInfo? = nil) {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        let encoded = Rich.encode(text: body, quote: quote)
        Task {
            do {
                if let message = try await Api.sendRich(chatID: chatID, type: 1, body: encoded) {
                    await MainActor.run { self.append(message) }
                } else {
                    self.loadHistory(chatID: chatID)
                }
                await MainActor.run { self.bump(chatID: chatID, preview: body) }
            } catch {
                await MainActor.run { self.show(error.localizedDescription) }
            }
        }
    }

    func sendImage(_ image: UIImage, to chatID: Int, done: @escaping (String?) -> Void) {
        Task {
            do {
                let m = try await Api.sendImage(chatID: chatID, image: image)
                await MainActor.run {
                    if let m { self.append(m) }
                    self.bump(chatID: chatID, preview: "[图片]")
                    done(nil)
                }
            } catch {
                await MainActor.run { done(error.localizedDescription) }
            }
        }
    }

    func sendFile(_ url: URL, to chatID: Int, done: @escaping (String?) -> Void) {
        Task {
            do {
                let m = try await Api.sendFile(chatID: chatID, fileURL: url)
                await MainActor.run {
                    if let m { self.append(m) }
                    self.bump(chatID: chatID, preview: "[文件] \(url.lastPathComponent)")
                    done(nil)
                }
            } catch {
                await MainActor.run { done(error.localizedDescription) }
            }
        }
    }

    func sendVoice(_ url: URL, durationMS: Int, to chatID: Int, done: @escaping (String?) -> Void) {
        Task {
            do {
                let m = try await Api.sendVoice(chatID: chatID, fileURL: url, durationMS: durationMS)
                await MainActor.run {
                    if let m { self.append(m) }
                    self.bump(chatID: chatID, preview: "[语音]")
                    done(nil)
                }
            } catch {
                await MainActor.run { done(error.localizedDescription) }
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

    // MARK: - 朋友圈

    func loadMoments(before: Int = 0) async {
        guard Prefs.loggedIn else { return }
        do {
            let list = try await Api.momentsFeed(beforeID: before)
            await MainActor.run {
                self.momentsError = ""
                if before == 0 {
                    self.moments = list
                } else {
                    let known = Set(self.moments.map { $0.id })
                    self.moments += list.filter { !known.contains($0.id) }
                }
            }
        } catch {
            await MainActor.run {
                self.lastError = error.localizedDescription
                self.momentsError = error.localizedDescription
            }
        }
    }

    func postMoment(_ body: String, images: [UIImage], done: @escaping (String?) -> Void) {
        Task {
            var ids: [Int] = []
            do {
                for image in images {
                    guard let data = image.jpegData(compressionQuality: 0.82) else { continue }
                    let id = try await Api.upload(data, mime: "image/jpeg",
                                                  filename: "moment_\(Int(Date().timeIntervalSince1970)).jpg")
                    ids.append(id)
                }
                _ = try await Api.createMoment(body: body, mediaIDs: ids)
                await self.loadMoments()
                await MainActor.run { done(nil) }
            } catch {
                await MainActor.run { done(error.localizedDescription) }
            }
        }
    }

    func like(_ moment: Moment) {
        Task {
            do {
                let r = try await Api.likeMoment(id: moment.id)
                await MainActor.run {
                    guard let idx = self.moments.firstIndex(where: { $0.id == moment.id }) else { return }
                    self.moments[idx].liked = r.liked
                    self.moments[idx].likeCount = r.count > 0 ? r.count : max(0, self.moments[idx].likeCount + (r.liked ? 1 : -1))
                }
            } catch {
                await MainActor.run { self.show(error.localizedDescription) }
            }
        }
    }

    func comment(_ moment: Moment, text: String, done: @escaping (String?) -> Void) {
        Task {
            do {
                if let c = try await Api.commentMoment(id: moment.id, body: text) {
                    await MainActor.run {
                        guard let idx = self.moments.firstIndex(where: { $0.id == moment.id }) else { return }
                        self.moments[idx].comments.append(c)
                        done(nil)
                    }
                } else {
                    await self.loadMoments()
                    await MainActor.run { done(nil) }
                }
            } catch {
                await MainActor.run { done(error.localizedDescription) }
            }
        }
    }

    func deleteMoment(_ moment: Moment) {
        Task {
            do {
                try await Api.deleteMoment(id: moment.id)
                await MainActor.run { self.moments.removeAll { $0.id == moment.id } }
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
            typing[chatID] = nil
            bump(chatID: chatID, preview: (raw["body"] as? String) ?? "")

        case "msg_delete":
            guard let chatID = jsonInt(event["chat_id"]),
                  let seq = jsonInt(event["seq"]) else { return }
            if var list = messages[chatID], let idx = list.firstIndex(where: { $0.seq == seq }) {
                list[idx].deleted = true
                list[idx].body = ""
                messages[chatID] = list
            }

        case "typing":
            if let chatID = jsonInt(event["chat_id"]),
               let uid = jsonInt(event["user_id"]), uid != Prefs.uid {
                typing[chatID] = uid
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
                    if self?.typing[chatID] == uid { self?.typing[chatID] = nil }
                }
            }

        case "upd":
            if let pts = jsonInt(event["pts"]) { Prefs.pts = pts }
            Task { await loadDialogs() }

        case "error":
            if (event["err"] as? String) == "UNAUTHORIZED" {
                NotificationCenter.default.post(name: .oldchatAuthExpired, object: nil)
            }

        case "presence", "pong":
            break

        default:
            break
        }
    }

    private func append(_ message: Message) {
        var list = messages[message.chatID] ?? []
        guard !list.contains(where: { $0.id == message.id }) else { return }
        list.append(message)
        let merged = list.sorted { $0.seq < $1.seq }
        messages[message.chatID] = merged
        MessageCache.save(merged, chatID: message.chatID)
    }

    private func bump(chatID: Int, preview: String) {
        guard let idx = dialogs.firstIndex(where: { $0.chatID == chatID }) else {
            Task { await loadDialogs() }
            return
        }
        dialogs[idx].preview = preview.isEmpty ? dialogs[idx].preview : preview
        dialogs[idx].activity = Date()
        if activeChatID != chatID { dialogs[idx].unread += 1 }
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
