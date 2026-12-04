//
//  UI12Chats.swift
//  会话列表。
//

import UIKit

final class DialogCell12: UITableViewCell {

    static let reuseID = "DialogCell12"

    private let card = UIView()
    let avatar = AvatarView12()
    let titleLabel = UILabel()
    let previewLabel = UILabel()
    let timeLabel = UILabel()
    let badge = UILabel()

    /// 卡片常态底色，按下时在它上面盖一层淡色
    private var cardColor = Theme12.surface

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        // 用透明选中层接管高亮，保留 setHighlighted 回调但不出现系统灰底
        selectionStyle = .default
        selectedBackgroundView = UIView()
        accessoryType = .none

        card.backgroundColor = Theme12.surface
        card.layer.cornerRadius = 14
        card.translatesAutoresizingMaskIntoConstraints = false
        contentView.insertSubview(card, at: 0)

        avatar.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.font = UIFont.systemFont(ofSize: 15.5, weight: .medium)
        titleLabel.textColor = Theme12.text
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        previewLabel.font = UIFont.systemFont(ofSize: 12.5)
        previewLabel.textColor = Theme12.sub
        previewLabel.translatesAutoresizingMaskIntoConstraints = false

        timeLabel.font = UIFont.systemFont(ofSize: 10.5)
        timeLabel.textColor = Theme12.sub
        timeLabel.textAlignment = .right
        timeLabel.translatesAutoresizingMaskIntoConstraints = false

        badge.font = UIFont.systemFont(ofSize: 10.5, weight: .semibold)
        badge.textColor = .white
        badge.backgroundColor = Theme12.danger
        badge.textAlignment = .center
        badge.layer.cornerRadius = 9
        badge.clipsToBounds = true
        badge.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(avatar)
        contentView.addSubview(titleLabel)
        contentView.addSubview(previewLabel)
        contentView.addSubview(timeLabel)
        contentView.addSubview(badge)

        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 8),
            card.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),
            card.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 3),
            card.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -3),

            avatar.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            avatar.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            avatar.widthAnchor.constraint(equalToConstant: 46),
            avatar.heightAnchor.constraint(equalToConstant: 46),

            titleLabel.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 12),
            titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(equalTo: timeLabel.leadingAnchor, constant: -8),

            timeLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            timeLabel.topAnchor.constraint(equalTo: titleLabel.topAnchor),

            previewLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            previewLabel.trailingAnchor.constraint(equalTo: badge.leadingAnchor, constant: -8),
            previewLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 5),

            badge.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            badge.centerYAnchor.constraint(equalTo: previewLabel.centerYAnchor),
            badge.heightAnchor.constraint(equalToConstant: 18),
            badge.widthAnchor.constraint(greaterThanOrEqualToConstant: 18),
        ])
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard") }

    override func setHighlighted(_ highlighted: Bool, animated: Bool) {
        super.setHighlighted(highlighted, animated: animated)
        UIView.animate(withDuration: animated ? 0.12 : 0) {
            self.card.backgroundColor = highlighted
                ? Theme12.primary.withAlphaComponent(0.10)
                : self.cardColor
        }
    }

    func configure(_ dialog: Dialog) {
        cardColor = Theme12.surface.withAlphaComponent(HomeBackground12.shared.enabled ? 0.88 : 1)
        card.backgroundColor = cardColor
        avatar.set(id: dialog.chatID, name: dialog.displayTitle,
                   avatar: dialog.avatar, size: 46)
        titleLabel.text = dialog.displayTitle
        previewLabel.text = dialog.preview.isEmpty ? " " : dialog.preview
        timeLabel.text = Fmt12.listTime(dialog.activity)
        if dialog.unread > 0 && !dialog.isMuted {
            badge.isHidden = false
            // 前后留一个空格，两位数也不会顶到圆角边缘
            badge.text = " \(UI12.badge(dialog.unread)) "
        } else {
            badge.isHidden = true
            badge.text = nil
        }
    }
}

final class Chats12ViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {

    private let table = UITableView(frame: .zero, style: .plain)
    private var rows: [Dialog] = []
    private let refresh = UIRefreshControl()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "消息"
        view.backgroundColor = Theme12.bg

        table.tableFooterView = UIView()
        table.rowHeight = 70
        table.separatorStyle = .none
        table.contentInset = UIEdgeInsets(top: 4, left: 0, bottom: 8, right: 0)
        table.dataSource = self
        table.delegate = self
        table.register(DialogCell12.self, forCellReuseIdentifier: DialogCell12.reuseID)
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

        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "刷新", style: .plain,
                                                           target: self, action: #selector(pullRefresh))

        NotificationCenter.default.addObserver(self, selector: #selector(storeChanged),
                                               name: .oc12StoreChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(homeChanged),
                                               name: .oc12HomeBackgroundChanged, object: nil)
        rows = Store12.shared.dialogs
        installBackground()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        rows = Store12.shared.dialogs
        installBackground()
        table.reloadData()
        if rows.isEmpty { pullRefresh() }
    }

    @objc private func homeChanged() {
        installBackground()
        table.reloadData()
    }

    /// 主页背景：预模糊图铺满 + 一层底色，卡片用 88% 白，文字始终清楚
    private func installBackground() {
        table.backgroundView = nil
        guard let image = HomeBackground12.shared.blurred ?? HomeBackground12.shared.image else {
            // 没有背景图时用浅灰蓝打底，白卡片才浮得起来；用白色会和卡片糊成一整片
            table.backgroundColor = Theme12.bg
            return
        }
        table.backgroundColor = .clear

        let box = UIView()
        box.backgroundColor = Theme12.bg

        let picture = UIImageView(image: image)
        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        picture.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(picture)

        let dim = UIView()
        dim.backgroundColor = Theme12.bg.withAlphaComponent(HomeBackground12.shared.dim)
        dim.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(dim)

        NSLayoutConstraint.activate([
            picture.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            picture.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            picture.topAnchor.constraint(equalTo: box.topAnchor),
            picture.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            dim.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            dim.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            dim.topAnchor.constraint(equalTo: box.topAnchor),
            dim.bottomAnchor.constraint(equalTo: box.bottomAnchor),
        ])
        table.backgroundView = box
    }

    @objc private func storeChanged() {
        rows = Store12.shared.dialogs
        table.reloadData()
        refresh.endRefreshing()
    }

    @objc private func pullRefresh() {
        DispatchQueue.global(qos: .userInitiated).async {
            Store12.shared.reloadAll()
            DispatchQueue.main.async { self.refresh.endRefreshing() }
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        rows.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: DialogCell12.reuseID, for: indexPath)
        if let cell = cell as? DialogCell12 { cell.configure(rows[indexPath.row]) }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let dialog = rows[indexPath.row]
        let chat = Chat12ViewController(chatID: dialog.chatID,
                                        title: dialog.displayTitle,
                                        isGroup: dialog.isGroup)
        chat.hidesBottomBarWhenPushed = true
        navigationController?.pushViewController(chat, animated: true)
    }

    func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool { true }

    func tableView(_ tableView: UITableView, editActionsForRowAt indexPath: IndexPath) -> [UITableViewRowAction]? {
        let dialog = rows[indexPath.row]
        let mute = UITableViewRowAction(style: .normal,
                                        title: dialog.isMuted ? "取消免打扰" : "免打扰") { _, _ in
            DispatchQueue.global(qos: .userInitiated).async {
                _ = try? Api.setDialogSettings(chatID: dialog.chatID, muted: !dialog.isMuted)
                Store12.shared.reloadDialogs()
            }
        }
        mute.backgroundColor = Theme12.sub
        return [mute]
    }
}
