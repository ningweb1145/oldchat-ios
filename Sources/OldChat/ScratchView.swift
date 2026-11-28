import SwiftUI

struct ScratchView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m

    @State private var status = ScratchStatus()
    @State private var loading = true
    @State private var playing = false
    @State private var reward = 0
    @State private var message = ""
    @State private var revealed = false
    @State private var error = ""

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label("刮刮乐", systemImage: "ticket.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(m.onPrimaryContainer)
                            Spacer()
                            Text("余额 \(Prefs.coins) 旧币")
                                .font(.system(size: 11.5))
                                .foregroundColor(m.onPrimaryContainer.opacity(0.8))
                        }
                        Text(loading ? "正在查询次数…" : (status.canPlay ? "今日还剩 \(max(status.remaining, 1)) 次" : "今天的次数用完了"))
                            .font(.system(size: 12))
                            .foregroundColor(m.onPrimaryContainer.opacity(0.85))
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(m.primaryContainer)
                    .clipShape(RoundedRectangle(cornerRadius: M3Shape.xlarge, style: .continuous))

                    ZStack {
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .fill(LinearGradient(colors: [m.tertiaryContainer, m.secondaryContainer],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(height: 200)
                        if revealed {
                            VStack(spacing: 8) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 30, weight: .light))
                                    .foregroundColor(m.onTertiaryContainer)
                                Text(reward > 0 ? "+\(reward) 旧币" : "谢谢参与")
                                    .font(.system(size: 30, weight: .bold))
                                    .foregroundColor(m.onTertiaryContainer)
                            }
                            .transition(.scale.combined(with: .opacity))
                        } else {
                            VStack(spacing: 10) {
                                Image(systemName: "hand.tap")
                                    .font(.system(size: 34, weight: .light))
                                    .foregroundColor(m.onTertiaryContainer)
                                Text("刮开看看")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(m.onTertiaryContainer)
                            }
                        }
                    }

                    if !message.isEmpty {
                        Text(message)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(m.onSurface)
                    }
                    if !error.isEmpty {
                        Text(error).font(.system(size: 12)).foregroundColor(m.error)
                    }

                    M3Button(title: playing ? "刮开中…" : "刮一张",
                             icon: "wand.and.stars", fullWidth: true,
                             enabled: !playing && !loading && status.canPlay) {
                        play()
                    }

                    Text("每天有固定次数，奖励直接进旧币余额。")
                        .font(.system(size: 11))
                        .foregroundColor(m.onSurfaceVariant)
                }
                .padding(18)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("刮刮乐", displayMode: .inline)
            .navigationBarItems(trailing: Button("关闭") { presentation.wrappedValue.dismiss() })
        }
        .onAppear(perform: load)
    }

    private func load() {
        loading = true
        Task {
            do {
                let s = try await Api.scratchStatus()
                await MainActor.run { status = s; loading = false }
            } catch {
                await MainActor.run {
                    loading = false
                    self.error = error.localizedDescription
                    // 状态接口不可用时仍然允许试一次，服务端会给出真实结果
                    status = ScratchStatus(remaining: 1, usedToday: 0, canPlay: true, maxDaily: 3, reward: 0, text: "")
                }
            }
        }
    }

    private func play() {
        playing = true
        error = ""
        message = ""
        withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { revealed = false }
        Task {
            do {
                let r = try await Api.scratchPlay()
                await MainActor.run {
                    playing = false
                    reward = r.reward
                    message = r.text
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.72)) { revealed = true }
                    store.show(r.reward > 0 ? "刮到 \(r.reward) 旧币" : "这次没中，再试一次")
                }
                if let s = try? await Api.scratchStatus() {
                    await MainActor.run { status = s }
                }
            } catch {
                await MainActor.run { playing = false; self.error = error.localizedDescription }
            }
        }
    }
}
