import SwiftUI

struct ForwardRef: Identifiable {
    var bundle: ForwardBundle
    /// 必须稳定，否则每次 body 求值都会生成新 id，sheet 会反复弹出
    var id: String {
        let first = bundle.items.first?.src ?? ""
        return "\(bundle.title)#\(bundle.items.count)#\(first)"
    }
}

/// 聊天里的「聊天记录」卡片
struct ForwardCard: View {
    let bundle: ForwardBundle
    var mine: Bool
    var onTap: () -> Void

    @Environment(\.m3) private var m

    private var lines: [ForwardItem] { Array(bundle.items.prefix(4)) }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 6) {
                Text(bundle.title.isEmpty ? "聊天记录" : bundle.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(mine ? m.onPrimaryContainer : m.onSurface)
                    .lineLimit(1)

                VStack(alignment: .leading, spacing: 2) {
                    ForEach(lines) { item in
                        HStack(spacing: 4) {
                            Text(item.sender)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundColor(mine ? m.onPrimaryContainer.opacity(0.75) : m.onSurfaceVariant)
                                .lineLimit(1)
                            Text("：")
                                .font(.system(size: 11.5))
                                .foregroundColor(m.onSurfaceVariant)
                            Text(item.summary)
                                .font(.system(size: 11.5))
                                .foregroundColor(m.onSurfaceVariant)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                    }
                }

                Rectangle()
                    .fill((mine ? m.onPrimaryContainer : m.primary).opacity(0.16))
                    .frame(height: 0.6)

                HStack(spacing: 5) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 9.5))
                    Text("聊天记录")
                        .font(.system(size: 10.5))
                    Spacer(minLength: 0)
                    Text("\(bundle.items.count) 条")
                        .font(.system(size: 10))
                        .foregroundColor(m.onSurfaceVariant)
                }
                .foregroundColor(mine ? m.onPrimaryContainer.opacity(0.7) : m.onSurfaceVariant)
            }
            .padding(11)
            .frame(width: 250, alignment: .leading)
            .background(mine ? m.primaryContainer : m.surfaceHigh)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressStyle())
    }
}

/// 点开后的完整聊天记录
struct ForwardDetailView: View {
    let bundle: ForwardBundle

    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(bundle.title.isEmpty ? "聊天记录" : bundle.title)
                            .font(.system(size: 19, weight: .bold))
                            .foregroundColor(m.onSurface)
                        Text("共 \(bundle.items.count) 条消息")
                            .font(.system(size: 11.5))
                            .foregroundColor(m.onSurfaceVariant)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)

                    ForEach(bundle.items) { item in
                        HStack(alignment: .top, spacing: 9) {
                            Avatar(title: item.sender.isEmpty ? "?" : String(item.sender.prefix(1)),
                                   tint: Palette.forID(item.sender.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }),
                                   size: 32, url: item.avatar)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(item.sender.isEmpty ? "成员" : item.sender)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(m.onSurfaceVariant)
                                    Text(Fmt.messageTime(item.time))
                                        .font(.system(size: 9.5))
                                        .foregroundColor(m.onSurfaceVariant.opacity(0.7))
                                }
                                itemBody(item)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)

                        Rectangle().fill(m.outlineVariant.opacity(0.4))
                            .frame(height: 0.5).padding(.leading, 57)
                    }
                }
                .padding(.bottom, 30)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("聊天记录", displayMode: .inline)
            .navigationBarItems(trailing: Button("关闭") { presentation.wrappedValue.dismiss() })
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    @ViewBuilder
    private func itemBody(_ item: ForwardItem) -> some View {
        if item.type.lowercased() == "image", item.mediaID > 0 {
            WebImage(url: MediaRef.build(scope: 0, mediaID: item.mediaID))
                .frame(width: 120, height: 120)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        } else if item.type.lowercased() == "image", !item.mediaURL.isEmpty {
            WebImage(url: item.mediaURL)
                .frame(width: 120, height: 120)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        } else {
            Text(item.summary)
                .font(.system(size: 14.5))
                .foregroundColor(m.onSurface)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
