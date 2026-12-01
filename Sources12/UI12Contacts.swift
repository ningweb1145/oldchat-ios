//
//  UI12Contacts.swift
//  联系人：新的朋友、群聊、好友；点进去是资料页，群里点成员进群资料。
//

import UIKit

final class ContactCell12: UITableViewCell {

    static let reuseID = "ContactCell12"

    let avatar = AvatarView12()
    let titleLabel = UILabel()
    let subLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = Theme12.surface
        avatar.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = UIFont.systemFont(ofSize: 15)
        titleLabel.textColor = Theme12.text
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        subLabel.font = UIFont.systemFont(ofSize: 11.5)
        subLabel.textColor = Theme12.sub
        subLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(avatar)
        contentView.addSubview(titleLabel)
        contentView.addSubview(subLabel)
        NSLayoutConstraint.activate([
            avatar.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            avatar.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            avatar.widthAnchor.constraint(equalToConstant: 40),
            avatar.heightAnchor.constraint(equalToConstant: 40),
            titleLabel.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 12),
            titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),
            subLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            subLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard") }
}

final class Contacts12ViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {

    private let table = UITableView(frame: .zero, style: .grouped)
    private let refresh = UIRefreshControl()

    private var friendRows: [Friend] = []
    private var groupRows: [Dialog] = []
    private var requestRows: [FriendRequest] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "联系人"
        view.backgroundColor = Theme12.bg
        table.backgroundColor = Theme12.bg
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 58
        table.register(ContactCell12.self, forCellReuseIdentifier: ContactCell12.reuseID)
        table.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(table)
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: view.topAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        refresh.addTarget(self, action: #selector(pullRefresh), for: .valueChanged)
        table.refreshControl = refresh

        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "加好友", style: .plain,
                                                            target: self, action: #selector(addFriend))
        NotificationCenter.default.addObserver(self, selector: #selector(storeChanged),
                                               name: .oc12StoreChanged, object: nil)
        apply()
    }

    private func apply() {
        friendRows = Store12.shared.friends.sorted { $0.display < $1.display }
        groupRows = Store12.shared.dialogs.filter { $0.isGroup }
        requestRows = Store12.shared.requests
        table.reloadData()
        refresh.endRefreshing()
    }

    @objc private func storeChanged() { apply() }

    @objc private func pullRefresh() {
        DispatchQueue.global(qos: .userInitiated).async {
            Store12.shared.reloadFriends()
            Store12.shared.reloadDialogs()
        }
    }

    func numberOfSections(in tableView: UITableView) -> Int { 3 }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if section == 0 { return 2 }
        if section == 1 { return groupRows.count }
        return friendRows.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if section == 0 { return "新的朋友" }
        if section == 1 { return groupRows.isEmpty ? nil : "群聊" }
        return friendRows.isEmpty ? "还没有好友" : "好友"
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: ContactCell12.reuseID, for: indexPath)
        guard let cell = cell as? ContactCell12 else { return UITableViewCell() }
        if indexPath.section == 0 {
            if indexPath.row == 0 {
                cell.avatar.set(id: 999, name: "新", avatar: "", size: 40)
                cell.titleLabel.text = "好友申请"
                cell.subLabel.text = requestRows.isEmpty ? "暂无新的申请" : "\(requestRows.count) 条待处理"
            } else {
                cell.avatar.set(id: 998, name: "群", avatar: "", size: 40)
                cell.titleLabel.text = "群邀请"
                cell.subLabel.text = "别人邀请你加入的群"
            }
        } else if indexPath.section == 1 {
            let group = groupRows[indexPath.row]
            cell.avatar.set(id: group.chatID, name: group.displayTitle, avatar: group.avatar, size: 40)
            cell.titleLabel.text = group.displayTitle
            cell.subLabel.text = group.memberCount > 0 ? "\(group.memberCount) 人" : "群聊"
        } else {
            let friend = friendRows[indexPath.row]
            cell.avatar.set(id: friend.uid, name: friend.display, avatar: friend.avatar, size: 40)
            cell.titleLabel.text = friend.display
            cell.subLabel.text = friend.online ? "在线" : "@\(friend.username)"
            cell.subLabel.textColor = friend.online ? Theme12.primary : Theme12.sub
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 0 {
            if indexPath.row == 0 {
                showRequests()
            } else {
                let invites = Invites12ViewController()
                invites.hidesBottomBarWhenPushed = true
                navigationController?.pushViewController(invites, animated: true)
            }
        } else if indexPath.section == 1 {
            let group = groupRows[indexPath.row]
            let chat = Chat12ViewController(chatID: group.chatID, title: group.displayTitle,
                                            isGroup: true)
            chat.hidesBottomBarWhenPushed = true
            navigationController?.pushViewController(chat, animated: true)
        } else {
            let friend = friendRows[indexPath.row]
            let profile = Profile12ViewController(uid: friend.uid, fallbackName: friend.display)
            profile.hidesBottomBarWhenPushed = true
            navigationController?.pushViewController(profile, animated: true)
        }
    }

    private func showRequests() {
        guard !requestRows.isEmpty else { return }
        let sheet = UIAlertController(title: "好友申请", message: nil, preferredStyle: .actionSheet)
        for request in requestRows.prefix(12) {
            sheet.addAction(UIAlertAction(title: "\(request.display) · \(request.message.isEmpty ? "请求加你为好友" : request.message)",
                                          style: .default) { _ in
                self.handleRequest(request)
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.maxY, width: 1, height: 1)
        }
        present(sheet, animated: true, completion: nil)
    }

    private func handleRequest(_ request: FriendRequest) {
        UI12.confirm("处理申请", request.display, destructive: "同意", on: self) {
            DispatchQueue.global(qos: .userInitiated).async {
                try? Api.respondFriendRequest(id: request.id, accept: true)
                Store12.shared.reloadFriends()
                DispatchQueue.main.async { UI12.toast("已同意", on: self.view) }
            }
        }
    }

    @objc private func addFriend() {
        UI12.prompt("加好友", placeholder: "用户名 / 旧号 / UID", on: self) { query in
            guard !query.isEmpty else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let users = try Api.findUsers(query)
                    DispatchQueue.main.async {
                        guard let first = users.first else {
                            UI12.alert("没找到", "换个用户名或 UID 试试", on: self)
                            return
                        }
                        let profile = Profile12ViewController(uid: first.uid, fallbackName: first.display)
                        profile.hidesBottomBarWhenPushed = true
                        self.navigationController?.pushViewController(profile, animated: true)
                    }
                } catch {
                    DispatchQueue.main.async { UI12.alert("搜索失败", error.localizedDescription, on: self) }
                }
            }
        }
    }
}

// MARK: - 个人资料

final class Profile12ViewController: UIViewController {

    private let uid: Int
    private let fallbackName: String
    private var profile: UserProfile?

    private let avatar = AvatarView12()
    private let nameLabel = UILabel()
    private let userLabel = UILabel()
    private let signLabel = UILabel()
    private let action = UIButton(type: .system)

    init(uid: Int, fallbackName: String) {
        self.uid = uid
        self.fallbackName = fallbackName
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard") }

    @objc private func reportTapped() {
        let shown = (profile?.display).map { $0.isEmpty ? fallbackName : $0 } ?? fallbackName
        Report12Flow.start(userID: uid, chatID: 0, name: shown, on: self)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "资料"
        view.backgroundColor = Theme12.bg

        if uid > 0, uid != Prefs.uid {
            navigationItem.rightBarButtonItem = UIBarButtonItem(title: "举报", style: .plain,
                                                               target: self, action: #selector(reportTapped))
        }

        avatar.translatesAutoresizingMaskIntoConstraints = false
        nameLabel.font = UIFont.systemFont(ofSize: 20, weight: .semibold)
        nameLabel.textColor = Theme12.text
        nameLabel.textAlignment = .center
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        userLabel.font = UIFont.systemFont(ofSize: 12)
        userLabel.textColor = Theme12.sub
        userLabel.textAlignment = .center
        userLabel.translatesAutoresizingMaskIntoConstraints = false
        signLabel.font = UIFont.systemFont(ofSize: 13)
        signLabel.textColor = Theme12.sub
        signLabel.textAlignment = .center
        signLabel.numberOfLines = 0
        signLabel.translatesAutoresizingMaskIntoConstraints = false
        action.setTitle("发消息", for: .normal)
        action.setTitleColor(.white, for: .normal)
        action.backgroundColor = Theme12.primary
        action.layer.cornerRadius = 10
        action.titleLabel?.font = UIFont.systemFont(ofSize: 15, weight: .medium)
        action.addTarget(self, action: #selector(openChat), for: .touchUpInside)
        action.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(avatar)
        view.addSubview(nameLabel)
        view.addSubview(userLabel)
        view.addSubview(signLabel)
        view.addSubview(action)

        NSLayoutConstraint.activate([
            avatar.topAnchor.constraint(equalTo: view.topAnchor, constant: 40),
            avatar.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            avatar.widthAnchor.constraint(equalToConstant: 84),
            avatar.heightAnchor.constraint(equalToConstant: 84),

            nameLabel.topAnchor.constraint(equalTo: avatar.bottomAnchor, constant: 14),
            nameLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            nameLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),

            userLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 4),
            userLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            userLabel.trailingAnchor.constraint(equalTo: nameLabel.trailingAnchor),

            signLabel.topAnchor.constraint(equalTo: userLabel.bottomAnchor, constant: 10),
            signLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 30),
            signLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -30),

            action.topAnchor.constraint(equalTo: signLabel.bottomAnchor, constant: 24),
            action.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 30),
            action.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -30),
            action.heightAnchor.constraint(equalToConstant: 44),
        ])

        avatar.set(id: uid, name: fallbackName, avatar: "", size: 84)
        nameLabel.text = fallbackName
        userLabel.text = "UID \(uid)"

        DispatchQueue.global(qos: .userInitiated).async {
            let info = try? Api.user(uid: self.uid)
            DispatchQueue.main.async {
                guard let info = info else { return }
                self.profile = info
                self.avatar.set(id: info.uid, name: info.display, avatar: info.avatar, size: 84)
                self.nameLabel.text = info.display
                self.userLabel.text = info.username.isEmpty ? "UID \(info.uid)" : "@\(info.username)"
                self.signLabel.text = info.signature.isEmpty ? "这个人很懒，什么都没写" : info.signature
                if info.uid == Prefs.uid {
                    self.action.setTitle("这是我", for: .normal)
                    self.action.backgroundColor = Theme12.sub
                } else if !info.isFriend {
                    self.action.setTitle("加为好友", for: .normal)
                }
            }
        }
    }

    @objc private func openChat() {
        guard uid != Prefs.uid else { return }
        if profile?.isFriend == false {
            DispatchQueue.global(qos: .userInitiated).async {
                try? Api.addFriend(uid: self.uid, message: "你好")
                DispatchQueue.main.async {
                    UI12.toast("好友申请已发送", on: self.view)
                    self.action.setTitle("已申请", for: .normal)
                    self.action.backgroundColor = Theme12.sub
                }
            }
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let dialog = try? Api.openDirect(peer: self.uid)
            DispatchQueue.main.async {
                guard let dialog = dialog else {
                    UI12.alert("开不了会话", "可能还不是好友", on: self)
                    return
                }
                Store12.shared.reloadDialogs()
                let chat = Chat12ViewController(chatID: dialog.chatID,
                                                title: dialog.displayTitle.isEmpty ? self.fallbackName : dialog.displayTitle,
                                                isGroup: dialog.isGroup)
                chat.hidesBottomBarWhenPushed = true
                self.navigationController?.pushViewController(chat, animated: true)
            }
        }
    }
}
