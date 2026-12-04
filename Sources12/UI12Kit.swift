//
//  UI12Kit.swift
//  iOS 12 分支的界面基础件：配色、头像、图片异步加载、消息气泡、通用弹窗。
//  这里刻意不用任何 iOS 13+ 的 API（SF Symbols、UIColor.system*、contentConfiguration 都不用）。
//

import UIKit

enum Theme12 {
    /// 与启动屏（LaunchBackground）同一个色，从点图标到界面不会闪一下
    static let bg = UIColor(red: 0.941, green: 0.961, blue: 0.984, alpha: 1)
    static let surface = UIColor.white
    static let primary = UIColor(red: 0.29, green: 0.42, blue: 0.61, alpha: 1)
    static let onPrimary = UIColor.white
    static let text = UIColor(white: 0.10, alpha: 1)
    static let sub = UIColor(white: 0.45, alpha: 1)
    static let line = UIColor(white: 0.90, alpha: 1)
    static let bubbleIn = UIColor.white
    static let bubbleOut = UIColor(red: 0.84, green: 0.90, blue: 0.98, alpha: 1)
    static let danger = UIColor(red: 0.78, green: 0.25, blue: 0.25, alpha: 1)

    static let avatars: [UIColor] = [
        UIColor(red: 0.36, green: 0.47, blue: 0.66, alpha: 1),
        UIColor(red: 0.55, green: 0.42, blue: 0.62, alpha: 1),
        UIColor(red: 0.30, green: 0.55, blue: 0.50, alpha: 1),
        UIColor(red: 0.68, green: 0.48, blue: 0.36, alpha: 1),
        UIColor(red: 0.45, green: 0.50, blue: 0.62, alpha: 1),
        UIColor(red: 0.62, green: 0.38, blue: 0.42, alpha: 1),
        UIColor(red: 0.40, green: 0.52, blue: 0.36, alpha: 1),
        UIColor(red: 0.50, green: 0.44, blue: 0.30, alpha: 1),
    ]

    static func color(for id: Int) -> UIColor {
        guard !avatars.isEmpty else { return primary }
        return avatars[abs(id) % avatars.count]
    }
}

enum Fmt12 {
    private static let time: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let day: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "M月d日 HH:mm"
        return f
    }()

    static func chatTime(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return time.string(from: date) }
        if cal.isDateInYesterday(date) { return "昨天 " + time.string(from: date) }
        return day.string(from: date)
    }

    static func listTime(_ date: Date) -> String {
        guard date.timeIntervalSince1970 > 0 else { return "" }
        let cal = Calendar.current
        if cal.isDateInToday(date) { return time.string(from: date) }
        if cal.isDateInYesterday(date) { return "昨天" }
        let f = DateFormatter()
        f.dateFormat = "M/d"
        return f.string(from: date)
    }

    static func bytes(_ value: Int64) -> String {
        let f = ByteCountFormatter()
        f.countStyle = .file
        return f.string(fromByteCount: value)
    }
}

// MARK: - 图片

final class ImageLoader12 {

    static let shared = ImageLoader12()

    private let cache = NSCache<NSString, UIImage>()
    private var inflight: [String: Bool] = [:]
    private let lock = NSLock()

    private init() {
        cache.countLimit = 200
    }

    func cached(_ url: String) -> UIImage? {
        cache.object(forKey: url as NSString)
    }

    /// 传入 ocmedia 引用或 http 地址；回调在主线程
    func load(_ raw: String, completion: @escaping (UIImage?) -> Void) {
        let key = raw
        if let hit = cache.object(forKey: key as NSString) {
            completion(hit)
            return
        }
        lock.lock()
        if inflight[key] == true {
            lock.unlock()
            return
        }
        inflight[key] = true
        lock.unlock()

        DispatchQueue.global(qos: .utility).async {
            let resolved = MediaResolver.shared.resolve(raw)
            guard !resolved.isEmpty, let url = URL(string: resolved) else {
                self.finish(key)
                DispatchQueue.main.async { completion(nil) }
                return
            }
            URLSession.shared.dataTask(with: url) { data, _, _ in
                let image = data.flatMap { UIImage(data: $0) }
                if let image = image { self.cache.setObject(image, forKey: key as NSString) }
                self.finish(key)
                DispatchQueue.main.async { completion(image) }
            }.resume()
        }
    }

    private func finish(_ key: String) {
        lock.lock(); inflight[key] = nil; lock.unlock()
    }

    func clear() {
        cache.removeAllObjects()
    }
}

// MARK: - 头像

final class AvatarView12: UIView {

    private let label = UILabel()
    private let imageView = UIImageView()
    private var currentKey: String = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme12.primary
        clipsToBounds = true

        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: topAnchor),
            imageView.bottomAnchor.constraint(equalTo: bottomAnchor),
            imageView.leadingAnchor.constraint(equalTo: leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])

        label.textAlignment = .center
        label.textColor = .white
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = min(bounds.width, bounds.height) / 2
    }

    func set(id: Int, name: String, avatar: String, size: CGFloat) {
        backgroundColor = Theme12.color(for: id)
        label.text = name.isEmpty ? "?" : String(name.prefix(1))
        label.font = UIFont.systemFont(ofSize: size * 0.42, weight: .semibold)
        if avatar != currentKey {
            currentKey = avatar
            imageView.image = nil
            guard !avatar.isEmpty else { return }
            ImageLoader12.shared.load(avatar) { [weak self] image in
                guard let self = self, self.currentKey == avatar else { return }
                self.imageView.image = image
            }
        }
    }
}

// MARK: - 小工具

enum UI12 {

    static func alert(_ title: String, _ message: String, on view: UIViewController, done: (() -> Void)? = nil) {
        let box = UIAlertController(title: title, message: message, preferredStyle: .alert)
        box.addAction(UIAlertAction(title: "好", style: .default) { _ in done?() })
        view.present(box, animated: true, completion: nil)
    }

    static func confirm(_ title: String, _ message: String, destructive: String = "确定",
                        on view: UIViewController, action: @escaping () -> Void) {
        let box = UIAlertController(title: title, message: message, preferredStyle: .alert)
        box.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        box.addAction(UIAlertAction(title: destructive, style: .destructive) { _ in action() })
        view.present(box, animated: true, completion: nil)
    }

    static func prompt(_ title: String, placeholder: String, on view: UIViewController,
                       action: @escaping (String) -> Void) {
        let box = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        box.addTextField { field in
            field.placeholder = placeholder
            field.autocapitalizationType = .none
        }
        box.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        box.addAction(UIAlertAction(title: "确定", style: .default) { _ in
            action(box.textFields?.first?.text ?? "")
        })
        view.present(box, animated: true, completion: nil)
    }

    /// 带密码输入的确认框（注销账号要用）
    static func promptSecure(_ title: String, placeholder: String, on view: UIViewController,
                             action: @escaping (String) -> Void) {
        let box = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        box.addTextField { field in
            field.placeholder = placeholder
            field.isSecureTextEntry = true
            field.autocapitalizationType = .none
        }
        box.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        box.addAction(UIAlertAction(title: "确定", style: .default) { _ in
            action(box.textFields?.first?.text ?? "")
        })
        view.present(box, animated: true, completion: nil)
    }

    static func actionSheet(_ title: String, on view: UIViewController,
                            items: [(String, UIAlertAction.Style, () -> Void)]) {
        let sheet = UIAlertController(title: title, message: nil, preferredStyle: .actionSheet)
        for item in items {
            sheet.addAction(UIAlertAction(title: item.0, style: item.1) { _ in item.2() })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        if let pop = sheet.popoverPresentationController, let view = view.view {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.maxY, width: 1, height: 1)
        }
        view.present(sheet, animated: true, completion: nil)
    }

    static func toast(_ text: String, on view: UIView) {
        let label = UILabel()
        label.text = text
        label.textColor = .white
        label.font = UIFont.systemFont(ofSize: 13)
        label.numberOfLines = 0
        label.textAlignment = .center
        label.backgroundColor = UIColor(white: 0, alpha: 0.78)
        label.layer.cornerRadius = 10
        label.clipsToBounds = true
        label.alpha = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -80),
            label.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -60),
        ])
        let insets = UIEdgeInsets(top: 9, left: 16, bottom: 9, right: 16)
        let wrapper = UIView()
        _ = wrapper
        label.sizeToFit()
        label.text = "  \(text)  "
        UIView.animate(withDuration: 0.2, animations: { label.alpha = 1 }) { _ in
            UIView.animate(withDuration: 0.3, delay: 1.6, options: [], animations: { label.alpha = 0 }) { _ in
                label.removeFromSuperview()
            }
        }
        _ = insets
    }

    static func badge(_ count: Int) -> String {
        count > 99 ? "99+" : String(count)
    }
}

// MARK: - 消息气泡

final class ChatCell12: UITableViewCell {

    static let reuseID = "ChatCell12"

    private let avatar = AvatarView12()
    private let nameLabel = UILabel()
    private let bubble = UIView()
    private let quoteBar = UIView()
    private let quoteLabel = UILabel()
    private let bodyLabel = UILabel()
    private let picture = UIImageView()
    private let timeLabel = UILabel()

    private var avatarWidth: NSLayoutConstraint!
    private var bubbleLeading: NSLayoutConstraint!
    private var bubbleTrailing: NSLayoutConstraint!
    private var bubbleMinLeading: NSLayoutConstraint!
    private var bubbleTop: NSLayoutConstraint!
    private var timeLeading: NSLayoutConstraint!
    private var timeTrailing: NSLayoutConstraint!
    private var pictureWidth: NSLayoutConstraint!
    private var pictureHeight: NSLayoutConstraint!

    var onTapImage: ((Message) -> Void)?
    var onLongPress: ((Message) -> Void)?
    private var message: Message?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none

        avatar.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(avatar)
        avatarWidth = avatar.widthAnchor.constraint(equalToConstant: 36)
        NSLayoutConstraint.activate([
            avatarWidth,
            avatar.heightAnchor.constraint(equalTo: avatar.widthAnchor),
            avatar.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 6),
            avatar.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
        ])

        nameLabel.font = UIFont.systemFont(ofSize: 11)
        nameLabel.textColor = Theme12.sub
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(nameLabel)

        bubble.translatesAutoresizingMaskIntoConstraints = false
        bubble.layer.cornerRadius = 14
        contentView.addSubview(bubble)

        quoteBar.translatesAutoresizingMaskIntoConstraints = false
        quoteBar.backgroundColor = Theme12.primary.withAlphaComponent(0.6)
        quoteBar.layer.cornerRadius = 1.5
        bubble.addSubview(quoteBar)

        quoteLabel.font = UIFont.systemFont(ofSize: 11.5)
        quoteLabel.textColor = Theme12.primary
        quoteLabel.numberOfLines = 2
        quoteLabel.translatesAutoresizingMaskIntoConstraints = false
        bubble.addSubview(quoteLabel)

        bodyLabel.font = UIFont.systemFont(ofSize: 15)
        bodyLabel.textColor = Theme12.text
        bodyLabel.numberOfLines = 0
        bodyLabel.translatesAutoresizingMaskIntoConstraints = false
        bubble.addSubview(bodyLabel)

        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        picture.layer.cornerRadius = 10
        picture.translatesAutoresizingMaskIntoConstraints = false
        picture.isUserInteractionEnabled = true
        picture.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapImage)))
        bubble.addSubview(picture)

        timeLabel.font = UIFont.systemFont(ofSize: 9)
        timeLabel.textColor = Theme12.sub
        timeLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(timeLabel)

        pictureWidth = picture.widthAnchor.constraint(equalToConstant: 168)
        pictureHeight = picture.heightAnchor.constraint(equalToConstant: 168)
        bubbleLeading = bubble.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: 8)
        bubbleTrailing = bubble.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -14)
        // 自己的消息留出左侧最小边距。必须复用同一条约束，否则 cell 每次复用都会多挂一条，
        // 别人消息也会被这条「>= 60」顶歪
        bubbleMinLeading = bubble.leadingAnchor.constraint(greaterThanOrEqualTo: contentView.leadingAnchor,
                                                           constant: 60)
        bubbleTop = bubble.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 6)
        // 时间放气泡外侧：别人在右，自己在左。原来固定放右边，自己的消息会把时间顶出屏幕
        timeLeading = timeLabel.leadingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: 6)
        timeTrailing = timeLabel.trailingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: -6)
        // 先给一个默认位置，避免 configure 之前布局有歧义
        timeLeading.isActive = true
        NSLayoutConstraint.activate([
            bubbleTop,
            bubble.widthAnchor.constraint(lessThanOrEqualTo: contentView.widthAnchor, multiplier: 0.72),
            bubble.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -6),

            quoteBar.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: 8),
            quoteBar.topAnchor.constraint(equalTo: bubble.topAnchor, constant: 8),
            quoteBar.bottomAnchor.constraint(equalTo: quoteLabel.bottomAnchor, constant: 4),
            quoteBar.widthAnchor.constraint(equalToConstant: 3),

            quoteLabel.leadingAnchor.constraint(equalTo: quoteBar.trailingAnchor, constant: 6),
            quoteLabel.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -8),
            quoteLabel.topAnchor.constraint(equalTo: bubble.topAnchor, constant: 6),

            bodyLabel.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: 10),
            bodyLabel.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -10),
            bodyLabel.topAnchor.constraint(equalTo: quoteLabel.bottomAnchor, constant: 3),
            bodyLabel.bottomAnchor.constraint(lessThanOrEqualTo: bubble.bottomAnchor, constant: -8),

            picture.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: 4),
            picture.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -4),
            picture.topAnchor.constraint(equalTo: bodyLabel.bottomAnchor, constant: 4),
            picture.bottomAnchor.constraint(equalTo: bubble.bottomAnchor, constant: -4),
            pictureWidth,
            pictureHeight,

            nameLabel.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: 2),
            nameLabel.bottomAnchor.constraint(equalTo: bubble.topAnchor, constant: -2),

            timeLabel.firstBaselineAnchor.constraint(equalTo: bodyLabel.firstBaselineAnchor),
        ])

        let press = UILongPressGestureRecognizer(target: self, action: #selector(longPress))
        press.minimumPressDuration = 0.35
        bubble.addGestureRecognizer(press)
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard") }

    @objc private func tapImage() {
        if let message = message { onTapImage?(message) }
    }

    @objc private func longPress() {
        if let message = message { onLongPress?(message) }
    }

    func configure(_ message: Message, showName: Bool) {
        self.message = message
        let mine = message.mine
        let hasText = !message.displayText.isEmpty
        let isImage = message.isImage
        let isSticker = message.isSticker

        nameLabel.isHidden = !showName || mine
        nameLabel.text = "  \(message.senderName)"
        // 群聊显示名字时给上面留出一行，否则名字会被 cell 顶边裁掉
        bubbleTop.constant = nameLabel.isHidden ? 6 : 22

        avatar.set(id: message.senderID,
                   name: message.senderName,
                   avatar: message.senderAvatar,
                   size: 36)

        bubbleLeading.isActive = !mine
        bubbleTrailing.isActive = mine
        bubbleMinLeading.isActive = mine
        timeLeading.isActive = !mine
        timeTrailing.isActive = mine
        bubble.backgroundColor = isSticker ? .clear : (mine ? Theme12.bubbleOut : Theme12.bubbleIn)
        bubble.layer.cornerRadius = isSticker ? 0 : 14

        if let quote = message.quoted {
            quoteLabel.isHidden = false
            quoteBar.isHidden = false
            quoteLabel.text = "\(quote.name)：\(quote.text)"
            quoteLabel.textColor = mine ? Theme12.primary : Theme12.primary
        } else {
            quoteLabel.isHidden = true
            quoteBar.isHidden = true
            quoteLabel.text = nil
        }

        var text = message.displayText
        if message.isSystem {
            text = message.body
        } else if message.isRedPacket {
            text = "红包 · \(message.body.isEmpty ? "点击查看" : message.body)"
        } else if message.type == 7, let card = message.card {
            text = "名片 · \(card.display)"
        } else if message.type == 4 {
            text = "文件 · \(message.body)"
        } else if message.type == 3 {
            text = "语音 \(message.voiceSeconds)″"
        } else if message.deleted {
            text = "该消息已撤回"
        }
        if message.isImage { text = "" }

        bodyLabel.text = text
        bodyLabel.isHidden = text.isEmpty
        bodyLabel.textColor = message.isSystem || message.deleted ? Theme12.sub : Theme12.text
        bodyLabel.font = message.isSystem ? UIFont.systemFont(ofSize: 12.5) : UIFont.systemFont(ofSize: 15)

        picture.isHidden = !isImage
        picture.layer.cornerRadius = isSticker ? 0 : 10
        picture.contentMode = isSticker ? .scaleAspectFit : .scaleAspectFill
        pictureWidth.constant = isSticker ? 128 : 168
        pictureHeight.constant = isSticker ? 128 : 168
        if isImage {
            picture.image = nil
            let mediaID = message.mediaID
            let chatID = message.chatID
            DispatchQueue.global(qos: .utility).async {
                let ref = MediaRef.build(scope: chatID, mediaID: mediaID, kind: "thumb")
                let url = MediaResolver.shared.resolve(ref)
                guard !url.isEmpty else { return }
                ImageLoader12.shared.load(url) { [weak self] image in
                    guard let self = self, self.message?.seq == message.seq else { return }
                    self.picture.image = image
                }
            }
        }
        _ = hasText

        timeLabel.text = Fmt12.chatTime(message.createdAt)
    }
}
