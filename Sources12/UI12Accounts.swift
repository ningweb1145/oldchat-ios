//
//  UI12Accounts.swift
//  多账号界面：登录页的账号条、设置页的账号列表（切换 / 添加 / 删除）。
//

import UIKit

/// 登录页上的一个账号圆钮：头像 + 名字，点一下直接切过去
final class AccountChip12: UIControl {

    private let avatar = AvatarView12()
    private let nameLabel = UILabel()
    private let uid: Int

    init(account: Account) {
        self.uid = account.uid
        super.init(frame: .zero)

        translatesAutoresizingMaskIntoConstraints = false

        avatar.translatesAutoresizingMaskIntoConstraints = false
        avatar.isUserInteractionEnabled = false
        addSubview(avatar)

        nameLabel.text = account.display
        nameLabel.font = UIFont.systemFont(ofSize: 11)
        nameLabel.textColor = Theme12.text
        nameLabel.textAlignment = .center
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(nameLabel)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 64),
            avatar.topAnchor.constraint(equalTo: topAnchor),
            avatar.centerXAnchor.constraint(equalTo: centerXAnchor),
            avatar.widthAnchor.constraint(equalToConstant: 48),
            avatar.heightAnchor.constraint(equalToConstant: 48),

            nameLabel.topAnchor.constraint(equalTo: avatar.bottomAnchor, constant: 4),
            nameLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
            nameLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
            nameLabel.heightAnchor.constraint(equalToConstant: 14),
        ])

        avatar.set(id: account.uid, name: account.display, avatar: account.avatar, size: 48)
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard") }
}

/// 账号列表
final class Accounts12ViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {

    private let table = UITableView(frame: .zero, style: .grouped)
    private var accounts: [Account] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "账号"
        view.backgroundColor = Theme12.bg

        table.backgroundColor = Theme12.bg
        table.dataSource = self
        table.delegate = self
        table.tableFooterView = UIView()
        table.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(table)
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: view.topAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done,
                                                           target: self, action: #selector(close))
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "添加", style: .plain,
                                                           target: self, action: #selector(addAccount))
        accounts = AccountBook.all
    }

    @objc private func close() {
        dismiss(animated: true)
    }

    @objc private func addAccount() {
        Store12.shared.prepareAddAccount()
        dismiss(animated: true)
    }

    func numberOfSections(in tableView: UITableView) -> Int { 1 }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        accounts.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        "账号密码保存在本机 Keychain，切换时自动重新登录"
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let account = accounts[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.backgroundColor = Theme12.surface
        cell.textLabel?.text = account.display
        cell.textLabel?.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        cell.textLabel?.textColor = Theme12.text
        cell.detailTextLabel?.text = "@\(account.username)"
        cell.detailTextLabel?.font = UIFont.systemFont(ofSize: 12)
        cell.detailTextLabel?.textColor = Theme12.sub
        cell.imageView?.image = avatarImage(account, size: 36)

        if account.uid == Prefs.uid {
            let tag = UILabel()
            tag.text = "当前"
            tag.font = UIFont.systemFont(ofSize: 11, weight: .semibold)
            tag.textColor = .white
            tag.backgroundColor = Theme12.primary
            tag.textAlignment = .center
            tag.layer.cornerRadius = 9
            tag.clipsToBounds = true
            tag.frame = CGRect(x: 0, y: 0, width: 42, height: 18)
            cell.accessoryView = tag
        } else {
            cell.accessoryType = .none
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let account = accounts[indexPath.row]
        guard account.uid != Prefs.uid else { return }
        Store12.shared.switchAccount(account)
        dismiss(animated: true)
    }

    func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool { true }

    func tableView(_ tableView: UITableView, titleForDeleteConfirmationButtonForRowAt indexPath: IndexPath) -> String? {
        "删除"
    }

    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle,
                   forRowAt indexPath: IndexPath) {
        guard editingStyle == .delete else { return }
        let account = accounts[indexPath.row]
        let isCurrent = account.uid == Prefs.uid
        UI12.confirm("删除「\(account.display)」？",
                     isCurrent ? "会同时退出当前登录，只从这台设备移除，不影响账号本身"
                               : "只从这台设备移除，不影响账号本身",
                     destructive: "删除", on: self) {
            Store12.shared.removeAccount(account)
            self.accounts = AccountBook.all
            self.table.reloadData()
            if isCurrent { self.dismiss(animated: true) }
        }
    }

    private func avatarImage(_ account: Account, size: CGFloat) -> UIImage {
        let color = Theme12.color(for: account.uid)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        return renderer.image { ctx in
            color.setFill()
            ctx.cgContext.fillEllipse(in: CGRect(x: 0, y: 0, width: size, height: size))
            let text = (account.display.isEmpty ? "?" : String(account.display.prefix(1))) as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: size * 0.42, weight: .semibold),
                .foregroundColor: UIColor.white,
            ]
            let s = text.size(withAttributes: attrs)
            text.draw(at: CGPoint(x: (size - s.width) / 2, y: (size - s.height) / 2),
                      withAttributes: attrs)
        }
    }
}
