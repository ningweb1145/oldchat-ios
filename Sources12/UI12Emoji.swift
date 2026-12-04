//
//  UI12Emoji.swift
//  聊天里的表情面板（iOS 12）：我的收藏 + 表情广场。
//

import UIKit

final class EmojiCell12: UICollectionViewCell {

    static let reuseID = "EmojiCell12"

    let imageView = UIImageView()
    private(set) var token = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = Theme12.surface
        contentView.layer.cornerRadius = 12
        contentView.clipsToBounds = true

        imageView.contentMode = .scaleAspectFit
        imageView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 8),
            imageView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),
            imageView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            imageView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),
        ])
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard") }

    func prepare(token newToken: String) {
        token = newToken
        imageView.image = nil
    }
}

final class EmojiBoard12ViewController: UIViewController, UICollectionViewDelegate,
    UICollectionViewDataSource, UICollectionViewDelegateFlowLayout, UIImagePickerControllerDelegate,
    UINavigationControllerDelegate {

    let chatID: Int
    private let segment = UISegmentedControl(items: ["我的", "表情广场"])
    private var collection: UICollectionView!
    private let emptyLabel = UILabel()

    private var segmentTab = 0
    private var plaza: [EmojiItem] = []
    private var loadingPlaza = false
    private var sending = false
    private var warming: Set<String> = []
    private var lastWidth: CGFloat = 0

    init(chatID: Int) {
        self.chatID = chatID
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("不支持 Storyboard") }

    private var mine: [SavedEmoji12] { EmojiBook12.shared.items }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "表情"
        view.backgroundColor = Theme12.bg

        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "关闭", style: .plain,
                                                           target: self, action: #selector(close))
        updateRightButton()

        segment.selectedSegmentIndex = 0
        segment.tintColor = Theme12.primary
        segment.addTarget(self, action: #selector(switched), for: .valueChanged)
        segment.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(segment)

        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 10
        layout.minimumLineSpacing = 10
        layout.sectionInset = UIEdgeInsets(top: 12, left: 16, bottom: 24, right: 16)
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collection.backgroundColor = .clear
        collection.dataSource = self
        collection.delegate = self
        collection.alwaysBounceVertical = true
        collection.register(EmojiCell12.self, forCellWithReuseIdentifier: EmojiCell12.reuseID)
        collection.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collection)

        emptyLabel.font = UIFont.systemFont(ofSize: 13)
        emptyLabel.textColor = Theme12.sub
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        emptyLabel.isHidden = true
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            segment.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 10),
            segment.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            segment.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            segment.heightAnchor.constraint(equalToConstant: 32),

            collection.topAnchor.constraint(equalTo: segment.bottomAnchor, constant: 8),
            collection.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collection.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collection.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 20),
            emptyLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 40),
            emptyLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -40),
        ])

        let press = UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:)))
        press.minimumPressDuration = 0.4
        collection.addGestureRecognizer(press)

        refreshEmpty()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // collection 首次布局前宽度是 0，四列会算成 56pt 的小格子；宽度定了再重算一次
        let width = collection.bounds.width
        if width > 0, abs(width - lastWidth) > 0.5 {
            lastWidth = width
            collection.collectionViewLayout.invalidateLayout()
        }
    }

    // MARK: 顶栏

    @objc private func close() {
        dismiss(animated: true, completion: nil)
    }

    private func updateRightButton() {
        if segmentTab == 0 {
            navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .add,
                                                                target: self, action: #selector(addTapped))
        } else {
            navigationItem.rightBarButtonItem = UIBarButtonItem(title: "刷新", style: .plain,
                                                                target: self, action: #selector(reloadPlaza))
        }
    }

    @objc private func switched() {
        segmentTab = segment.selectedSegmentIndex
        updateRightButton()
        refreshEmpty()
        collection.reloadData()
        if segmentTab == 1 && plaza.isEmpty && !loadingPlaza { loadPlaza() }
    }

    private func refreshEmpty() {
        if segmentTab == 0 {
            emptyLabel.isHidden = !mine.isEmpty
            emptyLabel.text = mine.isEmpty
                ? "还没有收藏的表情\n点右上角 ＋ 从相册添加，或者去广场挑几个"
                : nil
        } else {
            emptyLabel.isHidden = !(plaza.isEmpty && !loadingPlaza)
            emptyLabel.text = plaza.isEmpty ? (loadingPlaza ? "正在加载…" : "广场里还没有表情") : nil
        }
    }

    // MARK: 数据

    private func loadPlaza() {
        guard !loadingPlaza else { return }
        loadingPlaza = true
        refreshEmpty()
        DispatchQueue.global(qos: .userInitiated).async {
            var list: [EmojiItem] = []
            var failure: String?
            do { list = try Api.emojiPlaza() }
            catch { failure = error.localizedDescription }
            DispatchQueue.main.async {
                self.loadingPlaza = false
                if let failure = failure {
                    UI12.toast(failure, on: self.view)
                } else {
                    self.plaza = list
                }
                self.refreshEmpty()
                self.collection.reloadData()
            }
        }
    }

    @objc private func reloadPlaza() { loadPlaza() }

    // MARK: 集合

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        segmentTab == 0 ? mine.count : plaza.count
    }

    func collectionView(_ collectionView: UICollectionView,
                        layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        let width = collectionView.bounds.width
        let side = floor((width - 32 - 30) / 4)
        return CGSize(width: max(56, side), height: max(56, side))
    }

    func collectionView(_ collectionView: UICollectionView,
                        cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: EmojiCell12.reuseID,
                                                      for: indexPath) as! EmojiCell12
        if segmentTab == 0 {
            let emoji = mine[indexPath.item]
            cell.prepare(token: emoji.id)
            cell.imageView.image = EmojiBook12.shared.image(for: emoji)
            if emoji.mediaID == 0 { warmUp(emoji) }
        } else {
            let item = plaza[indexPath.item]
            let token = "p\(item.mediaID)-\(item.url)"
            cell.prepare(token: token)
            let ref = item.url.isEmpty ? String(item.mediaID) : item.url
            ImageLoader12.shared.load(ref) { [weak cell] image in
                guard let cell = cell, cell.token == token else { return }
                cell.imageView.image = image
            }
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        if segmentTab == 0 {
            send(mine[indexPath.item])
        } else {
            let item = plaza[indexPath.item]
            UI12.actionSheet("表情", on: self, items: [
                ("收藏到我的表情", .default, { self.favorite(item) }),
                ("直接发送", .default, { self.sendPlaza(item) }),
            ])
        }
    }

    // MARK: 长按删除

    @objc private func longPressed(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, segmentTab == 0 else { return }
        let point = gesture.location(in: collection)
        guard let indexPath = collection.indexPathForItem(at: point),
              indexPath.item < mine.count else { return }
        let emoji = mine[indexPath.item]
        UI12.confirm("删除这个表情？", "只删本机收藏，广场里的原图不受影响",
                     destructive: "删除", on: self) {
            EmojiBook12.shared.remove(emoji)
            self.collection.reloadData()
            self.refreshEmpty()
        }
    }

    // MARK: 添加 / 上传

    @objc private func addTapped() {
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
        picker.dismiss(animated: true, completion: nil)
        guard let image = (info[.editedImage] as? UIImage) ?? (info[.originalImage] as? UIImage) else { return }
        guard let saved = EmojiBook12.shared.add(image: image, name: "本地表情") else {
            UI12.toast("保存失败，换张图片试试", on: view)
            return
        }
        collection.reloadData()
        refreshEmpty()
        UI12.toast("已保存到我的表情", on: view)
        warmUp(saved)
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true, completion: nil)
    }

    /// 后台先传一次拿 media_id，发的时候直接复用
    private func warmUp(_ emoji: SavedEmoji12) {
        guard emoji.mediaID == 0, !warming.contains(emoji.id),
              let image = EmojiBook12.shared.image(for: emoji) else { return }
        warming.insert(emoji.id)
        let data = image.pngData() ?? image.jpegData(compressionQuality: 0.92)
        guard let body = data else { return }
        let isPNG = body.count > 8 && body[0] == 0x89
        DispatchQueue.global(qos: .utility).async {
            if let id = try? Api.upload(body, mime: isPNG ? "image/png" : "image/jpeg",
                                        filename: "emoji_\(emoji.id).png") {
                DispatchQueue.main.async {
                    EmojiBook12.shared.updateMediaID(id: emoji.id, mediaID: id)
                }
            }
        }
    }

    // MARK: 发送 / 收藏

    private func send(_ emoji: SavedEmoji12) {
        guard !sending else { return }
        sending = true
        UI12.toast("正在发送…", on: view)
        Store12.shared.sendSticker(emoji, chatID: chatID) { [weak self] error in
            guard let self = self else { return }
            self.sending = false
            if let error = error {
                UI12.alert("发送失败", error, on: self)
            } else {
                self.dismiss(animated: true, completion: nil)
            }
        }
    }

    private func sendPlaza(_ item: EmojiItem) {
        guard !sending else { return }
        sending = true
        UI12.toast("正在发送…", on: view)
        DispatchQueue.global(qos: .userInitiated).async {
            let image = EmojiBook12.shared.fetchPlazaImage(item)
            DispatchQueue.main.async {
                guard let image = image else {
                    self.sending = false
                    UI12.toast("图片下载失败，检查网络", on: self.view)
                    return
                }
                guard let saved = EmojiBook12.shared.add(image: image,
                                                         name: item.name,
                                                         mediaID: item.mediaID,
                                                         remote: item.url,
                                                         fromPlaza: true) else {
                    self.sending = false
                    UI12.toast("保存到本机失败", on: self.view)
                    return
                }
                self.collection.reloadData()
                // send() 自己会把 sending 置位，这里先放掉，否则会被守卫吞掉
                self.sending = false
                self.send(saved)
            }
        }
    }

    private func favorite(_ item: EmojiItem) {
        if EmojiBook12.shared.isSaved(mediaID: item.mediaID, remote: item.url) {
            UI12.toast("已经在「我的」里了", on: view)
            return
        }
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
                    UI12.toast("已收藏，可在「我的」里发送", on: self.view)
                    self.refreshEmpty()
                    if self.segmentTab == 0 { self.collection.reloadData() }
                }
            }
        }
    }
}
