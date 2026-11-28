import SwiftUI
import UIKit

struct ChatView: View {
    let chatID: Int
    let title: String
    var isGroup: Bool = false

    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var scheme
    @State private var text = ""
    @State private var sending = false
    @State private var showSendRed = false
    @State private var packet: PacketRef?

    private var list: [Message] { store.messages[chatID] ?? [] }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(list) { message in
                            row(message, previous: previous(of: message))
                                .id(message.id)
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 14)
                }
                .onAppear {
                    scroll(proxy, animated: false)
                }
                .onChange(of: list.count) { _ in
                    scroll(proxy, animated: true)
                }
            }

            composer
        }
        .background(Theme.bg(scheme).ignoresSafeArea())
        .navigationBarTitle(title, displayMode: .inline)
        .onAppear {
            store.loadHistory(chatID: chatID)
            Task { await Api.markRead(chatID: chatID) }
        }
        .sheet(isPresented: $showSendRed) {
            SendRedPacketSheet(chatID: chatID, isGroup: isGroup) {
                store.loadHistory(chatID: chatID)
            }
        }
        .sheet(item: $packet) { ref in
            RedPacketSheet(packetID: ref.id) {
                store.loadHistory(chatID: chatID)
            }
        }
    }

    private func previous(of message: Message) -> Message? {
        guard let idx = list.firstIndex(where: { $0.id == message.id }), idx > 0 else { return nil }
        return list[idx - 1]
    }

    private func scroll(_ proxy: ScrollViewProxy, animated: Bool) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            if animated {
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
            } else {
                proxy.scrollTo("bottom", anchor: .bottom)
            }
        }
    }

    // MARK: - 消息

    @ViewBuilder
    private func row(_ message: Message, previous: Message?) -> some View {
        if message.isSystem {
            Text(message.body)
                .font(.system(size: 11.5))
                .foregroundColor(Theme.sub(scheme))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Theme.surface2(scheme))
                .clipShape(Capsule())
                .frame(maxWidth: .infinity)
        } else {
            HStack(alignment: .top, spacing: 8) {
                if message.mine {
                    Spacer(minLength: 44)
                } else {
                    Avatar(title: message.senderName.isEmpty ? "?" : String(message.senderName.prefix(1)),
                           tint: Palette.forID(message.senderID), size: 34)
                }

                VStack(alignment: message.mine ? .trailing : .leading, spacing: 4) {
                    if isGroup && !message.mine {
                        Text(message.senderName.isEmpty ? "成员\(message.senderID)" : message.senderName)
                            .font(.system(size: 11))
                            .foregroundColor(Theme.sub(scheme))
                            .padding(.leading, 2)
                    }

                    bubble(message)

                    HStack(spacing: 4) {
                        Text(Fmt.messageTime(message.createdAt))
                            .font(.system(size: 10))
                            .foregroundColor(Theme.sub(scheme).opacity(0.8))
                        if message.mine {
                            Image(systemName: "checkmark")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundColor(Theme.sub(scheme).opacity(0.7))
                        }
                    }
                    .padding(.horizontal, 3)
                }

                if message.mine {
                    Avatar(title: store.me.initials, tint: store.me.tint, size: 34)
                } else {
                    Spacer(minLength: 44)
                }
            }
        }
    }

    private func bubble(_ message: Message) -> some View {
        if message.isRedPacket && !message.redPacketID.isEmpty {
            return AnyView(RedPacketCard(title: message.redPacketTitle,
                                         mine: message.mine,
                                         claimed: false)
                .onTapGesture { packet = PacketRef(id: message.redPacketID) })
        }
        return AnyView(normalBubble(message))
    }

    private func normalBubble(_ message: Message) -> some View {
        Group {
            if message.deleted {
                Text("消息已撤回")
                    .font(.system(size: 13.5))
                    .italic()
                    .foregroundColor(Theme.sub(scheme))
            } else if message.isImage {
                HStack(spacing: 8) {
                    Image(systemName: "photo")
                        .font(.system(size: 15))
                        .foregroundColor(Theme.sub(scheme))
                    Text("图片 \(message.mediaID)")
                        .font(.system(size: 13.5))
                        .foregroundColor(Theme.text(scheme))
                }
            } else if message.isVoice {
                HStack(spacing: 8) {
                    Image(systemName: "waveform")
                        .font(.system(size: 14))
                        .foregroundColor(Theme.text(scheme))
                    Text(message.voiceText.isEmpty ? "语音 \(message.voiceSeconds)\"" : message.voiceText)
                        .font(.system(size: 13.5))
                        .foregroundColor(Theme.text(scheme))
                        .lineLimit(3)
                }
            } else {
                Text(message.body.isEmpty ? " " : message.body)
                    .font(.system(size: 15))
                    .foregroundColor(Theme.text(scheme))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(message.mine ? Theme.bubbleOut(scheme) : Theme.bubbleIn(scheme))
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(Theme.line(scheme), lineWidth: message.mine ? 0 : 1)
        )
        .frame(maxWidth: 280, alignment: message.mine ? .trailing : .leading)
        .contextMenu {
            Button {
                UIPasteboard.general.string = message.previewText
            } label: {
                Label("复制", systemImage: "doc.on.doc")
            }
            if message.mine && !message.deleted {
                Button {
                    Task {
                        try? await Api.delete(chatID: message.chatID, seq: message.seq)
                        store.loadHistory(chatID: message.chatID)
                    }
                } label: {
                    Label("撤回", systemImage: "arrow.uturn.backward")
                }
            }
        }
    }

    // MARK: - 输入

    private var composer: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.line(scheme)).frame(height: 1)
            HStack(alignment: .bottom, spacing: 9) {
                Button {
                    showSendRed = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Theme.text(scheme))
                        .frame(width: 36, height: 36)
                        .background(Theme.surface2(scheme))
                        .clipShape(Circle())
                }
                .buttonStyle(PressStyle())

                TextField("发消息…", text: $text, onCommit: send)
                    .font(.system(size: 15))
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                    .background(Theme.surface(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Theme.line(scheme), lineWidth: 1))

                Button(action: send) {
                    Image(systemName: sending ? "clock" : "arrow.up")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                        .background(canSend ? Theme.accent : Theme.sub(scheme).opacity(0.45))
                        .clipShape(Circle())
                }
                .disabled(!canSend)
                .buttonStyle(PressStyle())
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 8)
        }
        .background(Theme.surface(scheme).ignoresSafeArea(edges: .bottom))
    }

    private var canSend: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !sending
    }

    private func send() {
        guard canSend else { return }
        let body = text
        text = ""
        sending = true
        store.send(body, to: chatID)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { sending = false }
    }
}

/// sheet(item:) 要 Identifiable
struct PacketRef: Identifiable {
    let id: String
}
