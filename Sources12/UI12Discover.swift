//
//  UI12Discover.swift
//  iOS 12 分支「发现」：朋友圈、表情广场、主题市场、称号、刮刮乐、金币签到。
//  全程 UIKit + 同步调用，不用 SwiftUI / async-await / Combine / SF Symbols。
//

import UIKit

// MARK: - 颜色小工具

extension UIColor {

    /// "4A6C9B" / "#4A6C9B" / "#4A6C9BFF" 都能吃，解析不出来就用兜底色
    static func oc12(hex raw: String, fallback: UIColor = Theme12.primary) -> UIColor {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if s.hasPrefix("#") { s.removeFirst() }
        if s.count == 3 {
            var out = ""
            for c in s { out.append(c); out.append(c) }
            s = out
        }
        guard (s.count == 6 || s.count == 8), let v = UInt32(s, radix: 16) else { return fallback }
        let alpha = s.count == 8
        let r = CGFloat((v >> (alpha ? 24 : 16)) & 0xFF) / 255
        let g = CGFloat((v >> (alpha ? 16 : 8)) & 0xFF) / 255
        let b = CGFloat((v >> (alpha ? 8 : 0)) & 0xFF) / 255
        let a = alpha ? CGFloat(v & 0xFF) / 255 : 1
        return UIColor(red: r, green: g, blue: b, alpha: a)
    }
}

// MARK: - 时间人话

enum MomentTime12 {

    static func text(_ date: Date) -> String {
        let delta = -date.timeIntervalSinceNow
        guard date.timeIntervalSince1970 > 0 else { return "" }
        if delta < 60 { return "刚刚" }
        if delta < 3600 { return "\(Int(delta / 60)) 分钟前" }
        if delta < 86400 { return "\(Int(delta / 3600)) 小时前" }
        if delta < 86400 * 2 { return "昨天 \(Fmt12.chatTime(date))" }
        if delta < 86400 * 7 { return "\(Int(delta / 86400)) 天前" }
        return Fmt12.chatTime(date)
    }
}

// MARK: - 单图预览（任意 http / ocmedia 引用）

final class PhotoPreview12ViewController: UIViewController {

    var ref: String = ""

    private let imageView = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .whiteLarge)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        imageView.contentMode = .scaleAspectFit
        imageView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: view.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            imageView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.hidesWhenStopped = true
        spinner.startAnimating()
        view.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
        view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(close)))

        let raw = ref
        ImageLoader12.shared.load(raw) { [weak self] image in
            guard let self = self else { return }
            self.spinner.stopAnimating()
            self.imageView.image = image
            if image == nil { UI12.toast("图片加载失败", on: self.view) }
        }
    }

    @objc private func close() {
        dismiss(animated: true, completion: nil)
    }
}

// MARK: - 图片九宫格

final class MomentGrid12: UIView {

    static let side: CGFloat = 92
    static let gap: CGFloat = 6
    static let columns = 3

    private var tiles: [UIImageView] = []
    private var moreLabel: UILabel?
    var onTap: ((Int) -> Void)?

    static func height(for count: Int) -> CGFloat {
        let n = min(max(count, 0), 9)
        guard n > 0 else { return 0 }
        let rows = (n + columns - 1) / columns
        return CGFloat(rows) * side + CGFloat(rows - 1) * gap
    }

    func setImages(_ refs: [String]) {
        for tile in tiles { tile.removeFromSuperview() }
        tiles = []
        moreLabel?.removeFromSuperview()
        moreLabel = nil

        let shown = Array(refs.prefix(9))
        for (index, ref) in shown.enumerated() {
            let tile = UIImageView()
            tile.backgroundColor = Theme12.line
            tile.contentMode = .scaleAspectFill
            tile.clipsToBounds = true
            tile.layer.cornerRadius = 6
            tile.isUserInteractionEnabled = true
            tile.tag = index
            tile.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tileTapped(_:))))
            addSubview(tile)
            tiles.append(tile)
            ImageLoader12.shared.load(ref) { [weak tile] image in tile?.image = image }
        }

        // 超过 9 张时在第 9 格盖个「+N」
        if refs.count > 9, let last = tiles.last {
            let mask = UILabel()
            mask.text = "+\(refs.count - 9)"
            mask.textColor = .white
            mask.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
            mask.textAlignment = .center
            mask.backgroundColor = UIColor(white: 0, alpha: 0.45)
            last.addSubview(mask)
            mask.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                mask.topAnchor.constraint(equalTo: last.topAnchor),
                mask.bottomAnchor.constraint(equalTo: last.bottomAnchor),
                mask.leadingAnchor.constraint(equalTo: last.leadingAnchor),
                mask.trailingAnchor.constraint(equalTo: last.trailingAnchor),
            ])
            moreLabel = mask
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let step = MomentGrid12.side + MomentGrid12.gap
        for (index, tile) in tiles.enumerated() {
            let row = index / MomentGrid12.columns
            let col = index % MomentGrid12.columns
            tile.frame = CGRect(x: CGFloat(col) * step, y: CGFloat(row) * step,
                                width: MomentGrid12.side, height: MomentGrid12.side)
        }
    }

    @objc private func tileTapped(_ gesture: UITapGestureRecognizer) {
        onTap?(gesture.view?.tag ?? 0)
    }
}

// MARK: - 朋友圈单元格

final class MomentCell12: UITableViewCell {

    static let reuseID = "MomentCell12"

    private let avatar = AvatarView12()
    private let nameLabel = UILabel()
    private let timeLabel = UILabel()
    private let bodyLabel = UILabel()
    private let grid = MomentGrid12()
    private let commentsLabel = UILabel()
    private let likeButton = UIButton(type: .system)
    private let commentButton = UIButton(type: .system)
    private let deleteButton = UIButton(type: .system)
    private let actionRow = UIStackView()
    private let stack = UIStackView()
    private let separator = UIView()
    private var gridHeight: NSLayoutConstraint!

    var onLike: (() -> Void)?
    var onComment: (() -> Void)?
    var onDelete: (() -> Void)?
    var onImage: ((Int) -> Void)?
    var onAvatar: (() -> Void)?
    var onLongPress: (() -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = Theme12.surface
        contentView.backgroundColor = Theme12.surface

        avatar.translatesAutoresizingMaskIntoConstraints = false
        avatar.isUserInteractionEnabled = true
        avatar.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(avatarTapped)))
        NSLayoutConstraint.activate([
            avatar.widthAnchor.constraint(equalToConstant: 40),
            avatar.heightAnchor.constraint(equalToConstant: 40),
        ])

        nameLabel.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        nameLabel.textColor = Theme12.primary
        nameLabel.numberOfLines = 1

        timeLabel.font = UIFont.systemFont(ofSize: 11)
        timeLabel.textColor = Theme12.sub

        let nameBox = UIStackView(arrangedSubviews: [nameLabel, timeLabel])
        nameBox.axis = .vertical
        nameBox.spacing = 2
        nameBox.alignment = .leading

        let header = UIStackView(arrangedSubviews: [avatar, nameBox])
        header.axis = .horizontal
        header.spacing = 10
        header.alignment = .top

        bodyLabel.font = UIFont.systemFont(ofSize: 15)
        bodyLabel.textColor = Theme12.text
        bodyLabel.numberOfLines = 0

        grid.translatesAutoresizingMaskIntoConstraints = false
        gridHeight = grid.heightAnchor.constraint(equalToConstant: 0)
        gridHeight.priority = .required
        gridHeight.isActive = true
        grid.onTap = { [weak self] index in self?.onImage?(index) }

        commentsLabel.font = UIFont.systemFont(ofSize: 13)
        commentsLabel.textColor = Theme12.text
        commentsLabel.numberOfLines = 0

        if #available(iOS 13.0, *) {
            likeButton.setImage(UIImage(systemName: "hand.thumbsup"), for: .normal)
        }
        likeButton.titleLabel?.font = UIFont.systemFont(ofSize: 12.5)
        likeButton.tintColor = Theme12.sub
        likeButton.setTitleColor(Theme12.sub, for: .normal)
        likeButton.addTarget(self, action: #selector(likeTapped), for: .touchUpInside)

        commentButton.setTitle("评论", for: .normal)
        commentButton.titleLabel?.font = UIFont.systemFont(ofSize: 12.5)
        commentButton.setTitleColor(Theme12.sub, for: .normal)
        commentButton.addTarget(self, action: #selector(commentTapped), for: .touchUpInside)

        deleteButton.setTitle("删除", for: .normal)
        deleteButton.titleLabel?.font = UIFont.systemFont(ofSize: 12.5)
        deleteButton.setTitleColor(Theme12.danger, for: .normal)
        deleteButton.addTarget(self, action: #selector(deleteTapped), for: .touchUpInside)

        let spacer = UIView()
        actionRow.axis = .horizontal
        actionRow.spacing = 18
        actionRow.alignment = .center
        actionRow.addArrangedSubview(likeButton)
        actionRow.addArrangedSubview(commentButton)
        actionRow.addArrangedSubview(spacer)
        actionRow.addArrangedSubview(deleteButton)
        actionRow.translatesAutoresizingMaskIntoConstraints = false
        actionRow.heightAnchor.constraint(equalToConstant: 26).isActive = true

        stack.axis = .vertical
        stack.spacing = 7
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(header)
        stack.addArrangedSubview(bodyLabel)
        stack.addArrangedSubview(grid)
        stack.addArrangedSubview(commentsLabel)
        stack.addArrangedSubview(actionRow)
        stack.setCustomSpacing(9, after: grid)
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -11),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14),
        ])

        separator.backgroundColor = Theme12.line
        separator.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(separator)
        NSLayoutConstraint.activate([
            separator.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 64),
            separator.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            separator.heightAnchor.constraint(equalToConstant: 0.5),
        ])

        let press = UILongPressGestureRecognizer(target: self, action: #selector(pressed(_:)))
        contentView.addGestureRecognizer(press)
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard") }

    func configure(_ moment: Moment) {
        avatar.set(id: moment.uid, name: moment.name, avatar: moment.avatar, size: 40)
        nameLabel.text = moment.name.isEmpty ? "用户\(moment.uid)" : moment.name
        timeLabel.text = MomentTime12.text(moment.createdAt)

        let body = moment.body.trimmingCharacters(in: .whitespacesAndNewlines)
        bodyLabel.text = body
        bodyLabel.isHidden = body.isEmpty

        let refs = moment.images.isEmpty ? moment.mediaIDs.map { String($0) } : moment.images
        grid.isHidden = refs.isEmpty
        gridHeight.constant = MomentGrid12.height(for: refs.count)
        grid.setImages(refs)

        let comments = moment.comments
        commentsLabel.isHidden = comments.isEmpty
        if !comments.isEmpty {
            let text = NSMutableAttributedString()
            for (index, comment) in comments.enumerated() {
                if index > 0 { text.append(NSAttributedString(string: "\n")) }
                let who = comment.name.isEmpty ? "用户\(comment.uid)" : comment.name
                text.append(NSAttributedString(string: who + "：",
                                               attributes: [.font: UIFont.systemFont(ofSize: 13, weight: .medium),
                                                            .foregroundColor: Theme12.primary]))
                text.append(NSAttributedString(string: comment.body,
                                               attributes: [.font: UIFont.systemFont(ofSize: 13),
                                                            .foregroundColor: Theme12.text]))
            }
            commentsLabel.attributedText = text
        } else {
            commentsLabel.attributedText = nil
        }

        if #available(iOS 13.0, *) {
            let symbol = moment.liked ? "hand.thumbsup.fill" : "hand.thumbsup"
            likeButton.setImage(UIImage(systemName: symbol), for: .normal)
        }
        let likeTitle = moment.likeCount > 0 ? " \(moment.likeCount)" : " 赞"
        likeButton.setTitle(likeTitle, for: .normal)
        likeButton.tintColor = moment.liked ? Theme12.primary : Theme12.sub
        likeButton.setTitleColor(moment.liked ? Theme12.primary : Theme12.sub, for: .normal)

        deleteButton.isHidden = !moment.canDelete
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        onLike = nil; onComment = nil; onDelete = nil; onImage = nil; onAvatar = nil; onLongPress = nil
    }

    @objc private func likeTapped() { onLike?() }
    @objc private func commentTapped() { onComment?() }
    @objc private func deleteTapped() { onDelete?() }
    @objc private func avatarTapped() { onAvatar?() }

    @objc private func pressed(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        onLongPress?()
    }
}

// MARK: - 朋友圈

final class Moments12ViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {

    private let table = UITableView(frame: .zero, style: .plain)
    private let refresh = UIRefreshControl()
    private var items: [Moment] = []
    private var loading = false
    private var reachedEnd = false
    private var busyLike: Set<Int> = []

    private let uid: Int
    private var ownerName: String

    init(uid: Int, fallbackName: String = "") {
        self.uid = max(0, uid)
        self.ownerName = fallbackName
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard") }

    private var mineFeed: Bool { uid == 0 || uid == Prefs.uid }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme12.bg
        title = uid == 0 ? "朋友圈" : (ownerName.isEmpty ? "TA 的朋友圈" : "\(ownerName)的朋友圈")

        table.backgroundColor = Theme12.bg
        table.dataSource = self
        table.delegate = self
        table.separatorStyle = .none
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 140
        table.register(MomentCell12.self, forCellReuseIdentifier: MomentCell12.reuseID)
        table.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(table)
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: view.topAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        refresh.addTarget(self, action: #selector(pulled), for: .valueChanged)
        if #available(iOS 10.0, *) {
            table.refreshControl = refresh
        } else {
            table.addSubview(refresh)
        }

        if mineFeed {
            navigationItem.rightBarButtonItem = UIBarButtonItem(title: "发布", style: .plain,
                                                                target: self, action: #selector(compose))
        }

        load(reset: true)
    }

    @objc private func pulled() { load(reset: true) }

    private func load(reset: Bool) {
        if loading { return }
        loading = true
        if reset { reachedEnd = false }
        let before = reset ? 0 : (items.last?.id ?? 0)
        let target = uid
        DispatchQueue.global(qos: .userInitiated).async {
            var list: [Moment] = []
            var failure: String?
            do {
                list = target > 0 ? try Api.userMoments(uid: target, beforeID: before)
                                  : try Api.momentsFeed(beforeID: before)
            } catch {
                failure = error.localizedDescription
            }
            DispatchQueue.main.async {
                self.loading = false
                self.refresh.endRefreshing()
                if let failure = failure {
                    UI12.toast(failure, on: self.view)
                    return
                }
                if reset {
                    self.items = list
                } else {
                    let known = Set(self.items.map { $0.id })
                    self.items.append(contentsOf: list.filter { !known.contains($0.id) })
                }
                if list.isEmpty { self.reachedEnd = true }
                if let first = list.first, self.ownerName.isEmpty, target > 0 {
                    self.ownerName = first.name
                    if !self.ownerName.isEmpty { self.title = "\(self.ownerName)的朋友圈" }
                }
                self.table.reloadData()
            }
        }
    }

    // MARK: 表格

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: MomentCell12.reuseID, for: indexPath)
        guard let cell = cell as? MomentCell12 else { return UITableViewCell() }
        let moment = items[indexPath.row]
        cell.configure(moment)
        cell.onLike = { [weak self] in self?.toggleLike(moment) }
        cell.onComment = { [weak self] in self?.comment(moment) }
        cell.onDelete = { [weak self] in self?.delete(moment) }
        cell.onAvatar = { [weak self] in self?.openProfile(moment) }
        cell.onLongPress = { [weak self] in self?.menu(moment) }
        cell.onImage = { [weak self] index in self?.preview(moment, at: index) }
        return cell
    }

    func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        guard !reachedEnd, !loading, indexPath.row >= items.count - 2 else { return }
        load(reset: false)
    }

    // MARK: 动作

    private func toggleLike(_ moment: Moment) {
        guard !busyLike.contains(moment.id) else { return }
        busyLike.insert(moment.id)
        DispatchQueue.global(qos: .userInitiated).async {
            var result: (liked: Bool, count: Int)?
            var failure: String?
            do { result = try Api.likeMoment(id: moment.id) }
            catch { failure = error.localizedDescription }
            DispatchQueue.main.async {
                self.busyLike.remove(moment.id)
                if let failure = failure {
                    UI12.toast(failure, on: self.view)
                    return
                }
                guard let result = result,
                      let index = self.items.firstIndex(where: { $0.id == moment.id }) else { return }
                self.items[index].liked = result.liked
                self.items[index].likeCount = result.count
                self.table.reloadRows(at: [IndexPath(row: index, section: 0)], with: .none)
            }
        }
    }

    private func comment(_ moment: Moment) {
        UI12.prompt("评论", placeholder: "说点什么…", on: self) { [weak self] text in
            guard let self = self else { return }
            let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                var failure: String?
                do { _ = try Api.commentMoment(id: moment.id, body: body) }
                catch { failure = error.localizedDescription }
                DispatchQueue.main.async {
                    if let failure = failure {
                        UI12.toast(failure, on: self.view)
                        return
                    }
                    self.load(reset: true)
                }
            }
        }
    }

    private func delete(_ moment: Moment) {
        UI12.confirm("删除这条朋友圈？", "删掉之后找不回来了", destructive: "删除", on: self) { [weak self] in
            guard let self = self else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                var failure: String?
                do { try Api.deleteMoment(id: moment.id) }
                catch { failure = error.localizedDescription }
                DispatchQueue.main.async {
                    if let failure = failure {
                        UI12.toast(failure, on: self.view)
                        return
                    }
                    self.items.removeAll { $0.id == moment.id }
                    self.table.reloadData()
                }
            }
        }
    }

    private func menu(_ moment: Moment) {
        var items: [(String, UIAlertAction.Style, () -> Void)] = [
            ("复制文字", .default, { UIPasteboard.general.string = moment.body }),
            ("评论", .default, { [weak self] in self?.comment(moment) }),
            ("赞", .default, { [weak self] in self?.toggleLike(moment) }),
        ]
        if moment.canDelete {
            items.append(("删除", .destructive, { [weak self] in self?.delete(moment) }))
        }
        UI12.actionSheet("这条朋友圈", on: self, items: items)
    }

    private func preview(_ moment: Moment, at index: Int) {
        let refs = moment.images.isEmpty ? moment.mediaIDs.map { String($0) } : moment.images
        guard index >= 0, index < refs.count else { return }
        let box = PhotoPreview12ViewController()
        box.ref = refs[index]
        box.modalTransitionStyle = .crossDissolve
        present(box, animated: true, completion: nil)
    }

    private func openProfile(_ moment: Moment) {
        guard moment.uid > 0 else { return }
        if moment.uid == Prefs.uid {
            let me = Profile12ViewController(uid: Prefs.uid, fallbackName: Prefs.nickname)
            me.hidesBottomBarWhenPushed = true
            navigationController?.pushViewController(me, animated: true)
        } else {
            let other = Profile12ViewController(uid: moment.uid, fallbackName: moment.name)
            other.hidesBottomBarWhenPushed = true
            navigationController?.pushViewController(other, animated: true)
        }
    }

    @objc private func compose() {
        let box = MomentCompose12ViewController()
        box.onPosted = { [weak self] in
            self?.load(reset: true)
        }
        let nav = UINavigationController(rootViewController: box)
        present(nav, animated: true, completion: nil)
    }
}

// MARK: - 发布朋友圈

final class MomentCompose12ViewController: UIViewController, UITextViewDelegate,
                                         UIImagePickerControllerDelegate, UINavigationControllerDelegate {

    var onPosted: (() -> Void)?

    private let textView = UITextView()
    private let placeholder = UILabel()
    private let scroll = UIScrollView()
    private let photoRow = UIStackView()
    private let addButton = UIButton(type: .system)
    private let overlay = UIView()
    private let spinner = UIActivityIndicatorView(style: .whiteLarge)
    private var photos: [UIImage] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "发朋友圈"
        view.backgroundColor = Theme12.surface
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "取消", style: .plain,
                                                           target: self, action: #selector(cancel))
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "发布", style: .done,
                                                            target: self, action: #selector(publish))

        textView.font = UIFont.systemFont(ofSize: 16)
        textView.textColor = Theme12.text
        textView.delegate = self
        textView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(textView)
        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            textView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            textView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            textView.heightAnchor.constraint(equalToConstant: 150),
        ])

        placeholder.text = "这一刻的想法…"
        placeholder.font = UIFont.systemFont(ofSize: 16)
        placeholder.textColor = Theme12.sub
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(placeholder)
        NSLayoutConstraint.activate([
            placeholder.topAnchor.constraint(equalTo: textView.topAnchor, constant: 8),
            placeholder.leadingAnchor.constraint(equalTo: textView.leadingAnchor, constant: 5),
        ])

        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.showsHorizontalScrollIndicator = false
        view.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: textView.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            scroll.heightAnchor.constraint(equalToConstant: 76),
        ])

        photoRow.axis = .horizontal
        photoRow.spacing = 8
        photoRow.alignment = .center
        photoRow.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(photoRow)
        NSLayoutConstraint.activate([
            photoRow.topAnchor.constraint(equalTo: scroll.topAnchor),
            photoRow.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            photoRow.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            photoRow.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            photoRow.heightAnchor.constraint(equalTo: scroll.heightAnchor),
        ])

        addButton.setTitle("＋ 图片", for: .normal)
        addButton.titleLabel?.font = UIFont.systemFont(ofSize: 14)
        addButton.setTitleColor(Theme12.primary, for: .normal)
        addButton.layer.borderColor = Theme12.line.cgColor
        addButton.layer.borderWidth = 1
        addButton.layer.cornerRadius = 8
        addButton.addTarget(self, action: #selector(pickPhoto), for: .touchUpInside)
        addButton.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            addButton.widthAnchor.constraint(equalToConstant: 72),
            addButton.heightAnchor.constraint(equalToConstant: 72),
        ])
        photoRow.addArrangedSubview(addButton)

        overlay.backgroundColor = UIColor(white: 0, alpha: 0.25)
        overlay.isHidden = true
        overlay.translatesAutoresizingMaskIntoConstraints = false
        spinner.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(spinner)
        view.addSubview(overlay)
        NSLayoutConstraint.activate([
            overlay.topAnchor.constraint(equalTo: view.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            overlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            spinner.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),
        ])
        view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard)))
    }

    func textViewDidChange(_ textView: UITextView) {
        placeholder.isHidden = !textView.text.isEmpty
    }

    @objc private func dismissKeyboard() { view.endEditing(true) }

    @objc private func cancel() { dismiss(animated: true, completion: nil) }

    @objc private func pickPhoto() {
        guard photos.count < 9 else { UI12.toast("最多 9 张", on: view); return }
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "从相册选", style: .default) { _ in self.openPicker() })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = addButton
            pop.sourceRect = addButton.bounds
        }
        present(sheet, animated: true, completion: nil)
    }

    private func openPicker() {
        guard UIImagePickerController.isSourceTypeAvailable(.photoLibrary) else {
            UI12.toast("这台设备没有相册", on: view)
            return
        }
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.delegate = self
        present(picker, animated: true, completion: nil)
    }

    func imagePickerController(_ picker: UIImagePickerController,
                               didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        picker.dismiss(animated: true) {
            if let image = info[.originalImage] as? UIImage {
                self.photos.append(image)
                self.rebuildPhotos()
            }
        }
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true, completion: nil)
    }

    private func rebuildPhotos() {
        for view in photoRow.arrangedSubviews where view !== addButton {
            photoRow.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        for (index, image) in photos.enumerated() {
            let thumb = UIButton(type: .custom)
            thumb.setImage(image, for: .normal)
            thumb.imageView?.contentMode = .scaleAspectFill
            thumb.clipsToBounds = true
            thumb.layer.cornerRadius = 8
            thumb.tag = index
            thumb.addTarget(self, action: #selector(removePhoto(_:)), for: .touchUpInside)
            thumb.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                thumb.widthAnchor.constraint(equalToConstant: 72),
                thumb.heightAnchor.constraint(equalToConstant: 72),
            ])
            photoRow.insertArrangedSubview(thumb, at: index)
        }
        addButton.isHidden = photos.count >= 9
    }

    @objc private func removePhoto(_ sender: UIButton) {
        guard sender.tag < photos.count else { return }
        photos.remove(at: sender.tag)
        rebuildPhotos()
    }

    @objc private func publish() {
        let body = textView.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty || !photos.isEmpty else {
            UI12.toast("写点什么再发吧", on: view)
            return
        }
        view.endEditing(true)
        setBusy(true)
        let shots = photos
        DispatchQueue.global(qos: .userInitiated).async {
            var mediaIDs: [Int] = []
            var failure: String?
            do {
                for (index, image) in shots.enumerated() {
                    let scaled = image.oc12Scaled(maxSide: 1600)
                    let data = scaled.jpegData(compressionQuality: 0.85) ?? Data()
                    let id = try Api.upload(data, mime: "image/jpeg", filename: "moment_\(index).jpg")
                    mediaIDs.append(id)
                }
                _ = try Api.createMoment(body: body, mediaIDs: mediaIDs)
            } catch {
                failure = error.localizedDescription
            }
            DispatchQueue.main.async {
                self.setBusy(false)
                if let failure = failure {
                    UI12.toast(failure, on: self.view)
                    return
                }
                self.onPosted?()
                self.dismiss(animated: true, completion: nil)
            }
        }
    }

    private func setBusy(_ busy: Bool) {
        overlay.isHidden = !busy
        if busy { spinner.startAnimating() } else { spinner.stopAnimating() }
        navigationItem.rightBarButtonItem?.isEnabled = !busy
        navigationItem.leftBarButtonItem?.isEnabled = !busy
    }
}

// MARK: - 发现首页

final class Discover12ViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {

    private let table = UITableView(frame: .zero, style: .grouped)
    private let rows: [(title: String, sub: String)] = [
        ("朋友圈", "看看大家最近在想什么"),
        ("表情广场", "收集、上传表情"),
        ("主题市场", "换一套聊天皮肤"),
        ("我的称号", "解锁并佩戴称号"),
        ("刮刮乐", "每天刮一张，攒金币"),
        ("金币与签到", "余额、每日签到"),
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "发现"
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
    }

    func numberOfSections(in tableView: UITableView) -> Int { 1 }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        "社区与趣味"
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        let row = rows[indexPath.row]
        cell.textLabel?.text = row.title
        cell.textLabel?.font = UIFont.systemFont(ofSize: 15.5)
        cell.textLabel?.textColor = Theme12.text
        cell.detailTextLabel?.text = row.sub
        cell.detailTextLabel?.font = UIFont.systemFont(ofSize: 11.5)
        cell.detailTextLabel?.textColor = Theme12.sub
        cell.accessoryType = .disclosureIndicator
        cell.backgroundColor = Theme12.surface
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        var target: UIViewController
        switch indexPath.row {
        case 0:
            target = Moments12ViewController(uid: 0)
        case 1:
            target = EmojiPlaza12ViewController()
        case 2:
            target = ThemeMarket12ViewController()
        case 3:
            target = Titles12ViewController()
        case 4:
            target = Scratch12ViewController()
        default:
            target = Wallet12ViewController()
        }
        target.hidesBottomBarWhenPushed = true
        navigationController?.pushViewController(target, animated: true)
    }
}

// MARK: - 表情广场

final class EmojiPlaza12ViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {

    private let table = UITableView(frame: .zero, style: .plain)
    private let refresh = UIRefreshControl()
    private var items: [EmojiItem] = []
    private var loading = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "表情广场"
        view.backgroundColor = Theme12.bg
        table.backgroundColor = Theme12.bg
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 64
        table.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(table)
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: view.topAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        refresh.addTarget(self, action: #selector(pulled), for: .valueChanged)
        if #available(iOS 10.0, *) { table.refreshControl = refresh }
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "上传", style: .plain,
                                                            target: self, action: #selector(upload))
        load()
    }

    @objc private func pulled() { load() }

    private func load() {
        if loading { return }
        loading = true
        DispatchQueue.global(qos: .userInitiated).async {
            var list: [EmojiItem] = []
            var failure: String?
            do { list = try Api.emojiPlaza() }
            catch { failure = error.localizedDescription }
            DispatchQueue.main.async {
                self.loading = false
                self.refresh.endRefreshing()
                if let failure = failure {
                    UI12.toast(failure, on: self.view)
                    return
                }
                self.items = list
                self.table.reloadData()
            }
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "EmojiCell12")
        let item = items[indexPath.row]
        cell.textLabel?.text = item.name.isEmpty ? "表情 \(item.id)" : item.name
        cell.textLabel?.font = UIFont.systemFont(ofSize: 14.5)
        cell.textLabel?.textColor = Theme12.text
        let owner = item.ownerName.isEmpty ? (item.ownerID > 0 ? "用户\(item.ownerID)" : "") : item.ownerName
        cell.detailTextLabel?.text = owner.isEmpty ? "点开看大图" : "来自 \(owner)"
        cell.detailTextLabel?.font = UIFont.systemFont(ofSize: 11.5)
        cell.detailTextLabel?.textColor = Theme12.sub
        cell.imageView?.image = nil
        cell.accessoryType = .disclosureIndicator
        cell.backgroundColor = Theme12.surface

        let ref = item.url.isEmpty ? String(item.mediaID) : item.url
        ImageLoader12.shared.load(ref) { [weak cell] image in
            guard let cell = cell else { return }
            if let image = image {
                cell.imageView?.image = image.oc12Scaled(maxSide: 120)
                cell.setNeedsLayout()
            }
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = items[indexPath.row]
        let saved = EmojiBook12.shared.isSaved(mediaID: item.mediaID, remote: item.url)
        UI12.actionSheet(item.name.isEmpty ? "表情" : item.name, on: self, items: [
            ("看大图", .default, { self.showPreview(item) }),
            (saved ? "已收藏" : "收藏到我的表情", .default, {
                guard !saved else {
                    UI12.toast("已经在「我的表情」里了", on: self.view)
                    return
                }
                self.favorite(item)
            }),
        ])
    }

    private func showPreview(_ item: EmojiItem) {
        let ref = item.url.isEmpty ? String(item.mediaID) : item.url
        let box = PhotoPreview12ViewController()
        box.ref = ref
        present(box, animated: true, completion: nil)
    }

    /// 收藏＝现在就把图存到本机，不保存链接
    private func favorite(_ item: EmojiItem) {
        UI12.toast("正在保存…", on: view)
        DispatchQueue.global(qos: .userInitiated).async {
            let image = EmojiBook12.shared.fetchPlazaImage(item)
            DispatchQueue.main.async {
                guard let image = image else {
                    UI12.toast("图片下载失败，检查网络", on: self.view)
                    return
                }
                if EmojiBook12.shared.add(image: image, name: item.name,
                                           mediaID: item.mediaID, remote: item.url,
                                           fromPlaza: true) == nil {
                    UI12.toast("保存到本机失败", on: self.view)
                } else {
                    UI12.toast("已收藏，聊天时在「表情 → 我的」里发送", on: self.view)
                }
            }
        }
    }

    @objc private func upload() {
        guard UIImagePickerController.isSourceTypeAvailable(.photoLibrary) else {
            UI12.toast("这台设备没有相册", on: view)
            return
        }
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.delegate = self
        present(picker, animated: true, completion: nil)
    }
}

extension EmojiPlaza12ViewController: UIImagePickerControllerDelegate, UINavigationControllerDelegate {

    func imagePickerController(_ picker: UIImagePickerController,
                               didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        guard let image = info[.originalImage] as? UIImage else {
            picker.dismiss(animated: true, completion: nil)
            return
        }
        picker.dismiss(animated: true) {
            UI12.toast("正在上传…", on: self.view)
            let scaled = image.oc12Scaled(maxSide: 512)
            DispatchQueue.global(qos: .userInitiated).async {
                var failure: String?
                do {
                    let data = scaled.pngData() ?? scaled.jpegData(compressionQuality: 0.9) ?? Data()
                    let mediaID = try Api.upload(data, mime: "image/png", filename: "emoji.png")
                    try Api.publishEmoji(mediaID: mediaID)
                } catch {
                    failure = error.localizedDescription
                }
                DispatchQueue.main.async {
                    if let failure = failure {
                        UI12.toast(failure, on: self.view)
                        return
                    }
                    UI12.toast("已发布到表情广场", on: self.view)
                    self.load()
                }
            }
        }
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true, completion: nil)
    }
}

// MARK: - 主题市场

final class ThemeMarket12ViewController: UIViewController, UITableViewDelegate, UITableViewDataSource,
                                        UIDocumentPickerDelegate {

    private let table = UITableView(frame: .zero, style: .plain)
    private let refresh = UIRefreshControl()
    private var items: [ThemeItem] = []
    private var loading = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "主题市场"
        view.backgroundColor = Theme12.bg
        table.backgroundColor = Theme12.bg
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 66
        table.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(table)
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: view.topAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        refresh.addTarget(self, action: #selector(pulled), for: .valueChanged)
        if #available(iOS 10.0, *) { table.refreshControl = refresh }
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "上传", style: .plain,
                                                            target: self, action: #selector(pickZip))
        load()
    }

    @objc private func pulled() { load() }

    private func load() {
        if loading { return }
        loading = true
        DispatchQueue.global(qos: .userInitiated).async {
            var list: [ThemeItem] = []
            var failure: String?
            do { list = try Api.themeMarket() }
            catch { failure = error.localizedDescription }
            DispatchQueue.main.async {
                self.loading = false
                self.refresh.endRefreshing()
                if let failure = failure {
                    UI12.toast(failure, on: self.view)
                    return
                }
                self.items = list
                self.table.reloadData()
            }
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "ThemeCell12")
        let item = items[indexPath.row]
        cell.textLabel?.text = item.name.isEmpty ? "主题 \(item.id)" : item.name
        cell.textLabel?.font = UIFont.systemFont(ofSize: 14.5)
        cell.textLabel?.textColor = Theme12.text
        var parts: [String] = []
        if !item.ownerName.isEmpty { parts.append(item.ownerName) }
        if item.downloads > 0 { parts.append("\(item.downloads) 次下载") }
        if item.assetCount > 0 { parts.append("\(item.assetCount) 个资源") }
        if !item.desc.isEmpty { parts.append(item.desc) }
        cell.detailTextLabel?.text = parts.joined(separator: " · ")
        cell.detailTextLabel?.numberOfLines = 2
        cell.detailTextLabel?.font = UIFont.systemFont(ofSize: 11.5)
        cell.detailTextLabel?.textColor = Theme12.sub
        cell.accessoryType = .disclosureIndicator
        cell.backgroundColor = Theme12.surface
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = items[indexPath.row]
        var actions: [(String, UIAlertAction.Style, () -> Void)] = [
            ("下载到本地", .default, { [weak self] in self?.download(item) }),
        ]
        if item.mine {
            actions.append(("删除", .destructive, { [weak self] in self?.delete(item) }))
        }
        UI12.actionSheet(item.name.isEmpty ? "主题 \(item.id)" : item.name, on: self, items: actions)
    }

    private func download(_ item: ThemeItem) {
        UI12.toast("开始下载…", on: view)
        DispatchQueue.global(qos: .userInitiated).async {
            var failure: String?
            var saved: URL?
            do { saved = try Api.saveThemeZip(item) }
            catch { failure = error.localizedDescription }
            DispatchQueue.main.async {
                if let failure = failure {
                    UI12.toast(failure, on: self.view)
                    return
                }
                let name = saved?.lastPathComponent ?? "主题包"
                UI12.alert("下载完成", "已保存为 \(name)，可在「设置 → 存储与缓存」里查看占用。", on: self)
            }
        }
    }

    private func delete(_ item: ThemeItem) {
        UI12.confirm("删除这个主题？", "上传的包会一并下架", destructive: "删除", on: self) { [weak self] in
            guard let self = self else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                var failure: String?
                do { try Api.deleteTheme(themeID: item.id) }
                catch { failure = error.localizedDescription }
                DispatchQueue.main.async {
                    if let failure = failure {
                        UI12.toast(failure, on: self.view)
                        return
                    }
                    self.items.removeAll { $0.id == item.id }
                    self.table.reloadData()
                }
            }
        }
    }

    // MARK: 上传主题包

    @objc private func pickZip() {
        let picker = UIDocumentPickerViewController(documentTypes: ["public.zip-archive", "public.data"],
                                                    in: .import)
        picker.delegate = self
        present(picker, animated: true, completion: nil)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            UI12.toast("这个文件读不出来", on: view)
            return
        }
        UI12.toast("正在上传主题包…", on: view)
        DispatchQueue.global(qos: .userInitiated).async {
            var failure: String?
            var mediaID = 0
            do { mediaID = try Api.upload(data, mime: "application/zip", filename: url.lastPathComponent) }
            catch { failure = error.localizedDescription }
            DispatchQueue.main.async {
                if let failure = failure {
                    UI12.toast(failure, on: self.view)
                    return
                }
                self.askMeta(mediaID: mediaID, fallbackName: url.deletingPathExtension().lastPathComponent)
            }
        }
    }

    private func askMeta(mediaID: Int, fallbackName: String) {
        let box = UIAlertController(title: "发布主题", message: "给这套主题起个名字", preferredStyle: .alert)
        box.addTextField { field in
            field.placeholder = "主题名称"
            field.text = fallbackName
        }
        box.addTextField { field in field.placeholder = "一句话介绍（可留空）" }
        box.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        box.addAction(UIAlertAction(title: "发布", style: .default) { _ in
            let name = box.textFields?.first?.text ?? fallbackName
            let desc = box.textFields?.last?.text ?? ""
            DispatchQueue.global(qos: .userInitiated).async {
                var failure: String?
                do { try Api.publishTheme(zipMediaID: mediaID, name: name, description: desc) }
                catch { failure = error.localizedDescription }
                DispatchQueue.main.async {
                    if let failure = failure {
                        UI12.toast(failure, on: self.view)
                        return
                    }
                    UI12.toast("已发布", on: self.view)
                    self.load()
                }
            }
        })
        present(box, animated: true, completion: nil)
    }
}

// MARK: - 称号

final class Titles12ViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {

    private let table = UITableView(frame: .zero, style: .plain)
    private let refresh = UIRefreshControl()
    private let coinLabel = UILabel()
    private var items: [TitleItem] = []
    private var loading = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "我的称号"
        view.backgroundColor = Theme12.bg
        table.backgroundColor = Theme12.bg
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 58
        table.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(table)
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: view.topAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        refresh.addTarget(self, action: #selector(pulled), for: .valueChanged)
        if #available(iOS 10.0, *) { table.refreshControl = refresh }
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "自定义", style: .plain,
                                                            target: self, action: #selector(custom))
        load()
    }

    @objc private func pulled() { load() }

    private func load() {
        if loading { return }
        loading = true
        DispatchQueue.global(qos: .userInitiated).async {
            var list: [TitleItem] = []
            var failure: String?
            do { list = try Api.titles() }
            catch { failure = error.localizedDescription }
            DispatchQueue.main.async {
                self.loading = false
                self.refresh.endRefreshing()
                if let failure = failure {
                    UI12.toast(failure, on: self.view)
                    return
                }
                self.items = list
                self.table.reloadData()
            }
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "TitleCell12")
        let item = items[indexPath.row]
        cell.textLabel?.text = item.text
        cell.textLabel?.font = UIFont.systemFont(ofSize: 16, weight: .medium)
        cell.textLabel?.textColor = UIColor.oc12(hex: item.color, fallback: Theme12.text)

        var notes: [String] = []
        if item.equipped { notes.append("佩戴中") }
        else if item.unlocked { notes.append("点一下佩戴") }
        else if item.price > 0 { notes.append("\(item.price) 金币解锁") }
        else { notes.append("未解锁") }
        if item.custom { notes.append("自定义") }
        if !item.description.isEmpty { notes.append(item.description) }
        cell.detailTextLabel?.text = notes.joined(separator: " · ")
        cell.detailTextLabel?.font = UIFont.systemFont(ofSize: 11.5)
        cell.detailTextLabel?.textColor = Theme12.sub
        cell.backgroundColor = Theme12.surface
        cell.accessoryType = item.equipped ? .checkmark : .none
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = items[indexPath.row]
        if item.equipped { return }
        if item.unlocked {
            equip(item)
        } else {
            UI12.confirm("解锁「\(item.text)」？", "需要 \(item.price) 金币，当前 \(Prefs.coins) 金币",
                         destructive: "解锁", on: self) { [weak self] in self?.unlock(item) }
        }
    }

    private func equip(_ item: TitleItem) {
        DispatchQueue.global(qos: .userInitiated).async {
            var failure: String?
            do { _ = try Api.equipTitle(id: item.id) }
            catch { failure = error.localizedDescription }
            DispatchQueue.main.async {
                if let failure = failure {
                    UI12.toast(failure, on: self.view)
                    return
                }
                self.load()
            }
        }
    }

    private func unlock(_ item: TitleItem) {
        DispatchQueue.global(qos: .userInitiated).async {
            var failure: String?
            do {
                _ = try Api.unlockTitle(id: item.id)
                _ = try? Api.equipTitle(id: item.id)
            } catch {
                failure = error.localizedDescription
            }
            DispatchQueue.main.async {
                if let failure = failure {
                    UI12.toast(failure, on: self.view)
                    return
                }
                self.load()
            }
        }
    }

    @objc private func custom() {
        let box = UIAlertController(title: "自定义称号", message: "文字 + 颜色（如 4A6C9B）",
                                    preferredStyle: .alert)
        box.addTextField { field in
            field.placeholder = "称号文字"
            field.autocapitalizationType = .none
        }
        box.addTextField { field in
            field.placeholder = "颜色 #4A6C9B（可留空）"
            field.autocapitalizationType = .none
        }
        box.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        box.addAction(UIAlertAction(title: "创建", style: .default) { _ in
            let text = (box.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            let color = (box.textFields?.last?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            DispatchQueue.global(qos: .userInitiated).async {
                var failure: String?
                do { _ = try Api.createCustomTitle(text: text, color: color) }
                catch { failure = error.localizedDescription }
                DispatchQueue.main.async {
                    if let failure = failure {
                        UI12.toast(failure, on: self.view)
                        return
                    }
                    self.load()
                }
            }
        })
        present(box, animated: true, completion: nil)
    }
}

// MARK: - 刮刮乐

final class Scratch12ViewController: UIViewController {

    private let card = UIView()
    private let titleLabel = UILabel()
    private let subLabel = UILabel()
    private let playButton = UIButton(type: .system)
    private var status = ScratchStatus()
    private var playing = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "刮刮乐"
        view.backgroundColor = Theme12.bg

        card.backgroundColor = Theme12.surface
        card.layer.cornerRadius = 14
        card.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(card)
        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 28),
            card.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            card.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
        ])

        titleLabel.font = UIFont.systemFont(ofSize: 20, weight: .semibold)
        titleLabel.textColor = Theme12.text
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        subLabel.font = UIFont.systemFont(ofSize: 13)
        subLabel.textColor = Theme12.sub
        subLabel.textAlignment = .center
        subLabel.numberOfLines = 0
        subLabel.translatesAutoresizingMaskIntoConstraints = false

        playButton.setTitle("刮一张", for: .normal)
        playButton.titleLabel?.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
        playButton.setTitleColor(.white, for: .normal)
        playButton.backgroundColor = Theme12.primary
        playButton.layer.cornerRadius = 24
        playButton.translatesAutoresizingMaskIntoConstraints = false
        playButton.addTarget(self, action: #selector(play), for: .touchUpInside)

        card.addSubview(titleLabel)
        card.addSubview(subLabel)
        card.addSubview(playButton)
        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 26),
            titleLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),
            titleLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -18),
            subLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 10),
            subLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
            playButton.topAnchor.constraint(equalTo: subLabel.bottomAnchor, constant: 22),
            playButton.centerXAnchor.constraint(equalTo: card.centerXAnchor),
            playButton.widthAnchor.constraint(equalToConstant: 168),
            playButton.heightAnchor.constraint(equalToConstant: 48),
            playButton.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -26),
        ])

        load()
    }

    private func load() {
        playButton.isEnabled = false
        titleLabel.text = "正在读取…"
        subLabel.text = ""
        DispatchQueue.global(qos: .userInitiated).async {
            var status: ScratchStatus?
            var failure: String?
            do { status = try Api.scratchStatus() }
            catch { failure = error.localizedDescription }
            DispatchQueue.main.async {
                self.playButton.isEnabled = true
                if let failure = failure {
                    self.titleLabel.text = "暂时刮不了"
                    self.subLabel.text = failure
                    return
                }
                self.status = status ?? ScratchStatus()
                self.apply()
            }
        }
    }

    private func apply() {
        titleLabel.text = "今天还能刮 \(max(0, status.remaining)) 次"
        var parts: [String] = ["已用 \(status.usedToday)/\(status.maxDaily)"]
        if status.reward > 0 { parts.append("累计 \(status.reward) 金币") }
        if !status.text.isEmpty { parts.append(status.text) }
        subLabel.text = parts.joined(separator: " · ")
        playButton.isEnabled = status.canPlay && !playing
        playButton.alpha = playButton.isEnabled ? 1 : 0.45
    }

    @objc private func play() {
        guard !playing, status.canPlay else { return }
        playing = true
        playButton.isEnabled = false
        playButton.setTitle("刮开中…", for: .normal)
        DispatchQueue.global(qos: .userInitiated).async {
            var result: Api.ScratchResult?
            var failure: String?
            do { result = try Api.scratchPlay() }
            catch { failure = error.localizedDescription }
            DispatchQueue.main.async {
                self.playing = false
                self.playButton.setTitle("刮一张", for: .normal)
                if let failure = failure {
                    UI12.alert("没刮成", failure, on: self)
                    self.load()
                    return
                }
                let reward = result?.reward ?? 0
                let balance = result?.balance ?? Prefs.coins
                let extra = (result?.text.isEmpty == false) ? "\n\(result!.text)" : ""
                UI12.alert(reward > 0 ? "刮到 \(reward) 金币" : "这次是空的",
                           "当前余额 \(balance) 金币\(extra)", on: self)
                self.load()
            }
        }
    }
}

// MARK: - 金币与签到

final class Wallet12ViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {

    private let table = UITableView(frame: .zero, style: .grouped)
    private var checkedIn = false
    private var scratch: ScratchStatus?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "金币与签到"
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
        refreshScratch()
    }

    private func refreshScratch() {
        DispatchQueue.global(qos: .userInitiated).async {
            let status = try? Api.scratchStatus()
            DispatchQueue.main.async {
                self.scratch = status
                self.table.reloadData()
            }
        }
    }

    func numberOfSections(in tableView: UITableView) -> Int { 2 }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? 1 : 3
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? "余额" : "每天可以做的事"
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
        cell.backgroundColor = Theme12.surface
        cell.textLabel?.font = UIFont.systemFont(ofSize: 14.5)
        cell.detailTextLabel?.font = UIFont.systemFont(ofSize: 13)
        cell.detailTextLabel?.textColor = Theme12.sub
        cell.textLabel?.textColor = Theme12.text

        if indexPath.section == 0 {
            cell.textLabel?.text = "金币"
            cell.detailTextLabel?.text = "\(Prefs.coins)"
            cell.selectionStyle = .none
        } else if indexPath.row == 0 {
            cell.textLabel?.text = "每日签到"
            cell.detailTextLabel?.text = checkedIn ? "今天已签" : "领取金币"
            cell.accessoryType = checkedIn ? .none : .disclosureIndicator
        } else if indexPath.row == 1 {
            cell.textLabel?.text = "刮刮乐"
            cell.detailTextLabel?.text = scratch == nil ? "查看" : "剩 \(max(0, scratch!.remaining)) 次"
            cell.accessoryType = .disclosureIndicator
        } else {
            cell.textLabel?.text = "我的称号"
            cell.detailTextLabel?.text = Prefs.userTitle.isEmpty ? "未佩戴" : Prefs.userTitle
            cell.accessoryType = .disclosureIndicator
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 1 else { return }
        if indexPath.row == 0 {
            checkin()
        } else if indexPath.row == 1 {
            let box = Scratch12ViewController()
            box.hidesBottomBarWhenPushed = true
            navigationController?.pushViewController(box, animated: true)
        } else {
            let box = Titles12ViewController()
            box.hidesBottomBarWhenPushed = true
            navigationController?.pushViewController(box, animated: true)
        }
    }

    private func checkin() {
        guard !checkedIn else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            var text: String?
            var already = false
            var failure: String?
            do {
                let result = try Api.checkin()
                already = result.already
                text = result.text
            } catch {
                failure = error.localizedDescription
            }
            DispatchQueue.main.async {
                if let failure = failure {
                    UI12.toast(failure, on: self.view)
                    return
                }
                self.checkedIn = true
                self.table.reloadData()
                UI12.alert(already ? "今天已经签过了" : "签到成功",
                           text?.isEmpty == false ? text! : "金币已到账", on: self)
            }
        }
    }
}
