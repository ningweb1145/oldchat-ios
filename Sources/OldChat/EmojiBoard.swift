import SwiftUI
import UIKit

// MARK: - 聊天里的表情面板

/// 从输入栏「+ → 表情」进来。两页：我的（本机收藏，可直接发）、广场（挑喜欢的收藏）。
struct EmojiBoard: View {
    let chatID: Int

    @EnvironmentObject private var store: Store
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m
    @ObservedObject private var book = EmojiBook.shared

    @State private var tab = 0
    @State private var plaza: [EmojiItem] = []
    @State private var q = ""
    @State private var loading = false
    @State private var errorText = ""
    @State private var showPhoto = false
    @State private var sendingID: String?
    @State private var pendingDelete: SavedEmoji?
    @State private var preview: EmojiItem?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 4)

    var body: some View {
        NavigationView {
            VStack(spacing: 12) {
                Picker("", selection: $tab) {
                    Text("我的").tag(0)
                    Text("表情广场").tag(1)
                }
                .pickerStyle(SegmentedPickerStyle())
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .onChange(of: tab) { value in
                    if value == 1 && plaza.isEmpty && !loading { loadPlaza() }
                }

                if tab == 0 { mine } else { plazaView }
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("表情", displayMode: .inline)
            .navigationBarItems(
                leading: Button("关闭") { presentation.wrappedValue.dismiss() },
                trailing: AnyView(tab == 0
                    ? AnyView(Button { showPhoto = true } label: {
                        Label("添加", systemImage: "plus")
                    })
                    : AnyView(Button { loadPlaza() } label: {
                        Image(systemName: "arrow.clockwise")
                    })))
            .alert(item: $pendingDelete) { emoji in
                Alert(title: Text("删除这个表情？"),
                      message: Text("只删本机收藏，广场里的原图不受影响"),
                      primaryButton: .destructive(Text("删除")) {
                          book.remove(emoji)
                          store.show("已删除")
                      },
                      secondaryButton: .cancel(Text("取消")))
            }
        }
        .onAppear {
            // 只在需要时才打广场接口，进来先看自己的
            if tab == 1 { loadPlaza() }
        }
    }

    // MARK: 我的

    private var mine: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    showPhoto = true
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "plus.circle.fill").font(.system(size: 15, weight: .semibold))
                        Text("从相册添加表情").font(.system(size: 13.5, weight: .semibold))
                        Spacer(minLength: 0)
                        Text("\(book.items.count) 个").font(.system(size: 11.5))
                            .foregroundColor(m.onSurfaceVariant)
                    }
                    .foregroundColor(m.onSecondaryContainer)
                    .padding(.horizontal, 14)
                    .frame(height: 44)
                    .background(m.secondaryContainer)
                    .clipShape(RoundedRectangle(cornerRadius: M3Shape.medium, style: .continuous))
                }
                .buttonStyle(PressStyle())

                if book.items.isEmpty {
                    EmptyHint(icon: "face.smiling",
                              text: "还没有收藏的表情\n从相册加一张，或者去广场挑几个",
                              actionTitle: "去表情广场",
                              action: { tab = 1; loadPlaza() })
                        .padding(.top, 18)
                } else {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(book.items) { emoji in
                            emojiCell(emoji)
                        }
                    }
                }

                Text("长按可删除；表情存在本机，换设备需要重新收藏")
                    .font(.system(size: 10.5))
                    .foregroundColor(m.onSurfaceVariant)
                    .padding(.top, 2)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .sheet(isPresented: $showPhoto) {
            ImagePicker { image in
                if let image { addFromAlbum(image) }
            }
        }
    }

    private func emojiCell(_ emoji: SavedEmoji) -> some View {
        Button {
            send(emoji)
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(m.surfaceHigh)
                if let img = book.image(for: emoji) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFit()
                        .padding(8)
                } else {
                    Image(systemName: "photo")
                        .font(.system(size: 20))
                        .foregroundColor(m.onSurfaceVariant)
                }
                if sendingID == emoji.id {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(m.surface.opacity(0.72))
                    ProgressView()
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(m.outlineVariant.opacity(0.6), lineWidth: 0.8)
            )
        }
        .buttonStyle(PressStyle())
        .contextMenu {
            Button {
                UIPasteboard.general.image = book.image(for: emoji)
            } label: { Label("复制图片", systemImage: "doc.on.doc") }
            Button {
                pendingDelete = emoji
            } label: { Label("删除", systemImage: "trash") }
        }
    }

    private func send(_ emoji: SavedEmoji) {
        guard sendingID == nil else { return }
        sendingID = emoji.id
        store.sendSticker(emoji, to: chatID) { error in
            sendingID = nil
            if let error {
                store.show(error)
            } else {
                presentation.wrappedValue.dismiss()
            }
        }
    }

    private func addFromAlbum(_ image: UIImage) {
        if let saved = book.add(image: image, name: "本地表情") {
            store.show("已保存到我的表情")
            // 后台补一次上传，下次发送就不用再传
            warmUp(saved)
        } else {
            store.show("保存失败，换个图片试试")
        }
    }

    /// 先在后台传好拿 media_id，发送时直接复用；失败也不影响，发送时会再传
    private func warmUp(_ emoji: SavedEmoji) {
        guard emoji.mediaID == 0, let img = book.image(for: emoji),
              let data = img.pngData() ?? img.jpegData(compressionQuality: 0.92) else { return }
        Task {
            if let id = try? await Api.upload(data,
                                              mime: data.count > 8 && data[0] == 0x89 ? "image/png" : "image/jpeg",
                                              filename: "emoji_\(emoji.id).png") {
                await MainActor.run { book.updateMediaID(id: emoji.id, mediaID: id) }
            }
        }
    }

    // MARK: 广场

    private var plazaView: some View {
        VStack(spacing: 10) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundColor(m.onSurfaceVariant)
                TextField("搜索表情", text: $q, onCommit: loadPlaza)
                    .font(.system(size: 14.5))
                if !q.isEmpty {
                    Button { q = ""; loadPlaza() } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(m.onSurfaceVariant)
                    }
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 42)
            .background(m.surfaceHigh)
            .clipShape(Capsule())
            .padding(.horizontal, 16)

            if !errorText.isEmpty {
                Text(errorText).font(.system(size: 12)).foregroundColor(m.error)
            }

            ScrollView {
                if loading {
                    ProgressView().padding(.top, 50)
                } else if plaza.isEmpty {
                    EmptyHint(icon: "face.smiling", text: "广场里还没有表情")
                        .padding(.top, 30)
                } else {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(plaza) { item in
                            Button {
                                preview = item
                            } label: {
                                ZStack(alignment: .topTrailing) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(m.surfaceHigh)
                                        EmojiTile(item: item)
                                            .padding(8)
                                    }
                                    .aspectRatio(1, contentMode: .fit)
                                    .frame(maxWidth: .infinity)

                                    if book.isSaved(mediaID: item.mediaID, remote: item.url) {
                                        Image(systemName: "bookmark.fill")
                                            .font(.system(size: 9))
                                            .foregroundColor(m.onPrimary)
                                            .padding(5)
                                            .background(m.primary)
                                            .clipShape(Circle())
                                            .padding(3)
                                    }
                                }
                            }
                            .buttonStyle(PressStyle())
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
        }
        .sheet(item: $preview) { item in
            EmojiPreviewSheet(item: item)
        }
    }

    private func loadPlaza() {
        guard !loading else { return }
        loading = true
        errorText = ""
        let query = q.trimmingCharacters(in: .whitespaces)
        Task {
            do {
                let list = try await Api.emojiPlaza(q: query)
                await MainActor.run { plaza = list; loading = false }
            } catch {
                await MainActor.run {
                    loading = false
                    errorText = error.localizedDescription
                }
            }
        }
    }
}
