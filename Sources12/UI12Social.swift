//
//  UI12Social.swift
//  iOS 12 版新增页面：群邀请、先锋榜、我的举报、举报用户、注销账号。
//

import UIKit

// MARK: - 群邀请

final class Invites12ViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {

    private let table = UITableView(frame: .zero, style: .plain)
    private let emptyLabel = UILabel()
    private var items: [Api.GroupInvite12] = []
    private var loading = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "群邀请"
        view.backgroundColor = Theme12.bg
        table.backgroundColor = Theme12.bg
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 68
        table.separatorInset = UIEdgeInsets(top: 0, left: 72, bottom: 0, right: 0)
        table.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(table)
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: view.topAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        emptyLabel.text = "没有待处理的群邀请"
        emptyLabel.font = UIFont.systemFont(ofSize: 13)
        emptyLabel.textColor = Theme12.sub
        emptyLabel.textAlignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(emptyLabel)
        NSLayoutConstraint.activate([
            emptyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(load), for: .valueChanged)
        table.refreshControl = refresh
        load()
    }

    @objc private func load() {
        loading = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let result = try? Api.invites()
            DispatchQueue.main.async {
                self.loading = false
                self.table.refreshControl?.endRefreshing()
                self.items = result ?? []
                self.emptyLabel.isHidden = !self.items.isEmpty
                self.table.reloadData()
            }
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        items.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let reuse = "invite12"
        let cell = tableView.dequeueReusableCell(withIdentifier: reuse) ?? UITableViewCell(style: .subtitle, reuseIdentifier: reuse)
        let item = items[indexPath.row]
        cell.textLabel?.text = item.groupName.isEmpty ? "群聊 \(item.chatID)" : item.groupName
        cell.textLabel?.font = UIFont.systemFont(ofSize: 15, weight: .medium)
        cell.textLabel?.textColor = Theme12.text
        cell.detailTextLabel?.text = "\(item.inviterName.isEmpty ? "有人" : item.inviterName) 邀请你加入"
            + (item.memberCount > 0 ? " · \(item.memberCount) 人" : "")
        cell.detailTextLabel?.font = UIFont.systemFont(ofSize: 11.5)
        cell.detailTextLabel?.textColor = Theme12.sub
        cell.accessoryType = item.status.isEmpty || item.status == "pending" ? .disclosureIndicator : .none

        cell.contentView.viewWithTag(999)?.removeFromSuperview()
        let avatar = AvatarView12()
        avatar.tag = 999
        avatar.translatesAutoresizingMaskIntoConstraints = false
        cell.contentView.addSubview(avatar)
        NSLayoutConstraint.activate([
            avatar.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 16),
            avatar.centerYAnchor.constraint(equalTo: cell.contentView.centerYAnchor),
            avatar.widthAnchor.constraint(equalToConstant: 44),
            avatar.heightAnchor.constraint(equalToConstant: 44),
        ])
        avatar.set(id: item.chatID, name: item.groupName, avatar: item.groupAvatar, size: 44)
        cell.selectionStyle = .none
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = items[indexPath.row]
        guard item.status.isEmpty || item.status == "pending" else { return }
        UI12.actionSheet("\(item.groupName)", on: self, items: [
            ("接受邀请", .default, { [weak self] in self?.respond(item, accept: true) }),
            ("拒绝", .destructive, { [weak self] in self?.respond(item, accept: false) }),
        ])
    }

    private func respond(_ item: Api.GroupInvite12, accept: Bool) {
        view.isUserInteractionEnabled = false
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            var chatID = 0
            var error: String?
            do {
                chatID = try Api.respondInvite(inviteID: item.id, accept: accept)
            } catch let e {
                error = e.localizedDescription
            }
            DispatchQueue.main.async {
                self.view.isUserInteractionEnabled = true
                if let error = error {
                    UI12.alert("操作失败", error, on: self)
                    return
                }
                self.items.removeAll { $0.id == item.id }
                self.table.reloadData()
                self.emptyLabel.isHidden = !self.items.isEmpty
                if accept, chatID > 0, let nav = self.navigationController {
                    let chat = Chat12ViewController(chatID: chatID, title: item.groupName, isGroup: true)
                    nav.popViewController(animated: false)
                    nav.pushViewController(chat, animated: true)
                }
            }
        }
    }
}

// MARK: - 先锋榜

final class Pioneers12ViewController: UIViewController, UITableViewDataSource {

    private let table = UITableView(frame: .zero, style: .plain)
    private let emptyLabel = UILabel()
    private var items: [Api.Pioneer12] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "先锋榜"
        view.backgroundColor = Theme12.bg
        table.backgroundColor = Theme12.bg
        table.dataSource = self
        table.rowHeight = 62
        table.separatorInset = UIEdgeInsets(top: 0, left: 72, bottom: 0, right: 0)
        table.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(table)
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: view.topAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        emptyLabel.text = "名单还是空的"
        emptyLabel.font = UIFont.systemFont(ofSize: 13)
        emptyLabel.textColor = Theme12.sub
        emptyLabel.textAlignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(emptyLabel)
        NSLayoutConstraint.activate([
            emptyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
        load()
    }

    private func load() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let result = try? Api.pioneers()
            DispatchQueue.main.async {
                self.items = result ?? []
                self.emptyLabel.isHidden = !self.items.isEmpty
                self.table.reloadData()
            }
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        items.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let reuse = "pioneer12"
        let cell = tableView.dequeueReusableCell(withIdentifier: reuse) ?? UITableViewCell(style: .subtitle, reuseIdentifier: reuse)
        let item = items[indexPath.row]
        cell.textLabel?.text = "\(indexPath.row + 1). " + (item.name.isEmpty ? "用户 \(item.id)" : item.name)
        cell.textLabel?.font = UIFont.systemFont(ofSize: 15, weight: .medium)
        cell.textLabel?.textColor = Theme12.text
        cell.detailTextLabel?.text = item.tag.isEmpty ? "UID \(item.id)" : "\(item.tag) · UID \(item.id)"
        cell.detailTextLabel?.font = UIFont.systemFont(ofSize: 11.5)
        cell.detailTextLabel?.textColor = Theme12.sub
        cell.selectionStyle = .none

        cell.contentView.viewWithTag(999)?.removeFromSuperview()
        let avatar = AvatarView12()
        avatar.tag = 999
        avatar.translatesAutoresizingMaskIntoConstraints = false
        cell.contentView.addSubview(avatar)
        NSLayoutConstraint.activate([
            avatar.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 16),
            avatar.centerYAnchor.constraint(equalTo: cell.contentView.centerYAnchor),
            avatar.widthAnchor.constraint(equalToConstant: 40),
            avatar.heightAnchor.constraint(equalToConstant: 40),
        ])
        avatar.set(id: item.id, name: item.name, avatar: item.avatar, size: 40)
        return cell
    }
}

// MARK: - 我的举报

final class Reports12ViewController: UIViewController, UITableViewDataSource {

    private let table = UITableView(frame: .zero, style: .plain)
    private let emptyLabel = UILabel()
    private var items: [Api.ReportItem12] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "我的举报"
        view.backgroundColor = Theme12.bg
        table.backgroundColor = Theme12.bg
        table.dataSource = self
        table.rowHeight = 74
        table.separatorInset = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 0)
        table.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(table)
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: view.topAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        emptyLabel.text = "没有提交过举报"
        emptyLabel.font = UIFont.systemFont(ofSize: 13)
        emptyLabel.textColor = Theme12.sub
        emptyLabel.textAlignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(emptyLabel)
        NSLayoutConstraint.activate([
            emptyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
        load()
    }

    private func load() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let result = try? Api.myReports()
            DispatchQueue.main.async {
                self.items = result ?? []
                self.emptyLabel.isHidden = !self.items.isEmpty
                self.table.reloadData()
            }
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        items.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let reuse = "report12"
        let cell = tableView.dequeueReusableCell(withIdentifier: reuse) ?? UITableViewCell(style: .subtitle, reuseIdentifier: reuse)
        let item = items[indexPath.row]
        cell.textLabel?.text = "\(item.category.isEmpty ? "举报" : item.category) · \(statusText(item.status))"
        cell.textLabel?.font = UIFont.systemFont(ofSize: 14.5, weight: .medium)
        cell.textLabel?.textColor = Theme12.text
        cell.detailTextLabel?.text = item.reason.isEmpty ? "编号 \(item.id)" : item.reason
        cell.detailTextLabel?.font = UIFont.systemFont(ofSize: 11.5)
        cell.detailTextLabel?.textColor = Theme12.sub
        cell.detailTextLabel?.numberOfLines = 2
        cell.selectionStyle = .none
        return cell
    }

    private func statusText(_ s: String) -> String {
        switch s {
        case "pending": return "待处理"
        case "accepted", "approved": return "已受理"
        case "rejected": return "未通过"
        case "done": return "已处理"
        default: return s.isEmpty ? "已提交" : s
        }
    }
}

// MARK: - 举报用户（两步弹窗，iOS 12 没有多行输入框）

enum Report12Flow {

    static func start(userID: Int, chatID: Int, name: String, on view: UIViewController) {
        let categories = ["骚扰", "广告", "诈骗", "色情", "违法违规", "其他"]
        UI12.actionSheet("举报 \(name.isEmpty ? "该用户" : name)", on: view,
                         items: categories.map { c in
                            (c, .default, {
                                UI12.prompt("补充说明（可留空）", placeholder: "发生了什么", on: view) { text in
                                    submit(userID: userID, chatID: chatID, category: c, reason: text, on: view)
                                }
                            })
                         })
    }

    private static func submit(userID: Int, chatID: Int, category: String, reason: String,
                               on view: UIViewController) {
        DispatchQueue.global(qos: .userInitiated).async {
            var error: String?
            do {
                try Api.submitReport(targetType: "user", targetID: userID, chatID: chatID,
                                     category: category, reason: reason)
            } catch let e {
                error = e.localizedDescription
            }
            DispatchQueue.main.async {
                if let error = error {
                    UI12.alert("提交失败", error, on: view)
                } else {
                    UI12.alert("已提交", "我们会尽快处理这条举报。", on: view)
                }
            }
        }
    }
}

// MARK: - 注销账号

enum DeleteAccount12Flow {

    static func start(on view: UIViewController, done: @escaping () -> Void) {
        UI12.confirm("注销账号", "账号会被永久删除，聊天记录、好友、动态都不会保留。", destructive: "继续", on: view) {
            UI12.promptSecure("输入登录密码", placeholder: "密码", on: view) { password in
                guard !password.isEmpty else { return }
                UI12.prompt("确认注销", placeholder: "输入「注销」两个字", on: view) { text in
                    guard text == "注销" else {
                        UI12.alert("已取消", "输入不匹配，账号没有注销。", on: view)
                        return
                    }
                    perform(password: password, on: view, done: done)
                }
            }
        }
    }

    private static func perform(password: String, on view: UIViewController, done: @escaping () -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var error: String?
            do {
                try Api.deleteAccount(password: password)
            } catch let e {
                error = e.localizedDescription
            }
            DispatchQueue.main.async {
                if let error = error {
                    UI12.alert("注销失败", error, on: view)
                    return
                }
                AccountBook.remove(uid: Prefs.uid)
                // 先清当前账号，避免账号簿/登录态把它留下
                Prefs.clearAccount()
                AccountBook.setCurrent(0)
                Store12.shared.stop()
                done()
            }
        }
    }
}
