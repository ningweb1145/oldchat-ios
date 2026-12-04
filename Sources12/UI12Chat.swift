//
//  UI12Chat.swift
//  聊天页：消息列表 + 输入栏 + 引用 / @ / 图片 / 名片。
//

import UIKit

final class Chat12ViewController: UIViewController, UITableViewDelegate, UITableViewDataSource,
                                  UITextFieldDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate {

    private let chatID: Int
    private let chatTitle: String
    private let isGroup: Bool

    private let table = UITableView(frame: .zero, style: .plain)
    private let bar = UIView()
    private let input = UITextField()
    private let sendButton = UIButton(type: .system)
    private let plusButton = UIButton(type: .system)
    private let quoteBar = UIView()
    private let quoteLabel = UILabel()
    private let quoteClose = UIButton(type: .system)

    private var rows: [Message] = []
    private var quote: QuoteInfo?
    private var mentions: [Int] = []
    private var mentionNames: [Int: String] = [:]
    private var lastText = ""
    private var keyboardHeight: CGFloat = 0
    private var barBottom: NSLayoutConstraint!
    /// 引用条展开时把输入栏整体顶上去，不压住输入框
    private var quoteHeight: NSLayoutConstraint!
    private var inputTop: NSLayoutConstraint!
    private var loadingOlder = false

    init(chatID: Int, title: String, isGroup: Bool) {
        self.chatID = chatID
        self.chatTitle = title
        self.isGroup = isGroup
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard") }

    deinit {
        NotificationCenter.default.removeObserver(self)
        Store12.shared.closeChat()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = chatTitle
        view.backgroundColor = Theme12.bg

        table.backgroundColor = Theme12.bg
        table.separatorStyle = .none
        table.dataSource = self
        table.delegate = self
        table.estimatedRowHeight = 80
        table.rowHeight = UITableView.automaticDimension
        table.keyboardDismissMode = .interactive
        table.register(ChatCell12.self, forCellReuseIdentifier: ChatCell12.reuseID)
        table.contentInset = UIEdgeInsets(top: 6, left: 0, bottom: 6, right: 0)
        table.translatesAutoresizingMaskIntoConstraints = false

        bar.backgroundColor = Theme12.surface
        bar.translatesAutoresizingMaskIntoConstraints = false

        input.backgroundColor = Theme12.bg
        input.layer.cornerRadius = 17
        input.font = UIFont.systemFont(ofSize: 15)
        input.placeholder = "发消息…"
        input.delegate = self
        input.returnKeyType = .send
        input.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 1))
        input.leftViewMode = .always
        input.addTarget(self, action: #selector(textChanged), for: .editingChanged)
        input.translatesAutoresizingMaskIntoConstraints = false

        sendButton.setTitle("发送", for: .normal)
        sendButton.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        sendButton.setTitleColor(.white, for: .normal)
        sendButton.backgroundColor = Theme12.primary
        sendButton.layer.cornerRadius = 17
        sendButton.addTarget(self, action: #selector(sendTapped), for: .touchUpInside)
        sendButton.translatesAutoresizingMaskIntoConstraints = false

        plusButton.setTitle("＋", for: .normal)
        plusButton.titleLabel?.font = UIFont.systemFont(ofSize: 22, weight: .regular)
        plusButton.setTitleColor(Theme12.primary, for: .normal)
        plusButton.addTarget(self, action: #selector(attachTapped), for: .touchUpInside)
        plusButton.translatesAutoresizingMaskIntoConstraints = false

        quoteBar.backgroundColor = Theme12.surface
        quoteBar.translatesAutoresizingMaskIntoConstraints = false
        quoteBar.isHidden = true

        quoteLabel.font = UIFont.systemFont(ofSize: 11.5)
        quoteLabel.textColor = Theme12.primary
        quoteLabel.numberOfLines = 1
        quoteLabel.translatesAutoresizingMaskIntoConstraints = false

        quoteClose.setTitle("✕", for: .normal)
        quoteClose.setTitleColor(Theme12.sub, for: .normal)
        quoteClose.titleLabel?.font = UIFont.systemFont(ofSize: 12)
        quoteClose.addTarget(self, action: #selector(clearQuote), for: .touchUpInside)
        quoteClose.translatesAutoresizingMaskIntoConstraints = false

        quoteBar.addSubview(quoteLabel)
        quoteBar.addSubview(quoteClose)

        bar.addSubview(input)
        bar.addSubview(sendButton)
        bar.addSubview(plusButton)
        bar.addSubview(quoteBar)

        view.addSubview(table)
        view.addSubview(bar)

        barBottom = bar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        quoteHeight = quoteBar.heightAnchor.constraint(equalToConstant: 0)
        inputTop = input.topAnchor.constraint(equalTo: quoteBar.bottomAnchor, constant: 0)

        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: view.topAnchor),
            table.bottomAnchor.constraint(equalTo: bar.topAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            barBottom,

            quoteBar.topAnchor.constraint(equalTo: bar.topAnchor),
            quoteBar.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 12),
            quoteBar.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -12),
            quoteHeight,

            inputTop,

            quoteLabel.leadingAnchor.constraint(equalTo: quoteBar.leadingAnchor, constant: 8),
            quoteLabel.centerYAnchor.constraint(equalTo: quoteBar.centerYAnchor),
            quoteLabel.trailingAnchor.constraint(equalTo: quoteClose.leadingAnchor, constant: -6),

            quoteClose.trailingAnchor.constraint(equalTo: quoteBar.trailingAnchor, constant: -8),
            quoteClose.centerYAnchor.constraint(equalTo: quoteBar.centerYAnchor),
            quoteClose.widthAnchor.constraint(equalToConstant: 22),

            plusButton.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 8),
            plusButton.bottomAnchor.constraint(equalTo: bar.bottomAnchor, constant: -8),
            plusButton.widthAnchor.constraint(equalToConstant: 34),
            plusButton.heightAnchor.constraint(equalToConstant: 34),

            input.leadingAnchor.constraint(equalTo: plusButton.trailingAnchor, constant: 6),
            input.bottomAnchor.constraint(equalTo: bar.bottomAnchor, constant: -8),
            input.heightAnchor.constraint(equalToConstant: 34),

            sendButton.leadingAnchor.constraint(equalTo: input.trailingAnchor, constant: 6),
            sendButton.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -10),
            sendButton.bottomAnchor.constraint(equalTo: input.bottomAnchor),
            sendButton.widthAnchor.constraint(equalToConstant: 54),
            sendButton.heightAnchor.constraint(equalToConstant: 34),
        ])

        NotificationCenter.default.addObserver(self, selector: #selector(storeChanged),
                                               name: .oc12StoreChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(messagesChanged(_:)),
                                               name: .oc12MessagesChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboard(_:)),
                                               name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardHide),
                                               name: UIResponder.keyboardWillHideNotification, object: nil)

        Store12.shared.openChat(chatID)
        rows = Store12.shared.messages[chatID] ?? []
        Store12.shared.loadHistory(chatID: chatID) { [weak self] in
            self?.reload(scrollToBottom: true)
        }
        if isGroup {
            Store12.shared.members(chatID: chatID, reload: false, completion: nil)
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        Store12.shared.closeChat()
    }

    // MARK: - 键盘

    @objc private func keyboard(_ note: Notification) {
        guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        let height = max(0, view.bounds.height - view.convert(frame, from: nil).minY)
        keyboardHeight = height - view.safeAreaInsets.bottom
        barBottom.constant = -max(0, keyboardHeight)
        UIView.animate(withDuration: 0.22) {
            self.view.layoutIfNeeded()
            self.scrollToBottom(animated: false)
        }
    }

    @objc private func keyboardHide() {
        keyboardHeight = 0
        barBottom.constant = 0
        UIView.animate(withDuration: 0.22) { self.view.layoutIfNeeded() }
    }

    // MARK: - 数据

    @objc private func storeChanged() {
        // 群资料 / 成员变化后刷新名字
        if isGroup { table.reloadData() }
    }

    @objc private func messagesChanged(_ note: Notification) {
        guard let changed = note.object as? Int, changed == chatID else { return }
        let wasBottom = isNearBottom()
        rows = Store12.shared.messages[chatID] ?? []
        table.reloadData()
        if wasBottom { scrollToBottom(animated: true) }
        if Store12.shared.activeChat == chatID {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                Store12.shared.openChat(self.chatID)
            }
        }
    }

    private func reload(scrollToBottom: Bool) {
        rows = Store12.shared.messages[chatID] ?? []
        table.reloadData()
        if scrollToBottom { self.scrollToBottom(animated: false) }
    }

    private func isNearBottom() -> Bool {
        let offset = table.contentOffset.y + table.bounds.height
        return offset > table.contentSize.height - 90
    }

    private func scrollToBottom(animated: Bool) {
        guard !rows.isEmpty else { return }
        let index = IndexPath(row: rows.count - 1, section: 0)
        table.scrollToRow(at: index, at: .bottom, animated: animated)
    }

    // MARK: - 表格

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        rows.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: ChatCell12.reuseID, for: indexPath)
        guard let cell = cell as? ChatCell12 else { return UITableViewCell() }
        let message = rows[indexPath.row]
        let previous: Message? = indexPath.row > 0 ? rows[indexPath.row - 1] : nil
        let showName = isGroup && !message.mine && previous?.senderID != message.senderID
        cell.configure(message, showName: showName)
        cell.onTapImage = { [weak self] item in self?.preview(item) }
        cell.onLongPress = { [weak self] item in self?.menu(item, cell: cell) }
        return cell
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !loadingOlder, scrollView.contentOffset.y < 60, rows.count > 20 else { return }
        loadingOlder = true
        let height = scrollView.contentSize.height
        Store12.shared.loadOlder(chatID: chatID) { more in
            DispatchQueue.main.async {
                self.loadingOlder = false
                guard more else { return }
                self.rows = Store12.shared.messages[self.chatID] ?? []
                self.table.reloadData()
                let delta = self.table.contentSize.height - height
                self.table.contentOffset = CGPoint(x: 0, y: max(0, delta))
            }
        }
    }

    // MARK: - 输入

    @objc private func textChanged() {
        let text = input.text ?? ""
        // 刚敲下 @：弹成员面板
        if isGroup, text.count == lastText.count + 1, text.hasSuffix("@"), !lastText.hasSuffix("@") {
            lastText = text
            pickMention()
            return
        }
        lastText = text
    }

    private func pickMention() {
        Store12.shared.members(chatID: chatID, reload: false) { [weak self] list in
            guard let self = self else { return }
            if list.isEmpty {
                UI12.toast("成员还没加载出来", on: self.view)
                return
            }
            let sheet = UIAlertController(title: "选择要 @ 的人", message: nil, preferredStyle: .actionSheet)
            for member in list.prefix(30) {
                let title = member.uid == Prefs.uid ? "\(member.display)（我）" : member.display
                sheet.addAction(UIAlertAction(title: title, style: .default) { _ in
                    self.insertMention(member.uid, name: member.display)
                })
            }
            sheet.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
            if let pop = sheet.popoverPresentationController {
                pop.sourceView = self.view
                pop.sourceRect = CGRect(x: self.view.bounds.midX, y: self.view.bounds.maxY,
                                        width: 1, height: 1)
            }
            self.present(sheet, animated: true, completion: nil)
        }
    }

    private func insertMention(_ uid: Int, name: String) {
        var text = input.text ?? ""
        if text.hasSuffix("@") { text.removeLast() }
        let needSpace = !text.isEmpty && !text.hasSuffix(" ") && !text.hasSuffix("\n")
        text += (needSpace ? " " : "") + "@\(name) "
        input.text = text
        lastText = text
        mentionNames[uid] = name
        if !mentions.contains(uid) { mentions.append(uid) }
    }

    @objc private func sendTapped() {
        let text = input.text ?? ""
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        // 正文里还留着的 @ 才算数
        let active = mentions.filter { uid in
            guard let name = mentionNames[uid], !name.isEmpty else { return false }
            return text.contains("@\(name)")
        }
        let draft = quote
        input.text = ""
        lastText = ""
        clearQuote()
        storeQuoteBar()
        Store12.shared.sendText(text, chatID: chatID, quote: draft, mentions: active) { [weak self] error in
            guard let error = error, let self = self else { return }
            UI12.alert("发送失败", error, on: self)
        }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        sendTapped()
        return true
    }

    @objc private func clearQuote() {
        quote = nil
        storeQuoteBar()
    }

    private func storeQuoteBar() {
        let showing = quote != nil
        if let quote = quote {
            quoteBar.isHidden = false
            quoteLabel.text = "引用 \(quote.name)：\(quote.text)"
        } else {
            quoteBar.isHidden = true
            quoteLabel.text = nil
        }
        // 引用条展开时给它 30pt 并让输入框下移，否则会叠在一起
        quoteHeight.constant = showing ? 30 : 0
        inputTop.constant = showing ? 6 : 0
        view.layoutIfNeeded()
    }

    // MARK: - 长按菜单

    private func menu(_ message: Message, cell: ChatCell12) {
        var items: [(String, UIAlertAction.Style, () -> Void)] = []
        items.append(("复制", .default, {
            UIPasteboard.general.string = message.displayText
        }))
        if !message.isSystem && !message.deleted {
            items.append(("引用", .default, { [weak self] in
                self?.quote = QuoteInfo(name: message.senderName,
                                        text: message.displayText.isEmpty ? "[\(message.type == 2 ? "图片" : "消息")]" : message.displayText,
                                        uid: message.senderID,
                                        id: "\(message.chatID):\(message.seq)",
                                        type: message.quoteTypeName)
                self?.storeQuoteBar()
                self?.input.becomeFirstResponder()
            }))
        }
        if message.mine {
            items.append(("撤回", .destructive, { [weak self] in
                Store12.shared.recall(message) { error in
                    if let error = error, let self = self { UI12.alert("撤回失败", error, on: self) }
                }
            }))
        }
        if isGroup, !message.mine, message.senderID > 0 {
            items.append(("@ \(message.senderName)", .default, { [weak self] in
                self?.insertMention(message.senderID, name: message.senderName)
                self?.input.becomeFirstResponder()
            }))
        }
        UI12.actionSheet("消息", on: self, items: items)
    }

    // MARK: - 图片 / 名片

    private func preview(_ message: Message) {
        let viewer = ImageFull12ViewController()
        viewer.chatID = message.chatID
        viewer.mediaID = message.mediaID
        present(viewer, animated: true, completion: nil)
    }

    @objc private func attachTapped() {
        view.endEditing(true)
        UI12.actionSheet("发送", on: self, items: [
            ("表情", .default, { self.showEmojiBoard() }),
            ("图片", .default, { self.pickImage() }),
            ("名片", .default, { self.pickCard() }),
        ])
    }

    private func showEmojiBoard() {
        let board = EmojiBoard12ViewController(chatID: chatID)
        let nav = UINavigationController(rootViewController: board)
        nav.modalPresentationStyle = .fullScreen
        present(nav, animated: true, completion: nil)
    }

    private func pickImage() {
        guard UIImagePickerController.isSourceTypeAvailable(.photoLibrary) else {
            UI12.alert("打不开相册", "这台设备没有可用的照片库", on: self)
            return
        }
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.delegate = self
        present(picker, animated: true, completion: nil)
    }

    func imagePickerController(_ picker: UIImagePickerController,
                               didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        picker.dismiss(animated: true, completion: nil)
        guard let image = (info[.editedImage] as? UIImage) ?? (info[.originalImage] as? UIImage) else { return }
        // 压一下再传，手机上原图动辄 5MB
        let scaled = image.oc12Scaled(maxSide: 1600)
        UI12.toast("正在上传…", on: view)
        Store12.shared.sendImage(scaled, chatID: chatID) { [weak self] (error: String?) in
            if let error = error, let self = self { UI12.alert("发送失败", error, on: self) }
        }
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true, completion: nil)
    }

    private func pickCard() {
        var targets: [(String, CardInfo)] = []
        for friend in Store12.shared.friends.prefix(30) {
            targets.append((friend.display, CardInfo(kind: "user", id: friend.uid,
                                                     ncuid: "", name: friend.display,
                                                     avatar: friend.avatar, title: "",
                                                     subtitle: "", memberCount: 0)))
        }
        for dialog in Store12.shared.dialogs where dialog.isGroup {
            targets.append((dialog.displayTitle, CardInfo(kind: "group", id: dialog.chatID,
                                                          ncuid: "", name: dialog.displayTitle,
                                                          avatar: dialog.avatar, title: "",
                                                          subtitle: "", memberCount: dialog.memberCount)))
        }
        guard !targets.isEmpty else {
            UI12.alert("没有可发的名片", "先在联系人里加个好友", on: self)
            return
        }
        let sheet = UIAlertController(title: "发送名片", message: nil, preferredStyle: .actionSheet)
        for item in targets.prefix(25) {
            sheet.addAction(UIAlertAction(title: item.0, style: .default) { _ in
                Store12.shared.sendCard(item.1, chatID: self.chatID) { error in
                    if let error = error { UI12.alert("发送失败", error, on: self) }
                }
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.maxY, width: 1, height: 1)
        }
        present(sheet, animated: true, completion: nil)
    }
}

// MARK: - 看图

final class ImageFull12ViewController: UIViewController {

    var chatID: Int = 0
    var mediaID: Int = 0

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
        spinner.startAnimating()
        view.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
        view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(close)))

        DispatchQueue.global(qos: .userInitiated).async {
            let ref = MediaRef.build(scope: self.chatID, mediaID: self.mediaID, kind: "orig")
            let url = MediaResolver.shared.resolve(ref)
            ImageLoader12.shared.load(url) { image in
                self.spinner.stopAnimating()
                self.imageView.image = image
            }
        }
    }

    @objc private func close() {
        dismiss(animated: true, completion: nil)
    }
}

extension UIImage {
    /// 等比缩到最长边不超过 maxSide，省流量也省服务端空间
    func oc12Scaled(maxSide: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > maxSide else { return self }
        let scale = maxSide / longest
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        UIGraphicsBeginImageContextWithOptions(target, false, 1)
        draw(in: CGRect(origin: .zero, size: target))
        let out = UIGraphicsGetImageFromCurrentImageContext() ?? self
        UIGraphicsEndImageContext()
        return out
    }
}
