//
//  Store12.swift
//  iOS 12 分支的数据层：没有 Combine，用「字典 + 通知」当状态容器。
//  所有网络方法都是阻塞的，调用方保证在后台队列（统一走 Store12.work）。
//

import Foundation
#if canImport(UIKit)
import UIKit
#endif

extension Notification.Name {
    static let oc12StoreChanged = Notification.Name("oc12.store.changed")
    static let oc12MessagesChanged = Notification.Name("oc12.messages.changed")
    static let oc12LoginStateChanged = Notification.Name("oc12.login.changed")
}

final class Store12 {

    static let shared = Store12()

    private(set) var me: UserProfile = UserProfile()
    private(set) var dialogs: [Dialog] = []
    private(set) var friends: [Friend] = []
    private(set) var requests: [FriendRequest] = []
    /// chatID → 消息（按 seq 升序）
    private(set) var messages: [Int: [Message]] = [:]
    /// uid → 展示名
    private(set) var names: [Int: String] = [:]
    /// chatID → 成员
    private(set) var members: [Int: [ChatMember]] = [:]
    private(set) var unreadTotal: Int = 0

    private var pts: Int = 0
    private var timer: Timer?
    private let queue = DispatchQueue(label: "oc12.store", qos: .utility)
    private var polling = false
    var activeChat: Int?
    /// 正在切号：这段时间不换根控制器，避免闪一下登录页
    private(set) var switching = false

    private init() {}

    var loggedIn: Bool { !Prefs.token.isEmpty }

    // MARK: - 队列

    /// 统一的后台执行入口
    func work(_ block: @escaping () -> Void) {
        queue.async(execute: block)
    }

    private func main(_ block: @escaping () -> Void) {
        if Thread.isMainThread { block() } else { DispatchQueue.main.async(execute: block) }
    }

    // MARK: - 登录后启动

    func start() {
        guard loggedIn else { return }
        work { [weak self] in
            _ = try? Api.me()
            self?.reloadAll(notify: true)
            self?.startPolling()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        pts = 0
        me = UserProfile()
        messages.removeAll()
        dialogs = []
        friends = []
        requests = []
        members.removeAll()
        names.removeAll()
        main { NotificationCenter.default.post(name: .oc12StoreChanged, object: nil) }
    }

    // MARK: - 多账号

    /// 切到另一个已保存的账号：换 Prefs → 清状态 → 用保存的密码重新登录 → 重拉数据
    func switchAccount(_ account: Account) {
        guard account.uid > 0 else { return }
        if account.uid == Prefs.uid, loggedIn { return }

        AccountBook.captureCurrent()
        stop()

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

        AuthKeeper12.shared.reset()
        Rpc12.shared.resetForSwitch()
        switching = true
        main { NotificationCenter.default.post(name: .oc12LoginStateChanged, object: nil) }

        work { [weak self] in
            guard let self = self else { return }
            var ok = false
            do {
                _ = try Api.login(username: account.username, password: account.password)
                ok = true
            } catch {
                ok = false
            }
            if ok {
                self.reloadAll()
                self.startPolling()
            }
            self.main {
                self.switching = false
                NotificationCenter.default.post(name: .oc12LoginStateChanged, object: nil)
            }
        }
    }

    /// 「添加账号」：账号簿留着，退回登录页去登另一个号
    func prepareAddAccount() {
        AccountBook.captureCurrent()
        stop()
        Prefs.clearAccount()
        main { NotificationCenter.default.post(name: .oc12LoginStateChanged, object: nil) }
    }

    /// 删除账号。删的是当前账号时顺带退出（不能先 capture，否则又被写回去）
    func removeAccount(_ account: Account) {
        AccountBook.remove(uid: account.uid)
        guard account.uid == Prefs.uid else { return }
        stop()
        Api.logout()
        Prefs.clearAccount()
        main { NotificationCenter.default.post(name: .oc12LoginStateChanged, object: nil) }
    }

    // MARK: - 拉数据

    /// 首屏：一次批量把资料 / 会话 / 好友 / 游标都拿回来
    func reloadAll(notify: Bool = true) {
        do {
            let (profile, list, friendsList) = try Api.bootstrapSync()
            if let profile = profile { me = profile }
            dialogs = list.sorted { $0.activity > $1.activity }
            friends = friendsList
            for f in friendsList {
                if names[f.uid] == nil { names[f.uid] = f.display }
            }
            recomputeUnread()
            if let p = try? Api.syncState() { pts = p }
        } catch {
            // 失败保留旧数据，界面下拉刷新会再试
        }
        if notify { main { NotificationCenter.default.post(name: .oc12StoreChanged, object: nil) } }
    }

    func reloadDialogs() {
        guard let list = try? Api.dialogs() else { return }
        dialogs = list.sorted { $0.activity > $1.activity }
        recomputeUnread()
        main { NotificationCenter.default.post(name: .oc12StoreChanged, object: nil) }
    }

    func reloadFriends() {
        if let list = try? Api.friends() {
            friends = list
            for f in list where names[f.uid] == nil { names[f.uid] = f.display }
            main { NotificationCenter.default.post(name: .oc12StoreChanged, object: nil) }
        }
        if let req = try? Api.friendRequests() {
            requests = req
            main { NotificationCenter.default.post(name: .oc12StoreChanged, object: nil) }
        }
    }

    private func recomputeUnread() {
        unreadTotal = dialogs.reduce(0) { $0 + max(0, $1.unread) }
    }

    // MARK: - 轮询

    func startPolling() {
        main { [weak self] in
            guard let self = self else { return }
            self.timer?.invalidate()
            self.timer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { _ in
                self.pollOnce()
            }
        }
    }

    private func pollOnce() {
        if polling { return }
        polling = true
        work { [weak self] in
            guard let self = self, self.loggedIn else { self?.polling = false; return }
            defer { self.polling = false }
            var changed = false
            if self.pts > 0, let diff = try? Api.syncDifference(pts: self.pts) {
                if diff.serverPTS > 0 { self.pts = diff.serverPTS }
                changed = !diff.events.isEmpty || !diff.dialogs.isEmpty || !diff.messages.isEmpty
                if diff.tooLong { changed = true }
            } else {
                changed = true
            }
            if changed { self.reloadDialogs() }
            if let chatID = self.activeChat {
                self.fetchNewer(chatID: chatID)
            }
        }
    }

    // MARK: - 会话

    func chat(_ chatID: Int) -> Dialog? {
        dialogs.first { $0.chatID == chatID }
    }

    func displayName(_ uid: Int) -> String {
        if uid == Prefs.uid, !Prefs.nickname.isEmpty { return Prefs.nickname }
        if let n = names[uid], !n.isEmpty { return n }
        if let f = friends.first(where: { $0.uid == uid }) { return f.display }
        return "成员\(uid)"
    }

    /// 历史消息（进会话时先读缓存再拉网络）
    func loadHistory(chatID: Int, completion: @escaping () -> Void) {
        work { [weak self] in
            guard let self = self else { return }
            var cached = MessageCache.load(chatID: chatID)
            if let fresh = try? Api.history(chatID: chatID, before: 0, limit: 40) {
                cached = Self.merge(cached, fresh)
            }
            self.messages[chatID] = cached
            self.remember(cached)
            MessageCache.save(cached, chatID: chatID)
            self.main {
                NotificationCenter.default.post(name: .oc12MessagesChanged, object: chatID)
                completion()
            }
        }
    }

    /// 往前翻一页
    func loadOlder(chatID: Int, completion: @escaping (Bool) -> Void) {
        work { [weak self] in
            guard let self = self else { return }
            let first = self.messages[chatID]?.first?.seq ?? 0
            guard first > 0, let older = try? Api.history(chatID: chatID, before: first, limit: 40) else {
                self.main { completion(false) }
                return
            }
            guard !older.isEmpty else { self.main { completion(false) }; return }
            var list = self.messages[chatID] ?? []
            list = Self.merge(list, older)
            self.messages[chatID] = list
            self.remember(older)
            MessageCache.save(list, chatID: chatID)
            self.main {
                NotificationCenter.default.post(name: .oc12MessagesChanged, object: chatID)
                completion(true)
            }
        }
    }

    func fetchNewer(chatID: Int) {
        work { [weak self] in
            guard let self = self else { return }
            let last = self.messages[chatID]?.last?.seq ?? 0
            guard let fresh = try? Api.newer(chatID: chatID, after: last), !fresh.isEmpty else { return }
            var list = self.messages[chatID] ?? []
            let before = list.count
            list = Self.merge(list, fresh)
            guard list.count != before else { return }
            self.messages[chatID] = list
            self.remember(fresh)
            MessageCache.save(list, chatID: chatID)
            let newest = list.last?.seq ?? 0
            self.main {
                NotificationCenter.default.post(name: .oc12MessagesChanged, object: chatID)
                if let dialog = self.chat(chatID), newest > dialog.topSeq {
                    _ = dialog
                }
            }
            let d = self.dialogs.first { $0.chatID == chatID }
            if d != nil, chatID != self.activeChat {
                self.reloadDialogs()
            }
        }
    }

    func openChat(_ chatID: Int) {
        activeChat = chatID
        work { [weak self] in
            _ = try? Api.markRead(chatID: chatID, maxSeq: Int(Int32.max))
            self?.main {
                if let idx = self?.dialogs.firstIndex(where: { $0.chatID == chatID }) {
                    self?.dialogs[idx].unread = 0
                    self?.recomputeUnread()
                }
                NotificationCenter.default.post(name: .oc12StoreChanged, object: nil)
            }
        }
    }

    func closeChat() {
        activeChat = nil
    }

    // MARK: - 成员

    func members(chatID: Int, reload: Bool = false, completion: (([ChatMember]) -> Void)? = nil) {
        if !reload, let list = self.members[chatID], !list.isEmpty {
            completion?(list)
            return
        }
        work { [weak self] in
            guard let self = self else { return }
            let list = (try? Api.chatInfo(chatID: chatID, withMembers: true).members) ?? []
            let sorted = list.sorted { a, b in
                if a.role != b.role { return a.role > b.role }
                return a.display < b.display
            }
            self.members[chatID] = sorted
            for m in sorted where m.uid > 0 && !m.display.isEmpty { self.names[m.uid] = m.display }
            self.main {
                NotificationCenter.default.post(name: .oc12StoreChanged, object: nil)
                completion?(sorted)
            }
        }
    }

    // MARK: - 发送

    func sendText(_ text: String, chatID: Int, quote: QuoteInfo?, mentions: [Int],
                  completion: ((String?) -> Void)? = nil) {
        let body = TextClean.of(text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        let encoded = Rich.encode(text: body, quote: quote)
        work { [weak self] in
            do {
                if let message = try Api.sendRich(chatID: chatID, type: 1, body: encoded, mentions: mentions) {
                    self?.append(message, chatID: chatID)
                } else {
                    self?.fetchNewer(chatID: chatID)
                }
                self?.reloadDialogs()
                self?.main { completion?(nil) }
            } catch {
                self?.main { completion?(error.localizedDescription) }
            }
        }
    }

    #if canImport(UIKit)
    func sendImage(_ image: UIImage, chatID: Int, completion: ((String?) -> Void)? = nil) {
        work { [weak self] in
            do {
                if let message = try Api.sendImage(chatID: chatID, image: image) {
                    self?.append(message, chatID: chatID)
                } else {
                    self?.fetchNewer(chatID: chatID)
                }
                self?.reloadDialogs()
                self?.main { completion?(nil) }
            } catch {
                self?.main { completion?(error.localizedDescription) }
            }
        }
    }

    #endif
    func sendSticker(_ emoji: SavedEmoji12, chatID: Int, completion: ((String?) -> Void)? = nil) {
        work { [weak self] in
            do {
                let data = try Data(contentsOf: emoji.fileURL)
                let size = EmojiBook12.shared.image(for: emoji)?.size ?? CGSize(width: 240, height: 240)
                if let message = try Api.sendSticker(chatID: chatID, data: data, size: size) {
                    StickerMarks12.mark(message.mediaID)
                    self?.append(message, chatID: chatID)
                } else {
                    self?.fetchNewer(chatID: chatID)
                }
                self?.reloadDialogs()
                self?.main { completion?(nil) }
            } catch {
                self?.main { completion?(error.localizedDescription) }
            }
        }
    }

    func sendCard(_ card: CardInfo, chatID: Int, completion: ((String?) -> Void)? = nil) {
        var inner: [String: Any] = ["kind": card.kind, "id": String(card.id)]
        if !card.name.isEmpty { inner["name"] = card.name }
        if !card.ncuid.isEmpty { inner["ncuid"] = card.ncuid }
        guard let data = try? JSONSerialization.data(withJSONObject: ["card": inner]),
              let body = String(data: data, encoding: .utf8) else {
            completion?("名片生成失败")
            return
        }
        work { [weak self] in
            do {
                if let message = try Api.sendRich(chatID: chatID, type: 7, body: body) {
                    self?.append(message, chatID: chatID)
                }
                self?.reloadDialogs()
                self?.main { completion?(nil) }
            } catch {
                self?.main { completion?(error.localizedDescription) }
            }
        }
    }

    func recall(_ message: Message, completion: ((String?) -> Void)? = nil) {
        work { [weak self] in
            do {
                try Api.delete(chatID: message.chatID, seq: message.seq)
                var list = self?.messages[message.chatID] ?? []
                if let idx = list.firstIndex(where: { $0.seq == message.seq }) {
                    list[idx].deleted = true
                    list[idx].body = ""
                    self?.messages[message.chatID] = list
                }
                self?.main {
                    NotificationCenter.default.post(name: .oc12MessagesChanged, object: message.chatID)
                    completion?(nil)
                }
            } catch {
                self?.main { completion?(error.localizedDescription) }
            }
        }
    }

    private func append(_ message: Message, chatID: Int) {
        var list = messages[chatID] ?? []
        if !list.contains(where: { $0.seq == message.seq }) { list.append(message) }
        list.sort { $0.seq < $1.seq }
        messages[chatID] = list
        remember([message])
        MessageCache.save(list, chatID: chatID)
        main { NotificationCenter.default.post(name: .oc12MessagesChanged, object: chatID) }
    }

    private func remember(_ list: [Message]) {
        for m in list where m.senderID > 0 && !m.senderName.isEmpty {
            if names[m.senderID] == nil { names[m.senderID] = m.senderName }
        }
    }

    private static func merge(_ a: [Message], _ b: [Message]) -> [Message] {
        var map: [Int: Message] = [:]
        for m in a { map[m.seq] = m }
        for m in b { map[m.seq] = m }
        return map.values.sorted { $0.seq < $1.seq }
    }
}
