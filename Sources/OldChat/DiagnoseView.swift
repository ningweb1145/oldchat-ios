import SwiftUI
import UIKit

/// 接口自检：把「一打开就报错」拆成六步，哪一步断了一眼能看出来。
struct DiagnoseView: View {
    @Environment(\.presentationMode) private var presentation
    @Environment(\.m3) private var m
    @ObservedObject private var store = Store.shared

    @State private var steps: [Step] = []
    @State private var running = false
    @State private var copied = false

    struct Step: Identifiable {
        let id = UUID()
        let title: String
        let detail: String
        let ok: Bool
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 14) {
                    VStack(spacing: 0) {
                        row("入口", Prefs.entryHost)
                        divider
                        row("接口", Prefs.apiHost.isEmpty ? "未解析" : Prefs.apiHost)
                        divider
                        row("UID", Prefs.uid > 0 ? "\(Prefs.uid)" : "未登录")
                        divider
                        row("令牌", Prefs.token.isEmpty ? "无" : String(Prefs.token.prefix(10)) + "…")
                        divider
                        row("轮询", store.activeChatID == nil ? "全局 3 秒" : "会话 \(store.activeChatID!) · 3 秒")
                    }
                    .m3Card(m)

                    M3Button(title: running ? "检查中…" : "开始六步自检",
                             icon: "play.fill", fullWidth: true, enabled: !running) { run() }

                    if !steps.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(Array(steps.enumerated()), id: \.element.id) { idx, step in
                                if idx > 0 { divider }
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 6) {
                                        Image(systemName: step.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                            .font(.system(size: 13))
                                            .foregroundColor(step.ok ? m.success : Color.orange)
                                        Text(step.title)
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundColor(m.onSurface)
                                    }
                                    Text(step.detail)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(m.onSurfaceVariant)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                            }
                        }
                        .m3Card(m)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("最近请求")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(m.onSurfaceVariant)
                        let log = WireLog.shared.snapshot
                        if log.isEmpty {
                            Text("还没有记录").font(.system(size: 11.5)).foregroundColor(m.onSurfaceVariant)
                        } else {
                            ForEach(Array(log.suffix(12).enumerated()), id: \.offset) { _, line in
                                Text(line)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundColor(m.onSurfaceVariant)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .m3Card(m)

                    M3Button(title: copied ? "已复制" : "复制全部诊断信息",
                             icon: "doc.on.doc", kind: .tonal, fullWidth: true) {
                        UIPasteboard.general.string = report()
                        copied = true
                    }
                }
                .padding(16)
                .padding(.bottom, 20)
            }
            .background(m.surface.ignoresSafeArea())
            .navigationBarTitle("接口自检", displayMode: .inline)
            .navigationBarItems(trailing: Button("关闭") { presentation.wrappedValue.dismiss() })
        }
    }

    private var divider: some View {
        Rectangle().fill(m.outlineVariant.opacity(0.55)).frame(height: 1).padding(.leading, 14)
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.system(size: 13)).foregroundColor(m.onSurfaceVariant)
            Spacer()
            Text(value)
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(m.onSurface)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func run() {
        guard !running else { return }
        running = true
        steps = []
        Task {
            var list: [Step] = []

            // 1. 分发节点
            let cfg = await Bootstrap.load(timeout: 6)
            list.append(Step(title: "1 · 分发节点 bootstrap.json",
                             detail: cfg.base == nil ? "没拿到 base_url，检查入口地址" : "base_url = \(cfg.base!.absoluteString)",
                             ok: cfg.base != nil))
            await publish(list)

            // 2. 公钥
            do {
                let keys = try await Api.serverKeys()
                let active = keys.first
                list.append(Step(title: "2 · 服务端公钥 /v3/keys",
                                 detail: active == nil ? "没有返回可用公钥" : "key_id=\(active!.id) 共 \(keys.count) 把",
                                 ok: active != nil))
            } catch {
                list.append(Step(title: "2 · 服务端公钥 /v3/keys", detail: error.localizedDescription, ok: false))
            }
            await publish(list)

            // 3. Noise 握手 + 无鉴权接口
            do {
                let _ = try await Rpc.shared.call("sys.getServerKeys", [:])
                list.append(Step(title: "3 · Noise 握手 /v3/rpc", detail: "握手成功，加密通道可用", ok: true))
            } catch {
                list.append(Step(title: "3 · Noise 握手 /v3/rpc", detail: error.localizedDescription, ok: false))
            }
            await publish(list)

            // 4. 带令牌
            do {
                let me = try await Api.me()
                list.append(Step(title: "4 · 用户资料 users.me",
                                 detail: "uid=\(me.uid) username=\(me.username)", ok: me.uid > 0))
            } catch {
                list.append(Step(title: "4 · 用户资料 users.me", detail: error.localizedDescription, ok: false))
            }
            await publish(list)

            // 5. 会话列表
            do {
                let dialogs = try await Api.dialogs()
                list.append(Step(title: "5 · 会话列表 dialogs.get",
                                 detail: "\(dialogs.count) 个会话", ok: true))
            } catch {
                list.append(Step(title: "5 · 会话列表 dialogs.get", detail: error.localizedDescription, ok: false))
            }
            await publish(list)

            // 6. 增量
            do {
                let d = try await Api.syncDifference(pts: Prefs.pts)
                let detail = d.tooLong
                    ? "增量过长，需要全量重拉（server_pts=\(d.serverPTS)）"
                    : "pts \(Prefs.pts) → \(d.pts)，\(d.events.count) 个事件"
                list.append(Step(title: "6 · 增量同步 sync.getDifference", detail: detail, ok: !d.tooLong))
            } catch {
                list.append(Step(title: "6 · 增量同步 sync.getDifference", detail: error.localizedDescription, ok: false))
            }
            await publish(list)
            await MainActor.run { running = false }
        }
    }

    private func publish(_ list: [Step]) async {
        await MainActor.run { steps = list }
    }

    private func report() -> String {
        var lines: [String] = []
        lines.append("旧聊 iOS 诊断 · \(Date())")
        lines.append("入口 \(Prefs.entryHost)")
        lines.append("接口 \(Prefs.apiHost)")
        lines.append("UID \(Prefs.uid) · PTS \(Prefs.pts)")
        lines.append("令牌 \(Prefs.token.isEmpty ? "无" : String(Prefs.token.prefix(12)) + "…")")
        lines.append("--- 自检 ---")
        for s in steps {
            lines.append("\(s.ok ? "OK " : "NG ") + s.title + " · " + s.detail)
        }
        lines.append("--- 最近请求 ---")
        lines += WireLog.shared.snapshot
        return lines.joined(separator: "\n")
    }
}
