import SwiftUI
import UIKit

struct MeView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.m3) private var m
    @ObservedObject private var theme = ThemeStore.shared

    @State private var route: MeRoute?
    @State private var confirmLogout = false
    @State private var checkingIn = false

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 14) {
                    profileCard
                    walletCard

                    VStack(spacing: 0) {
                        M3Row(icon: "person.text.rectangle", title: "编辑资料", subtitle: "昵称、签名、头像") { route = .edit }
                        divider
                        M3Row(icon: "shield.lefthalf.filled", title: "账号安全", subtitle: "改密码、绑定邮箱") { route = .security }
                        divider
                        M3Row(icon: "paintpalette", title: "外观", subtitle: "主题色 · \(colorName)") { route = .appearance }
                        divider
                        M3Row(icon: "photo.on.rectangle", title: "我的朋友圈", subtitle: "发过的动态") { route = .moments }
                        divider
                        M3Row(icon: "flag", title: "我的举报", subtitle: "提交过的记录") { route = .reports }
                    }
                    .m3Card(m)

                    VStack(spacing: 0) {
                        M3Row(icon: "crown", title: "称号", subtitle: Prefs.userTitle.isEmpty ? "去挑一个" : Prefs.userTitle) { route = .titles }
                        divider
                        M3Row(icon: "star", title: "先锋榜", subtitle: "最早的一批用户") { route = .pioneers }
                        divider
                        M3Row(icon: "gearshape", title: "设置", subtitle: "服务器、自检、缓存") { route = .settings }
                    }
                    .m3Card(m)

                    Button {
                        confirmLogout = true
                    } label: {
                        Text("退出登录")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(m.error)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .m3Card(m)
                    }
                    .buttonStyle(PressStyle())

                    HStack(spacing: 3) {
                        Text("旧聊 iOS 2.0 ·")
                            .foregroundColor(m.onSurfaceVariant)
                        Text("柠跃")
                            .fontWeight(.semibold)
                            .foregroundColor(Color(hex: "#2F6BFF"))
                    }
                    .font(.system(size: 10.5))
                    .padding(.top, 2)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 110)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarHidden(true)
        .nativeSwipeBack()
            .onAppear { store.refreshMe() }
            .sheet(item: $route) { route in
                destination(route)
            }
            .alert(isPresented: $confirmLogout) {
                Alert(title: Text("退出登录？"),
                      message: Text("本机保存的登录状态会被清除。"),
                      primaryButton: .destructive(Text("退出")) { store.logout() },
                      secondaryButton: .cancel(Text("取消")))
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    @ViewBuilder
    private func destination(_ route: MeRoute) -> some View {
        switch route {
        case .edit: EditProfileView().environmentObject(store)
        case .security: SecurityView()
        case .appearance: AppearanceView().environmentObject(store)
        case .moments: UserMomentsView(uid: Prefs.uid, name: "我的朋友圈")
        case .titles: TitlesView()
        case .scratch: ScratchView().environmentObject(store)
        case .settings: SettingsView().environmentObject(store)
        case .invites: InviteListView().environmentObject(store)
        case .pioneers: PioneerView()
        case .reports: MyReportsView()
        }
    }

    private var colorName: String {
        if let hit = M3.seeds.first(where: { $0.1.lowercased() == theme.seed.lowercased() }) {
            return hit.0
        }
        return "自定义"
    }

    private var profileCard: some View {
        VStack(spacing: 10) {
            Button { route = .edit } label: {
                Avatar(title: store.me.initials, tint: store.me.tint, size: 78, url: store.me.avatar)
                    .overlay(
                        Circle().stroke(m.primary.opacity(0.18), lineWidth: 2)
                    )
            }
            .buttonStyle(PressStyle())
            VStack(spacing: 3) {
                HStack(spacing: 6) {
                    Text(store.me.display)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(m.onSurface)
                    if !Prefs.userTitle.isEmpty {
                        Text(Prefs.userTitle)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(m.onPrimaryContainer)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(m.primaryContainer).clipShape(Capsule())
                    }
                }
                Text("@\(store.me.username.isEmpty ? Prefs.username : store.me.username) · UID \(Prefs.uid)")
                    .font(.system(size: 11.5))
                    .foregroundColor(m.onSurfaceVariant)
                if !store.me.signature.isEmpty {
                    Text(store.me.signature)
                        .font(.system(size: 12.5))
                        .foregroundColor(m.onSurface)
                        .multilineTextAlignment(.center)
                        .padding(.top, 2)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .m3Card(m, radius: M3Shape.xlarge)
    }

    private var walletCard: some View {
        VStack(spacing: 12) {
            HStack(spacing: 0) {
                VStack(spacing: 3) {
                    Text("\(Prefs.coins)")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(m.onSurface)
                    Text("旧币").font(.system(size: 10.5)).foregroundColor(m.onSurfaceVariant)
                }
                .frame(maxWidth: .infinity)
                Rectangle().fill(m.outlineVariant).frame(width: 1, height: 30)
                VStack(spacing: 3) {
                    Text("\(Prefs.reputation)")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(m.onSurface)
                    Text("信誉分").font(.system(size: 10.5)).foregroundColor(m.onSurfaceVariant)
                }
                .frame(maxWidth: .infinity)
                Rectangle().fill(m.outlineVariant).frame(width: 1, height: 30)
                VStack(spacing: 3) {
                    Text("\(store.dialogs.count)")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(m.onSurface)
                    Text("会话").font(.system(size: 10.5)).foregroundColor(m.onSurfaceVariant)
                }
                .frame(maxWidth: .infinity)
            }
            HStack(spacing: 10) {
                M3Button(title: checkingIn ? "签到中…" : "每日签到", icon: "calendar.badge.plus",
                         kind: .tonal, fullWidth: true, enabled: !checkingIn) {
                    checkin()
                }
                M3Button(title: "刮刮乐", icon: "ticket", kind: .tonal, fullWidth: true) {
                    route = .scratch
                }
            }
        }
        .padding(14)
        .m3Card(m)
    }

    private var divider: some View {
        Rectangle().fill(m.outlineVariant.opacity(0.6)).frame(height: 1).padding(.leading, 66)
    }

    private func checkin() {
        checkingIn = true
        Task {
            do {
                let r = try await Api.checkin()
                await MainActor.run { checkingIn = false; store.show(r.text) }
            } catch {
                await MainActor.run { checkingIn = false; store.show(error.localizedDescription) }
            }
        }
    }
}

enum MeRoute: String, Identifiable {
    case edit, security, appearance, moments, titles, scratch, settings
    case invites, pioneers, reports
    var id: String { rawValue }
}

// MARK: - 编辑资料

struct EditProfileView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var nickname = ""
    @State private var bio = ""
    /// 服务端存的是 ocmedia:// 引用；上传完直接把引用交回去
    @State private var avatar = ""
    @State private var picked: UIImage?
    @State private var showPicker = false
    @State private var uploading = false
    @State private var busy = false
    @State private var loaded = false
    @State private var error = ""

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    Button { showPicker = true } label: {
                        ZStack(alignment: .bottomTrailing) {
                            if let picked {
                                Image(uiImage: picked)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(width: 90, height: 90)
                                    .clipShape(Circle())
                            } else {
                                Avatar(title: nickname.isEmpty ? store.me.initials : String(nickname.prefix(1)),
                                       tint: store.me.tint, size: 90, url: avatar)
                            }
                            ZStack {
                                Circle().fill(m.primary).frame(width: 30, height: 30)
                                Image(systemName: uploading ? "arrow.triangle.2.circlepath" : "camera.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(m.onPrimary)
                            }
                            .overlay(Circle().stroke(m.surface, lineWidth: 2))
                        }
                    }
                    .buttonStyle(PressStyle())
                    .padding(.top, 8)

                    Text(uploading ? "头像上传中…" : "点头像从相册换一张")
                        .font(.system(size: 11.5))
                        .foregroundColor(m.onSurfaceVariant)

                    M3Field(label: "昵称", text: $nickname, placeholder: "别人看到的名字", icon: "face.smiling")
                    M3Field(label: "个性签名", text: $bio, placeholder: "一句话介绍自己", icon: "text.quote")

                    if !error.isEmpty {
                        Text(error)
                            .font(.system(size: 12))
                            .foregroundColor(m.error)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    M3Button(title: busy ? "保存中…" : "保存", icon: "checkmark", fullWidth: true,
                             enabled: !busy && !uploading) {
                        save()
                    }
                }
                .padding(18)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("编辑资料", displayMode: .inline)
            .navigationBarItems(leading: Button("取消") { presentation.wrappedValue.dismiss() })
            .sheet(isPresented: $showPicker) {
                ImagePicker { image in
                    if let image { uploadAvatar(image) }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .onAppear {
            guard !loaded else { return }
            loaded = true
            nickname = store.me.nickname
            bio = store.me.signature
            avatar = store.me.avatar
        }
    }

    /// 相册选图 → 压到 512 → 上传 → 拿 media_id 拼 ocmedia 引用
    private func uploadAvatar(_ image: UIImage) {
        picked = image
        uploading = true
        error = ""
        Task {
            do {
                let scaled = image.ocScaled(max: 512)
                guard let data = scaled.jpegData(compressionQuality: 0.86) else {
                    throw RpcError.malformed("图片压缩失败")
                }
                let id = try await Api.upload(data, mime: "image/jpeg", filename: "avatar.jpg")
                guard id > 0 else { throw RpcError.malformed("上传后没拿到 media_id") }
                await MainActor.run {
                    avatar = MediaRef.build(scope: 0, mediaID: id)
                    uploading = false
                }
            } catch {
                await MainActor.run {
                    uploading = false
                    picked = nil
                    self.error = error.localizedDescription
                }
            }
        }
    }

    private func save() {
        busy = true
        error = ""
        Task {
            do {
                _ = try await Api.updateProfile(nickname: nickname, bio: bio,
                                                avatarURL: avatar.isEmpty ? nil : avatar)
                await MainActor.run {
                    var me = store.me
                    if !nickname.isEmpty { me.nickname = nickname }
                    me.signature = bio
                    if !avatar.isEmpty { me.avatar = avatar }
                    store.me = me
                    busy = false
                    store.show("已保存")
                    presentation.wrappedValue.dismiss()
                }
            } catch {
                await MainActor.run {
                    busy = false
                    self.error = error.localizedDescription
                }
            }
        }
    }
}

// MARK: - 账号安全

struct SecurityView: View {
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var mode = 0        // 0 改密码 / 1 绑邮箱
    @State private var oldPassword = ""
    @State private var useEmail = false
    @State private var emailCode = ""
    @State private var email = Prefs.email
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var busy = false
    @State private var message = ""
    @State private var error = ""
    @State private var cooldown = 0
    @State private var showDelete = false

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 14) {
                    HStack(spacing: 4) {
                        chip("修改密码", active: mode == 0) { mode = 0 }
                        chip("绑定邮箱", active: mode == 1) { mode = 1 }
                    }
                    .padding(4)
                    .background(m.surfaceHigh)
                    .clipShape(Capsule())

                    if mode == 0 {
                        VStack(spacing: 14) {
                            HStack {
                                Text("用旧密码验证").font(.system(size: 13)).foregroundColor(m.onSurface)
                                Spacer()
                                Toggle("", isOn: $useEmail).labelsHidden()
                                    .toggleStyle(SwitchToggleStyle(tint: m.primary))
                            }
                            if useEmail {
                                codeRow
                            } else {
                                M3Field(label: "旧密码", text: $oldPassword, secure: true, icon: "lock")
                            }
                            M3Field(label: "新密码", text: $newPassword, secure: true, icon: "lock.rotation")
                            M3Field(label: "确认新密码", text: $confirmPassword, secure: true, icon: "lock.rotation")
                        }
                        .padding(16)
                        .m3Card(m)
                    } else {
                        VStack(spacing: 14) {
                            M3Field(label: "邮箱", text: $email, placeholder: "QQ / 163 / 126 / Outlook / Gmail",
                                    keyboard: .emailAddress, icon: "envelope")
                            codeRow
                        }
                        .padding(16)
                        .m3Card(m)
                    }

                    if !message.isEmpty {
                        Text(message).font(.system(size: 12)).foregroundColor(m.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if !error.isEmpty {
                        Text(error).font(.system(size: 12)).foregroundColor(m.error)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    M3Button(title: busy ? "提交中…" : (mode == 0 ? "修改密码" : "绑定邮箱"),
                             icon: mode == 0 ? "key" : "envelope.badge", fullWidth: true, enabled: !busy) {
                        submit()
                    }

                    Button { showDelete = true } label: {
                        Text("注销账号")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundColor(m.error)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .m3Card(m)
                    }
                    .buttonStyle(PressStyle())
                    .padding(.top, 6)
                }
                .padding(18)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("账号安全", displayMode: .inline)
            .navigationBarItems(leading: Button("关闭") { presentation.wrappedValue.dismiss() })
            .sheet(isPresented: $showDelete) { DeleteAccountSheet() }
        }
        .onReceive(ticker) { _ in if cooldown > 0 { cooldown -= 1 } }
    }

    private var codeRow: some View {
        HStack(spacing: 10) {
            M3Field(label: "邮箱验证码", text: $emailCode, placeholder: "6 位数字",
                    keyboard: .numberPad, icon: "number")
            Button {
                sendCode()
            } label: {
                Text(cooldown > 0 ? "\(cooldown)s" : "发送")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(m.onPrimary)
                    .frame(width: 62, height: 40)
                    .background(cooldown > 0 ? m.surfaceHighest : m.primary)
                    .clipShape(Capsule())
            }
            .disabled(cooldown > 0)
            .padding(.top, 18)
        }
    }

    private func chip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundColor(active ? m.onSecondaryContainer : m.onSurfaceVariant)
                .frame(maxWidth: .infinity).frame(height: 34)
                .background(active ? m.secondaryContainer : Color.clear)
                .clipShape(Capsule())
        }
        .buttonStyle(PressStyle())
    }

    private func sendCode() {
        let mail = mode == 1 ? email : Prefs.email
        guard mail.contains("@") else { error = "先绑定一个邮箱"; return }
        error = ""
        Task {
            do {
                try await Api.sendEmailCode(email: mail, purpose: mode == 0 ? "reset_password" : "bind")
                await MainActor.run { cooldown = 60; store2("验证码已发出") }
            } catch {
                await MainActor.run { self.error = error.localizedDescription }
            }
        }
    }

    private func store2(_ text: String) {
        message = text
    }

    private func submit() {
        error = ""
        message = ""
        busy = true
        Task {
            do {
                if mode == 0 {
                    guard newPassword.count >= 6, newPassword == confirmPassword else {
                        throw RpcError.malformed("两次输入的新密码不一致或少于 6 位")
                    }
                    try await Api.changePassword(mode: useEmail ? "email_code" : "old_password",
                                                 oldPassword: oldPassword,
                                                 emailCode: emailCode,
                                                 newPassword: newPassword)
                    await MainActor.run { message = "密码已修改" }
                } else {
                    let bound = try await Api.bindEmail(email: email, code: emailCode)
                    await MainActor.run { message = "已绑定 \(bound.isEmpty ? email : bound)" }
                }
                await MainActor.run { busy = false }
            } catch {
                await MainActor.run { busy = false; self.error = error.localizedDescription }
            }
        }
    }
}

// MARK: - 外观

struct AppearanceView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m
    @ObservedObject private var theme = ThemeStore.shared
    @ObservedObject private var home = HomeBackground.shared
    @Environment(\.colorScheme) private var scheme

    @State private var showBgPicker = false
    @State private var confirmRemoveBg = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 4)

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("主题色")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(m.onSurfaceVariant)

                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(M3.seeds, id: \.1) { seed in
                            let palette = M3.palette(seed: seed.1, dark: theme.isDark(scheme))
                            Button {
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                    theme.seed = seed.1
                                }
                            } label: {
                                VStack(spacing: 6) {
                                    ZStack {
                                        Circle().fill(palette.primary).frame(width: 46, height: 46)
                                        if theme.seed.lowercased() == seed.1.lowercased() {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 16, weight: .bold))
                                                .foregroundColor(palette.onPrimary)
                                        }
                                    }
                                    Text(seed.0)
                                        .font(.system(size: 10.5))
                                        .foregroundColor(m.onSurfaceVariant)
                                }
                            }
                            .buttonStyle(PressStyle())
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("自定义色相")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(m.onSurfaceVariant)
                        Slider(value: Binding(get: { theme.hue },
                                              set: { theme.setHue($0) }), in: 0...1)
                            .accentColor(m.primary)
                        HStack(spacing: 0) {
                            ForEach(0..<24) { i in
                                Rectangle()
                                    .fill(Color(hue: Double(i) / 24, saturation: 0.72, brightness: 0.92))
                                    .frame(height: 12)
                            }
                        }
                        .clipShape(Capsule())
                    }
                    .padding(14)
                    .m3Card(m)

                    Text("明暗模式")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(m.onSurfaceVariant)

                    HStack(spacing: 4) {
                        modeButton("跟随系统", 0)
                        modeButton("浅色", 1)
                        modeButton("深色", 2)
                    }
                    .padding(4)
                    .background(m.surfaceHigh)
                    .clipShape(Capsule())

                    homeCard

                    VStack(alignment: .leading, spacing: 8) {
                        Text("预览").font(.system(size: 13, weight: .semibold)).foregroundColor(m.onSurfaceVariant)
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 14).fill(m.primary).frame(height: 54)
                                .overlay(Text("主色").font(.system(size: 12, weight: .semibold)).foregroundColor(m.onPrimary))
                            RoundedRectangle(cornerRadius: 14).fill(m.secondaryContainer).frame(height: 54)
                                .overlay(Text("容器").font(.system(size: 12, weight: .semibold)).foregroundColor(m.onSecondaryContainer))
                            RoundedRectangle(cornerRadius: 14).fill(m.tertiaryContainer).frame(height: 54)
                                .overlay(Text("辅助").font(.system(size: 12, weight: .semibold)).foregroundColor(m.onTertiaryContainer))
                        }
                    }
                    .padding(14)
                    .m3Card(m)
                }
                .padding(18)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("外观", displayMode: .inline)
            .navigationBarItems(trailing: Button("完成") { presentation.wrappedValue.dismiss() })
            .sheet(isPresented: $showBgPicker) {
                ImagePicker { image in
                    guard let image else { return }
                    if home.save(image) {
                        store.show("主页背景已保存到本机")
                    } else {
                        store.show("保存失败，换一张试试")
                    }
                }
            }
            .alert(isPresented: $confirmRemoveBg) {
                Alert(title: Text("移除主页背景？"),
                      message: Text("只会删掉本机这份副本，相册里的原图不动。"),
                      primaryButton: .destructive(Text("移除")) {
                          home.clear()
                          store.show("已恢复默认背景")
                      },
                      secondaryButton: .cancel(Text("取消")))
            }
        }
    }

    // MARK: 主页背景

    private var homeCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Text("主页背景")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(m.onSurfaceVariant)
                Spacer(minLength: 0)
                if home.enabled {
                    Label("已存本机", systemImage: "internaldrive")
                        .font(.system(size: 10.5))
                        .foregroundColor(m.onSurfaceVariant)
                }
            }

            HStack(alignment: .top, spacing: 12) {
                Group {
                    if let img = home.image {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                    } else {
                        ZStack {
                            m.surfaceHigh
                            VStack(spacing: 5) {
                                Image(systemName: "photo.on.rectangle.angled")
                                    .font(.system(size: 20, weight: .light))
                                Text("未设置")
                                    .font(.system(size: 10.5))
                            }
                            .foregroundColor(m.onSurfaceVariant)
                        }
                    }
                }
                .frame(width: 128, height: 82)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(m.outlineVariant.opacity(0.7), lineWidth: 1)
                )

                VStack(alignment: .leading, spacing: 9) {
                    M3Button(title: home.enabled ? "更换图片" : "选择图片",
                             icon: "photo", kind: .tonal) { showBgPicker = true }
                    if home.enabled {
                        Button {
                            confirmRemoveBg = true
                        } label: {
                            Label("移除背景", systemImage: "trash")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(m.error)
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                Spacer(minLength: 0)
            }

            if home.enabled {
                VStack(spacing: 6) {
                    sliderLine("模糊", text: "\(Int(home.blur.rounded()))",
                               value: Binding(get: { home.blur }, set: { home.blur = $0 }),
                               range: 0...24)
                    sliderLine("压暗", text: "\(Int((home.scrim * 100).rounded()))%",
                               value: Binding(get: { home.scrim }, set: { home.scrim = $0 }),
                               range: 0...0.6)
                }
            }

            Text("图片会裁切压缩后存进 App 自己的目录，不保存外部链接；删除相册原图也不影响显示。")
                .font(.system(size: 10.5))
                .foregroundColor(m.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .m3Card(m)
    }

    private func sliderLine(_ title: String, text: String,
                            value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(spacing: 1) {
            HStack {
                Text(title)
                    .font(.system(size: 12.5))
                    .foregroundColor(m.onSurface)
                Spacer()
                Text(text)
                    .font(.system(size: 11.5))
                    .foregroundColor(m.onSurfaceVariant)
            }
            Slider(value: value, in: range)
                .accentColor(m.primary)
        }
    }

    private func modeButton(_ title: String, _ value: Int) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.2)) { theme.mode = value }
        } label: {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundColor(theme.mode == value ? m.onSecondaryContainer : m.onSurfaceVariant)
                .frame(maxWidth: .infinity).frame(height: 34)
                .background(theme.mode == value ? m.secondaryContainer : Color.clear)
                .clipShape(Capsule())
        }
        .buttonStyle(PressStyle())
    }
}

// MARK: - 称号

struct TitlesView: View {
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var items: [TitleItem] = []
    @State private var loading = true
    @State private var error = ""
    @State private var busyID = 0
    @State private var showCreate = false

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 10) {
                    if loading {
                        ProgressView().padding(.top, 40)
                    } else {
                        if !error.isEmpty {
                            Text(error).font(.system(size: 12)).foregroundColor(m.error)
                        }
                        ForEach(items) { item in
                            HStack(spacing: 12) {
                                Text(item.text.isEmpty ? "称号 \(item.id)" : item.text)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(Color(hex: item.color.isEmpty ? "#2F6BFF" : item.color))
                                    .padding(.horizontal, 10).padding(.vertical, 5)
                                    .background(Color(hex: item.color.isEmpty ? "#2F6BFF" : item.color).opacity(0.14))
                                    .clipShape(Capsule())
                                VStack(alignment: .leading, spacing: 1) {
                                    if item.price > 0 {
                                        Text("\(item.price) 旧币").font(.system(size: 11)).foregroundColor(m.onSurfaceVariant)
                                    } else {
                                        Text(item.unlocked ? "已拥有" : "免费").font(.system(size: 11)).foregroundColor(m.onSurfaceVariant)
                                    }
                                }
                                Spacer()
                                if item.equipped {
                                    Text("佩戴中")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundColor(m.onPrimaryContainer)
                                        .padding(.horizontal, 10).frame(height: 30)
                                        .background(m.primaryContainer).clipShape(Capsule())
                                } else if item.unlocked {
                                    Button { equip(item) } label: {
                                        Text("佩戴")
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundColor(m.onPrimary)
                                            .padding(.horizontal, 12).frame(height: 30)
                                            .background(m.primary).clipShape(Capsule())
                                    }
                                    .disabled(busyID == item.id)
                                } else {
                                    Button { unlock(item) } label: {
                                        Text(busyID == item.id ? "…" : "解锁")
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundColor(m.primary)
                                            .padding(.horizontal, 12).frame(height: 30)
                                            .overlay(Capsule().stroke(m.primary, lineWidth: 1))
                                    }
                                    .disabled(busyID == item.id)
                                }
                            }
                            .padding(12)
                            .m3Card(m)
                        }
                        if items.isEmpty && error.isEmpty {
                            EmptyHint(icon: "crown", text: "还没有可解锁的称号")
                        }
                    }

                    M3Button(title: "自定义称号", icon: "wand.and.stars", kind: .tonal, fullWidth: true) {
                        showCreate = true
                    }
                    .padding(.top, 4)
                }
                .padding(16)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("称号", displayMode: .inline)
            .navigationBarItems(trailing: Button("关闭") { presentation.wrappedValue.dismiss() })
            .sheet(isPresented: $showCreate) {
                CreateTitleSheet { load() }
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        loading = true
        Task {
            do {
                let list = try await Api.titles()
                await MainActor.run { items = list; loading = false }
            } catch {
                await MainActor.run { loading = false; self.error = error.localizedDescription }
            }
        }
    }

    private func unlock(_ item: TitleItem) {
        busyID = item.id
        Task {
            do {
                _ = try await Api.unlockTitle(id: item.id)
                await load()
                await MainActor.run { busyID = 0 }
            } catch {
                await MainActor.run { busyID = 0; self.error = error.localizedDescription }
            }
        }
    }

    private func equip(_ item: TitleItem) {
        busyID = item.id
        Task {
            do {
                _ = try await Api.equipTitle(id: item.id)
                await load()
                await MainActor.run { busyID = 0 }
            } catch {
                await MainActor.run { busyID = 0; self.error = error.localizedDescription }
            }
        }
    }
}

struct CreateTitleSheet: View {
    var onDone: (() -> Void)?
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var text = ""
    @State private var color = "#2F6BFF"
    @State private var busy = false
    @State private var error = ""

    private let colors = ["#2F6BFF", "#7B4FE0", "#D6336C", "#E8710A", "#2E8B57", "#0E9AA7", "#5B6470"]

    var body: some View {
        NavigationView {
            VStack(spacing: 16) {
                Text(text.isEmpty ? "预览称号" : text)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Color(hex: color))
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(Color(hex: color).opacity(0.14))
                    .clipShape(Capsule())

                M3Field(label: "称号文字", text: $text, placeholder: "最多几个字", icon: "textformat")

                HStack(spacing: 10) {
                    ForEach(colors, id: \.self) { hex in
                        Button {
                            color = hex
                        } label: {
                            ZStack {
                                Circle().fill(Color(hex: hex)).frame(width: 32, height: 32)
                                if color == hex {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(.white)
                                }
                            }
                        }
                    }
                }

                if !error.isEmpty {
                    Text(error).font(.system(size: 12)).foregroundColor(m.error)
                }

                M3Button(title: busy ? "创建中…" : "创建", icon: "wand.and.stars", fullWidth: true,
                         enabled: !busy && !text.trimmingCharacters(in: .whitespaces).isEmpty) {
                    create()
                }
                Spacer()
            }
            .padding(18)
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("自定义称号", displayMode: .inline)
            .navigationBarItems(leading: Button("取消") { presentation.wrappedValue.dismiss() })
        }
    }

    private func create() {
        busy = true
        Task {
            do {
                _ = try await Api.createCustomTitle(text: text, color: color)
                await MainActor.run {
                    busy = false
                    onDone?()
                    presentation.wrappedValue.dismiss()
                }
            } catch {
                await MainActor.run { busy = false; self.error = error.localizedDescription }
            }
        }
    }
}
