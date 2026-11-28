import SwiftUI
import UIKit

struct LoginView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var scheme

    @State private var username = Prefs.username
    @State private var password = ""
    @State private var nickname = ""
    @State private var email = ""
    @State private var code = ""
    @State private var register = false
    @State private var showServer = false
    @State private var sending = false
    @State private var cooldown = 0

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Spacer().frame(height: 54)

                brand

                VStack(spacing: 0) {
                    field(icon: "person", placeholder: "用户名", text: $username, secure: false)
                    divider
                    field(icon: "lock", placeholder: "密码", text: $password, secure: true)
                    if register {
                        divider
                        field(icon: "textformat", placeholder: "昵称（可留空）", text: $nickname, secure: false)
                        divider
                        field(icon: "envelope", placeholder: "邮箱（QQ / 163 / 126 / Outlook / Gmail）",
                              text: $email, secure: false, keyboard: .emailAddress)
                        divider
                        codeRow
                    }
                }
                .cardStyle(scheme)
                .padding(.horizontal, 22)

                Button {
                    store.login(username: username, password: password,
                                register: register, nickname: nickname,
                                email: email.trimmingCharacters(in: .whitespaces),
                                emailCode: code.trimmingCharacters(in: .whitespaces))
                } label: {
                    HStack {
                        if store.loading { ProgressView().progressViewStyle(.circular).foregroundColor(.white) }
                        Text(store.loading ? "请稍候…" : (register ? "注册并登录" : "登录"))
                            .font(.system(size: 15.5, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Theme.accent)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(PressStyle())
                .disabled(store.loading)
                .padding(.horizontal, 22)

                HStack(spacing: 18) {
                    Button(register ? "已有账号？去登录" : "没有账号？注册一个") {
                        withAnimation(.easeOut(duration: 0.2)) { register.toggle() }
                    }
                    Button("服务器") { showServer = true }
                }
                .font(.system(size: 13.5))
                .foregroundColor(Theme.sub(scheme))

                Spacer(minLength: 40)
            }
        }
        .background(Theme.bg(scheme).ignoresSafeArea())
        .sheet(isPresented: $showServer) {
            ServerView()
                .environmentObject(store)
        }
        .onReceive(ticker) { _ in
            if cooldown > 0 { cooldown -= 1 }
        }
    }

    /// 验证码一行：左边输入框，右边发送按钮（带 60 秒冷却）
    private var codeRow: some View {
        HStack(spacing: 6) {
            field(icon: "number", placeholder: "邮箱验证码", text: $code, secure: false, keyboard: .numberPad)
            Button {
                sendCode()
            } label: {
                Text(sending ? "发送中" : (cooldown > 0 ? "\(cooldown)s" : "发送验证码"))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(cooldown > 0 ? Theme.sub(scheme) : Theme.accent)
                    .frame(width: 76, height: 30)
                    .background(Theme.surface2(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(PressStyle())
            .disabled(sending || cooldown > 0)
            .padding(.trailing, 12)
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
                try await Api.sendEmailCode(email: mail)
                await MainActor.run {
                    sending = false
                    cooldown = 60
                    store.show("验证码已发出，去邮箱查收")
                }
            } catch {
                await MainActor.run {
                    sending = false
                    store.show(error.localizedDescription)
                }
            }
        }
    }

    private var brand: some View {
        VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(LinearGradient(colors: [Theme.accent, Theme.accent.opacity(0.72)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 84, height: 84)
                Image(systemName: "bubble.left.and.bubble.right.fill")
                    .font(.system(size: 34, weight: .regular))
                    .foregroundColor(.white.opacity(0.94))
            }
            Text("旧聊")
                .font(.system(size: 26, weight: .bold))
                .foregroundColor(Theme.text(scheme))
            Text(register ? "创建一个新账号" : "登录后继续聊天")
                .font(.system(size: 13))
                .foregroundColor(Theme.sub(scheme))
        }
        .padding(.bottom, 8)
    }

    private var divider: some View {
        Rectangle().fill(Theme.line(scheme)).frame(height: 1).padding(.leading, 46)
    }

    private func field(icon: String, placeholder: String, text: Binding<String>, secure: Bool,
                       keyboard: UIKeyboardType = .default) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14))
                .foregroundColor(Theme.sub(scheme))
                .frame(width: 22)
            if secure {
                SecureField(placeholder, text: text)
                    .font(.system(size: 15))
            } else {
                TextField(placeholder, text: text)
                    .font(.system(size: 15))
                    .keyboardType(keyboard)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }
}

/// 服务器地址：显示的是分发入口，真正跑接口的地址由它解析出来
struct ServerView: View {
    @Environment(\.presentationMode) private var presentation
    @EnvironmentObject private var store: Store

    @State private var text = Prefs.entryHost
    @State private var manual = Prefs.manualBase
    @State private var resolving = false
    @State private var resolved = Prefs.apiHost

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("服务器地址"),
                        footer: Text("默认 \(Prefs.entryDefault)。这是分发节点，只提供 bootstrap.json；真正跑 /v3/rpc 的接口地址由它下发，客户端自动切换。")) {
                    TextField("http://…", text: $text)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .keyboardType(.URL)
                }

                Section(header: Text("当前接口")) {
                    HStack {
                        Text(resolving ? "解析中…" : (resolved.isEmpty ? "未解析" : Prefs.short(resolved)))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                        Spacer()
                        if resolving { ProgressView() }
                    }
                }

                Section(footer: Text("锁定后不再跟随分发节点下发的地址，适合自建服务器。")) {
                    Toggle("锁定接口地址", isOn: $manual)
                }

                Section {
                    Button("恢复默认") {
                        text = Prefs.entryDefault
                        manual = false
                    }
                }
            }
            .navigationBarTitle("服务器", displayMode: .inline)
            .navigationBarItems(
                leading: Button("取消") { presentation.wrappedValue.dismiss() },
                trailing: Button("保存") { save() }.disabled(text.isEmpty || resolving)
            )
        }
    }

    private func save() {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.hasPrefix("http://"), !value.hasPrefix("https://") {
            value = "http://" + value
        }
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
                if url == nil {
                    store.show("这个地址上没有可用的接口，检查一下再试")
                } else {
                    store.show("已切换到 \(Prefs.short(url!.absoluteString))")
                }
                presentation.wrappedValue.dismiss()
            }
        }
    }
}
