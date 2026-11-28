import SwiftUI
import UIKit

struct DiscoverView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.m3) private var m

    @State private var showEmoji = false

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("发现")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundColor(m.onSurface)
                    Text("朋友圈、表情广场")
                        .font(.system(size: 11.5))
                        .foregroundColor(m.onSurfaceVariant)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 10)

                ScrollView {
                    VStack(spacing: 12) {
                        NavigationLink(destination: MomentsView()) {
                            entry(icon: "photo.on.rectangle.angled", title: "朋友圈",
                                  subtitle: "看看大家在聊什么", tint: m.primary)
                        }
                        .buttonStyle(PressStyle())

                        Button { showEmoji = true } label: {
                            entry(icon: "face.smiling", title: "表情广场",
                                  subtitle: "发布、收藏聊天里的小图", tint: m.tertiary)
                        }
                        .buttonStyle(PressStyle())

                        if !store.moments.isEmpty {
                            HStack {
                                Text("最近动态")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(m.onSurfaceVariant)
                                Spacer()
                            }
                            .padding(.top, 4)

                            ForEach(store.moments.prefix(3)) { moment in
                                NavigationLink(destination: MomentsView()) {
                                    HStack(spacing: 10) {
                                        Avatar(title: moment.name.isEmpty ? "?" : String(moment.name.prefix(1)),
                                               tint: Palette.forID(moment.uid), size: 36, url: moment.avatar)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(moment.name.isEmpty ? "用户\(moment.uid)" : moment.name)
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundColor(m.onSurface)
                                            Text(moment.body.isEmpty ? "[图片]" : moment.body)
                                                .font(.system(size: 12))
                                                .foregroundColor(m.onSurfaceVariant)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        Text(Fmt.moment(moment.createdAt))
                                            .font(.system(size: 10))
                                            .foregroundColor(m.onSurfaceVariant)
                                    }
                                    .padding(12)
                                    .m3Card(m)
                                }
                                .buttonStyle(PressStyle())
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 110)
                }
            }
            .navigationBarHidden(true)
        .nativeSwipeBack()
            .sheet(isPresented: $showEmoji) { EmojiView().environmentObject(store) }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .onAppear {
            Task { if store.moments.isEmpty { await store.loadMoments() } }
        }
    }

    private func entry(icon: String, title: String, subtitle: String, tint: Color) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(tint.opacity(0.16))
                    .frame(width: 50, height: 50)
                Image(systemName: icon)
                    .font(.system(size: 21, weight: .medium))
                    .foregroundColor(tint)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 15.5, weight: .semibold)).foregroundColor(m.onSurface)
                Text(subtitle).font(.system(size: 11.5)).foregroundColor(m.onSurfaceVariant)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(m.onSurfaceVariant.opacity(0.7))
        }
        .padding(13)
        .m3Card(m)
    }
}

// MARK: - 朋友圈

struct MomentsView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.m3) private var m

    @State private var showCompose = false
    @State private var commentTarget: Moment?

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            m.surface.ignoresSafeArea()

            ScrollView {
                LazyVStack(spacing: 10) {
                    if store.moments.isEmpty {
                        EmptyHint(icon: "photo.on.rectangle.angled",
                                  text: store.momentsError.isEmpty ? "还没有动态\n发一条，让朋友看看" : store.momentsError,
                                  actionTitle: "发朋友圈",
                                  action: { showCompose = true })
                    } else {
                        ForEach(store.moments) { moment in
                            MomentCard(moment: moment) {
                                commentTarget = moment
                            }
                            .environmentObject(store)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 110)
            }
            .refreshableCompat { await store.loadMoments() }

            M3FAB(icon: "square.and.pencil", label: "发动态") { showCompose = true }
                .padding(.trailing, 20)
                .padding(.bottom, 92)
        }
        .navigationBarTitle("朋友圈", displayMode: .inline)
        .sheet(isPresented: $showCompose) {
            ComposeMomentView().environmentObject(store)
        }
        .sheet(item: $commentTarget) { moment in
            CommentSheet(moment: moment).environmentObject(store)
        }
        .onAppear {
            Task { await store.loadMoments() }
        }
    }
}

struct MomentCard: View {
    let moment: Moment
    var onComment: () -> Void

    @EnvironmentObject private var store: Store
    @Environment(\.m3) private var m
    @State private var showDelete = false
    @State private var viewer: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                Avatar(title: moment.name.isEmpty ? "?" : String(moment.name.prefix(1)),
                       tint: Palette.forID(moment.uid), size: 40, url: moment.avatar)
                VStack(alignment: .leading, spacing: 1) {
                    Text(moment.name.isEmpty ? "用户\(moment.uid)" : moment.name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(m.onSurface)
                    Text(Fmt.moment(moment.createdAt))
                        .font(.system(size: 10.5))
                        .foregroundColor(m.onSurfaceVariant)
                }
                Spacer()
                Menu {
                    Button { onComment() } label: { Label("评论", systemImage: "text.bubble") }
                    Button { UIPasteboard.general.string = moment.body } label: {
                        Label("复制文字", systemImage: "doc.on.doc")
                    }
                    if moment.canDelete {
                        Button { showDelete = true } label: { Label("删除", systemImage: "trash") }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(m.onSurfaceVariant)
                        .frame(width: 30, height: 30)
                }
            }

            if !moment.body.isEmpty {
                Text(moment.body)
                    .font(.system(size: 14.5))
                    .foregroundColor(m.onSurface)
                    .fixedSize(horizontal: false, vertical: true)
            }

            MomentImages(moment: moment) { url in viewer = url }

            HStack(spacing: 18) {
                Button {
                    store.like(moment)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: moment.liked ? "heart.fill" : "heart")
                            .foregroundColor(moment.liked ? m.error : m.onSurfaceVariant)
                        Text(moment.likeCount > 0 ? "\(moment.likeCount)" : "赞")
                            .foregroundColor(m.onSurfaceVariant)
                    }
                    .font(.system(size: 12.5, weight: .medium))
                }
                .buttonStyle(PressStyle())

                Button(action: onComment) {
                    HStack(spacing: 5) {
                        Image(systemName: "text.bubble")
                        Text(moment.comments.isEmpty ? "评论" : "\(moment.comments.count)")
                    }
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(m.onSurfaceVariant)
                }
                .buttonStyle(PressStyle())

                Spacer()
            }

            if !moment.comments.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(moment.comments) { c in
                        HStack(alignment: .top, spacing: 4) {
                            Text(c.name.isEmpty ? "用户\(c.uid)" : c.name)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(m.primary)
                            Text(c.body)
                                .font(.system(size: 11.5))
                                .foregroundColor(m.onSurface)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(m.surfaceHighest)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(13)
        .m3Card(m)
        .alert(isPresented: $showDelete) {
            Alert(title: Text("删除这条动态？"),
                  primaryButton: .destructive(Text("删除")) { store.deleteMoment(moment) },
                  secondaryButton: .cancel(Text("取消")))
        }
        .fullScreenCover(item: Binding(get: { viewer.map { URLRef(id: $0) } },
                                       set: { viewer = $0?.id })) { ref in
            ImageViewer(url: ref.id)
        }
    }
}

struct MomentImages: View {
    let moment: Moment
    var onTap: (String) -> Void

    @Environment(\.m3) private var m
    @State private var urls: [String] = []

    private var ids: [Int] { moment.mediaIDs }

    private var hasImages: Bool { !moment.images.isEmpty || !moment.mediaIDs.isEmpty }

    /// 服务端给的是 ocmedia 引用 / 相对路径 / media_id，三种都要能落到图片上
    private var refs: [String] {
        var out: [String] = []
        for url in moment.images where !url.isEmpty { out.append(url) }
        if out.isEmpty {
            out = ids.map { MediaRef.build(scope: 0, mediaID: $0) }
        }
        return out
    }

    var body: some View {
        Group {
            if urls.isEmpty && hasImages {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(m.surfaceHighest)
                    .frame(height: 120)
                    .overlay(
                        ProgressView().scaleEffect(0.8)
                    )
            } else if !urls.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: urls.count == 1 ? 1 : 3),
                          spacing: 5) {
                    ForEach(Array(urls.enumerated()), id: \.offset) { _, url in
                        WebImage(url: url)
                            .frame(height: urls.count == 1 ? 180 : 92)
                            .frame(maxWidth: .infinity)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .onTapGesture { onTap(url) }
                    }
                }
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        let targets = refs
        guard !targets.isEmpty else { return }
        if !moment.images.isEmpty, moment.images == targets {
            // 已经是 http 地址的先用上，别等换址
            urls = targets
        }
        Task {
            // 批量换签名地址（scope 0 = 公共媒体），失败会退到带 token 直连
            await MediaResolver.shared.prefetch(targets)
            var out: [String] = []
            for ref in targets {
                let real = await MediaResolver.shared.resolve(ref)
                out.append(real.isEmpty ? ref : real)
            }
            await MainActor.run { urls = out }
        }
    }
}

struct ComposeMomentView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var text = ""
    @State private var images: [UIImage] = []
    @State private var showPicker = false
    @State private var posting = false
    @State private var error = ""

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    TextEditor(text: $text)
                        .font(.system(size: 15))
                        .frame(minHeight: 130)
                        .padding(10)
                        .background(m.surfaceHigh)
                        .clipShape(RoundedRectangle(cornerRadius: M3Shape.medium, style: .continuous))

                    if !images.isEmpty {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                            ForEach(Array(images.enumerated()), id: \.offset) { idx, image in
                                Image(uiImage: image)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(height: 92)
                                    .frame(maxWidth: .infinity)
                                    .clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(
                                        Button {
                                            images.remove(at: idx)
                                        } label: {
                                            Image(systemName: "xmark.circle.fill")
                                                .foregroundColor(.white)
                                                .padding(4)
                                        }, alignment: .topTrailing)
                            }
                        }
                    }

                    Button { showPicker = true } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "photo.badge.plus")
                            Text(images.isEmpty ? "添加图片" : "再加几张")
                        }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(m.primary)
                        .padding(.vertical, 8)
                    }

                    if !error.isEmpty {
                        Text(error).font(.system(size: 12)).foregroundColor(m.error)
                    }
                }
                .padding(16)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("发朋友圈", displayMode: .inline)
            .navigationBarItems(
                leading: Button("取消") { presentation.wrappedValue.dismiss() },
                trailing: Button(posting ? "发布中…" : "发布") { post() }
                    .disabled(posting || (text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && images.isEmpty))
            )
        }
        .sheet(isPresented: $showPicker) {
            MultiImagePicker { picked in
                images = Array((images + picked).prefix(9))
            }
        }
    }

    private func post() {
        posting = true
        error = ""
        store.postMoment(text.trimmingCharacters(in: .whitespacesAndNewlines), images: images) { err in
            posting = false
            if let err {
                error = err
            } else {
                presentation.wrappedValue.dismiss()
            }
        }
    }
}

struct CommentSheet: View {
    let moment: Moment

    @EnvironmentObject private var store: Store
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var text = ""
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        NavigationView {
            VStack(spacing: 12) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 9) {
                        Text(moment.body)
                            .font(.system(size: 14))
                            .foregroundColor(m.onSurface)
                        if let current = store.moments.first(where: { $0.id == moment.id }) {
                            ForEach(current.comments) { c in
                                HStack(alignment: .top, spacing: 6) {
                                    Text(c.name.isEmpty ? "用户\(c.uid)" : c.name)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(m.primary)
                                    Text(c.body)
                                        .font(.system(size: 12))
                                        .foregroundColor(m.onSurface)
                                    Spacer()
                                }
                                .padding(9)
                                .background(m.surfaceHigh)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    }
                    .padding(16)
                }

                HStack(spacing: 8) {
                    TextField("写评论…", text: $text)
                        .font(.system(size: 14))
                        .padding(.horizontal, 13)
                        .frame(height: 42)
                        .background(m.surfaceHigh)
                        .clipShape(Capsule())
                    M3Button(title: "发送", kind: .filled, enabled: !busy && !text.trimmingCharacters(in: .whitespaces).isEmpty) {
                        send()
                    }
                }
                .padding(14)
                if !error.isEmpty {
                    Text(error).font(.system(size: 12)).foregroundColor(m.error)
                }
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("评论", displayMode: .inline)
            .navigationBarItems(trailing: Button("关闭") { presentation.wrappedValue.dismiss() })
        }
    }

    private func send() {
        busy = true
        error = ""
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        store.comment(moment, text: body) { err in
            busy = false
            if let err { error = err } else { text = "" }
        }
    }
}

// MARK: - 某人的朋友圈

struct UserMomentsView: View {
    let uid: Int
    let name: String

    @Environment(\.m3) private var m
    @State private var moments: [Moment] = []
    @State private var loading = true
    @State private var error = ""

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if loading {
                    ProgressView().padding(.top, 40)
                } else if moments.isEmpty {
                    EmptyHint(icon: "photo.on.rectangle", text: error.isEmpty ? "这个人还没发过动态" : error)
                } else {
                    ForEach(moments) { moment in
                        MomentCard(moment: moment) {}
                    }
                }
            }
            .padding(16)
        }
        .background(m.surface.ignoresSafeArea())
        .navigationBarTitle(name, displayMode: .inline)
        .onAppear(perform: load)
    }

    private func load() {
        Task {
            do {
                let list = try await Api.userMoments(uid: uid)
                await MainActor.run { moments = list; loading = false }
            } catch {
                await MainActor.run { loading = false; self.error = error.localizedDescription }
            }
        }
    }
}
