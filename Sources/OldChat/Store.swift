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
    /// chatID → 正在输入的人名。typing 事件只有 user_id，名字靠本地缓存补
    @Published var typingLabel: [Int: String] = [:]
    /// uid → 昵称池：好友、群成员、历史消息里的作者名、users.get 的返回都往这里放
    @Published var names: [Int: String] = [:]
    /// chatID → 群成员名单，@ 面板直接读这份缓存
    @Published var chatMembers: [Int: [ChatMember]] = [:]
    /// chatID → 服务端给的真实标题（会话列表里的 title 可能是空的）
    @Published var chatTitles: [Int: String] = [:]
    /// chatID → 还有没有更早的历史（nil 视为还有）
    @Published var hasMore: [Int: Bool] = [:]
    /// chatID → 是否正在向前翻历史
    @Published var loadingOlder: [Int: Bool] = [:]

    private var toastToken = 0
    /// 已经在请求资料的用户，避免同一秒内重复打 users.get
    private var nameRequests: Set<Int> = []
    /// 已经拉过成员名单的会话
    private var memberFetched: Set<Int> = []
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
            // 老版本升级上来时账号簿还没有「当前」标记，这里补一下
            if Prefs.uid > 0, AccountBook.currentUID != Prefs.uid {
                AccountBook.currentUID = Prefs.uid
                AccountBook.captureCurrent()
            }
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
                // 冷启动时 JWT 往往已经过期（有效期 7 天），先静默换一枚新的，
                // 否则首屏那几个请求会全部 401，界面空白好几秒
                if AuthKeeper.tokenExpired {
                    _ = await AuthKeeper.shared.relogin()
                }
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
        // 退出登录不删账号：密码还在 Keychain 里，下次可以从列表一键切回来
        AccountBook.captureCurrent()
        Task {
            await Api.logout()
            await MainActor.run {
                AccountBook.setCurrent(0)
                self.reset()
            }
        }
    }

    // MARK: - 多账号

    /// 切到另一个已保存的账号：换 Prefs → 清内存状态 → 重新登录 → 重拉数据。
    /// 消息缓存按 uid 分目录，切回来还是各自的记录。
    func switchAccount(_ account: Account) {
        guard account.uid > 0 else { return }
        if account.uid == Prefs.uid, Prefs.loggedIn { return }

        // 先把当前账号的昵称、头像、接口地址写回账号簿
        AccountBook.captureCurrent()
        stopPolling()
        Live.shared.stop()

        Prefs.clearAccount()
        Prefs.entryHost = account.entry.isEmpty ? Prefs.entryDefault : account.entry
        Prefs.apiHost = account.api
        Prefs.username = account.username
        Prefs.nickname = account.nickname
        Prefs.avatar = account.avatar
        Prefs.uid = account.uid
        Prefs.lastUsername = account.username
        Vault.save(username: account.username, password: account.password)
        AccountBook.setCurrent(account.uid)

        reset()
        loading = true

        Task {
            await AuthKeeper.shared.reset()
            await Rpc.shared.resetForSwitch()
            do {
                let profile = try await Api.login(username: account.username, password: account.password)
                await MainActor.run {
                    self.me = profile
                    self.loggedIn = true
                    self.loading = false
                    self.show("已切换到 \(profile.display)")
                }
                await self.refreshAll()
                Live.shared.start()
                self.startPolling()
            } catch {
                await MainActor.run {
                    self.loading = false
                    self.lastError = error.localizedDescription
                    self.show("切换失败：\(error.localizedDescription)")
                }
            }
        }
    }

    /// 「添加账号」：账号簿留着，退回登录页去登另一个号
    func prepareAddAccount() {
        AccountBook.captureCurrent()
        stopPolling()
        Live.shared.stop()
        Prefs.clearAccount()
        reset()
    }

    /// 删除一个已保存的账号。删的是当前账号时顺便退出，
    /// 注意不能走 `logout()`——那里会先把 Prefs 写回账号簿，等于白删。
    func removeAccount(_ account: Account) {
        AccountBook.remove(uid: account.uid)
        guard account.uid == Prefs.uid else { return }
        stopPolling()
        Live.shared.stop()
        Task {
            await Api.logout()
            await MainActor.run {
                Prefs.clearAccount()
                self.reset()
            }
        }
    }

    private func forceLogout() {
        stopPolling()
        Live.shared.stop()
        Prefs.clearAccount()
        reset()
        // 凭证还在就再试一次：服务端临时抽风时能原地恢复。
        // 账号密码真错了的话 AuthKeeper 已经把凭证删了，这里 hasCredential 为 false。
        Task {
            let outcome = await AuthKeeper.shared.relogin()
            if Vault.hasCredential, case .refreshed = outcome {
                await MainActor.run { self.loggedIn = Prefs.loggedIn }
                await self.refreshAll()
                Live.shared.start()
                self.startPolling()
                await MainActor.run { self.show("网络恢复了，已自动重新登录") }
                return
            }
            await MainActor.run { self.show("登录已失效，请重新登录") }
        }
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
            await MainActor.run {
                self.friends = list
                for f in list where !f.display.isEmpty { self.names[f.uid] = f.display }
            }
        } catch {
            await MainActor.run { self.lastError = error.localizedDescription }
        }
    }

    /// 用户名的统一出口：自己 → 好友 → 名字池 → 兜底。
    /// 群里的「正在输入」以前只显示“成员”，就是因为它只查了 friends。
    func displayName(_ uid: Int) -> String {
        if uid <= 0 { return "成员" }
        if uid == Prefs.uid, !me.display.isEmpty { return me.display }
        if let f = friends.first(where: { $0.uid == uid }), !f.display.isEmpty { return f.display }
        if let n = names[uid], !n.isEmpty { return n }
        return "成员\(uid)"
    }

    /// 名字池里没有的人，批量找服务端要一次资料（不阻塞界面）
    private func resolveNames(_ ids: [Int]) {
        let todo = ids.filter { $0 > 0 && (names[$0] ?? "").isEmpty && !nameRequests.contains($0) }
        guard !todo.isEmpty else { return }
        todo.forEach { nameRequests.insert($0) }
        Task {
            let users = (try? await Api.users(ids: todo)) ?? []
            await MainActor.run {
                for u in users where !u.display.isEmpty { self.names[u.uid] = u.display }
                todo.forEach { self.nameRequests.remove($0) }
                for (cid, uid) in self.typing {
                    self.typingLabel[cid] = self.displayName(uid)
                }
            }
        }
    }

    /// 群成员名单。@ 面板、正在输入、引用都靠它补名字，每会话只拉一次。
    /// 群昵称比 users.get 的全局昵称更贴近聊天里看到的名字，优先用群昵称。
    func loadMembers(chatID: Int, force: Bool = false) {
        if !force, let list = chatMembers[chatID], !list.isEmpty { return }
        guard !memberFetched.contains(chatID) || force else { return }
        memberFetched.insert(chatID)
        Task {
            guard let info = try? await Api.chatInfo(chatID: chatID, withMembers: true) else {
                await MainActor.run { self.memberFetched.remove(chatID) }
                return
            }
            await MainActor.run {
                // 群主/管理员排前面，@ 的时候更好找
                self.chatMembers[chatID] = info.members.sorted { a, b in
                    if a.role != b.role { return a.role > b.role }
                    return a.display < b.display
                }
                for m in info.members where m.uid > 0 && !m.display.isEmpty {
                    self.names[m.uid] = m.display
                }
                for (cid, uid) in self.typing {
                    self.typingLabel[cid] = self.displayName(uid)
                }
            }
        }
    }

    private func resolveChatMembers(_ chatID: Int) {
        loadMembers(chatID: chatID)
    }

    private func clearTyping(_ chatID: Int) {
        typing[chatID] = nil
        typingLabel[chatID] = nil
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
                if await applyEvent(event) { needsDialogs = true }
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
                        self.remember(merged)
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
        remember(merged)
        MessageCache.save(merged, chatID: chatID)
    }

    func send(_ text: String, to chatID: Int, quote: QuoteInfo? = nil, mentions: [Int] = []) {
        // 先把输入法留下的 U+FFFC 空框之类清掉，再判空
        let body = TextClean.of(text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        let encoded = Rich.encode(text: body, quote: quote)
        Task {
            do {
                if let message = try await Api.sendRich(chatID: chatID, type: 1, body: encoded,
                                                        mentions: mentions) {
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

    /// 发名片：type=7，body 是 `{"card":{...}}`，和收到的名片消息同一套结构。
    /// 服务端只负责原样转发，接收方按 kind + id 去拉资料。
    func sendCard(_ card: CardInfo, to chatID: Int) {
        guard card.id > 0, !card.kind.isEmpty else {
            show("这张名片信息不完整")
            return
        }
        var inner: [String: Any] = ["kind": card.kind, "id": String(card.id)]
        if !card.name.isEmpty { inner["name"] = card.name }
        if !card.ncuid.isEmpty { inner["ncuid"] = card.ncuid }
        if !card.avatar.isEmpty { inner["avatar"] = card.avatar }
        guard let data = try? JSONSerialization.data(withJSONObject: ["card": inner]),
              let body = String(data: data, encoding: .utf8) else {
            show("名片生成失败")
            return
        }
        Task {
            do {
                if let message = try await Api.sendRich(chatID: chatID, type: 7, body: body) {
                    await MainActor.run { self.append(message) }
                } else {
                    self.loadHistory(chatID: chatID)
                }
                await MainActor.run { self.bump(chatID: chatID, preview: "[名片] \(card.display)") }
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

    func sendGif(_ data: Data, size: CGSize, to chatID: Int, done: @escaping (String?) -> Void) {
        Task {
            do {
                let m = try await Api.sendGif(chatID: chatID, data: data, size: size)
                await MainActor.run {
                    if let m { self.append(m) }
                    self.bump(chatID: chatID, preview: "[动图]")
                    done(nil)
                }
            } catch {
                await MainActor.run { done(error.localizedDescription) }
            }
        }
    }

    func sendVideo(_ url: URL, size: CGSize, duration: Double, to chatID: Int,
                   done: @escaping (String?) -> Void) {
        Task {
            // 手机拍的视频多是 mov，直接传服务端会按普通文件存，对方只能看到一条文件。
            // 所以一律先转成 mp4 再发；本来就是 mp4 的，转码失败也照发。
            let compressed = await VideoTool.export(url: url)
            let target: URL
            if let compressed {
                target = compressed
            } else if VideoTool.isMP4(url: url), VideoTool.playable(url: url) {
                target = url
            } else {
                await MainActor.run {
                    try? FileManager.default.removeItem(at: url)
                    done("这个视频转不成 MP4，换一个试试")
                }
                return
            }
            let info: (size: CGSize, duration: Double) = compressed != nil
                ? VideoTool.info(url: target)
                : (size: size, duration: duration)
            let ms = Int((info.1 * 1000).rounded())
            do {
                let m = try await Api.sendVideo(chatID: chatID, fileURL: target,
                                                size: info.0, durationMS: ms)
                await MainActor.run {
                    if let m {
                        VideoMetaStore.shared.put(mediaID: m.mediaID, size: info.0, durationMS: ms)
                        if let thumb = VideoTool.thumbnail(url: target) {
                            VideoThumbStore.shared.put(thumb, chatID: chatID, mediaID: m.mediaID)
                        }
                        self.append(m)
                    }
                    self.bump(chatID: chatID, preview: "[视频]")
                    if let compressed { try? FileManager.default.removeItem(at: compressed) }
                    try? FileManager.default.removeItem(at: url)
                    done(nil)
                }
            } catch {
                await MainActor.run {
                    if let compressed { try? FileManager.default.removeItem(at: compressed) }
                    try? FileManager.default.removeItem(at: url)
                    done(error.localizedDescription)
                }
            }
        }
    }

    func sendSticker(_ emoji: SavedEmoji, to chatID: Int, done: @escaping (String?) -> Void) {
        Task {
            do {
                let data = try Data(contentsOf: emoji.fileURL)
                let size = EmojiBook.shared.image(for: emoji)?.size ?? CGSize(width: 240, height: 240)
                let m = try await Api.sendSticker(chatID: chatID, data: data, size: size)
                if let m { StickerMarks.mark(m.mediaID) }
                await MainActor.run {
                    if let m { self.append(m) }
                    self.bump(chatID: chatID, preview: "[表情]")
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
            clearTyping(chatID)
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
                // 服务端只给 user_id，昵称靠事件里的附带字段 / 名字池 / users.get 兜底
                let inline = event.firstString("nickname", "user_name", "display_name", "name")
                if !inline.isEmpty { names[uid] = inline }
                typing[chatID] = uid
                typingLabel[chatID] = displayName(uid)
                if (names[uid] ?? "").isEmpty {
                    resolveChatMembers(chatID)
                    resolveNames([uid])
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
                    guard let self, self.typing[chatID] == uid else { return }
                    self.clearTyping(chatID)
                }
            }

        case "upd":
            // 1.0.40 起服务端把增量事件打包成 {"type":"upd","pts":N,"events":[{kind:…}]}
            let pts = jsonInt(event["pts"]) ?? 0
            let events = (event["events"] as? [[String: Any]]) ?? []
            if pts > 0 {
                // pts 断档：中间漏了事件，补一次差量，别每包都补
                let gap = Prefs.pts > 0 && pts > Prefs.pts + 1
                Prefs.pts = pts
                if gap { Task { await self.pollDifference() } }
            }
            if events.isEmpty {
                Task { await self.loadDialogs() }
            } else {
                Task {
                    var needDialogs = false
                    for e in events {
                        if await self.applyEvent(e) { needDialogs = true }
                    }
                    if needDialogs { await self.loadDialogs() }
                }
            }

        case "read_outbox":
            if let chatID = jsonInt(event["chat_id"]) {
                let seq = jsonInt(event["read_seq"]) ?? 0
                markOutboxRead(chatID, seq: seq)
            }

        case "error":
            if (event["err"] as? String) == "UNAUTHORIZED" {
                // 先试静默重登，成功就重连 WS；失败才是真的失效
                Task {
                    let outcome = await AuthKeeper.shared.relogin()
                    switch outcome {
                    case .refreshed:
                        Live.shared.stop()
                        Live.shared.start()
                    default:
                        NotificationCenter.default.post(name: .oldchatAuthExpired, object: nil)
                    }
                }
            }

        case "presence", "pong":
            break

        default:
            break
        }
    }

    // MARK: - 增量事件（1.0.40）

    /// `upd.events[]` 与 `sync.getDifference` 的 `events[]` 是同一套结构，统一走这里。
    /// 返回 true 表示建议刷新会话列表（预览/排序变了）。
    @discardableResult
    private func applyEvent(_ event: [String: Any]) async -> Bool {
        let kind = jsonInt(event["kind"]) ?? 0
        let cid = jsonInt(event["chat_id"]) ?? 0
        switch kind {
        case 1:
            // 新消息：WS 里在顶层 message，差量接口里可能包在 payload.message
            guard let raw = event.o("message") ?? event.o("payload")?.o("message") else { return false }
            let chatID = jsonInt(raw["chat_id"]) ?? cid
            guard chatID > 0 else { return false }
            var item = raw
            if item["chat_id"] == nil { item["chat_id"] = chatID }
            if item["sender"] == nil, let sender = event.o("sender") { item["sender"] = sender }
            guard let m = Message.from(item, chatID: chatID, myUID: Prefs.uid, type: "group") else { return false }
            await MainActor.run {
                self.append(m)
                self.clearTyping(chatID)
                self.bump(chatID: chatID, preview: m.previewText)
            }
            return true

        case 2:
            // 本端已在别处读过：未读清零
            guard cid > 0 else { return false }
            await MainActor.run { self.clearUnread(cid) }
            return true

        case 3:
            // 对方已读到 seq，双勾变蓝
            guard cid > 0 else { return false }
            let seq = jsonInt(event["read_seq"]) ?? 0
            await MainActor.run { self.markOutboxRead(cid, seq: seq) }
            return false

        case 4:
            // 有人 @ 我
            guard cid > 0 else { return false }
            await MainActor.run { self.markMention(cid) }
            return true

        case 7:
            // 会话设置（免打扰 / 折叠）
            guard cid > 0 else { return false }
            let s = event.o("payload") ?? event
            let muted = s.b("muted")
            let until = jsonInt(s["mute_until"]) ?? 0
            let folded = s.b("folded")
            await MainActor.run { self.applyDialogSettings(cid, muted: muted, muteUntil: until, folded: folded) }
            return false

        case 8:
            // 好友申请 / 入群申请 / 举报结果
            let name = event["event"] as? String ?? ""
            switch name {
            case "friend_request":
                await loadRequests()
                await MainActor.run { self.show("有人请求添加你为好友") }
            case "group_join_request":
                let group = event["group_title"] as? String ?? "群聊"
                let who = event["applicant_name"] as? String ?? "有人"
                await MainActor.run { self.show("\(who) 申请加入「\(group)」") }
            case "group_join_approved":
                await MainActor.run { self.show("入群申请已通过") }
                await self.loadDialogs()
            case "group_join_denied":
                await MainActor.run { self.show("入群申请未通过") }
            case "report_result":
                await MainActor.run { self.show(event["body"] as? String ?? "举报有结果了") }
            default:
                await self.loadDialogs()
            }
            return true

        default:
            return true
        }
    }

    private func clearUnread(_ chatID: Int) {
        guard let i = dialogs.firstIndex(where: { $0.chatID == chatID }) else { return }
        if dialogs[i].unread != 0 || dialogs[i].mentions != 0 {
            dialogs[i].unread = 0
            dialogs[i].mentions = 0
        }
    }

    private func markOutboxRead(_ chatID: Int, seq: Int) {
        guard seq > 0, let i = dialogs.firstIndex(where: { $0.chatID == chatID }) else { return }
        if seq > dialogs[i].outboxReadSeq { dialogs[i].outboxReadSeq = seq }
    }

    private func markMention(_ chatID: Int) {
        guard let i = dialogs.firstIndex(where: { $0.chatID == chatID }) else {
            Task { await loadDialogs() }
            return
        }
        dialogs[i].mentions += 1
        dialogs[i].unread += 1
    }

    private func applyDialogSettings(_ chatID: Int, muted: Bool, muteUntil: Int, folded: Bool) {
        guard let i = dialogs.firstIndex(where: { $0.chatID == chatID }) else { return }
        dialogs[i].muted = muted
        dialogs[i].muteUntil = muteUntil
        dialogs[i].folded = folded
    }

    private func append(_ message: Message) {
        var list = messages[message.chatID] ?? []
        guard !list.contains(where: { $0.id == message.id }) else { return }
        list.append(message)
        let merged = list.sorted { $0.seq < $1.seq }
        messages[message.chatID] = merged
        remember([message])
        MessageCache.save(merged, chatID: message.chatID)
    }

    /// 把消息里的作者名写进名字池，后面的“正在输入”/群名片/引用都有名字可用
    private func remember(_ list: [Message]) {
        for m in list where m.senderID > 0 && !m.senderName.isEmpty {
            if names[m.senderID] == nil { names[m.senderID] = m.senderName }
        }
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
