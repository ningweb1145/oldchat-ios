import SwiftUI

enum Theme {
    static let accent = Color(red: 0.24, green: 0.33, blue: 0.42)
    static let accentSoft = Color(red: 0.96, green: 0.94, blue: 0.89)
    static let goldLine = Color(red: 0.71, green: 0.68, blue: 0.60)

    static func bg(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.07, green: 0.08, blue: 0.10) : Color(red: 0.90, green: 0.89, blue: 0.86)
    }

    static func surface(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.11, green: 0.12, blue: 0.15) : Color(red: 0.98, green: 0.97, blue: 0.95)
    }

    static func surface2(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.15, green: 0.16, blue: 0.20) : Color(red: 0.93, green: 0.92, blue: 0.89)
    }

    static func text(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.90, green: 0.92, blue: 0.95) : Color(red: 0.16, green: 0.19, blue: 0.22)
    }

    static func sub(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.60, green: 0.64, blue: 0.70) : Color(red: 0.40, green: 0.44, blue: 0.47)
    }

    static func line(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.07)
    }

    static func bubbleIn(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.17, green: 0.19, blue: 0.23) : Color.white
    }

    static func bubbleOut(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.26, green: 0.34, blue: 0.30) : Color(red: 0.82, green: 0.87, blue: 0.80)
    }
}

extension View {
    func cardStyle(_ scheme: ColorScheme, radius: CGFloat = 14) -> some View {
        self.background(Theme.surface(scheme))
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(Theme.line(scheme), lineWidth: 1)
            )
    }
}

/// 按下时轻微缩放，给列表行一点反馈
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct Avatar: View {
    let title: String
    let tint: Color
    var size: CGFloat = 46
    var online: Bool = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                    .fill(LinearGradient(colors: [tint.opacity(0.95), tint.opacity(0.65)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Text(title.isEmpty ? "?" : String(title.prefix(1)))
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundColor(.white)
            }
            .frame(width: size, height: size)

            if online {
                Circle()
                    .fill(Color.green)
                    .frame(width: size * 0.24, height: size * 0.24)
                    .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
                    .offset(x: 1, y: 1)
            }
        }
    }
}

struct Badge: View {
    let count: Int

    var body: some View {
        if count > 0 {
            Text(count > 99 ? "99+" : "\(count)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.red)
                .clipShape(Capsule())
        }
    }
}

/// 顶部的轻提示，2 秒后自己消失
struct ToastView: View {
    let text: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text(text)
            .font(.system(size: 13.5))
            .foregroundColor(Theme.text(scheme))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Theme.surface(scheme))
            .clipShape(Capsule())
            .overlay(Capsule().stroke(Theme.line(scheme), lineWidth: 1))
            .shadow(color: Color.black.opacity(0.12), radius: 12, y: 6)
            .padding(.horizontal, 24)
    }
}

struct EmptyHint: View {
    let icon: String
    let text: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 34, weight: .light))
                .foregroundColor(Theme.sub(scheme).opacity(0.6))
            Text(text)
                .font(.system(size: 13.5))
                .foregroundColor(Theme.sub(scheme))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 54)
    }
}

enum Fmt {
    static let time: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    static let day: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "M月d日"
        return f
    }()

    static let full: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "M月d日 HH:mm"
        return f
    }()

    /// 会话列表那种「刚刚 / 12:30 / 昨天 / 3月2日」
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
}
