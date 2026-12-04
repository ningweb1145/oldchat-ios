//
//  UI12Me.swift
//  「我」、设置、群资料。缓存统计与清理也在这里（对应主分支的设置页）。
//

import UIKit

// MARK: - 缓存

enum Cache12 {

    struct Slice {
        let title: String
        let hint: String
        let bytes: Int64
    }

    /// 只统计当前账号的目录（消息缓存按 uid 分开）
    private static var messageDir: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                                  in: .userDomainMask).first else { return nil }
        let scope = Prefs.uid > 0 ? "u\(Prefs.uid)" : "guest"
        return base.appendingPathComponent("oc_messages", isDirectory: true)
            .appendingPathComponent(scope, isDirectory: true)
    }

    private static func folderSize(_ url: URL) -> Int64 {
        guard let items = try? FileManager.default.contentsOfDirectory(at: url,
                                                                     includingPropertiesForKeys: [.fileSizeKey],
                                                                     options: []) else { return 0 }
        var total: Int64 = 0
        for item in items {
            let size = (try? item.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            total += Int64(size)
        }
        return total
    }

    static func snapshot() -> [Slice] {
        var list: [Slice] = []
        if let dir = messageDir {
            let size = folderSize(dir)
            if size > 0 { list.append(Slice(title: "聊天记录", hint: "清掉后会重新联网拉取", bytes: size)) }
        }
        let urlCache = Int64(URLCache.shared.currentDiskUsage + URLCache.shared.currentMemoryUsage)
        if urlCache > 0 { list.append(Slice(title: "网络缓存", hint: "头像与图片，重新下载即可", bytes: urlCache)) }
        let tmp = folderSize(FileManager.default.temporaryDirectory)
        if tmp > 0 { list.append(Slice(title: "临时文件", hint: "语音、另存的文件", bytes: tmp)) }
        return list
    }

    static func total() -> Int64 { snapshot().reduce(0) { $0 + $1.bytes } }

    @discardableResult
    static func clear(all: Bool) -> Int64 {
        let before = total()
        URLCache.shared.removeAllCachedResponses()
        ImageLoader12.shared.clear()
        MediaResolver.shared.clear()
        MessageCache.clearAll()
        if all {
            let tmp = FileManager.default.temporaryDirectory
            if let items = try? FileManager.default.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil, options: []) {
                for item in items { try? FileManager.default.removeItem(at: item) }
            }
        }
        return max(0, before - total())
    }
}

// MARK: - 我

final class Me12ViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {

    private let table = UITableView(frame: .zero, style: .grouped)
    private let header = UIView()
    private let avatar = AvatarView12()
    private let nameLabel = UILabel()
    private let subLabel = UILabel()
    private let rows: [(String, String)] = [("我的资料", ""), ("朋友圈", ""),
                                            ("群邀请", ""), ("先锋榜", ""),
                                            ("我的举报", ""), ("设置", "")]

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "我"
        view.backgroundColor = Theme12.bg
        table.backgroundColor = Theme12.bg
        table.dataSource = self
        table.delegate = self
        table.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(table)
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: view.topAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        buildHeader()
        NotificationCenter.default.addObserver(self, selector: #selector(storeChanged),
                                               name: .oc12StoreChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(storeChanged),
                                               name: .oc12LoginStateChanged, object: nil)
    }

    private func buildHeader() {
        header.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: 96)
        avatar.translatesAutoresizingMaskIntoConstraints = false
        nameLabel.font = UIFont.systemFont(ofSize: 18, weight: .semibold)
        nameLabel.textColor = Theme12.text
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        subLabel.font = UIFont.systemFont(ofSize: 12)
        subLabel.textColor = Theme12.sub
        subLabel.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(avatar)
        header.addSubview(nameLabel)
        header.addSubview(subLabel)
        NSLayoutConstraint.activate([
            avatar.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 18),
            avatar.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            avatar.widthAnchor.constraint(equalToConstant: 62),
            avatar.heightAnchor.constraint(equalToConstant: 62),
            nameLabel.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 14),
            nameLabel.bottomAnchor.constraint(equalTo: header.centerYAnchor, constant: 2),
            subLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            subLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 4),
        ])
        table.tableHeaderView = header
        refreshHeader()
    }

    private func refreshHeader() {
        let me = Store12.shared.me
        let name = me.display.isEmpty ? (Prefs.nickname.isEmpty ? "未登录" : Prefs.nickname) : me.display
        avatar.set(id: me.uid == 0 ? Prefs.uid : me.uid, name: name,
                   avatar: me.avatar.isEmpty ? Prefs.avatar : me.avatar, size: 62)
        nameLabel.text = name
        let user = me.username.isEmpty ? Prefs.username : me.username
        subLabel.text = user.isEmpty ? "UID \(Prefs.uid)" : "@\(user)"
    }

    @objc private func storeChanged() { refreshHeader() }

    func numberOfSections(in tableView: UITableView) -> Int { 1 }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.textLabel?.text = rows[indexPath.row].0
        cell.textLabel?.font = UIFont.systemFont(ofSize: 15)
        cell.textLabel?.textColor = Theme12.text
        cell.accessoryType = .disclosureIndicator
        cell.backgroundColor = Theme12.surface
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch indexPath.row {
        case 0:
            let profile = Profile12ViewController(uid: Prefs.uid, fallbackName: Prefs.nickname)
            profile.hidesBottomBarWhenPushed = true
            navigationController?.pushViewController(profile, animated: true)
        case 1:
            let moments = Moments12ViewController(uid: Prefs.uid)
            moments.hidesBottomBarWhenPushed = true
            navigationController?.pushViewController(moments, animated: true)
        case 2:
            let invites = Invites12ViewController()
            invites.hidesBottomBarWhenPushed = true
            navigationController?.pushViewController(invites, animated: true)
        case 3:
            let pioneers = Pioneers12ViewController()
            pioneers.hidesBottomBarWhenPushed = true
            navigationController?.pushViewController(pioneers, animated: true)
        case 4:
            let reports = Reports12ViewController()
            reports.hidesBottomBarWhenPushed = true
            navigationController?.pushViewController(reports, animated: true)
        default:
            let settings = Settings12ViewController()
            settings.hidesBottomBarWhenPushed = true
            navigationController?.pushViewController(settings, animated: true)
        }
    }
}

// MARK: - 设置

final class Settings12ViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {

    private let table = UITableView(frame: .zero, style: .grouped)
    private var slices: [Cache12.Slice] = []
    private var clearing = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "设置"
        view.backgroundColor = Theme12.bg
        table.backgroundColor = Theme12.bg
        table.dataSource = self
        table.delegate = self
        table.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(table)
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: view.topAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        refreshCache()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        table.reloadData()
    }

    private func refreshCache() {
        DispatchQueue.global(qos: .utility).async {
            let list = Cache12.snapshot()
            DispatchQueue.main.async {
                self.slices = list
                self.table.reloadData()
            }
        }
    }

    func numberOfSections(in tableView: UITableView) -> Int { 5 }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if section == 0 { return 4 }
        if section == 1 { return 2 }
        if section == 2 { return 1 }
        if section == 3 { return 2 + slices.count }
        return 1
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if section == 0 { return "账号" }
        if section == 1 { return "服务器" }
        if section == 2 { return "外观" }
        if section == 3 { return "存储与缓存" }
        return nil
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
        cell.backgroundColor = Theme12.surface
        cell.textLabel?.font = UIFont.systemFont(ofSize: 14.5)
        cell.detailTextLabel?.font = UIFont.systemFont(ofSize: 12.5)
        cell.detailTextLabel?.textColor = Theme12.sub
        cell.textLabel?.textColor = Theme12.text

        if indexPath.section == 0 {
            if indexPath.row == 0 {
                let name = Store12.shared.me.display
                cell.textLabel?.text = name.isEmpty ? Prefs.username : name
                cell.detailTextLabel?.text = AccountBook.count > 1 ? "\(AccountBook.count) 个已保存" : ""
            } else if indexPath.row == 1 {
                cell.textLabel?.text = "切换账号"
                cell.accessoryType = .disclosureIndicator
            } else if indexPath.row == 2 {
                cell.textLabel?.text = "添加账号"
                cell.textLabel?.textColor = Theme12.primary
            } else {
                cell.textLabel?.text = "注销账号"
                cell.textLabel?.textColor = Theme12.danger
            }
        } else if indexPath.section == 1 {
            if indexPath.row == 0 {
                cell.textLabel?.text = "服务器地址"
                cell.detailTextLabel?.text = Prefs.addressSummary
                cell.accessoryType = .disclosureIndicator
            } else {
                cell.textLabel?.text = "重新解析接口"
                cell.detailTextLabel?.text = ""
            }
        } else if indexPath.section == 2 {
            cell.textLabel?.text = "主页背景"
            cell.detailTextLabel?.text = HomeBackground12.shared.enabled ? "已设置" : "未设置"
            cell.accessoryType = .disclosureIndicator
        } else if indexPath.section == 3 {
            if indexPath.row < slices.count {
                let slice = slices[indexPath.row]
                cell.textLabel?.text = slice.title
                cell.detailTextLabel?.text = Fmt12.bytes(slice.bytes)
            } else if indexPath.row == slices.count {
                cell.textLabel?.text = "合计"
                cell.detailTextLabel?.text = Fmt12.bytes(slices.reduce(0) { $0 + $1.bytes })
            } else {
                cell.textLabel?.text = clearing ? "正在清理…" : "清理缓存"
                cell.textLabel?.textColor = Theme12.danger
                cell.detailTextLabel?.text = ""
            }
        } else {
            cell.textLabel?.text = "退出登录"
            cell.textLabel?.textColor = Theme12.danger
            cell.textLabel?.textAlignment = .center
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 0 {
            if indexPath.row == 1 {
                let list = Accounts12ViewController()
                let nav = UINavigationController(rootViewController: list)
                present(nav, animated: true)
            } else if indexPath.row == 2 {
                UI12.confirm("添加账号", "当前账号会退到登录页，保存的账号仍可随时切回",
                             destructive: "继续", on: self) {
                    Store12.shared.prepareAddAccount()
                }
            } else {
                DeleteAccount12Flow.start(on: self) {
                    DispatchQueue.main.async {
                        NotificationCenter.default.post(name: .oc12LoginStateChanged, object: nil)
                    }
                }
            }
        } else if indexPath.section == 1 {
            if indexPath.row == 0 {
                UI12.prompt("服务器地址", placeholder: Prefs.entryHost, on: self) { text in
                    let value = text.trimmingCharacters(in: .whitespaces)
                    guard !value.isEmpty else { return }
                    Prefs.entryHost = value
                    Prefs.apiHost = ""
                    Prefs.manualBase = true
                    Rpc12.shared.setBase(Prefs.baseURL)
                    self.table.reloadData()
                }
            } else {
                DispatchQueue.global(qos: .userInitiated).async {
                    let ok = Server.resolve(force: true) != nil
                    DispatchQueue.main.async {
                        UI12.toast(ok ? "接口地址已更新" : "解析失败，检查网络", on: self.view)
                        self.table.reloadData()
                    }
                }
            }
        } else if indexPath.section == 2 {
            let panel = HomeBackground12ViewController()
            panel.hidesBottomBarWhenPushed = true
            navigationController?.pushViewController(panel, animated: true)
        } else if indexPath.section == 3 {
            guard indexPath.row == slices.count + 1, !clearing else { return }
            let total = Fmt12.bytes(slices.reduce(0) { $0 + $1.bytes })
            UI12.confirm("清理缓存", "当前占用 \(total)，聊天记录清掉后会重新联网拉取", destructive: "清理", on: self) {
                self.clearing = true
                self.table.reloadData()
                DispatchQueue.global(qos: .utility).async {
                    let freed = Cache12.clear(all: true)
                    Store12.shared.reloadDialogs()
                    DispatchQueue.main.async {
                        self.clearing = false
                        self.refreshCache()
                        UI12.toast(freed > 0 ? "已释放 \(Fmt12.bytes(freed))" : "缓存已经是空的", on: self.view)
                    }
                }
            }
        } else {
            UI12.confirm("退出登录", "账号会留在列表里，随时能切回来", destructive: "退出", on: self) {
                AccountBook.captureCurrent()
                DispatchQueue.global(qos: .userInitiated).async {
                    Api.logout()
                    Store12.shared.stop()
                    Prefs.clearAccount()
                    AccountBook.setCurrent(0)
                    DispatchQueue.main.async {
                        NotificationCenter.default.post(name: .oc12LoginStateChanged, object: nil)
                    }
                }
            }
        }
    }
}

// MARK: - 群资料

final class GroupInfo12ViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {

    private let chatID: Int
    private var info: ChatInfo?
    private var memberList: [ChatMember] = []
    private let table = UITableView(frame: .zero, style: .grouped)

    init(chatID: Int) {
        self.chatID = chatID
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "群资料"
        view.backgroundColor = Theme12.bg
        table.backgroundColor = Theme12.bg
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 54
        table.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(table)
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: view.topAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        load()
    }

    private func load() {
        DispatchQueue.global(qos: .userInitiated).async {
            let value = try? Api.chatInfo(chatID: self.chatID, withMembers: true)
            DispatchQueue.main.async {
                self.info = value
                self.memberList = value?.members ?? []
                self.table.reloadData()
            }
        }
    }

    private func ban(_ member: ChatMember, minutes: Int) {
        DispatchQueue.global(qos: .userInitiated).async {
            var error: String?
            do {
                try Api.banMember(chatID: self.chatID, userID: member.uid, minutes: minutes)
            } catch let e {
                error = e.localizedDescription
            }
            DispatchQueue.main.async {
                if let error = error {
                    UI12.alert("操作失败", error, on: self)
                } else {
                    UI12.toast(minutes == 0 ? "已解除禁言" : "已禁言", on: self.view)
                }
            }
        }
    }

    func numberOfSections(in tableView: UITableView) -> Int { 2 }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? 2 : memberList.count + 1
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if section == 0 { return nil }
        return "成员（\(memberList.count)）"
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 {
            let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
            cell.backgroundColor = Theme12.surface
            cell.textLabel?.textColor = Theme12.text
            cell.detailTextLabel?.textColor = Theme12.sub
            if indexPath.row == 0 {
                cell.textLabel?.text = "群名称"
                cell.detailTextLabel?.text = info?.title ?? ""
                cell.accessoryType = .disclosureIndicator
            } else {
                cell.textLabel?.text = "群号"
                cell.detailTextLabel?.text = String(chatID)
            }
            return cell
        }
        if indexPath.row == memberList.count {
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.textLabel?.text = "退出群聊"
            cell.textLabel?.textColor = Theme12.danger
            cell.textLabel?.textAlignment = .center
            return cell
        }
        let member = memberList[indexPath.row]
        let cell = ContactCell12(style: .default, reuseIdentifier: ContactCell12.reuseID)
        cell.avatar.set(id: member.uid, name: member.display, avatar: member.avatar, size: 40)
        cell.titleLabel.text = member.display
        cell.subLabel.text = member.roleName.isEmpty ? "@\(member.username)" : "\(member.roleName) · @\(member.username)"
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 0, indexPath.row == 0 {
            UI12.prompt("修改群名称", placeholder: info?.title ?? "", on: self) { text in
                let value = text.trimmingCharacters(in: .whitespaces)
                guard !value.isEmpty else { return }
                DispatchQueue.global(qos: .userInitiated).async {
                    try? Api.updateGroup(chatID: self.chatID, title: value)
                    DispatchQueue.main.async {
                        self.load()
                        Store12.shared.reloadDialogs()
                    }
                }
            }
            return
        }
        if indexPath.section == 1 {
            if indexPath.row < memberList.count {
                let member = memberList[indexPath.row]
                guard member.uid != Prefs.uid else { return }
                UI12.actionSheet(member.display, on: self, items: [
                    ("禁言 1 小时", .default, { [weak self] in self?.ban(member, minutes: 60) }),
                    ("禁言 24 小时", .default, { [weak self] in self?.ban(member, minutes: 1440) }),
                    ("解除禁言", .default, { [weak self] in self?.ban(member, minutes: 0) }),
                ])
                return
            }
            if indexPath.row == memberList.count {
                UI12.confirm("退出群聊", "退出后就收不到这个群的消息了", destructive: "退出", on: self) {
                    DispatchQueue.global(qos: .userInitiated).async {
                        do {
                            try Api.leaveGroup(chatID: self.chatID)
                            DispatchQueue.main.async {
                                Store12.shared.reloadDialogs()
                                self.navigationController?.popToRootViewController(animated: true)
                            }
                        } catch {
                            DispatchQueue.main.async { UI12.alert("没退成", error.localizedDescription, on: self) }
                        }
                    }
                }
                return
            }
            let member = memberList[indexPath.row]
            let profile = Profile12ViewController(uid: member.uid, fallbackName: member.display)
            navigationController?.pushViewController(profile, animated: true)
        }
    }
}
