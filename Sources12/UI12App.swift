//
//  UI12App.swift
//  iOS 12 入口：AppDelegate + 登录页。
//  登录成功后换根控制器为四栏 TabBar。
//

import UIKit

@UIApplicationMain
final class App12Delegate: UIResponder, UIApplicationDelegate {

    var window: UIWindow?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        Prefs.migrate()
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.backgroundColor = Theme12.bg
        self.window = window

        if Store12.shared.loggedIn {
            window.rootViewController = App12Delegate.makeTabs()
            Store12.shared.start()
        } else {
            window.rootViewController = UINavigationController(rootViewController: Login12ViewController())
        }
        window.makeKeyAndVisible()

        NotificationCenter.default.addObserver(self, selector: #selector(authExpired),
                                               name: .oc12AuthExpired, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(loginStateChanged),
                                               name: .oc12LoginStateChanged, object: nil)
        return true
    }

    @objc private func loginStateChanged() {
        DispatchQueue.main.async { [weak self] in self?.syncRoot() }
    }

    /// 登录态变了（登录 / 切换账号 / 添加账号 / 退出）就换根控制器。
    /// 正在切号时不换，避免中间那一瞬间闪一下登录页。
    func syncRoot() {
        guard let window = window, !Store12.shared.switching else { return }
        let logged = Store12.shared.loggedIn
        let showingTabs = window.rootViewController is UITabBarController
        if logged, !showingTabs {
            window.rootViewController = App12Delegate.makeTabs()
            Store12.shared.start()
        } else if !logged, showingTabs {
            Store12.shared.stop()
            window.rootViewController = UINavigationController(rootViewController: Login12ViewController())
        }
    }

    @objc private func authExpired() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.window?.rootViewController is UITabBarController else { return }
            Store12.shared.stop()
            Prefs.clearAccount()
            let login = UINavigationController(rootViewController: Login12ViewController())
            self.window?.rootViewController = login
            UI12.alert("登录已失效", "凭证已过期，请重新登录", on: login.topViewController ?? login)
        }
    }


    static func makeTabs() -> UITabBarController {
        let tabs = UITabBarController()
        let chats = UINavigationController(rootViewController: Chats12ViewController())
        let contacts = UINavigationController(rootViewController: Contacts12ViewController())
        let discover = UINavigationController(rootViewController: Discover12ViewController())
        let me = UINavigationController(rootViewController: Me12ViewController())
        chats.tabBarItem = UITabBarItem(title: "消息", image: TabIcons12.make(0), tag: 0)
        contacts.tabBarItem = UITabBarItem(title: "联系人", image: TabIcons12.make(1), tag: 1)
        discover.tabBarItem = UITabBarItem(title: "发现", image: TabIcons12.make(2), tag: 2)
        me.tabBarItem = UITabBarItem(title: "我", image: TabIcons12.make(3), tag: 3)
        tabs.viewControllers = [chats, contacts, discover, me]
        tabs.tabBar.tintColor = Theme12.primary
        tabs.tabBar.unselectedItemTintColor = Theme12.sub
        return tabs
    }
}

// MARK: - 底栏图标

/// iOS 12 没有 SF Symbols，图标只能用 Core Graphics 画。
/// 统一 26×26、1.6pt 线宽，模板渲染，跟随 tintColor 变色。
enum TabIcons12 {

    static func make(_ kind: Int) -> UIImage {
        let side: CGFloat = 26
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
        let image = renderer.image { ctx in
            let c = ctx.cgContext
            UIColor.black.setStroke()
            UIColor.black.setFill()
            c.setLineWidth(1.6)
            c.setLineCap(.round)
            c.setLineJoin(.round)

            switch kind {
            case 0:     // 消息：圆角气泡 + 左下小尾巴
                UIBezierPath(roundedRect: CGRect(x: 2.2, y: 3.6, width: 21.6, height: 15.6),
                             cornerRadius: 5.2).stroke()
                let tail = UIBezierPath()
                tail.move(to: CGPoint(x: 7.2, y: 18.4))
                tail.addLine(to: CGPoint(x: 7.2, y: 23.2))
                tail.addLine(to: CGPoint(x: 12.4, y: 18.4))
                tail.close()
                tail.fill()

            case 1:     // 联系人：一大一小两个人
                UIBezierPath(ovalIn: CGRect(x: 6.4, y: 3.4, width: 7.6, height: 7.6)).stroke()
                let body = UIBezierPath()
                body.move(to: CGPoint(x: 2.6, y: 22.2))
                body.addQuadCurve(to: CGPoint(x: 17.8, y: 22.2),
                                  controlPoint: CGPoint(x: 10.2, y: 11.6))
                body.stroke()

                UIBezierPath(ovalIn: CGRect(x: 16.2, y: 5.6, width: 5.6, height: 5.6)).stroke()
                let small = UIBezierPath()
                small.move(to: CGPoint(x: 16.4, y: 21.4))
                small.addQuadCurve(to: CGPoint(x: 23.4, y: 21.4),
                                   controlPoint: CGPoint(x: 19.9, y: 15.4))
                small.stroke()

            case 2:     // 发现：圆 + 指针
                UIBezierPath(ovalIn: CGRect(x: 3.2, y: 3.2, width: 19.6, height: 19.6)).stroke()
                let needle = UIBezierPath()
                needle.move(to: CGPoint(x: 17.2, y: 8.8))
                needle.addLine(to: CGPoint(x: 8.8, y: 17.2))
                needle.addLine(to: CGPoint(x: 11.6, y: 11.6))
                needle.close()
                needle.fill()

            default:    // 我：头 + 肩
                UIBezierPath(ovalIn: CGRect(x: 8.4, y: 3.8, width: 9.2, height: 9.2)).stroke()
                let shoulder = UIBezierPath()
                shoulder.move(to: CGPoint(x: 3.6, y: 22.4))
                shoulder.addQuadCurve(to: CGPoint(x: 22.4, y: 22.4),
                                      controlPoint: CGPoint(x: 13, y: 12.6))
                shoulder.stroke()
            }
        }
        return image.withRenderingMode(.alwaysTemplate)
    }
}

// MARK: - 登录

final class Login12ViewController: UIViewController {

    private let card = UIView()
    private let titleLabel = UILabel()
    private let subtitle = UILabel()
    private let serverField = UITextField()
    private let userField = UITextField()
    private let passField = UITextField()
    private let nicknameField = UITextField()
    private let emailField = UITextField()
    private let codeField = UITextField()
    private let codeButton = UIButton(type: .system)
    private let mainButton = UIButton(type: .system)
    private let switchButton = UIButton(type: .system)
    private let scroll = UIScrollView()
    private let accountsBar = UIScrollView()
    private let accountsStack = UIStackView()

    private var registering = false
    private var busy = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme12.bg
        navigationController?.setNavigationBarHidden(true, animated: false)

        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = true
        view.addSubview(scroll)

        accountsBar.showsHorizontalScrollIndicator = false
        accountsBar.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(accountsBar)

        accountsStack.axis = .horizontal
        accountsStack.spacing = 10
        accountsStack.alignment = .top
        accountsStack.translatesAutoresizingMaskIntoConstraints = false
        accountsBar.addSubview(accountsStack)

        card.backgroundColor = Theme12.surface
        card.layer.cornerRadius = 18
        card.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(card)

        titleLabel.text = "旧聊"
        titleLabel.font = UIFont.systemFont(ofSize: 28, weight: .bold)
        titleLabel.textColor = Theme12.text
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        subtitle.text = "iOS 12 版 · 与服务端同一套协议"
        subtitle.font = UIFont.systemFont(ofSize: 12)
        subtitle.textColor = Theme12.sub
        subtitle.translatesAutoresizingMaskIntoConstraints = false

        for field in [serverField, userField, passField, nicknameField, emailField, codeField] {
            field.borderStyle = .none
            field.backgroundColor = Theme12.bg
            field.layer.cornerRadius = 10
            field.font = UIFont.systemFont(ofSize: 15)
            field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 1))
            field.leftViewMode = .always
            field.autocorrectionType = .no
            field.autocapitalizationType = .none
            field.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(field)
        }
        serverField.text = Prefs.entryHost
        serverField.placeholder = "服务器地址"
        serverField.keyboardType = .URL
        userField.text = Prefs.lastUsername
        userField.placeholder = "用户名"
        passField.placeholder = "密码"
        passField.isSecureTextEntry = true
        nicknameField.placeholder = "昵称（可选）"
        emailField.placeholder = "邮箱"
        emailField.keyboardType = .emailAddress
        codeField.placeholder = "邮箱验证码"
        codeField.keyboardType = .numberPad

        codeButton.setTitle("获取验证码", for: .normal)
        codeButton.titleLabel?.font = UIFont.systemFont(ofSize: 12)
        codeButton.setTitleColor(Theme12.primary, for: .normal)
        codeButton.addTarget(self, action: #selector(sendCode), for: .touchUpInside)
        codeButton.translatesAutoresizingMaskIntoConstraints = false

        mainButton.setTitle("登录", for: .normal)
        mainButton.titleLabel?.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
        mainButton.setTitleColor(.white, for: .normal)
        mainButton.backgroundColor = Theme12.primary
        mainButton.layer.cornerRadius = 12
        mainButton.addTarget(self, action: #selector(submit), for: .touchUpInside)
        mainButton.translatesAutoresizingMaskIntoConstraints = false

        switchButton.setTitle("没有账号？注册一个", for: .normal)
        switchButton.titleLabel?.font = UIFont.systemFont(ofSize: 12)
        switchButton.setTitleColor(Theme12.primary, for: .normal)
        switchButton.addTarget(self, action: #selector(toggleMode), for: .touchUpInside)
        switchButton.translatesAutoresizingMaskIntoConstraints = false

        card.addSubview(titleLabel)
        card.addSubview(subtitle)
        card.addSubview(codeField)
        card.addSubview(codeButton)
        card.addSubview(mainButton)
        card.addSubview(switchButton)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            accountsBar.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 26),
            accountsBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 22),
            accountsBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -22),
            accountsBar.heightAnchor.constraint(equalToConstant: 68),

            accountsStack.topAnchor.constraint(equalTo: accountsBar.contentLayoutGuide.topAnchor),
            accountsStack.leadingAnchor.constraint(equalTo: accountsBar.contentLayoutGuide.leadingAnchor),
            accountsStack.trailingAnchor.constraint(equalTo: accountsBar.contentLayoutGuide.trailingAnchor),
            accountsStack.heightAnchor.constraint(equalTo: accountsBar.frameLayoutGuide.heightAnchor),

            card.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 104),
            card.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 22),
            card.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -22),
            card.bottomAnchor.constraint(equalTo: scroll.bottomAnchor, constant: -40),

            titleLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 22),
            titleLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 20),
            subtitle.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            subtitle.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),

            serverField.topAnchor.constraint(equalTo: subtitle.bottomAnchor, constant: 20),
            serverField.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            serverField.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            serverField.heightAnchor.constraint(equalToConstant: 44),

            userField.topAnchor.constraint(equalTo: serverField.bottomAnchor, constant: 10),
            userField.leadingAnchor.constraint(equalTo: serverField.leadingAnchor),
            userField.trailingAnchor.constraint(equalTo: serverField.trailingAnchor),
            userField.heightAnchor.constraint(equalToConstant: 44),

            passField.topAnchor.constraint(equalTo: userField.bottomAnchor, constant: 10),
            passField.leadingAnchor.constraint(equalTo: serverField.leadingAnchor),
            passField.trailingAnchor.constraint(equalTo: serverField.trailingAnchor),
            passField.heightAnchor.constraint(equalToConstant: 44),

            nicknameField.topAnchor.constraint(equalTo: passField.bottomAnchor, constant: 10),
            nicknameField.leadingAnchor.constraint(equalTo: serverField.leadingAnchor),
            nicknameField.trailingAnchor.constraint(equalTo: serverField.trailingAnchor),
            nicknameField.heightAnchor.constraint(equalToConstant: 44),

            emailField.topAnchor.constraint(equalTo: nicknameField.bottomAnchor, constant: 10),
            emailField.leadingAnchor.constraint(equalTo: serverField.leadingAnchor),
            emailField.trailingAnchor.constraint(equalTo: codeButton.leadingAnchor, constant: -8),
            emailField.heightAnchor.constraint(equalToConstant: 44),

            codeButton.centerYAnchor.constraint(equalTo: emailField.centerYAnchor),
            codeButton.trailingAnchor.constraint(equalTo: serverField.trailingAnchor),

            codeField.topAnchor.constraint(equalTo: emailField.bottomAnchor, constant: 10),
            codeField.leadingAnchor.constraint(equalTo: serverField.leadingAnchor),
            codeField.trailingAnchor.constraint(equalTo: serverField.trailingAnchor),
            codeField.heightAnchor.constraint(equalToConstant: 44),

            mainButton.topAnchor.constraint(equalTo: codeField.bottomAnchor, constant: 18),
            mainButton.leadingAnchor.constraint(equalTo: serverField.leadingAnchor),
            mainButton.trailingAnchor.constraint(equalTo: serverField.trailingAnchor),
            mainButton.heightAnchor.constraint(equalToConstant: 46),

            switchButton.topAnchor.constraint(equalTo: mainButton.bottomAnchor, constant: 12),
            switchButton.centerXAnchor.constraint(equalTo: card.centerXAnchor),
            switchButton.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -18),
        ])

        applyMode()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        reloadAccounts()
    }

    private func applyMode() {
        nicknameField.isHidden = !registering
        emailField.isHidden = !registering
        codeField.isHidden = !registering
        codeButton.isHidden = !registering
        mainButton.setTitle(registering ? "注册" : "登录", for: .normal)
        switchButton.setTitle(registering ? "已有账号？去登录" : "没有账号？注册一个", for: .normal)
        reloadAccounts()
    }

    /// 登录页顶部的已保存账号：点一下直接切
    private func reloadAccounts() {
        accountsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let others = AccountBook.all.filter { $0.uid != Prefs.uid }
        accountsBar.isHidden = others.isEmpty || registering
        for account in others {
            let chip = AccountChip12(account: account)
            chip.tag = account.uid
            chip.addTarget(self, action: #selector(tapAccount(_:)), for: .touchUpInside)
            accountsStack.addArrangedSubview(chip)
        }
    }

    @objc private func tapAccount(_ sender: AccountChip12) {
        guard let account = AccountBook.all.first(where: { $0.uid == sender.tag }) else { return }
        Store12.shared.switchAccount(account)
    }

    @objc private func toggleMode() {
        registering.toggle()
        applyMode()
    }

    @objc private func sendCode() {
        let email = emailField.text?.trimmingCharacters(in: .whitespaces) ?? ""
        guard !email.isEmpty else { UI12.alert("先填邮箱", "注册需要邮箱验证码", on: self); return }
        codeButton.isEnabled = false
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try Api.sendEmailCode(email: email, purpose: self.registering ? "register" : "reset")
                DispatchQueue.main.async {
                    self.codeButton.isEnabled = true
                    UI12.toast("验证码已发送", on: self.view)
                }
            } catch {
                DispatchQueue.main.async {
                    self.codeButton.isEnabled = true
                    UI12.alert("发送失败", error.localizedDescription, on: self)
                }
            }
        }
    }

    @objc private func submit() {
        guard !busy else { return }
        let server = (serverField.text ?? "").trimmingCharacters(in: .whitespaces)
        let username = (userField.text ?? "").trimmingCharacters(in: .whitespaces)
        let password = passField.text ?? ""
        guard !username.isEmpty, !password.isEmpty else {
            UI12.alert("还没填完", "用户名和密码都要填", on: self)
            return
        }
        if !server.isEmpty, server != Prefs.entryHost {
            Prefs.entryHost = server
            Prefs.apiHost = ""
            Prefs.manualBase = true
            Rpc12.shared.setBase(Prefs.baseURL)
        }

        busy = true
        mainButton.setTitle(registering ? "注册中…" : "登录中…", for: .normal)
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                if self.registering {
                    _ = try Api.register(username: username, password: password,
                                         nickname: self.nicknameField.text ?? "",
                                         email: self.emailField.text ?? "",
                                         emailCode: self.codeField.text ?? "")
                } else {
                    _ = try Api.login(username: username, password: password)
                }
                Prefs.lastUsername = username
                DispatchQueue.main.async {
                    self.busy = false
                    self.enterApp()
                }
            } catch {
                DispatchQueue.main.async {
                    self.busy = false
                    self.applyMode()
                    UI12.alert("没成功", error.localizedDescription, on: self)
                }
            }
        }
    }

    private func enterApp() {
        guard let window = UIApplication.shared.keyWindow ?? UIApplication.shared.delegate?.window ?? nil else { return }
        // 不做淡入过渡，登录成功直接进主界面
        window.rootViewController = App12Delegate.makeTabs()
        Store12.shared.start()
    }
}
