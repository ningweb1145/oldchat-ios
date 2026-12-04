import SwiftUI
import UIKit

// MARK: - 表情广场

struct EmojiView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var items: [EmojiItem] = []
    @State private var q = ""
    @State private var loading = true
    @State private var error = ""
    @State private var showPhoto = false
    @State private var publishing = false
    @State private var preview: EmojiItem?

    var body: some View {
        NavigationView {
            VStack(spacing: 10) {
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass").foregroundColor(m.onSurfaceVariant)
                    TextField("搜索表情", text: $q, onCommit: load)
                        .font(.system(size: 14.5))
                    Button { load() } label: {
                        Image(systemName: "arrow.clockwise").foregroundColor(m.primary)
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(m.surfaceHigh)
                .clipShape(Capsule())
                .padding(.horizontal, 16)

                if !error.isEmpty {
                    Text(error).font(.system(size: 12)).foregroundColor(m.error)
                }

                ScrollView {
                    if loading {
                        ProgressView().padding(.top, 40)
                    } else if items.isEmpty {
                        EmptyHint(icon: "face.smiling", text: "广场里还没有表情")
                    } else {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                            ForEach(items) { item in
                                Button {
                                    preview = item
                                } label: {
                                    EmojiTile(item: item)
                                        .aspectRatio(1, contentMode: .fit)
                                        .frame(maxWidth: .infinity)
                                        .background(m.surfaceHigh)
                                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                }
                                .buttonStyle(PressStyle())
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 20)
                    }
                }

                HStack {
                    M3Button(title: publishing ? "发布中…" : "发布表情", icon: "plus", kind: .tonal,
                             enabled: !publishing) { showPhoto = true }
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("表情广场", displayMode: .inline)
            .navigationBarItems(trailing: Button("关闭") { presentation.wrappedValue.dismiss() })
            .sheet(isPresented: $showPhoto) {
                ImagePicker { image in
                    if let image { publish(image) }
                }
            }
            .sheet(item: $preview) { item in
                EmojiPreviewSheet(item: item)
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        loading = true
        error = ""
        Task {
            do {
                let list = try await Api.emojiPlaza(q: q.trimmingCharacters(in: .whitespaces))
                await MainActor.run { items = list; loading = false }
            } catch {
                await MainActor.run { loading = false; self.error = error.localizedDescription }
            }
        }
    }

    private func publish(_ image: UIImage) {
        publishing = true
        Task {
            do {
                guard let data = image.jpegData(compressionQuality: 0.85) else { return }
                let id = try await Api.upload(data, mime: "image/jpeg",
                                              filename: "emoji_\(Int(Date().timeIntervalSince1970)).jpg")
                try await Api.publishEmoji(mediaID: id)
                await load()
                await MainActor.run { publishing = false; store.show("已发布到表情广场") }
            } catch {
                await MainActor.run { publishing = false; store.show(error.localizedDescription) }
            }
        }
    }
}

struct EmojiTile: View {
    let item: EmojiItem
    @Environment(\.m3) private var m
    @State private var url = ""

    var body: some View {
        Group {
            if !url.isEmpty {
                WebImage(url: url, contentMode: .fit)
            } else {
                Image(systemName: "face.smiling")
                    .font(.system(size: 24))
                    .foregroundColor(m.onSurfaceVariant)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        if !item.url.isEmpty { url = item.url; return }
        guard item.mediaID > 0 else { return }
        Task {
            let link = await MediaResolver.shared.resolve(MediaRef.build(scope: 0, mediaID: item.mediaID))
            await MainActor.run { url = link }
        }
    }
}

struct EmojiPreviewSheet: View {
    let item: EmojiItem
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m
    @ObservedObject private var book = EmojiBook.shared
    @State private var url = ""
    @State private var saving = false
    @State private var saved = false
    @State private var err = ""

    var body: some View {
        NavigationView {
            VStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 20).fill(m.surfaceHigh).frame(width: 200, height: 200)
                    if url.isEmpty {
                        ProgressView()
                    } else {
                        WebImage(url: url, contentMode: .fit).frame(width: 180, height: 180)
                    }
                }
                if !item.name.isEmpty {
                    Text(item.name).font(.system(size: 15, weight: .medium)).foregroundColor(m.onSurface)
                }

                M3Button(title: saved ? "已收藏" : (saving ? "保存中…" : "收藏到我的表情"),
                         icon: saved ? "checkmark" : "bookmark",
                         kind: saved ? .tonal : .filled,
                         enabled: !saving && !saved) {
                    save()
                }
                Text("图片会下载到本机，之后没网也能发")
                    .font(.system(size: 11))
                    .foregroundColor(m.onSurfaceVariant)
                if !err.isEmpty {
                    Text(err)
                        .font(.system(size: 12))
                        .foregroundColor(m.error)
                        .multilineTextAlignment(.center)
                }
                Spacer()
            }
            .padding(20)
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("表情", displayMode: .inline)
            .navigationBarItems(trailing: Button("关闭") { presentation.wrappedValue.dismiss() })
        }
        .onAppear {
            saved = book.isSaved(mediaID: item.mediaID, remote: item.url)
            if !item.url.isEmpty { url = item.url; return }
            guard item.mediaID > 0 else { return }
            Task {
                let link = await MediaResolver.shared.resolve(MediaRef.build(scope: 0, mediaID: item.mediaID))
                await MainActor.run { url = link }
            }
        }
    }

    private func save() {
        guard !saving else { return }
        saving = true
        Task {
            do {
                _ = try await book.addFromPlaza(item)
                await MainActor.run {
                    saving = false
                    saved = true
                    err = ""
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                }
            } catch {
                await MainActor.run {
                    saving = false
                    err = error.localizedDescription
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                }
            }
        }
    }
}

// MARK: - 主题市场

struct ThemeMarketView: View {
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var items: [ThemeItem] = []
    @State private var q = ""
    @State private var sort = "new"
    @State private var mineOnly = false
    @State private var loading = true
    @State private var error = ""
    @State private var downloading = 0
    @State private var showZipPicker = false
    @State private var publishTarget: URL?
    @State private var shareItem: URLRef?

    var body: some View {
        NavigationView {
            VStack(spacing: 10) {
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass").foregroundColor(m.onSurfaceVariant)
                    TextField("搜索主题", text: $q, onCommit: load).font(.system(size: 14.5))
                    if loading { ProgressView() }
                }
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(m.surfaceHigh)
                .clipShape(Capsule())
                .padding(.horizontal, 16)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        M3Chip(title: "最新", icon: "sparkles", selected: sort == "new") { sort = "new"; load() }
                        M3Chip(title: "热门", icon: "flame", selected: sort == "hot") { sort = "hot"; load() }
                        M3Chip(title: "我的", icon: "person", selected: mineOnly) { mineOnly.toggle(); load() }
                    }
                    .padding(.horizontal, 16)
                }

                if !error.isEmpty {
                    Text(error).font(.system(size: 12)).foregroundColor(m.error).padding(.horizontal, 16)
                }

                ScrollView {
                    LazyVStack(spacing: 8) {
                        if !loading && items.isEmpty {
                            EmptyHint(icon: "paintpalette", text: "还没有主题")
                        }
                        ForEach(items) { item in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 10) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 12).fill(m.tertiaryContainer)
                                            .frame(width: 44, height: 44)
                                        Image(systemName: "paintpalette.fill")
                                            .foregroundColor(m.onTertiaryContainer)
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.name.isEmpty ? "主题 \(item.id)" : item.name)
                                            .font(.system(size: 14.5, weight: .semibold))
                                            .foregroundColor(m.onSurface)
                                        Text("\(item.ownerName.isEmpty ? "匿名" : item.ownerName) · \(item.downloads) 次下载 · \(Fmt.fileSize(item.zipSize))")
                                            .font(.system(size: 10.5))
                                            .foregroundColor(m.onSurfaceVariant)
                                    }
                                    Spacer()
                                    if item.mine {
                                        Menu {
                                            Button { remove(item) } label: { Label("删除", systemImage: "trash") }
                                        } label: {
                                            Image(systemName: "ellipsis").foregroundColor(m.onSurfaceVariant)
                                                .frame(width: 30, height: 30)
                                        }
                                    }
                                }
                                if !item.desc.isEmpty {
                                    Text(item.desc)
                                        .font(.system(size: 12))
                                        .foregroundColor(m.onSurfaceVariant)
                                        .lineLimit(2)
                                }
                                HStack(spacing: 8) {
                                    if !item.style.isEmpty {
                                        Text(item.style)
                                            .font(.system(size: 10.5, weight: .medium))
                                            .foregroundColor(m.onSecondaryContainer)
                                            .padding(.horizontal, 8).padding(.vertical, 2)
                                            .background(m.secondaryContainer).clipShape(Capsule())
                                    }
                                    Spacer()
                                    M3Button(title: downloading == item.id ? "下载中…" : "下载",
                                             icon: "arrow.down.circle", kind: .tonal,
                                             enabled: downloading != item.id) {
                                        download(item)
                                    }
                                }
                            }
                            .padding(12)
                            .m3Card(m)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }

                HStack {
                    M3Button(title: "发布主题包", icon: "square.and.arrow.up", kind: .tonal) {
                        showZipPicker = true
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("主题市场", displayMode: .inline)
            .navigationBarItems(trailing: Button("关闭") { presentation.wrappedValue.dismiss() })
            .sheet(isPresented: $showZipPicker) {
                DocumentPicker { url in
                    publishTarget = url
                }
            }
            .sheet(item: Binding(get: { publishTarget.map { URLRef(id: $0.absoluteString) } },
                                 set: { publishTarget = $0.flatMap { URL(string: $0.id) } })) { ref in
                if let url = URL(string: ref.id) {
                    PublishThemeSheet(fileURL: url) { load() }
                }
            }
            .sheet(item: $shareItem) { ref in
                if let url = URL(string: ref.id) { ActivityView(items: [url]) }
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        loading = true
        error = ""
        Task {
            do {
                let list = try await Api.themeMarket(q: q.trimmingCharacters(in: .whitespaces),
                                                     sort: sort, mine: mineOnly)
                await MainActor.run { items = list; loading = false }
            } catch {
                await MainActor.run { loading = false; self.error = error.localizedDescription }
            }
        }
    }

    private func download(_ item: ThemeItem) {
        downloading = item.id
        Task {
            do {
                let file = try await Api.saveThemeZip(item)
                await MainActor.run {
                    downloading = 0
                    shareItem = URLRef(id: file.absoluteString)
                }
            } catch {
                await MainActor.run { downloading = 0; self.error = error.localizedDescription }
            }
        }
    }

    private func remove(_ item: ThemeItem) {
        Task {
            do {
                try await Api.deleteTheme(themeID: item.id)
                await load()
            } catch {
                await MainActor.run { self.error = error.localizedDescription }
            }
        }
    }
}

struct PublishThemeSheet: View {
    let fileURL: URL
    var onDone: (() -> Void)?

    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var name = ""
    @State private var desc = ""
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        NavigationView {
            VStack(spacing: 14) {
                Text(fileURL.lastPathComponent)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(m.onSurfaceVariant)
                    .frame(maxWidth: .infinity, alignment: .leading)
                M3Field(label: "主题名称", text: $name, placeholder: "给主题起个名字", icon: "textformat")
                M3Field(label: "简介", text: $desc, placeholder: "选填", icon: "text.alignleft")
                if !error.isEmpty {
                    Text(error).font(.system(size: 12)).foregroundColor(m.error)
                }
                M3Button(title: busy ? "上传中…" : "上传并发布", icon: "arrow.up.circle", fullWidth: true, enabled: !busy) {
                    publish()
                }
                Spacer()
            }
            .padding(18)
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("发布主题", displayMode: .inline)
            .navigationBarItems(leading: Button("取消") { presentation.wrappedValue.dismiss() })
        }
    }

    private func publish() {
        busy = true
        error = ""
        Task {
            do {
                let scoped = fileURL.startAccessingSecurityScopedResource()
                let data = try Data(contentsOf: fileURL)
                if scoped { fileURL.stopAccessingSecurityScopedResource() }
                let media = try await Api.upload(data, mime: "application/zip",
                                                 filename: fileURL.lastPathComponent)
                try await Api.publishTheme(zipMediaID: media,
                                           name: name.isEmpty ? fileURL.deletingPathExtension().lastPathComponent : name,
                                           description: desc)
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
