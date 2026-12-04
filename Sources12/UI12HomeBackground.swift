//
//  UI12HomeBackground.swift
//  设置 → 外观 → 主页背景（iOS 12）
//

import UIKit

final class HomeBackground12ViewController: UIViewController, UITableViewDelegate,
    UITableViewDataSource, UIImagePickerControllerDelegate, UINavigationControllerDelegate {

    private let table = UITableView(frame: .zero, style: .grouped)
    private let dimSlider = UISlider()
    private let dimValue = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "主页背景"
        view.backgroundColor = Theme12.bg

        table.backgroundColor = Theme12.bg
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 52
        table.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(table)
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: view.topAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        dimSlider.minimumValue = 0
        dimSlider.maximumValue = 0.6
        dimSlider.value = Float(HomeBackground12.shared.dim)
        dimSlider.tintColor = Theme12.primary
        dimSlider.addTarget(self, action: #selector(dimChanged), for: .valueChanged)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        table.reloadData()
    }

    // MARK: 表

    func numberOfSections(in tableView: UITableView) -> Int { 3 }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if section == 0 { return 1 }
        if section == 1 { return HomeBackground12.shared.enabled ? 2 : 1 }
        return 1
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if section == 0 { return "当前背景" }
        if section == 1 { return "图片" }
        return "压暗"
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 1 {
            return "图片会裁切压缩后存进 App 自己的目录，不保存外部链接；删除相册原图也不影响显示。"
        }
        if section == 2 {
            return "压暗越多，背景越淡、文字越清楚。"
        }
        return nil
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        if indexPath.section == 0 { return 178 }
        if indexPath.section == 2 { return 78 }
        return 52
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 {
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.selectionStyle = .none
            cell.backgroundColor = Theme12.surface
            let box = UIView()
            box.translatesAutoresizingMaskIntoConstraints = false
            box.backgroundColor = Theme12.bg
            box.layer.cornerRadius = 12
            box.clipsToBounds = true
            if let image = HomeBackground12.shared.image {
                let iv = UIImageView(image: image)
                iv.contentMode = .scaleAspectFill
                iv.clipsToBounds = true
                iv.translatesAutoresizingMaskIntoConstraints = false
                box.addSubview(iv)
                let shade = UIView()
                shade.translatesAutoresizingMaskIntoConstraints = false
                shade.backgroundColor = Theme12.bg.withAlphaComponent(HomeBackground12.shared.dim)
                box.addSubview(shade)
                NSLayoutConstraint.activate([
                    iv.leadingAnchor.constraint(equalTo: box.leadingAnchor),
                    iv.trailingAnchor.constraint(equalTo: box.trailingAnchor),
                    iv.topAnchor.constraint(equalTo: box.topAnchor),
                    iv.bottomAnchor.constraint(equalTo: box.bottomAnchor),
                    shade.leadingAnchor.constraint(equalTo: box.leadingAnchor),
                    shade.trailingAnchor.constraint(equalTo: box.trailingAnchor),
                    shade.topAnchor.constraint(equalTo: box.topAnchor),
                    shade.bottomAnchor.constraint(equalTo: box.bottomAnchor),
                ])
            } else {
                let label = UILabel()
                label.text = "还没有设置背景"
                label.font = UIFont.systemFont(ofSize: 12.5)
                label.textColor = Theme12.sub
                label.textAlignment = .center
                label.translatesAutoresizingMaskIntoConstraints = false
                box.addSubview(label)
                NSLayoutConstraint.activate([
                    label.centerXAnchor.constraint(equalTo: box.centerXAnchor),
                    label.centerYAnchor.constraint(equalTo: box.centerYAnchor),
                ])
            }
            cell.contentView.addSubview(box)
            // grouped 样式的 cell 本身已经左右各留了 16，这里再贴边就会溢出到屏幕外
            NSLayoutConstraint.activate([
                box.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor),
                box.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor),
                box.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 12),
                box.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -12),
            ])
            return cell
        }

        if indexPath.section == 2 {
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.selectionStyle = .none
            cell.backgroundColor = Theme12.surface
            dimSlider.translatesAutoresizingMaskIntoConstraints = false
            dimValue.translatesAutoresizingMaskIntoConstraints = false
            dimValue.font = UIFont.systemFont(ofSize: 12.5)
            dimValue.textColor = Theme12.sub
            dimValue.textAlignment = .right
            dimValue.text = "\(Int((HomeBackground12.shared.dim * 100).rounded()))%"
            cell.contentView.addSubview(dimSlider)
            cell.contentView.addSubview(dimValue)
            NSLayoutConstraint.activate([
                dimSlider.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 16),
                dimSlider.centerYAnchor.constraint(equalTo: cell.contentView.centerYAnchor),
                dimSlider.trailingAnchor.constraint(equalTo: dimValue.leadingAnchor, constant: -12),

                dimValue.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -16),
                dimValue.centerYAnchor.constraint(equalTo: cell.contentView.centerYAnchor),
                dimValue.widthAnchor.constraint(equalToConstant: 52),
            ])
            return cell
        }

        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.textLabel?.font = UIFont.systemFont(ofSize: 14.5)
        cell.textLabel?.textColor = Theme12.text
        cell.backgroundColor = Theme12.surface
        if indexPath.row == 0 {
            cell.textLabel?.text = HomeBackground12.shared.enabled ? "更换图片" : "选择图片"
            cell.textLabel?.textColor = Theme12.primary
        } else {
            cell.textLabel?.text = "移除背景"
            cell.textLabel?.textColor = Theme12.danger
            cell.textLabel?.textAlignment = .center
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 1 else { return }
        if indexPath.row == 0 {
            pick()
        } else {
            UI12.confirm("移除主页背景？", "只删 App 里的副本，相册原图不动",
                         destructive: "移除", on: self) {
                HomeBackground12.shared.clear()
                self.table.reloadData()
            }
        }
    }

    // MARK: 选图

    private func pick() {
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
        UI12.toast("正在保存…", on: view)
        HomeBackground12.shared.save(image) { [weak self] ok in
            guard let self = self else { return }
            if ok {
                self.table.reloadData()
                UI12.toast("主页背景已保存到本机", on: self.view)
            } else {
                UI12.toast("保存失败，换一张试试", on: self.view)
            }
        }
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true, completion: nil)
    }

    @objc private func dimChanged() {
        HomeBackground12.shared.dim = CGFloat(dimSlider.value)
        dimValue.text = "\(Int((dimSlider.value * 100).rounded()))%"
        // 只重画预览那一段，避免把正在拖的滑块从视图里拆下来
        table.reloadSections(IndexSet(integer: 0), with: .none)
    }
}
