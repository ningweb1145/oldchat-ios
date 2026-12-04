//
//  AttachMenu.swift
//  输入栏「+」的附件菜单：一张连体小卡片，锚在按钮上方。
//

import SwiftUI

/// 菜单锚点：+ 按钮在聊天页坐标系里的位置
struct AttachAnchorKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

struct AttachItem: Identifiable {
    var id: String { title }
    let title: String
    let symbol: String
    let action: () -> Void
}

struct AttachMenu: View {
    let items: [AttachItem]
    var onClose: () -> Void

    @Environment(\.m3) private var m

    private let width: CGFloat = 178
    private let rowHeight: CGFloat = 44

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                Button {
                    onClose()
                    // 等菜单收起的动画起步再弹下一个面板，两个 sheet 不会打架
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { item.action() }
                } label: {
                    HStack(spacing: 11) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(m.primary)
                            .frame(width: 20)
                        Text(item.title)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(m.onSurface)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .frame(height: rowHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(AttachRowStyle(highlight: m.primary.opacity(0.10)))

                if index < items.count - 1 {
                    Rectangle()
                        .fill(m.outlineVariant.opacity(0.5))
                        .frame(height: 0.5)
                        .padding(.leading, 45)
                }
            }
        }
        .frame(width: width)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(m.surfaceHigh))
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .shadow(color: Color.black.opacity(0.18), radius: 18, x: 0, y: 8)
    }
}

private struct AttachRowStyle: ButtonStyle {
    let highlight: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? highlight : Color.clear)
    }
}
