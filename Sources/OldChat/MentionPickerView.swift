import SwiftUI

/// 输入框里打「@」后弹出的成员选择器。
/// 名字优先用群昵称，和聊天里看到的保持一致。
struct MentionPickerView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    var members: [ChatMember]
    var onPick: (ChatMember) -> Void

    @State private var query = ""
    @State private var appeared = false

    private var keyword: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var filtered: [ChatMember] {
        let base = members.filter { $0.uid > 0 }
        guard !keyword.isEmpty else { return base }
        return base.filter {
            $0.display.lowercased().contains(keyword)
                || $0.username.lowercased().contains(keyword)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(m.onSurfaceVariant.opacity(0.35))
                .frame(width: 36, height: 4)
                .padding(.top, 10)
                .padding(.bottom, 12)

            HStack(spacing: 8) {
                Text("提醒谁看")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(m.onSurface)
                Spacer()
                Text("\(filtered.count)")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(m.onSurfaceVariant)
            }
            .padding(.horizontal, 20)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(m.onSurfaceVariant)
                TextField("搜索成员", text: $query)
                    .font(.system(size: 14))
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
            .padding(.horizontal, 14)
            .frame(height: 38)
            .background(m.surfaceHigh)
            .clipShape(Capsule())
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 8)

            if members.isEmpty {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("正在加载群成员…")
                        .font(.system(size: 12.5))
                        .foregroundColor(m.onSurfaceVariant)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
            } else if filtered.isEmpty {
                Text("没有匹配的成员")
                    .font(.system(size: 12.5))
                    .foregroundColor(m.onSurfaceVariant)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(filtered.enumerated()), id: \.element.uid) { idx, member in
                            if idx > 0 {
                                Rectangle()
                                    .fill(m.outlineVariant.opacity(0.5))
                                    .frame(height: 1)
                                    .padding(.leading, 62)
                            }
                            row(member)
                        }
                    }
                    .padding(.bottom, 18)
                }
            }
        }
        .background(m.surface.ignoresSafeArea())
        .onAppear {
            guard !appeared else { return }
            appeared = true
        }
    }

    private func row(_ member: ChatMember) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onPick(member)
            presentation.wrappedValue.dismiss()
        } label: {
            HStack(spacing: 11) {
                Avatar(title: member.display, tint: Palette.forID(member.uid),
                       size: 38, url: member.avatar, online: member.online)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(member.display)
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundColor(m.onSurface)
                            .lineLimit(1)
                        if member.role > 0 {
                            Text(member.role >= 2 ? "群主" : "管理员")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundColor(m.onPrimaryContainer)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(m.primaryContainer)
                                .clipShape(Capsule())
                        }
                        if member.uid == Prefs.uid {
                            Text("我")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundColor(m.onSurfaceVariant)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(m.surfaceHighest)
                                .clipShape(Capsule())
                        }
                    }
                    if !member.username.isEmpty && member.username != member.display {
                        Text("@\(member.username)")
                            .font(.system(size: 11.5))
                            .foregroundColor(m.onSurfaceVariant)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "at")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(m.primary.opacity(0.8))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
}
