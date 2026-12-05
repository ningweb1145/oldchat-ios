import SwiftUI
import AVFoundation
import UIKit

/// 全屏查看的目标：图和视频共用一个 cover
struct OpenMedia: Identifiable {
    let id: String
    var video: Bool = false
}

struct ChatView: View {
    let chatID: Int
    let title: String
    var isGroup: Bool = false

    @EnvironmentObject private var store: Store
    @Environment(\.m3) private var m
    @Environment(\.presentationMode) private var presentation

    @State private var text = ""
    @State private var showPhoto = false
    @State private var showFile = false
    @State private var showVoice = false
    @State private var showRed = false
    @State private var showInfo = false
    @State private var showSearch = false
    @State private var showFiles = false
    @State private var forwarding: Message?
    @State private var packet: String?
    @State private var showAttach = false
    @State private var showEmoji = false
    @State private var showCardPicker = false
    /// 单独选视频
    @State private var showVideoPicker = false
    /// 输入「@」后弹出的成员选择器
    @State private var showMention = false
    /// 本条草稿里 @ 了谁（uid 有序），发送时作为 mentions 传给服务端
    @State private var mentionUIDs: [Int] = []
    @State private var mentionNames: [Int: String] = [:]
    /// 上一次的输入，用来判断是不是刚敲了一个 @
    @State private var lastText = ""
    @State private var keyboardUp = false
    @State private var profileTarget: ProfileTarget?
    @State private var openedForward: ForwardBundle?
    /// 点开的群名片（走 chats.preview 拿群资料）
    @State private var groupCard: CardInfo?
    /// 从群名片进群后要 push 的新会话
    @State private var pushChat: ChatRef?
    /// 全屏看图 / 看视频：同一个 cover，避免两个 fullScreenCover 互相顶掉
    @State private var mediaOpen: OpenMedia?
    /// 正在引用的消息（输入框上方的草稿条）
    @State private var quoteDraft: QuoteInfo?
    /// 是否跟随最新消息：用户上滑看历史时置 false，滑回底部自动恢复
    @State private var followBottom = true
    /// 离开底部那一刻的最后一条 seq，用来算“下面还有几条新消息”
    @State private var backFloorSeq = 0
    /// 正在被程序化滚回底部：这期间忽略观察器的“离开底部”判定
    @State private var jumping = false
    /// 程序化滚动的保护截止时间 + 令牌，用户一动手就作废
    @State private var autoScrollUntil = Date.distantPast
    @State private var stickToken = 0
    /// 发送按钮的回弹脉冲
    @State private var sendPulse = false
    /// 刚到达、还没播过入场动画的消息 seq
    @State private var freshSeqs: Set<Int> = []
    /// 引用跳转后要高亮的原消息 seq
    @State private var flashSeq: Int?
    @State private var flashPulse = false

    private var list: [Message] { store.messages[chatID] ?? [] }

    var body: some View {
        VStack(spacing: 0) {
            header

            ScrollViewReader { proxy in
                messageScroll(proxy)
            }

            typingBar

            composer
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.84), value: store.typing[chatID])
        .background(m.surface.ignoresSafeArea())
        .navigationBarHidden(true)
        .nativeSwipeBack()
        .onAppear {
            followBottom = true
            store.enter(chatID: chatID)
            store.loadHistory(chatID: chatID, limit: 60)
            store.loadChatTitle(chatID: chatID)
            if isGroup { store.loadMembers(chatID: chatID) }
            markRead()
        }
        .onDisappear { store.leave(chatID: chatID) }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardUp = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardUp = false
        }
        .sheet(isPresented: $showPhoto) {
            MediaPicker(mode: .all) { picked in
                send(picked)
            }
        }
        .sheet(isPresented: $showVideoPicker) {
            MediaPicker(mode: .video) { picked in
                send(picked)
            }
        }
        .sheet(isPresented: $showFile) {
            DocumentPicker { url in
                if let url {
                    store.sendFile(url, to: chatID) { err in
                        if let err { store.show(err) }
                    }
                }
            }
        }
        .sheet(isPresented: $showVoice) {
            VoiceRecorder { url, duration in
                if let url {
                    store.sendVoice(url, durationMS: duration, to: chatID) { err in
                        if let err { store.show(err) }
                    }
                }
            }
        }
        .sheet(isPresented: $showRed) {
            SendRedPacketSheet(chatID: chatID, isGroup: isGroup) {
                store.loadHistory(chatID: chatID)
            }
        }
        .sheet(isPresented: $showInfo) {
            ChatInfoView(chatID: chatID, fallbackTitle: title, isGroup: isGroup)
                .environmentObject(store)
        }
        .sheet(isPresented: $showSearch) {
            MessageSearchSheet(chatID: chatID).environmentObject(store)
        }
        .sheet(isPresented: $showFiles) {
            ChatFilesSheet(chatID: chatID)
        }
        .sheet(item: $forwarding) { message in
            ForwardSheet(message: message).environmentObject(store)
        }
        .sheet(item: Binding(get: { packet.map { PacketRef(id: $0) } },
                             set: { packet = $0?.id })) { ref in
            RedPacketSheet(packetID: ref.id) { store.loadHistory(chatID: chatID) }
        }
        .fullScreenCover(item: Binding(get: { mediaOpen }, set: { mediaOpen = $0 })) { item in
            if item.video {
                VideoPlayerScreen(url: item.id)
            } else {
                ImageViewer(url: item.id)
            }
        }
        .sheet(item: $profileTarget) { target in
            UserProfileSheet(uid: target.uid, name: target.name, avatar: target.avatar)
                .environmentObject(store)
        }
        .sheet(isPresented: $showMention) {
            MentionPickerView(members: store.chatMembers[chatID] ?? []) { member in
                mentionUser(member.uid, name: member.display)
            }
            .environmentObject(store)
        }
        .sheet(isPresented: $showCardPicker) {
            CardPickerView { card in
                store.sendCard(card, to: chatID)
            }
            .environmentObject(store)
        }
        .sheet(isPresented: $showEmoji) {
            EmojiBoard(chatID: chatID).environmentObject(store)
        }
        .sheet(item: $groupCard) { card in
            GroupCardSheet(card: card) { id, name in
                // 进群后直接把会话推出来，不用用户再回列表找一遍
                store.loadHistory(chatID: id)
                pushChat = ChatRef(id: id, title: name)
            }
            .environmentObject(store)
        }
        .sheet(item: Binding(get: { openedForward.map { ForwardRef(bundle: $0) } },
                             set: { _ in openedForward = nil })) { ref in
            ForwardDetailView(bundle: ref.bundle)
        }
        .background(
            Group {
                // 群名片里点「进入群聊」后由这里 push，外层 NavigationView 提供返回
                if let ref = pushChat {
                    NavigationLink(isActive: Binding(get: { pushChat != nil },
                                                     set: { if !$0 { pushChat = nil } }),
                                   destination: {
                                       ChatView(chatID: ref.id, title: ref.title, isGroup: true)
                                   },
                                   label: { EmptyView() })
                        .hidden()
                }
            }
        )
        .coordinateSpace(name: "chatRoot")
        .overlayPreferenceValue(AttachAnchorKey.self) { anchor in
            attachLayer(anchor)
        }
    }

    /// 加号菜单：半透明遮罩 + 一张贴着加号上沿的连体小卡片
    @ViewBuilder
    private func attachLayer(_ anchor: CGRect) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                if showAttach {
                    Color.black.opacity(0.14)
                        .ignoresSafeArea()
                        .onTapGesture {
                            showAttach = false
                        }

                    let menuHeight: CGFloat = 44 * 7 + 3
                    let x = min(max(anchor.minX, 10), max(geo.size.width - 188, 10))
                    let y = max(anchor.minY - menuHeight - 8, 12)
                    AttachMenu(items: attachItems) { showAttach = false }
                        .offset(x: x, y: y)
                        .transition(.scale(scale: 0.88, anchor: .bottomLeading).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .animation(.spring(response: 0.28, dampingFraction: 0.86), value: showAttach)
        }
    }

    /// 消息滚动区（列表 + 贴底逻辑 + 回到底部按钮）
    @ViewBuilder
    private func messageScroll(_ proxy: ScrollViewProxy) -> some View {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        historyHeader(proxy)
    
                        ForEach(Array(list.enumerated()), id: \.element.id) { index, message in
                            messageBlock(message, index: index, proxy: proxy)
                        }
                        Color.clear
                            .frame(height: 1)
                            .id("bottom")
                            .onAppear {
                                followBottom = true
                                backFloorSeq = 0
                            }
                    }
                    .background(
                        ScrollBottomObserver(
                            onScroll: { distance, userMoved in
                                // 程序化滚动（进会话/发消息/点按钮）期间不判定，
                                // 否则“刚开始滚”的那一瞬间就会被当成离开底部。
                                if jumping || Date() < autoScrollUntil {
                                    if distance < 24 {
                                        jumping = false
                                        backFloorSeq = 0
                                        if !followBottom {
                                            withAnimation(.easeOut(duration: 0.16)) { followBottom = true }
                                        }
                                    }
                                    return
                                }
                                if followBottom {
                                    // 只认“用户真的拖动过”，图片撑高不算
                                    guard userMoved, distance > 30 else { return }
                                    backFloorSeq = list.last?.seq ?? 0
                                    stickToken += 1          // 作废还没执行的重试
                                    autoScrollUntil = .distantPast
                                    withAnimation(.easeOut(duration: 0.16)) { followBottom = false }
                                } else {
                                    guard distance < 24 else { return }
                                    backFloorSeq = 0
                                    withAnimation(.easeOut(duration: 0.16)) { followBottom = true }
                                }
                            },
                            onUserPan: {
                                // 用户一上手，立刻放弃后续的程序化滚动
                                stickToken += 1
                                autoScrollUntil = .distantPast
                            }
                        )
                    )
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }
                .onAppear {
                    followBottom = true
                    stick(proxy, animated: false)
                }
                // 首次进入时缓存先到、网络后到，条数会跳两次；
                // LazyVStack 的布局又比数据晚一拍，只在 onAppear 滚一次经常落空，
                // 所以这里按几个时间点重复校准。
                // 只有尾部多出新消息才跟随；往前翻历史（头部插入）绝不滚动
                .onChange(of: list.last?.seq ?? 0) { _ in
                    markFreshTail()
                    if followBottom { stick(proxy, animated: true) }
                }
                .onChange(of: quoteDraft?.text ?? "") { _ in
                    if quoteDraft != nil {
                        followBottom = true
                        stick(proxy, animated: true)
                    }
                }
                .onChange(of: store.typing[chatID] ?? 0) { _ in
                    // 输入状态条出现/消失会改高度，重新贴底
                    if followBottom { stick(proxy, animated: true) }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                    if followBottom { stick(proxy, animated: true) }
                }
                .overlay(
                    Group {
                        if !followBottom {
                            backToBottom(proxy)
                        }
                    },
                    alignment: .bottomTrailing
                )
                .animation(.spring(response: 0.34, dampingFraction: 0.74), value: followBottom)
    }

    // MARK: 顶栏

    private var header: some View {
        HStack(spacing: 10) {
            Button {
                presentation.wrappedValue.dismiss()
                store.leave(chatID: chatID)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(m.onSurface)
                    .frame(width: 38, height: 38)
                    .background(m.surfaceHigh)
                    .clipShape(Circle())
            }
            .buttonStyle(PressStyle())

            VStack(alignment: .leading, spacing: 1) {
                Text(displayTitle)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(m.onSurface)
                    .lineLimit(1)
                    .id(displayTitle)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundColor(m.onSurfaceVariant)
            }
            .animation(.easeOut(duration: 0.22), value: displayTitle)
            Spacer()

            Button { showSearch = true } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(m.onSurfaceVariant)
                    .frame(width: 38, height: 38)
                    .background(m.surfaceHigh)
                    .clipShape(Circle())
            }

            Menu {
                Button { showInfo = true } label: { Label(isGroup ? "群资料" : "聊天信息", systemImage: "info.circle") }
                Button { showFiles = true } label: { Label("聊天文件", systemImage: "folder") }
                Button { markRead() } label: { Label("标记已读", systemImage: "checkmark.circle") }
                Button {
                    store.loadHistory(chatID: chatID)
                } label: { Label("刷新", systemImage: "arrow.clockwise") }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(m.onSurfaceVariant)
                    .frame(width: 38, height: 38)
                    .background(m.surfaceHigh)
                    .clipShape(Circle())
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(m.surface)
        .overlay(Rectangle().fill(m.outlineVariant.opacity(0.5)).frame(height: 0.5), alignment: .bottom)
    }

    // MARK: 输入状态

    /// 谁在打字：头像 + 昵称 + 三个跳动的点。
    /// 名字取自 store.typingLabel（事件附带 / 好友 / 群成员 / 历史消息 / users.get）。
    @ViewBuilder
    private var typingBar: some View {
        if let uid = store.typing[chatID] {
            let label = store.typingLabel[chatID] ?? store.displayName(uid)
            HStack(spacing: 7) {
                Avatar(title: label.isEmpty ? "?" : String(label.prefix(1)),
                       tint: Palette.forID(uid), size: 20, url: "")
                Text(label)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(m.onSurfaceVariant)
                    .lineLimit(1)
                TypingDots(tint: m.primary, size: 4)
                Text("正在输入")
                    .font(.system(size: 11))
                    .foregroundColor(m.onSurfaceVariant.opacity(0.8))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 5)
            .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                    removal: .opacity))
        }
    }

    // MARK: 消息

    private var displayTitle: String {
        store.title(for: chatID, fallback: title.isEmpty ? "会话 \(chatID)" : title)
    }

    private var subtitle: String {
        if isGroup {
            let count = store.dialogs.first(where: { $0.chatID == chatID })?.memberCount ?? 0
            return count > 0 ? "群聊 · \(count) 位成员" : "群聊"
        }
        return "私聊"
    }

    private func showTime(_ index: Int) -> Bool {
        guard index > 0 else { return true }
        return list[index].createdAt.timeIntervalSince(list[index - 1].createdAt) > 300
    }

    private func name(for uid: Int) -> String {
        store.displayName(uid)
    }

    /// 单条消息的整块（时间分隔 + 左滑引用 + 高亮底），
    /// 单独拆出来是为了别把整个 body 拖到类型检查超时。
    @ViewBuilder
    private func messageBlock(_ message: Message, index: Int, proxy: ScrollViewProxy) -> some View {
        if showTime(index) {
            Text(Fmt.messageTime(message.createdAt))
                .font(.system(size: 10.5))
                .foregroundColor(m.onSurfaceVariant)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity)
        }
        SwipeToQuote {
            quoteMessage(message)
        } content: {
            row(message, previous: index > 0 ? list[index - 1] : nil,
                proxy: proxy, fresh: freshSeqs.contains(message.seq))
        }
        .contentShape(Rectangle())
        .contextMenu { menu(message) }
        .background(flashBackdrop(for: message))
        .id(message.id)
    }

    /// 点引用跳过来时，给原消息闪一层底色，眼睛跟得上
    @ViewBuilder
    private func flashBackdrop(for message: Message) -> some View {
        let on = flashSeq == message.seq
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(m.primary.opacity(on ? (flashPulse ? 0.20 : 0.05) : 0))
            .padding(.horizontal, -6)
            .padding(.vertical, -3)
    }

    private func row(_ message: Message, previous: Message?,
                     proxy: ScrollViewProxy, fresh: Bool) -> some View {
        Group {
        if message.isSystem {
            Text(message.body)
                .font(.system(size: 11.5))
                .foregroundColor(m.onSurfaceVariant)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(m.surfaceHigh)
                .clipShape(Capsule())
                .frame(maxWidth: .infinity)
        } else {
            HStack(alignment: .top, spacing: 8) {
                if message.mine {
                    Spacer(minLength: 46)
                } else if previous?.senderID != message.senderID {
                    Avatar(title: message.senderName.isEmpty ? "?" : String(message.senderName.prefix(1)),
                           tint: Palette.forID(message.senderID), size: 34,
                           url: message.senderAvatar)
                        .contentShape(Circle())
                        .onTapGesture {
                            guard message.senderID > 0 else { return }
                            profileTarget = ProfileTarget(uid: message.senderID,
                                                          name: message.senderName,
                                                          avatar: message.senderAvatar)
                        }
                        // 长按头像直接把这个人 @ 进输入框，省得再翻成员列表
                        .onLongPressGesture(minimumDuration: 0.35) {
                            guard isGroup, message.senderID > 0 else { return }
                            mentionUser(message.senderID,
                                        name: message.senderName.isEmpty
                                            ? name(for: message.senderID)
                                            : message.senderName)
                        }
                } else {
                    Color.clear.frame(width: 34, height: 1)
                }

                VStack(alignment: message.mine ? .trailing : .leading, spacing: 3) {
                    if isGroup && !message.mine && previous?.senderID != message.senderID {
                        Text(message.senderName.isEmpty ? "成员\(message.senderID)" : message.senderName)
                            .font(.system(size: 10.5))
                            .foregroundColor(m.onSurfaceVariant)
                            .padding(.leading, 4)
                    }

                    content(message, proxy: proxy)

                    Text(Fmt.messageTime(message.createdAt))
                        .font(.system(size: 9))
                        .foregroundColor(m.onSurfaceVariant.opacity(0.75))
                        .padding(.horizontal, 3)
                }

                if message.mine {
                    Avatar(title: store.me.initials, tint: store.me.tint, size: 34, url: store.me.avatar)
                } else {
                    Spacer(minLength: 46)
                }
            }
        }
        }
        .messageIn(fresh)
    }

    /// 点名片：个人名片进用户资料页，群名片进群名片页（可看群号/人数/加群方式）
    private func openCard(_ card: CardInfo) {
        if card.isGroup {
            guard card.id > 0 else {
                store.show("这张群名片没有带群号，打不开")
                return
            }
            groupCard = card
            return
        }
        guard card.id > 0 else {
            store.show("这张名片没有带用户 ID，打不开资料")
            return
        }
        profileTarget = ProfileTarget(uid: card.id, name: card.display, avatar: card.avatar)
    }

    @ViewBuilder
    private func content(_ message: Message, proxy: ScrollViewProxy) -> some View {
        if message.isRedPacket && !message.redPacketID.isEmpty {
            RedPacketCard(title: message.redPacketTitle, mine: message.mine)
                .onTapGesture { packet = message.redPacketID }
        } else if message.deleted {
            Text("消息已撤回")
                .font(.system(size: 13))
                .italic()
                .foregroundColor(m.onSurfaceVariant)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(m.surfaceHigh)
                .clipShape(RoundedRectangle(cornerRadius: M3Shape.medium, style: .continuous))
        } else if let forward = message.forward {
            ForwardCard(bundle: forward, mine: message.mine) {
                openedForward = forward
            }
        } else if let card = message.card {
            CardBubble(card: card, mine: message.mine)
                .onTapGesture { openCard(card) }
        } else if message.isSticker {
            StickerBubble(chatID: message.chatID, mediaID: message.mediaID) { url in
                mediaOpen = OpenMedia(id: url)
            }
        } else if message.isVideo {
            VideoBubble(chatID: message.chatID, mediaID: message.mediaID,
                        thumbMediaID: message.videoThumbMediaID, bodySize: message.videoSize,
                        seconds: message.videoSecondsText, mine: message.mine) { link in
                mediaOpen = OpenMedia(id: link, video: true)
            }
        } else if message.isGif {
            GifBubble(chatID: message.chatID, mediaID: message.mediaID) { url in
                mediaOpen = OpenMedia(id: url)
            }
        } else if message.isImage {
            MessageImage(chatID: message.chatID, mediaID: message.mediaID) { url in
                mediaOpen = OpenMedia(id: url)
            }
        } else if message.isVoice {
            VoiceBubble(chatID: message.chatID, mediaID: message.mediaID,
                        seconds: message.voiceSeconds, text: message.voiceText, mine: message.mine)
        } else if message.type == 4 {
            FileBubble(chatID: message.chatID, mediaID: message.mediaID, name: message.body)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                if let quote = message.quoted {
                    let accent = message.mine ? m.onPrimaryContainer : m.primary
                    Button {
                        jump(to: quote, proxy: proxy)
                    } label: {
                        HStack(spacing: 7) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(accent)
                                .frame(width: 3)
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 4) {
                                    Image(systemName: quote.symbol)
                                        .font(.system(size: 8.5, weight: .bold))
                                    Text(quote.name.isEmpty ? "引用" : quote.name)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .lineLimit(1)
                                    if quote.seq != nil {
                                        Image(systemName: "arrow.up.left")
                                            .font(.system(size: 8, weight: .bold))
                                            .opacity(0.55)
                                    }
                                }
                                .foregroundColor(accent)
                                Text(quoteText(quote))
                                    .font(.system(size: 11.5))
                                    .foregroundColor(m.onSurfaceVariant)
                                    .lineLimit(2)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .buttonStyle(QuoteChipStyle(accent: accent))
                }
                mentionBody(message)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .background(message.mine ? m.primaryContainer : m.surfaceHigh)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .frame(maxWidth: 280, alignment: message.mine ? .trailing : .leading)
        }
    }

    // MARK: 输入区

    private var composer: some View {
        VStack(spacing: 0) {
            if let draft = quoteDraft {
                HStack(spacing: 9) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(m.primary)
                        .frame(width: 3, height: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("引用 \(draft.name.isEmpty ? "消息" : draft.name)")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(m.primary)
                        Text(draft.text)
                            .font(.system(size: 11.5))
                            .foregroundColor(m.onSurfaceVariant)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Button {
                        quoteDraft = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundColor(m.onSurfaceVariant.opacity(0.8))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(m.surfaceHigh)
                .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity),
                                        removal: .opacity))
            }

            HStack(alignment: .bottom, spacing: 8) {
            Button {
                showAttach = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(m.onSecondaryContainer)
                    .frame(width: 42, height: 42)
                    .background(m.secondaryContainer)
                    .clipShape(Circle())
            }
            .buttonStyle(PressStyle())
            .background(
                GeometryReader { g in
                    Color.clear.preference(key: AttachAnchorKey.self,
                                           value: g.frame(in: .named("chatRoot")))
                }
            )

            TextField("发消息…", text: $text, onCommit: send)
                .font(.system(size: 15))
                .onChange(of: text) { value in
                    // 只在刚敲下 @（长度 +1 且末位是 @）时弹面板，避免退格、粘贴误触
                    let justTypedAt = value.count == lastText.count + 1
                        && value.hasSuffix("@") && !lastText.hasSuffix("@")
                    lastText = value
                    if justTypedAt, isGroup {
                        store.loadMembers(chatID: chatID)
                        showMention = true
                    }
                }
                .padding(.horizontal, 15)
                .frame(minHeight: 42)
                .background(m.surfaceHigh)
                .clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))

            if keyboardUp {
                Button {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                                    to: nil, from: nil, for: nil)
                } label: {
                    Image(systemName: "keyboard.chevron.compact.down")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(m.onSurfaceVariant)
                        .frame(width: 42, height: 42)
                        .background(m.surfaceHigh)
                        .clipShape(Circle())
                }
                .buttonStyle(PressStyle())
            }

            Button(action: send) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(canSend ? m.onPrimary : m.onSurfaceVariant)
                    .frame(width: 42, height: 42)
                    .background(canSend ? m.primary : m.surfaceHigh)
                    .clipShape(Circle())
                    .scaleEffect(sendPulse ? 0.84 : (canSend ? 1 : 0.94))
                    .rotationEffect(.degrees(sendPulse ? 12 : 0))
            }
            .disabled(!canSend)
            .buttonStyle(PressStyle())
            .animation(.spring(response: 0.34, dampingFraction: 0.62), value: canSend)
            .animation(.spring(response: 0.26, dampingFraction: 0.55), value: sendPulse)
        }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 10)
        }
        .background(m.surface)
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: quoteDraft)
    }

    /// 附件菜单的条目：顺序和图标都照旧版，只是收进一张连体卡片里
    private var attachItems: [AttachItem] {
        [
            AttachItem(title: "表情", symbol: "face.smiling") { showEmoji = true },
            AttachItem(title: "相册", symbol: "photo") { showPhoto = true },
            AttachItem(title: "视频", symbol: "video") { showVideoPicker = true },
            AttachItem(title: "文件", symbol: "doc") { showFile = true },
            AttachItem(title: "语音", symbol: "mic") { showVoice = true },
            AttachItem(title: "红包", symbol: "yensign.circle") { showRed = true },
            AttachItem(title: "名片", symbol: "person.crop.rectangle") { showCardPicker = true },
        ]
    }

    /// 相册 / 视频选择器的统一出口：图、动图、视频各走各的
    private func send(_ picked: PickedMedia?) {
        guard let picked else { return }
        switch picked {
        case .image(let image):
            store.sendImage(image, to: chatID) { err in
                if let err { store.show(err) }
            }
        case .gif(let data, let size):
            store.sendGif(data, size: size, to: chatID) { err in
                if let err { store.show(err) }
            }
        case .video(let url, let size, let duration):
            store.sendVideo(url, size: size, duration: duration, to: chatID) { err in
                if let err { store.show(err) }
            }
        }
    }

    private var canSend: Bool {
        !TextClean.of(text).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func send() {
        guard canSend else { return }
        let body = text
        let draft = quoteDraft
        // 正文里还留着的 @昵称 才算数：退格删掉名字的，uid 也跟着丢掉
        let activeMentions = mentionUIDs.filter { uid in
            guard let n = mentionNames[uid], !n.isEmpty else { return false }
            return body.contains("@\(n)")
        }
        text = ""
        quoteDraft = nil
        mentionUIDs = []
        mentionNames = [:]
        lastText = ""
        followBottom = true
        backFloorSeq = 0
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        sendPulse = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { sendPulse = false }
        store.send(body, to: chatID, quote: draft, mentions: activeMentions)
    }

    // MARK: 艾特

    /// 选人面板挑中 / 长按头像：把「@昵称 」插到光标所在文本末尾。
    private func mentionUser(_ uid: Int, name: String) {
        let display = name.isEmpty ? store.displayName(uid) : name
        var base = text
        // 刚敲下的那个 @ 已经被面板“消费”了，替换掉它，别出现 @@
        if base.hasSuffix("@") { base.removeLast() }
        let needSpace = !base.isEmpty && !base.hasSuffix(" ") && !base.hasSuffix("\n")
        text = base + (needSpace ? " " : "") + "@\(display) "
        lastText = text
        mentionNames[uid] = display
        if !mentionUIDs.contains(uid) { mentionUIDs.append(uid) }
        if uid != Prefs.uid {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            store.show("已提醒 \(display) 查看")
        }
        showMention = false
    }

    /// 正文里的 @昵称 单独上色；确认真的是 @ 我时加粗并用主色。
    private func mentionBody(_ message: Message) -> Text {
        let raw = message.displayText.isEmpty ? " " : message.displayText
        let base = message.mine ? m.onPrimaryContainer : m.onSurface
        let ids = message.mentions
        guard isGroup, !ids.isEmpty, raw.contains("@") else {
            return Text(raw).font(.system(size: 15)).foregroundColor(base)
        }

        let myName = store.displayName(Prefs.uid)
        let atMe = ids.contains(Prefs.uid) && !myName.isEmpty

        var out = Text("")
        var buffer = ""
        var i = raw.startIndex
        while i < raw.endIndex {
            let ch = raw[i]
            if ch == "@" {
                var j = raw.index(after: i)
                var name = ""
                while j < raw.endIndex, !raw[j].isWhitespace, raw[j] != "@" {
                    name.append(raw[j])
                    j = raw.index(after: j)
                }
                if !name.isEmpty {
                    if !buffer.isEmpty {
                        out = out + Text(buffer).font(.system(size: 15)).foregroundColor(base)
                        buffer = ""
                    }
                    let mine = atMe && (name == myName || name.contains(myName))
                    out = out + Text("@\(name)")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(mine ? m.primary : m.primary.opacity(0.9))
                    i = j
                    continue
                }
            }
            buffer.append(ch)
            i = raw.index(after: i)
        }
        if !buffer.isEmpty {
            out = out + Text(buffer).font(.system(size: 15)).foregroundColor(base)
        }
        return out
    }

    /// 左滑 / 长按「引用」：把这条消息做成引用草稿
    private func quoteMessage(_ message: Message) {
        let who = message.mine
            ? (store.me.display.isEmpty ? "我" : store.me.display)
            : (message.senderName.isEmpty ? name(for: message.senderID) : message.senderName)
        var text = message.previewText
        if text.count > 120 { text = String(text.prefix(120)) + "…" }
        quoteDraft = QuoteInfo(name: who, text: text, uid: message.senderID,
                               id: message.id, type: message.quoteTypeName)
    }

    /// 引用块里显示的那行字：服务端有时把图片/语音引用的 text 抹成空，
    /// 先看本地有没有原消息，再按类型补占位，别落到「不可用」。
    private func quoteText(_ quote: QuoteInfo) -> String {
        let own = quote.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !own.isEmpty { return quote.text }
        if let seq = quote.seq, let local = list.first(where: { $0.seq == seq }) {
            let text = local.previewText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { return text }
        }
        let fallback = QuoteInfo.placeholder(type: quote.type)
        return fallback.isEmpty ? "引用的消息不在本机" : fallback
    }

    // MARK: 引用追溯

    /// 点引用块：能定位就滚过去闪三下；目标在更早的历史里就自动往前翻几页。
    private func jump(to quote: QuoteInfo, proxy: ScrollViewProxy) {
        guard let seq = quote.seq else {
            store.show("这条引用没带原消息位置，可能发自旧版本")
            return
        }
        if let target = list.first(where: { $0.seq == seq }) {
            reveal(target, proxy: proxy)
            return
        }
        if seq < (list.first?.seq ?? Int.max), store.hasMore[chatID] != false {
            seek(seq: seq, page: 0, proxy: proxy)
        } else {
            store.show("原消息不在当前会话里")
        }
    }

    /// 往前翻着找，最多 6 页，避免一条远古引用把整个历史拉下来
    private func seek(seq: Int, page: Int, proxy: ScrollViewProxy) {
        if let target = list.first(where: { $0.seq == seq }) {
            reveal(target, proxy: proxy)
            return
        }
        guard page < 6, store.hasMore[chatID] != false else {
            store.show("翻不到这条原消息了")
            return
        }
        store.loadOlder(chatID: chatID) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                self.seek(seq: seq, page: page + 1, proxy: proxy)
            }
        }
    }

    private func reveal(_ message: Message, proxy: ScrollViewProxy) {
        followBottom = false
        // 已经在历史里了，别让“回到底部”按钮挂着一条假的未读数
        backFloorSeq = list.last?.seq ?? 0
        jumping = true
        // LazyVStack 里目标行可能还没实例化，隔几拍重复滚，越滚越准
        for (i, delay) in [0.0, 0.14, 0.32].enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                withAnimation(.easeInOut(duration: i == 0 ? 0.3 : 0.2)) {
                    proxy.scrollTo(message.id, anchor: .center)
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { jumping = false }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        flash(message.seq)
    }

    /// 原消息高亮闪三下
    private func flash(_ seq: Int) {
        flashSeq = seq
        flashPulse = false
        withAnimation(.easeInOut(duration: 0.3).repeatCount(3, autoreverses: true)) {
            flashPulse = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            withAnimation(.easeOut(duration: 0.4)) { flashSeq = nil }
            flashPulse = false
        }
    }

    /// 记下刚到达的尾部消息，只给它播一次入场动画。
    /// 90 秒以外的历史消息不播，免得往上翻记录时满屏乱弹。
    private func markFreshTail() {
        guard let last = list.last, last.seq > 0 else { return }
        // 自己刚发的一定播；别人的只在对时（90 秒内）播
        guard last.mine || Date().timeIntervalSince(last.createdAt) < 90 else { return }
        freshSeqs.insert(last.seq)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            freshSeqs.remove(last.seq)
        }
    }

    /// 列表顶部：滚动到这里自动往前翻一页
    @ViewBuilder
    private func historyHeader(_ proxy: ScrollViewProxy) -> some View {
        Group {
            if store.hasMore[chatID] == false {
                Text("没有更早的消息了")
                    .font(.system(size: 10.5))
                    .foregroundColor(m.onSurfaceVariant.opacity(0.8))
            } else {
                HStack(spacing: 6) {
                    if store.loadingOlder[chatID] == true {
                        ProgressView().scaleEffect(0.65)
                        Text("正在加载更早的消息…")
                    } else {
                        Image(systemName: "arrow.up.circle")
                        Text("上滑加载更早的消息")
                    }
                    Text("") // 占位保持宽度稳定
                }
                .font(.system(size: 10.5))
                .foregroundColor(m.onSurfaceVariant)
                .onAppear {
                    let top = list.first?.id
                    store.loadOlder(chatID: chatID) {
                        // 只有用户自己滚到顶部看历史，才需要拿原顶部当锚点回填；
                        // 刚进会话时保持沉底，别把列表钉在上面。
                        guard !followBottom, let top else { return }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            proxy.scrollTo(top, anchor: .top)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .id("older-\(list.first?.seq ?? 0)")
    }

    /// 沉到底部：多点重试，避开 LazyVStack 布局未完成的那一瞬间
    private func stick(_ proxy: ScrollViewProxy, animated: Bool) {
        stickToken += 1
        let token = stickToken
        autoScrollUntil = Date().addingTimeInterval(1.2)
        let steps: [Double] = [0, 0.10, 0.30, 0.60]
        for (i, delay) in steps.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard token == stickToken, followBottom else { return }
                if animated && i == steps.count - 1 {
                    withAnimation(.easeOut(duration: 0.18)) {
                        proxy.scrollTo("bottom", anchor: .bottom)
                    }
                } else {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
        }
    }

    /// 下面还有多少条是离开底部之后才来的
    private var unseen: Int {
        guard backFloorSeq > 0 else { return 0 }
        return list.reduce(0) { $0 + ($1.seq > backFloorSeq ? 1 : 0) }
    }

    /// QQ 式“回到底部”悬浮按钮
    private func backToBottom(_ proxy: ScrollViewProxy) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            jumping = true
            withAnimation(.easeOut(duration: 0.16)) {
                followBottom = true
                backFloorSeq = 0
            }
            stick(proxy, animated: true)
            // 兜底：万一观察器没回调，1.4 秒后解除豁免
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { jumping = false }
        } label: {
            ZStack {
                Circle()
                    .fill(m.surfaceHighest)
                    .frame(width: 42, height: 42)
                    .shadow(color: Color.black.opacity(0.16), radius: 8, y: 3)

                Image(systemName: "chevron.down")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(m.primary)

                if unseen > 0 {
                    Text(unseen > 99 ? "99+" : "\(unseen)")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(m.onPrimary)
                        .padding(.horizontal, 5)
                        .frame(minWidth: 18, minHeight: 18)
                        .background(m.primary)
                        .clipShape(Capsule())
                        .offset(x: 17, y: -16)
                }
            }
            .frame(width: 42, height: 42)
        }
        .buttonStyle(PressStyle())
        .padding(.trailing, 14)
        .padding(.bottom, 14)
        .transition(.scale(scale: 0.6).combined(with: .opacity))
    }

    /// 长按菜单：所有消息类型统一入口，图片/语音/转发也能引用
    @ViewBuilder
    private func menu(_ message: Message) -> some View {
        Button {
            quoteMessage(message)
        } label: { Label("引用", systemImage: "text.quote") }

        Button {
            UIPasteboard.general.string = message.previewText
        } label: { Label("复制", systemImage: "doc.on.doc") }

        Button {
            forwarding = message
        } label: { Label("转发", systemImage: "arrowshape.turn.up.right") }

        if message.mine {
            Button {
                Task {
                    try? await Api.delete(chatID: message.chatID, seq: message.seq)
                    store.loadHistory(chatID: message.chatID)
                }
            } label: { Label("撤回", systemImage: "arrow.uturn.backward") }
        }
    }

    private func markRead() {
        let maxSeq = list.map { $0.seq }.max() ?? 0
        if maxSeq > 0 {
            Task { await Api.markRead(chatID: chatID, maxSeq: maxSeq) }
        } else {
            Task { await Api.markRead(chatID: chatID) }
        }
    }
}

/// 引用块：按下时底色加深、轻微回缩，明确“这块能点”
struct QuoteChipStyle: ButtonStyle {
    var accent: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(7)
            .background(accent.opacity(configuration.isPressed ? 0.18 : 0.08))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

// MARK: - 图片气泡

struct MessageImage: View {
    let chatID: Int
    let mediaID: Int
    var onTap: (String) -> Void

    @Environment(\.m3) private var m
    @State private var url = ""
    @State private var failed = false

    var body: some View {
        ZStack {
            if url.isEmpty {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(m.surfaceHigh)
                    .frame(width: 180, height: 130)
                    .overlay(
                        Group {
                            if failed {
                                Image(systemName: "exclamationmark.triangle")
                                    .foregroundColor(m.onSurfaceVariant)
                            } else {
                                ProgressView()
                            }
                        }
                    )
            } else {
                WebImage(url: url)
                    .frame(width: 200, height: 200)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }
        }
        .animation(.easeOut(duration: 0.26), value: url.isEmpty)
        .onAppear(perform: load)
        .onTapGesture { if !url.isEmpty { onTap(url) } }
    }

    private func load() {
        guard url.isEmpty else { return }
        Task {
            // 走统一解析：签名地址失败会退到带 token 的直连下载
            let link = await MediaResolver.shared.resolve(MediaRef.build(scope: chatID, mediaID: mediaID))
            await MainActor.run {
                url = link
                failed = link.isEmpty
            }
        }
    }
}

// MARK: - 视频气泡

/// 首帧 + 播放键 + 时长。点一下先去换签名地址，再交给全屏播放器
struct VideoBubble: View {
    let chatID: Int
    let mediaID: Int
    /// 官方的首帧缩略图 media_id（可能没有）
    var thumbMediaID: Int = 0
    /// body 里记的宽高，没有就等本地元数据
    var bodySize: CGSize? = nil
    let seconds: String
    let mine: Bool
    var onPlay: (String) -> Void

    @Environment(\.m3) private var m
    @State private var thumb: UIImage?
    @State private var loading = false

    private var ratio: CGFloat {
        let size = bodySize ?? VideoMetaStore.shared.size(mediaID: mediaID)
        if let size, size.width > 0, size.height > 0 {
            return min(max(size.height / size.width, 0.6), 1.5)
        }
        return 0.72
    }

    var body: some View {
        ZStack {
            if let thumb {
                Image(uiImage: thumb)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Rectangle().fill(m.surfaceHigh)
                    .overlay(
                        Image(systemName: "video")
                            .font(.system(size: 22))
                            .foregroundColor(m.onSurfaceVariant.opacity(0.55))
                    )
            }

            Color.black.opacity(0.16)

            Image(systemName: "play.fill")
                .font(.system(size: 19, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 46, height: 46)
                .background(Color.black.opacity(0.38))
                .clipShape(Circle())

            VStack {
                Spacer()
                HStack {
                    Spacer()
                    Text(seconds)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(Color.black.opacity(0.46))
                        .clipShape(Capsule())
                }
            }
            .padding(8)

            if loading {
                Color.black.opacity(0.28)
                ProgressView().progressViewStyle(CircularProgressViewStyle(tint: .white))
            }
        }
        .frame(width: 196, height: 196 * ratio)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onTapGesture(perform: play)
        .onAppear(perform: loadThumb)
    }

    private func loadThumb() {
        guard thumb == nil else { return }
        VideoThumbStore.shared.thumb(chatID: chatID, mediaID: mediaID,
                                     thumbMediaID: thumbMediaID) { image in
            if let image { self.thumb = image }
        }
    }

    private func play() {
        guard !loading else { return }
        loading = true
        Task {
            let link = await MediaResolver.shared.resolve(MediaRef.build(scope: chatID, mediaID: mediaID))
            await MainActor.run {
                loading = false
                if link.isEmpty {
                    return
                }
                onPlay(link)
            }
        }
    }
}

// MARK: - 动图气泡

/// GIF 不套气泡，透明底直接铺开，点开可以全屏看
struct GifBubble: View {
    let chatID: Int
    let mediaID: Int
    var onTap: (String) -> Void

    @Environment(\.m3) private var m
    @State private var link = ""

    var body: some View {
        ZStack {
            if link.isEmpty {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(m.surfaceHigh)
                    .frame(width: 150, height: 150)
                    .overlay(ProgressView())
            } else {
                GifImage(url: link)
                    .frame(width: 168, height: 168)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onAppear(perform: load)
        .onTapGesture { if !link.isEmpty { onTap(link) } }
    }

    private func load() {
        guard link.isEmpty else { return }
        Task {
            let real = await MediaResolver.shared.resolve(MediaRef.build(scope: chatID, mediaID: mediaID))
            await MainActor.run { link = real }
        }
    }
}

// MARK: - 表情贴纸

/// 表情也是图片消息，但不套气泡、不裁圆角，按透明贴纸显示
struct StickerBubble: View {
    let chatID: Int
    let mediaID: Int
    var onTap: (String) -> Void

    @Environment(\.m3) private var m
    @State private var url = ""
    @State private var failed = false

    private let side: CGFloat = 118

    var body: some View {
        ZStack {
            if url.isEmpty {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(m.surfaceHigh.opacity(0.5))
                    .frame(width: side, height: side)
                    .overlay(
                        Group {
                            if failed {
                                Image(systemName: "exclamationmark.triangle")
                                    .foregroundColor(m.onSurfaceVariant)
                            } else {
                                ProgressView()
                            }
                        }
                    )
            } else {
                WebImage(url: url, contentMode: .fit)
                    .frame(width: side, height: side)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: url.isEmpty)
        .onAppear(perform: load)
        .onTapGesture { if !url.isEmpty { onTap(url) } }
    }

    private func load() {
        guard url.isEmpty else { return }
        Task {
            let link = await MediaResolver.shared.resolve(MediaRef.build(scope: chatID, mediaID: mediaID))
            await MainActor.run {
                url = link
                failed = link.isEmpty
            }
        }
    }
}

// MARK: - 语音气泡

struct VoiceBubble: View {
    let chatID: Int
    let mediaID: Int
    let seconds: Int
    let text: String
    let mine: Bool

    @Environment(\.m3) private var m
    @State private var player: AVPlayer?
    @State private var playing = false

    var body: some View {
        Button(action: play) {
            HStack(spacing: 8) {
                Image(systemName: playing ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 18))
                Image(systemName: "waveform")
                    .font(.system(size: 13))
                Text("\(seconds)\"")
                    .font(.system(size: 12, weight: .medium))
                if !text.isEmpty {
                    Text(text)
                        .font(.system(size: 12.5))
                        .lineLimit(2)
                        .padding(.leading, 2)
                }
            }
            .foregroundColor(mine ? m.onPrimaryContainer : m.onSurface)
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .background(mine ? m.primaryContainer : m.surfaceHigh)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(PressStyle())
    }

    private func play() {
        if playing {
            player?.pause()
            playing = false
            return
        }
        Task {
            let link = await MediaResolver.shared.resolve(MediaRef.build(scope: chatID, mediaID: mediaID, kind: "voice"))
            guard let u = URL(string: link) else { return }
            await MainActor.run {
                let p = AVPlayer(url: u)
                player = p
                p.play()
                playing = true
                NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime,
                                                       object: p.currentItem, queue: .main) { _ in
                    playing = false
                }
            }
        }
    }
}

// MARK: - 文件气泡

struct FileBubble: View {
    let chatID: Int
    let mediaID: Int
    let name: String

    @Environment(\.m3) private var m
    @State private var busy = false
    @State private var sheet: URL?

    var body: some View {
        Button(action: download) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9).fill(m.tertiaryContainer).frame(width: 34, height: 34)
                    Image(systemName: "doc.fill").font(.system(size: 15)).foregroundColor(m.onTertiaryContainer)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(name.isEmpty ? "文件" : name)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundColor(m.onSurface)
                        .lineLimit(2)
                    Text(busy ? "下载中…" : "点击打开")
                        .font(.system(size: 10.5))
                        .foregroundColor(m.onSurfaceVariant)
                }
            }
            .padding(11)
            .frame(maxWidth: 230, alignment: .leading)
            .background(m.surfaceHigh)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .sheet(item: Binding(get: { sheet.map { URLRef(id: $0.absoluteString) } },
                             set: { _ in sheet = nil })) { ref in
            if let url = URL(string: ref.id) { ActivityView(items: [url]) }
        }
    }

    private func download() {
        guard !busy else { return }
        busy = true
        Task {
            let link = await MediaResolver.shared.resolve(MediaRef.build(scope: chatID, mediaID: mediaID))
            guard let remote = URL(string: link),
                  let (data, _) = try? await URLSession.shared.ocData(URLRequest(url: remote)) else {
                await MainActor.run { busy = false }
                return
            }
            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent(name.isEmpty ? "file_\(mediaID)" : name)
            try? data.write(to: tmp)
            await MainActor.run {
                busy = false
                sheet = tmp
            }
        }
    }
}

// MARK: - 辅助

struct ProfileTarget: Identifiable {
    let uid: Int
    var name: String = ""
    var avatar: String = ""
    var id: Int { uid }
}

struct PacketRef: Identifiable { let id: String }
struct URLRef: Identifiable { let id: String }

struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}


// MARK: - 左滑引用

/// 消息行左滑露出「引用」，松手超过阈值就进入引用草稿。
/// SwiftUI 的 swipeActions 只能在 List 里用，这里手势模拟一套。
struct SwipeToQuote<Content: View>: View {
    var onQuote: () -> Void
    @ViewBuilder var content: () -> Content

    @Environment(\.m3) private var m
    @State private var offset: CGFloat = 0
    @State private var armed = false

    private let trigger: CGFloat = 42
    private let maxPull: CGFloat = 82

    var body: some View {
        ZStack(alignment: .trailing) {
            if offset < -4 {
                HStack(spacing: 5) {
                    Image(systemName: "text.quote")
                        .font(.system(size: 14, weight: .bold))
                    if armed {
                        Text("松手引用")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                }
                .foregroundColor(m.primary)
                .padding(.trailing, 18)
                .opacity(Double(min(1, -offset / 40)))
            }

            content()
                .contentShape(Rectangle())
                .offset(x: offset)
                .simultaneousGesture(drag)
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .local)
            .onChanged { value in
                let dx = value.translation.width
                let dy = value.translation.height
                guard dx < 0, abs(dx) > abs(dy) * 1.35 else { return }
                offset = max(-maxPull, dx)
                armed = offset < -trigger
            }
            .onEnded { value in
                let dx = value.translation.width
                let dy = value.translation.height
                // 松手时手指可能已经回弹，用预测终点兜一下
                let predicted = value.predictedEndTranslation.width
                let reached = armed || offset < -trigger || predicted < -(trigger + 20)
                if reached, dx < 0, abs(dx) > abs(dy) {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    onQuote()
                }
                armed = false
                withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) { offset = 0 }
            }
    }
}


// MARK: - 滚动位置观察

/// SwiftUI 的 ScrollView 拿不到 contentOffset，手势又容易被滚动吞掉。
/// 这里挂一个透明探针，顺着 superview 找到底层的 UIScrollView，
/// 直接观察 offset / contentSize，回调「距离底部还有多远」。
struct ScrollBottomObserver: UIViewRepresentable {
    /// (距离底部, 这次变化是不是用户拖动造成的)
    var onScroll: (CGFloat, Bool) -> Void
    var onUserPan: (() -> Void)? = nil

    func makeUIView(context: Context) -> ProbeView {
        let v = ProbeView()
        v.onScroll = onScroll
        v.onUserPan = onUserPan
        return v
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.onScroll = onScroll
        uiView.onUserPan = onUserPan
    }

    final class ProbeView: UIView {
        var onScroll: ((CGFloat, Bool) -> Void)?
        var onUserPan: (() -> Void)?
        private weak var scroll: UIScrollView?
        private var offsetToken: NSKeyValueObservation?
        private var sizeToken: NSKeyValueObservation?
        private var dragging = false
        private var lastOffset: CGFloat = -1
        private var lastSize: CGFloat = -1

        override func didMoveToWindow() {
            super.didMoveToWindow()
            attach()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            if scroll == nil { attach() }
        }

        private func attach() {
            guard scroll == nil, let sv = findScrollView() else { return }
            scroll = sv
            offsetToken = sv.observe(\.contentOffset, options: [.new]) { [weak self] sv, _ in
                self?.report(sv)
            }
            sizeToken = sv.observe(\.contentSize, options: [.new]) { [weak self] sv, _ in
                self?.report(sv)
            }
            sv.panGestureRecognizer.addTarget(self, action: #selector(pan(_:)))
            report(sv)
        }

        private func findScrollView() -> UIScrollView? {
            var view: UIView? = superview
            while let v = view {
                if let sv = v as? UIScrollView { return sv }
                view = v.superview
            }
            return nil
        }

        @objc private func pan(_ g: UIPanGestureRecognizer) {
            switch g.state {
            case .began:
                if let onUserPan { DispatchQueue.main.async { onUserPan() } }
            default:
                break
            }
        }

        private func report(_ sv: UIScrollView) {
            let inset = sv.adjustedContentInset
            let visible = sv.bounds.height - inset.top - inset.bottom
            guard visible > 0 else { return }
            let offset = sv.contentOffset.y + inset.top
            let content = sv.contentSize.height
            let distance = max(0, content - offset - visible)

            // 内容高度变化（图片加载完）会改变距离，但那不是用户在滚
            let moved = lastOffset >= 0 && abs(offset - lastOffset) > 0.5
            lastOffset = offset
            lastSize = content

            // 一律异步回调，避免 "Modifying state during view update"
            DispatchQueue.main.async { [weak self] in self?.onScroll?(distance, moved) }
        }
    }
}
