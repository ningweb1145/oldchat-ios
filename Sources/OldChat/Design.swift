import SwiftUI
import UIKit

// MARK: - 动态配色（Material 3 Expressive）

/// 由一颗「种子色」推出整套 M3 色板：主色、容器色、表面层级、描边。
/// 默认蓝色 #2F6BFF；换种子色时全 App 立即重绘。
struct M3Palette {
    let dark: Bool

    let primary: Color
    let onPrimary: Color
    let primaryContainer: Color
    let onPrimaryContainer: Color

    let secondary: Color
    let onSecondary: Color
    let secondaryContainer: Color
    let onSecondaryContainer: Color

    let tertiary: Color
    let onTertiary: Color
    let tertiaryContainer: Color
    let onTertiaryContainer: Color

    let error: Color
    let onError: Color
    let errorContainer: Color
    let onErrorContainer: Color

    let surface: Color
    let surfaceDim: Color
    let surfaceBright: Color
    let surfaceLow: Color
    let surfaceContainer: Color
    let surfaceHigh: Color
    let surfaceHighest: Color

    let onSurface: Color
    let onSurfaceVariant: Color
    let outline: Color
    let outlineVariant: Color

    let inverseSurface: Color
    let inverseOnSurface: Color
    let success: Color
}

private struct HSB {
    var h: CGFloat = 0.61
    var s: CGFloat = 0.82
    var b: CGFloat = 1.0

    init(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if text.hasPrefix("#") { text.removeFirst() }
        if text.count == 3 {
            var expanded = ""
            for ch in text { expanded.append(ch); expanded.append(ch) }
            text = expanded
        }
        guard text.count == 6, let value = UInt64(text, radix: 16) else { return }
        let r = CGFloat((value >> 16) & 0xFF) / 255
        let g = CGFloat((value >> 8) & 0xFF) / 255
        let bl = CGFloat(value & 0xFF) / 255
        var hh: CGFloat = 0, ss: CGFloat = 0, bb: CGFloat = 0
        UIColor(red: r, green: g, blue: bl, alpha: 1).getHue(&hh, saturation: &ss, brightness: &bb, alpha: nil)
        h = hh
        s = ss
        b = bb
    }
}

enum M3 {

    static let defaultSeed = "#2F6BFF"

    /// 预设主题色：名字 + 种子
    static let seeds: [(String, String)] = [
        ("蓝", "#2F6BFF"),
        ("靛", "#4F5BE8"),
        ("青", "#0E9AA7"),
        ("绿", "#2E8B57"),
        ("薄荷", "#20A47A"),
        ("黄", "#B98A00"),
        ("橙", "#E8710A"),
        ("红", "#C43B2E"),
        ("粉", "#D6336C"),
        ("紫", "#7B4FE0"),
        ("石", "#5B6470"),
    ]

    private static func tone(_ base: HSB, _ dh: CGFloat, _ s: CGFloat, _ b: CGFloat) -> Color {
        var h = base.h + dh
        h = h - floor(h)
        return Color(hue: Double(h),
                     saturation: Double(min(max(s, 0), 1)),
                     brightness: Double(min(max(b, 0), 1)))
    }

    static func palette(seed hex: String, dark: Bool) -> M3Palette {
        let base = HSB(hex: hex)
        // 主色饱和度不能太低，否则灰种子做不出「有颜色」的界面
        let seedSat = max(base.s, 0.55)

        if dark {
            return M3Palette(
                dark: true,
                primary: tone(base, 0, min(seedSat, 0.82), 0.88),
                onPrimary: tone(base, 0, 0.55, 0.13),
                primaryContainer: tone(base, 0, min(seedSat, 0.72), 0.34),
                onPrimaryContainer: tone(base, 0, 0.42, 0.94),
                secondary: tone(base, 0.035, 0.34, 0.82),
                onSecondary: tone(base, 0.035, 0.40, 0.14),
                secondaryContainer: tone(base, 0.035, 0.32, 0.30),
                onSecondaryContainer: tone(base, 0.035, 0.22, 0.92),
                tertiary: tone(base, -0.40, 0.40, 0.84),
                onTertiary: tone(base, -0.40, 0.45, 0.14),
                tertiaryContainer: tone(base, -0.40, 0.34, 0.30),
                onTertiaryContainer: tone(base, -0.40, 0.24, 0.93),
                error: Color(red: 1.0, green: 0.70, blue: 0.66),
                onError: Color(red: 0.42, green: 0.06, blue: 0.05),
                errorContainer: Color(red: 0.55, green: 0.16, blue: 0.14),
                onErrorContainer: Color(red: 1.0, green: 0.85, blue: 0.82),
                surface: tone(base, 0, 0.10, 0.075),
                surfaceDim: tone(base, 0, 0.10, 0.065),
                surfaceBright: tone(base, 0, 0.08, 0.22),
                surfaceLow: tone(base, 0, 0.09, 0.105),
                surfaceContainer: tone(base, 0, 0.08, 0.128),
                surfaceHigh: tone(base, 0, 0.08, 0.158),
                surfaceHighest: tone(base, 0, 0.08, 0.195),
                onSurface: tone(base, 0, 0.04, 0.94),
                onSurfaceVariant: tone(base, 0, 0.05, 0.74),
                outline: tone(base, 0, 0.05, 0.52),
                outlineVariant: tone(base, 0, 0.06, 0.29),
                inverseSurface: tone(base, 0, 0.04, 0.91),
                inverseOnSurface: tone(base, 0, 0.08, 0.14),
                success: Color(red: 0.45, green: 0.85, blue: 0.55)
            )
        }

        return M3Palette(
            dark: false,
            primary: tone(base, 0, min(seedSat, 0.92), 0.76),
            onPrimary: .white,
            primaryContainer: tone(base, 0, min(seedSat * 0.55, 0.48), 0.92),
            onPrimaryContainer: tone(base, 0, min(seedSat, 0.85), 0.20),
            secondary: tone(base, 0.035, 0.34, 0.42),
            onSecondary: .white,
            secondaryContainer: tone(base, 0.035, 0.30, 0.90),
            onSecondaryContainer: tone(base, 0.035, 0.45, 0.20),
            tertiary: tone(base, -0.40, 0.42, 0.50),
            onTertiary: .white,
            tertiaryContainer: tone(base, -0.40, 0.38, 0.90),
            onTertiaryContainer: tone(base, -0.40, 0.45, 0.20),
            error: Color(red: 0.72, green: 0.15, blue: 0.12),
            onError: .white,
            errorContainer: Color(red: 0.98, green: 0.87, blue: 0.86),
            onErrorContainer: Color(red: 0.40, green: 0.05, blue: 0.04),
            surface: tone(base, 0, 0.045, 0.985),
            surfaceDim: tone(base, 0, 0.05, 0.93),
            surfaceBright: tone(base, 0, 0.03, 1.0),
            surfaceLow: tone(base, 0, 0.05, 0.965),
            surfaceContainer: tone(base, 0, 0.055, 0.945),
            surfaceHigh: tone(base, 0, 0.06, 0.915),
            surfaceHighest: tone(base, 0, 0.065, 0.885),
            onSurface: tone(base, 0, 0.10, 0.12),
            onSurfaceVariant: tone(base, 0, 0.10, 0.38),
            outline: tone(base, 0, 0.08, 0.54),
            outlineVariant: tone(base, 0, 0.09, 0.82),
            inverseSurface: tone(base, 0, 0.10, 0.17),
            inverseOnSurface: tone(base, 0, 0.05, 0.95),
            success: Color(red: 0.15, green: 0.55, blue: 0.32)
        )
    }
}

/// 主题设置：种子色 + 明暗模式，存在 UserDefaults
final class ThemeStore: ObservableObject {
    static let shared = ThemeStore()

    @Published var seed: String {
        didSet { Prefs.themeSeed = seed }
    }

    /// 0 跟随系统 / 1 浅色 / 2 深色
    @Published var mode: Int {
        didSet { Prefs.themeMode = mode }
    }

    private init() {
        let saved = Prefs.themeSeed
        seed = saved.isEmpty ? M3.defaultSeed : saved
        mode = Prefs.themeMode
    }

    func isDark(_ system: ColorScheme) -> Bool {
        switch mode {
        case 1: return false
        case 2: return true
        default: return system == .dark
        }
    }

    func palette(_ system: ColorScheme) -> M3Palette {
        M3.palette(seed: seed, dark: isDark(system))
    }

    var preferredScheme: ColorScheme? {
        switch mode {
        case 1: return .light
        case 2: return .dark
        default: return nil
        }
    }

    /// 当前色相，用于自定义取色
    var hue: Double {
        let hsb = HSB(hex: seed)
        return Double(hsb.h)
    }

    func setHue(_ value: Double) {
        seed = M3.hex(hue: value, saturation: 0.78, brightness: 0.92)
    }
}

extension M3 {
    static func hex(hue: Double, saturation: Double, brightness: Double) -> String {
        let color = UIColor(hue: CGFloat(hue), saturation: CGFloat(saturation),
                            brightness: CGFloat(brightness), alpha: 1)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: nil)
        return String(format: "#%02X%02X%02X",
                      Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }
}

// MARK: - 环境注入

private struct M3Key: EnvironmentKey {
    static let defaultValue = M3.palette(seed: M3.defaultSeed, dark: false)
}

extension EnvironmentValues {
    var m3: M3Palette {
        get { self[M3Key.self] }
        set { self[M3Key.self] = newValue }
    }
}

extension Color {
    init(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if text.hasPrefix("#") { text.removeFirst() }
        if text.count == 3 {
            var expanded = ""
            for ch in text { expanded.append(ch); expanded.append(ch) }
            text = expanded
        }
        guard text.count == 6, let value = UInt64(text, radix: 16) else {
            self = .gray
            return
        }
        self = Color(red: Double((value >> 16) & 0xFF) / 255,
                     green: Double((value >> 8) & 0xFF) / 255,
                     blue: Double(value & 0xFF) / 255)
    }
}

// MARK: - 基础组件

/// M3 的形状阶梯：Expressive 偏爱大圆角
enum M3Shape {
    static let small: CGFloat = 10
    static let medium: CGFloat = 16
    static let large: CGFloat = 22
    static let xlarge: CGFloat = 28
}

extension View {
    /// 填充卡片：surfaceContainerLow
    func m3Card(_ m: M3Palette, radius: CGFloat = M3Shape.large) -> some View {
        self.background(m.surfaceLow)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    /// 带描边的卡片
    func m3Outlined(_ m: M3Palette, radius: CGFloat = M3Shape.large) -> some View {
        self.background(m.surface)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .stroke(m.outlineVariant, lineWidth: 1))
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.8), value: configuration.isPressed)
    }
}

struct M3Button: View {
    enum Kind { case filled, tonal, outlined, text, danger }

    let title: String
    var icon: String? = nil
    var kind: Kind = .filled
    var fullWidth: Bool = false
    var enabled: Bool = true
    var action: () -> Void

    @Environment(\.m3) private var m

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                }
                Text(title).font(.system(size: 15.5, weight: .semibold))
            }
            .foregroundColor(foreground)
            .padding(.horizontal, 22)
            .frame(height: 48)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .background(background)
            .clipShape(Capsule())
            .overlay(
                Capsule().stroke(kind == .outlined ? m.outline : Color.clear, lineWidth: 1)
            )
            .opacity(enabled ? 1 : 0.42)
        }
        .disabled(!enabled)
        .buttonStyle(PressStyle())
    }

    private var foreground: Color {
        switch kind {
        case .filled: return m.onPrimary
        case .tonal: return m.onSecondaryContainer
        case .outlined, .text: return m.primary
        case .danger: return m.onError
        }
    }

    private var background: Color {
        switch kind {
        case .filled: return m.primary
        case .tonal: return m.secondaryContainer
        case .outlined, .text: return .clear
        case .danger: return m.error
        }
    }
}

struct M3IconButton: View {
    let icon: String
    var active: Bool = false
    var tint: Color? = nil
    var size: CGFloat = 44
    var action: () -> Void

    @Environment(\.m3) private var m

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size * 0.4, weight: .medium))
                .foregroundColor(tint ?? (active ? m.onPrimaryContainer : m.onSurfaceVariant))
                .frame(width: size, height: size)
                .background(active ? m.primaryContainer : Color.clear)
                .clipShape(Circle())
        }
        .buttonStyle(PressStyle())
    }
}

struct M3Chip: View {
    let title: String
    var icon: String? = nil
    var selected: Bool = false
    var action: (() -> Void)? = nil

    @Environment(\.m3) private var m

    var body: some View {
        Group {
            if let action {
                Button(action: action) { content }.buttonStyle(PressStyle())
            } else {
                content
            }
        }
    }

    private var content: some View {
        HStack(spacing: 6) {
            if let icon { Image(systemName: icon).font(.system(size: 12, weight: .semibold)) }
            Text(title).font(.system(size: 13, weight: .medium))
        }
        .foregroundColor(selected ? m.onSecondaryContainer : m.onSurfaceVariant)
        .padding(.horizontal, 13)
        .frame(height: 34)
        .background(selected ? m.secondaryContainer : Color.clear)
        .clipShape(Capsule())
        .overlay(Capsule().stroke(selected ? Color.clear : m.outlineVariant, lineWidth: 1))
    }
}

struct M3Field: View {
    let label: String
    @Binding var text: String
    var placeholder: String = ""
    var secure: Bool = false
    var keyboard: UIKeyboardType = .default
    var icon: String? = nil
    var trailing: AnyView? = nil
    var onCommit: (() -> Void)? = nil

    @Environment(\.m3) private var m

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !label.isEmpty {
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(m.onSurfaceVariant)
            }
            HStack(spacing: 10) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 15))
                        .foregroundColor(m.onSurfaceVariant)
                        .frame(width: 20)
                }
                Group {
                    if secure {
                        SecureField(placeholder, text: $text)
                    } else {
                        TextField(placeholder, text: $text, onCommit: { onCommit?() })
                    }
                }
                .font(.system(size: 15.5))
                .foregroundColor(m.onSurface)
                .keyboardType(keyboard)
                .autocapitalization(.none)
                .disableAutocorrection(true)
                if let trailing { trailing }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(m.surfaceHighest)
            .clipShape(RoundedRectangle(cornerRadius: M3Shape.medium, style: .continuous))
        }
    }
}

/// 头像：M3 用圆形；在线点右下角。
/// 头像地址是 ocmedia:// 引用时，先在本地换成签名地址再加载；
/// 加载失败自动退回首字母，不会留一块空白。
struct Avatar: View {
    let title: String
    let tint: Color
    var size: CGFloat = 46
    var url: String = ""
    var online: Bool = false

    @State private var image: UIImage?

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ZStack {
                Circle().fill(LinearGradient(colors: [tint.opacity(0.95), tint.opacity(0.62)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: size, height: size)
                        .clipShape(Circle())
                } else {
                    Text(title.isEmpty ? "?" : String(title.prefix(1)))
                        .font(.system(size: size * 0.4, weight: .semibold))
                        .foregroundColor(.white)
                }
            }
            .frame(width: size, height: size)

            if online {
                Circle().fill(Color(red: 0.20, green: 0.72, blue: 0.40))
                    .frame(width: size * 0.24, height: size * 0.24)
                    .overlay(Circle().stroke(Color.white, lineWidth: 1.6))
                    .offset(x: 1, y: 1)
            }
        }
        .onAppear(perform: load)
        .onChange(of: url) { _ in load() }
    }

    private func load() {
        guard !url.isEmpty else { image = nil; return }
        if let hit = ImageCache.shared.cached(url) { image = hit; return }
        let target = url
        Task {
            let img = await ImageCache.shared.load(target)
            await MainActor.run {
                if self.url == target { self.image = img }
            }
        }
    }
}

struct Badge: View {
    let count: Int
    @Environment(\.m3) private var m

    var body: some View {
        if count > 0 {
            Text(count > 99 ? "99+" : "\(count)")
                .font(.system(size: 10.5, weight: .bold))
                .foregroundColor(m.onError)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(m.error)
                .clipShape(Capsule())
        }
    }
}

struct ToastView: View {
    let text: String
    @Environment(\.m3) private var m

    var body: some View {
        Text(text)
            .font(.system(size: 13.5, weight: .medium))
            .foregroundColor(m.inverseOnSurface)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(m.inverseSurface)
            .clipShape(RoundedRectangle(cornerRadius: M3Shape.medium, style: .continuous))
            .shadow(color: Color.black.opacity(0.18), radius: 16, y: 8)
            .padding(.horizontal, 24)
    }
}

struct EmptyHint: View {
    let icon: String
    let text: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    @Environment(\.m3) private var m

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(m.surfaceHigh).frame(width: 76, height: 76)
                Image(systemName: icon)
                    .font(.system(size: 30, weight: .light))
                    .foregroundColor(m.onSurfaceVariant)
            }
            Text(text)
                .font(.system(size: 13.5))
                .foregroundColor(m.onSurfaceVariant)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
            if let actionTitle, let action {
                M3Button(title: actionTitle, kind: .tonal, action: action)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 46)
    }
}

struct M3SectionTitle: View {
    let title: String
    var trailing: String? = nil
    @Environment(\.m3) private var m

    var body: some View {
        HStack {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(m.onSurfaceVariant)
            Spacer()
            if let trailing {
                Text(trailing).font(.system(size: 12)).foregroundColor(m.onSurfaceVariant)
            }
        }
        .padding(.horizontal, 4)
    }
}

/// 列表行：图标 + 标题 + 副标题 + 右侧内容
struct M3Row: View {
    let icon: String
    let title: String
    var subtitle: String = ""
    var detail: String = ""
    var iconTint: Color? = nil
    var action: (() -> Void)? = nil

    @Environment(\.m3) private var m

    var body: some View {
        Group {
            if let action {
                Button(action: action) { content }.buttonStyle(PressStyle())
            } else {
                content
            }
        }
    }

    private var content: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill((iconTint ?? m.primary).opacity(0.14))
                    .frame(width: 40, height: 40)
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundColor(iconTint ?? m.primary)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(m.onSurface)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundColor(m.onSurfaceVariant)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 12.5))
                    .foregroundColor(m.onSurfaceVariant)
                    .lineLimit(1)
            }
            if action != nil {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(m.onSurfaceVariant.opacity(0.7))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }
}

// MARK: - 顶栏 / 底部导航 / FAB

struct M3LargeTitle: View {
    let title: String
    var subtitle: String = ""
    @Environment(\.m3) private var m

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 32, weight: .bold))
                .foregroundColor(m.onSurface)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundColor(m.onSurfaceVariant)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct M3Bar: View {
    let title: String
    var trailing: AnyView? = nil

    @Environment(\.m3) private var m

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(m.onSurface)
                .lineLimit(1)
            Spacer(minLength: 6)
            if let trailing { trailing }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(m.surface.opacity(0.96))
    }
}

struct M3TabItem {
    let icon: String
    let activeIcon: String
    let title: String
}

struct M3NavBar: View {
    let items: [M3TabItem]
    @Binding var selection: Int
    var badge: Int = 0

    @Environment(\.m3) private var m

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                Button {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                        selection = index
                    }
                } label: {
                    VStack(spacing: 4) {
                        ZStack {
                            Capsule()
                                .fill(selection == index ? m.primaryContainer : Color.clear)
                                .frame(width: 58, height: 30)
                            Image(systemName: selection == index ? item.activeIcon : item.icon)
                                .font(.system(size: 17, weight: selection == index ? .semibold : .regular))
                                .foregroundColor(selection == index ? m.onPrimaryContainer : m.onSurfaceVariant)
                        }
                        Text(item.title)
                            .font(.system(size: 10.5, weight: selection == index ? .semibold : .medium))
                            .foregroundColor(selection == index ? m.onSurface : m.onSurfaceVariant)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .overlay(
                        Group {
                            if index == 0 && badge > 0 {
                                Badge(count: badge).offset(x: -18, y: 0)
                            }
                        }, alignment: .topTrailing)
                }
                .buttonStyle(PressStyle())
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background(
            m.surfaceContainer
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .shadow(color: Color.black.opacity(m.dark ? 0.4 : 0.08), radius: 14, y: 4)
        )
        .padding(.horizontal, 22)
        .padding(.bottom, 18)
    }
}

struct M3FAB: View {
    var icon: String = "plus"
    var label: String? = nil
    var action: () -> Void

    @Environment(\.m3) private var m

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 19, weight: .semibold))
                if let label {
                    Text(label).font(.system(size: 14.5, weight: .semibold))
                }
            }
            .foregroundColor(m.onPrimaryContainer)
            .padding(.horizontal, label == nil ? 17 : 20)
            .frame(height: 56)
            .background(m.primaryContainer)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: Color.black.opacity(m.dark ? 0.45 : 0.16), radius: 14, y: 6)
        }
        .buttonStyle(PressStyle())
    }
}

// MARK: - 图片异步加载

extension URLSession {
    /// iOS 14 没有 `data(for:)` / `upload(for:from:)`，这里用 dataTask 包一层
    func ocData(_ request: URLRequest) async throws -> (Data, URLResponse) {
        try await withCheckedThrowingContinuation { cont in
            self.dataTask(with: request) { data, response, error in
                if let error { cont.resume(throwing: error); return }
                guard let data, let response else {
                    cont.resume(throwing: URLError(.badServerResponse)); return
                }
                cont.resume(returning: (data, response))
            }.resume()
        }
    }

    func ocUpload(_ request: URLRequest, from body: Data) async throws -> (Data, URLResponse) {
        try await withCheckedThrowingContinuation { cont in
            self.uploadTask(with: request, from: body) { data, response, error in
                if let error { cont.resume(throwing: error); return }
                guard let data, let response else {
                    cont.resume(throwing: URLError(.badServerResponse)); return
                }
                cont.resume(returning: (data, response))
            }.resume()
        }
    }
}

final class ImageCache {
    static let shared = ImageCache()
    private let cache = NSCache<NSString, UIImage>()
    /// key → 这张图解压后占的字节数。NSCache 淘汰不给回调，所以这里只用于
    /// “设置页显示占了多少 / 有没有超预算”，超预算就整块清掉，不跟着猜。
    private var costs: [String: Int] = [:]
    private let lock = NSLock()
    private let budget = 64 * 1024 * 1024

    private init() {
        cache.countLimit = 240
        cache.totalCostLimit = budget
    }

    func cached(_ key: String) -> UIImage? { cache.object(forKey: key as NSString) }

    /// 图片没压缩，按 RGBA 估算：宽 × 高 × 4
    private static func cost(of image: UIImage) -> Int {
        let w = Int(image.size.width * image.scale)
        let h = Int(image.size.height * image.scale)
        return max(w * h * 4, 1024)
    }

    var memoryBytes: Int {
        lock.lock(); defer { lock.unlock() }
        return costs.values.reduce(0, +)
    }

    func store(_ image: UIImage, for key: String) {
        let cost = Self.cost(of: image)
        cache.setObject(image, forKey: key as NSString, cost: cost)
        lock.lock()
        costs[key] = cost
        let total = costs.values.reduce(0, +)
        lock.unlock()
        guard total > budget else { return }
        // 超预算整块清空，再把刚放进去的这张补回来
        cache.removeAllObjects()
        lock.lock(); costs.removeAll(); lock.unlock()
        cache.setObject(image, forKey: key as NSString, cost: cost)
        lock.lock(); costs[key] = cost; lock.unlock()
    }

    func clear() {
        cache.removeAllObjects()
        lock.lock(); costs.removeAll(); lock.unlock()
    }

    func load(_ url: String) async -> UIImage? {
        if let hit = cached(url) { return hit }
        // ocmedia:// 引用要先换成签名地址，否则头像全是空白
        let real = await MediaResolver.shared.resolve(url)
        guard !real.isEmpty else { return nil }
        if real != url, let hit = cached(real) { store(hit, for: url); return hit }
        guard let u = URL(string: real), let scheme = u.scheme,
              scheme == "http" || scheme == "https" else { return nil }
        var req = URLRequest(url: u)
        req.timeoutInterval = 20
        guard let (data, _) = try? await URLSession.shared.ocData(req) else { return nil }
        // 动图要解成全帧，否则聊天里只看到第一帧
        let image = Gif.isGIF(data) ? (Gif.decode(data) ?? UIImage(data: data)) : UIImage(data: data)
        guard let image else { return nil }
        store(image, for: url)
        store(image, for: real)
        return image
    }
}

struct WebImage: View {
    let url: String
    var contentMode: ContentMode = .fill
    @Environment(\.m3) private var m
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                Rectangle().fill(m.surfaceHighest)
                    .overlay(
                        Image(systemName: "photo")
                            .font(.system(size: 18))
                            .foregroundColor(m.onSurfaceVariant.opacity(0.6))
                    )
            }
        }
        .onAppear(perform: load)
        .onChange(of: url) { _ in load() }
    }

    private func load() {
        guard !url.isEmpty else { return }
        if let hit = ImageCache.shared.cached(url) { image = hit; return }
        Task {
            if let img = await ImageCache.shared.load(url) {
                await MainActor.run { self.image = img }
            }
        }
    }
}

/// iOS 14 没有 .refreshable，用 iOS 15 的 refreshable 兜一层
extension View {
    @ViewBuilder
    func refreshableCompat(action: @escaping () async -> Void) -> some View {
        if #available(iOS 15.0, *) {
            self.refreshable { await action() }
        } else {
            self
        }
    }
}

// MARK: - 时间格式

enum Fmt {
    static let time: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f
    }()

    static let day: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "M月d日"; return f
    }()

    static let full: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "M月d日 HH:mm"; return f
    }()

    static func short(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) {
            let gap = Date().timeIntervalSince(date)
            if gap < 60 { return "刚刚" }
            return time.string(from: date)
        }
        if cal.isDateInYesterday(date) { return "昨天" }
        return day.string(from: date)
    }

    static func messageTime(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return time.string(from: date) }
        if cal.isDateInYesterday(date) { return "昨天 " + time.string(from: date) }
        return full.string(from: date)
    }

    static func moment(_ date: Date) -> String {
        let gap = Date().timeIntervalSince(date)
        if gap < 60 { return "刚刚" }
        if gap < 3600 { return "\(Int(gap / 60)) 分钟前" }
        if gap < 86400 { return "\(Int(gap / 3600)) 小时前" }
        if gap < 86400 * 3 { return "\(Int(gap / 86400)) 天前" }
        return day.string(from: date)
    }

    static func fileSize(_ bytes: Int) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        if bytes < 1024 * 1024 { return String(format: "%.0f KB", Double(bytes) / 1024) }
        return String(format: "%.1f MB", Double(bytes) / 1024 / 1024)
    }
}

/// 页面统一的滚动容器背景
struct M3Screen<Content: View>: View {
    var title: String? = nil
    var subtitle: String = ""
    var trailing: AnyView? = nil
    let content: Content
    @Environment(\.m3) private var m

    init(title: String? = nil, subtitle: String = "", trailing: AnyView? = nil,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            if let title {
                HStack(alignment: .top) {
                    M3LargeTitle(title: title, subtitle: subtitle)
                    if let trailing { trailing }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 10)
            }
            ScrollView {
                content
                    .padding(.horizontal, 16)
                    .padding(.bottom, 100)
            }
        }
        .background(m.surface.ignoresSafeArea())
    }
}

// MARK: - 动效

/// 消息入场：新到达的消息从下方轻轻弹上来。
/// active 为 false（历史消息、翻页回填）时完全不参与动画，避免满屏乱弹。
struct MessageIn: ViewModifier {
    var active: Bool
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(active && !shown ? 0 : 1)
            .offset(y: active && !shown ? 16 : 0)
            .scaleEffect(active && !shown ? 0.96 : 1, anchor: .bottom)
            .onAppear { play() }
            .onChange(of: active) { _ in play() }
    }

    private func play() {
        guard active else { shown = true; return }
        // 先落回初始帧，下一拍再动画，避免同一 runloop 内被合并掉
        shown = false
        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.44, dampingFraction: 0.78)) { shown = true }
        }
    }
}

extension View {
    func messageIn(_ active: Bool) -> some View { modifier(MessageIn(active: active)) }
}

/// “正在输入”的三个点：依次起落，比转圈更像人在打字
struct TypingDots: View {
    var tint: Color
    var size: CGFloat = 5
    @State private var animating = false

    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(0..<3) { i in
                Circle()
                    .fill(tint)
                    .frame(width: size, height: size)
                    .offset(y: animating ? -2.5 : 1)
                    .opacity(animating ? 1 : 0.4)
                    .animation(.easeInOut(duration: 0.48)
                                .repeatForever(autoreverses: true)
                                .delay(Double(i) * 0.14),
                               value: animating)
            }
        }
        .frame(height: size + 6)
        .onAppear { animating = true }
    }
}

/// 内容替换时淡入淡出（切 Tab、换标题、刷新列表用）
struct SoftSwap: ViewModifier {
    var token: String
    func body(content: Content) -> some View {
        content
            .id(token)
            .transition(.opacity.combined(with: .scale(scale: 0.985)))
    }
}

extension View {
    func softSwap(_ token: String) -> some View { modifier(SoftSwap(token: token)) }
}
