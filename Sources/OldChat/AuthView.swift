import SwiftUI

struct AuthView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.m3) private var m

    @State private var username = Prefs.lastUsername.isEmpty ? Prefs.username : Prefs.lastUsername
    @State private var password = ""
    @State private var nickname = ""
    @State private var email = ""
    @State private var code = ""
    @State private var register = false
    @State private var showServer = false
    @State private var showRecover = false
    @State private var showDiagnose = false
    @State private var sending = false
    @State private var cooldown = 0

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Spacer().frame(height: 34)

                brand
                savedAccountsBar
                modeSwitch

                VStack(spacing: 14) {
                    M3Field(label: "用户名", text: $username, placeholder: "用户名",
                            icon: "at")
                    M3Field(label: "密码", text: $password, placeholder: "密码",
                            secure: true, icon: "lock")
                    if register {
                        M3Field(label: "昵称（可留空）", text: $nickname, placeholder: "别人看到的名字",
                                icon: "face.smiling")
                        M3Field(label: "邮箱", text: $email, placeholder: "QQ / 163 / 126 / Outlook / Gmail",
                                keyboard: .emailAddress, icon: "envelope")
                        codeRow
                    }
                }
                .padding(16)
                .m3Card(m, radius: M3Shape.xlarge)
                .padding(.horizontal, 18)

                M3Button(title: store.loading ? "请稍候…" : (register ? "注册并登录" : "登录"),
                         icon: register ? "person.badge.plus" : "arrow.right",
                         fullWidth: true,
                         enabled: !store.loading) {
                    store.login(username: username.trimmingCharacters(in: .whitespaces),
                                password: password,
                                register: register,
                                nickname: nickname,
                                email: email.trimmingCharacters(in: .whitespaces),
                                emailCode: code.trimmingCharacters(in: .whitespaces))
                }
                .padding(.horizontal, 18)

                HStack(spacing: 10) {
                    Button(register ? "已有账号" : "注册新账号") {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
                            register.toggle()
                        }
                    }
                    Circle().fill(m.outlineVariant).frame(width: 3, height: 3)
                    Button("找回密码") { showRecover = true }
                    Circle().fill(m.outlineVariant).frame(width: 3, height: 3)
                    Button("服务器") { showServer = true }
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(m.primary)

                Button("接口自检") { showDiagnose = true }
                    .font(.system(size: 12))
                    .foregroundColor(m.onSurfaceVariant)

                Spacer(minLength: 30)
            }
        }
        .background(m.surface.ignoresSafeArea())
        .sheet(isPresented: $showServer) { ServerView().environmentObject(store) }
        .sheet(isPresented: $showRecover) { RecoverView().environmentObject(store) }
        .sheet(isPresented: $showDiagnose) { DiagnoseView() }
        .onReceive(ticker) { _ in if cooldown > 0 { cooldown -= 1 } }
    }

    /// 账号簿里其它账号：点一下直接用保存的密码切过去
    @ViewBuilder
    private var savedAccountsBar: some View {
        let others = AccountBook.all.filter { $0.uid != Prefs.uid }
        if !others.isEmpty && !register {
            VStack(spacing: 9) {
                Text("已保存的账号")
                    .font(.system(size: 11.5))
                    .foregroundColor(m.onSurfaceVariant)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 16) {
                        ForEach(others) { account in
                            Button {
                                store.switchAccount(account)
                            } label: {
                                VStack(spacing: 5) {
                                    Avatar(title: account.display,
                                           tint: Palette.forID(account.uid),
                                           size: 48, url: account.avatar)
                                    Text(account.display)
                                        .font(.system(size: 11))
                                        .foregroundColor(m.onSurface)
                                        .lineLimit(1)
                                        .frame(width: 62)
                                }
                            }
                            .buttonStyle(PressStyle())
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private var brand: some View {
        VStack(spacing: 14) {
            Group {
                if let icon = AuthView.appLogo {
                    Image(uiImage: icon)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 92, height: 92)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .shadow(color: Color.black.opacity(0.22), radius: 18, y: 9)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(LinearGradient(colors: [m.primary, m.tertiary],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 92, height: 92)
                        Image(systemName: "bubble.left.and.bubble.right.fill")
                            .font(.system(size: 36))
                            .foregroundColor(.white)
                    }
                }
            }
            VStack(spacing: 3) {
                Text("旧聊")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundColor(m.onSurface)
                Text(register ? "创建一个新账号" : "原生 iOS · 端到端加密")
                    .font(.system(size: 12.5))
                    .foregroundColor(m.onSurfaceVariant)
            }
        }
    }

    /// bundle 里直接放的 Logo.png（不走 asset catalog，手工 bundle 没有 Assets.car）
    static var appLogo: UIImage? {
        if let img = UIImage(named: "Logo") { return img }
        if let path = Bundle.main.path(forResource: "Logo", ofType: "png") {
            return UIImage(contentsOfFile: path)
        }
        return nil
    }

    private var modeSwitch: some View {
        HStack(spacing: 4) {
            tabButton("登录", active: !register) {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { register = false }
            }
            tabButton("注册", active: register) {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { register = true }
            }
        }
        .padding(4)
        .background(m.surfaceHigh)
        .clipShape(Capsule())
        .padding(.horizontal, 60)
    }

    private func tabButton(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(active ? m.onSecondaryContainer : m.onSurfaceVariant)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background(active ? m.secondaryContainer : Color.clear)
                .clipShape(Capsule())
        }
        .buttonStyle(PressStyle())
    }

    private var codeRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("邮箱验证码")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(m.onSurfaceVariant)
            HStack(spacing: 10) {
                Image(systemName: "number")
                    .font(.system(size: 15))
                    .foregroundColor(m.onSurfaceVariant)
                    .frame(width: 20)
                TextField("6 位数字", text: $code)
                    .font(.system(size: 15.5))
                    .keyboardType(.numberPad)
                Button {
                    sendCode()
                } label: {
                    Text(sending ? "发送中" : (cooldown > 0 ? "\(cooldown)s" : "发送"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(cooldown > 0 ? m.onSurfaceVariant : m.onPrimary)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(cooldown > 0 ? m.surfaceHigh : m.primary)
                        .clipShape(Capsule())
                }
                .disabled(sending || cooldown > 0)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(m.surfaceHighest)
            .clipShape(RoundedRectangle(cornerRadius: M3Shape.medium, style: .continuous))
        }
    }

    private func sendCode() {
        let mail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard mail.contains("@"), mail.contains(".") else {
            store.show("先填一个能收信的邮箱")
            return
        }
        sending = true
        Task {
            do {
                try await Api.sendEmailCode(email: mail, purpose: "register")
                await MainActor.run {
                    sending = false
                    cooldown = 60
                    store.show("验证码已发出")
                }
            } catch {
                await MainActor.run {
                    sending = false
                    store.show(error.localizedDescription)
                }
            }
        }
    }
}

// MARK: - 找回 / 重置密码

struct RecoverView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var mode = 0          // 0 找回账号 / 1 重置密码
    @State private var email = Prefs.email
    @State private var code = ""
    @State private var password = ""
    @State private var confirm = ""
    @State private var sending = false
    @State private var cooldown = 0
    @State private var result = ""
    @State private var error = ""

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    HStack(spacing: 4) {
                        chip("找回账号", active: mode == 0) { mode = 0 }
                        chip("重置密码", active: mode == 1) { mode = 1 }
                    }
                    .padding(4)
                    .background(m.surfaceHigh)
                    .clipShape(Capsule())

                    VStack(spacing: 14) {
                        M3Field(label: "绑定邮箱", text: $email, placeholder: "用于收验证码",
                                keyboard: .emailAddress, icon: "envelope")
                        HStack(spacing: 10) {
                            M3Field(label: "邮箱验证码", text: $code, placeholder: "6 位数字",
                                    keyboard: .numberPad, icon: "number")
                            Button {
                                sendCode()
                            } label: {
                                Text(sending ? "…" : (cooldown > 0 ? "\(cooldown)s" : "发送"))
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundColor(m.onPrimary)
                                    .frame(width: 62, height: 40)
                                    .background(cooldown > 0 ? m.surfaceHighest : m.primary)
                                    .clipShape(Capsule())
                            }
                            .disabled(sending || cooldown > 0)
                            .padding(.top, 18)
                        }
                        if mode == 1 {
                            M3Field(label: "新密码", text: $password, secure: true, icon: "lock")
                            M3Field(label: "确认新密码", text: $confirm, secure: true, icon: "lock.rotation")
                        }
                    }
                    .padding(16)
                    .m3Card(m, radius: M3Shape.xlarge)

                    if !error.isEmpty {
                        Text(error)
                            .font(.system(size: 12.5))
                            .foregroundColor(m.error)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if !result.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("找到账号", systemImage: "checkmark.seal.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(m.primary)
                            Text(result)
                                .font(.system(size: 14))
                                .foregroundColor(m.onSurface)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(m.primaryContainer)
                        .clipShape(RoundedRectangle(cornerRadius: M3Shape.large, style: .continuous))
                    }

                    M3Button(title: mode == 0 ? "找回账号" : "重置密码",
                             icon: mode == 0 ? "magnifyingglass" : "key",
                             fullWidth: true,
                             enabled: valid) {
                        submit()
                    }
                }
                .padding(18)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle(mode == 0 ? "找回账号" : "重置密码", displayMode: .inline)
            .navigationBarItems(leading: Button("关闭") { presentation.wrappedValue.dismiss() })
        }
        .onReceive(ticker) { _ in if cooldown > 0 { cooldown -= 1 } }
    }

    private var valid: Bool {
        guard email.contains("@"), code.count >= 4 else { return false }
        if mode == 1 { return password.count >= 6 && password == confirm }
        return true
    }

    private func chip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundColor(active ? m.onSecondaryContainer : m.onSurfaceVariant)
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .background(active ? m.secondaryContainer : Color.clear)
                .clipShape(Capsule())
        }
        .buttonStyle(PressStyle())
    }

    private func sendCode() {
        let mail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard mail.contains("@") else { error = "先填邮箱"; return }
        sending = true
        error = ""
        Task {
            do {
                try await Api.sendEmailCode(email: mail,
                                            purpose: mode == 0 ? "recover_account" : "reset_password")
                await MainActor.run {
                    sending = false
                    cooldown = 60
                    store.show("验证码已发出")
                }
            } catch {
                await MainActor.run { sending = false; self.error = error.localizedDescription }
            }
        }
    }

    private func submit() {
        error = ""
        result = ""
        let mail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do {
                if mode == 0 {
                    let a = try await Api.recoverAccount(email: mail, code: code)
                    await MainActor.run {
                        var lines = ["用户名：\(a.username)"]
                        if !a.uidCode.isEmpty { lines.append("旧号：\(a.uidCode)") }
                        if !a.nickname.isEmpty { lines.append("昵称：\(a.nickname)") }
                        result = lines.joined(separator: "\n")
                    }
                } else {
                    try await Api.resetPassword(email: mail, code: code, newPassword: password)
                    await MainActor.run {
                        result = "密码已重置，回到登录页用新密码登录。"
                        store.show("密码已重置")
                    }
                }
            } catch {
                await MainActor.run { self.error = error.localizedDescription }
            }
        }
    }
}

// MARK: - 服务器

struct ServerView: View {
    @Environment(\.presentationMode) private var presentation
    @EnvironmentObject private var store: Store
    @Environment(\.m3) private var m

    @State private var text = Prefs.entryHost
    @State private var manual = Prefs.manualBase
    @State private var resolving = false
    @State private var resolved = Prefs.apiHost

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("分发入口")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(m.onSurfaceVariant)
                        M3Field(label: "", text: $text, placeholder: "http://oc.mcl0.cn",
                                keyboard: .URL, icon: "network")
                        Text("这里填分发节点，它只提供 bootstrap.json；真正跑 /v3/rpc 的接口地址由它下发，客户端会自动切换。")
                            .font(.system(size: 11.5))
                            .foregroundColor(m.onSurfaceVariant)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(16)
                    .m3Card(m, radius: M3Shape.large)

                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12)
                                .fill(m.tertiaryContainer).frame(width: 40, height: 40)
                            Image(systemName: "bolt.horizontal").foregroundColor(m.onTertiaryContainer)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("当前接口")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(m.onSurface)
                            Text(resolving ? "解析中…" : (resolved.isEmpty ? "未解析" : Prefs.short(resolved)))
                                .font(.system(size: 12))
                                .foregroundColor(m.onSurfaceVariant)
                                .lineLimit(1)
                        }
                        Spacer()
                        if resolving { ProgressView() }
                    }
                    .padding(14)
                    .m3Card(m, radius: M3Shape.large)

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("锁定接口地址").font(.system(size: 14, weight: .medium)).foregroundColor(m.onSurface)
                            Text("自建服务器时不再跟随分发节点").font(.system(size: 11.5)).foregroundColor(m.onSurfaceVariant)
                        }
                        Spacer()
                        Toggle("", isOn: $manual).labelsHidden().toggleStyle(SwitchToggleStyle(tint: m.primary))
                    }
                    .padding(14)
                    .m3Card(m, radius: M3Shape.large)

                    M3Button(title: "恢复默认", icon: "arrow.counterclockwise", kind: .text, fullWidth: true) {
                        text = Prefs.entryDefault
                        manual = false
                    }

                    M3Button(title: "保存并重新解析", icon: "checkmark", fullWidth: true, enabled: !text.isEmpty) {
                        save()
                    }
                    .padding(.top, 6)
                }
                .padding(18)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("服务器", displayMode: .inline)
            .navigationBarItems(leading: Button("取消") { presentation.wrappedValue.dismiss() })
        }
    }

    private func save() {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.hasPrefix("http://"), !value.hasPrefix("https://") { value = "http://" + value }
        Prefs.entryHost = value
        Prefs.manualBase = manual
        if !manual { Prefs.apiHost = "" }

        resolving = true
        Task {
            let url = await Server.resolve(force: true)
            await MainActor.run {
                resolving = false
                resolved = url?.absoluteString ?? ""
                Rpc.shared.setBase(Prefs.baseURL)
                Live.shared.stop()
                if Prefs.loggedIn { Live.shared.start() }
                store.show(url == nil ? "这个地址上没有可用接口" : "已切换到 \(Prefs.short(url!.absoluteString))")
                presentation.wrappedValue.dismiss()
            }
        }
    }
}
