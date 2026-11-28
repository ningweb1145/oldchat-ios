import SwiftUI
import UIKit

/// 接口自检：把「打开就报错」拆成五步分别跑，哪一步断了一眼能看出来。
/// 顺带把最近几次请求的明文摘要列出来——服务端说「格式异常」时，
/// 真正的原因往往是它回了别的结构，而不是网络不通。
struct DiagnoseView: View {
    @Environment(\.presentationMode) private var presentation
    @Environment(\.colorScheme) private var scheme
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
            List {
                Section(header: Text("当前配置")) {
                    row("入口", Prefs.entryHost)
                    row("接口", Prefs.apiHost.isEmpty ? "未解析" : Prefs.apiHost)
                    row("UID", Prefs.uid > 0 ? "\(Prefs.uid)" : "未登录")
                    row("令牌", Prefs.token.isEmpty ? "无" : String(Prefs.token.prefix(10)) + "…")
                }

                Section {
                    Button {
                        run()
                    } label: {
                        HStack {
                            Text(running ? "正在检查…" : "开始自检")
                            Spacer()
                            if running { ProgressView() }
                        }
                    }
                    .disabled(running)
                }

                if !steps.isEmpty {
                    Section(header: Text("自检结果")) {
                        ForEach(steps) { s in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Image(systemName: s.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                        .font(.system(size: 12))
                                        .foregroundColor(s.ok ? .green : .orange)
                                    Text(s.title).font(.system(size: 13.5, weight: .medium))
                                }
                                Text(s.detail)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundColor(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                Section(header: Text("最近请求")) {
                    let log = WireLog.shared.snapshot
                    if log.isEmpty {
                        Text("还没有记录").font(.system(size: 12.5)).foregroundColor(.secondary)
                    } else {
                        ForEach(Array(log.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.secondary)
                        }
                    }
                }

                Section {
                    Button(copied ? "已复制" : "复制全部诊断信息") {
                        UIPasteboard.general.string = report()
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { copied = false }
                    }
                    Button("清空日志") { WireLog.shared.clear(); steps = [] }
                        .foregroundColor(.red)
                }
            }
            .listStyle(GroupedListStyle())
            .navigationBarTitle("接口自检", displayMode: .inline)
            .navigationBarItems(trailing: Button("完成") { presentation.wrappedValue.dismiss() })
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private func add(_ title: String, _ detail: String, _ ok: Bool) {
        DispatchQueue.main.async {
            steps.append(Step(title: title, detail: detail, ok: ok))
        }
    }

    // MARK: - 五步

    private func run() {
        guard !running else { return }
        running = true
        steps = []
        WireLog.shared.clear()

        Task {
            let entry = Prefs.entryURL
            var base = URL(string: Prefs.apiHost).flatMap { $0.host == nil ? nil : $0 }

            // ① 分发节点（不代表接口能用，但能说明 DNS / 网络是否通）
            do {
                let t0 = Date()
                let data = try await HTTP.get(entry.appendingPathComponent("bootstrap.json"), timeout: 8)
                let ms = Int(Date().timeIntervalSince(t0) * 1000)
                let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
                let raw = obj.firstString("base_url")
                let size = data.count
                if let u = URL(string: raw), u.host != nil {
                    base = u
                    Prefs.apiHost = raw
                    add("① 分发节点", "\(entry.host ?? "?") · \(ms)ms · \(size)B · base_url=\(raw)", true)
                } else {
                    add("① 分发节点", "\(entry.host ?? "?") · \(ms)ms · \(size)B · 没给 base_url，这个地址可能本身就是接口",
                        true)
                }
            } catch {
                add("① 分发节点", "\(entry.absoluteString) → \(error.localizedDescription)", false)
            }

            guard let target = base else {
                add("② 接口地址", "没有可用的接口地址，先在「服务器」里填对", false)
                finish()
                return
            }
            add("② 接口地址", target.absoluteString, true)

            // ③ 公钥
            do {
                let t0 = Date()
                let keys = try await Noise.fetchKeys(base: target)
                let ms = Int(Date().timeIntervalSince(t0) * 1000)
                add("③ 服务器公钥", "key_id=\(keys.keyID) · \(keys.serverPub.prefix(4).hexString)… · \(ms)ms", true)
            } catch {
                add("③ 服务器公钥", error.localizedDescription, false)
            }

            // ④ 握手 + 一条免登录接口，能跑通说明帧结构与密钥都对
            do {
                let t0 = Date()
                let r = try await Rpc.shared.call("sys.getServerKeys")
                let ms = Int(Date().timeIntervalSince(t0) * 1000)
                add("④ Noise 握手", "\(ms)ms · \(summarize(r))", true)
            } catch {
                add("④ Noise 握手", error.localizedDescription, false)
            }

            // ⑤ 带令牌的接口：登录态是否真能用
            if Prefs.loggedIn {
                do {
                    let r = try await Rpc.shared.call("users.me", [:], token: Prefs.token)
                    add("⑤ users.me", summarize(r), true)
                } catch {
                    add("⑤ users.me", error.localizedDescription, false)
                }
                do {
                    let empty: [String: Any] = [:]
                    let list = try await Rpc.shared.batch([("dialogs.get", ["since_ms": 0, "limit": 20]),
                                                           ("friends.list", empty)],
                                                          token: Prefs.token)
                    let okCount = list.filter { ($0["ok"] as? Bool) == true }.count
                    add("⑥ 批量接口", "2 条中 \(okCount) 条成功", okCount == 2)
                } catch {
                    add("⑥ 批量接口", error.localizedDescription, false)
                }
            } else {
                add("⑤ 登录态", "未登录，跳过带令牌的检查", true)
            }

            finish()
        }
    }

    private func finish() {
        DispatchQueue.main.async { running = false }
    }

    private func summarize(_ r: [String: Any]) -> String {
        if r.isEmpty { return "ok（空结果）" }
        let keys = r.keys.sorted().prefix(8).joined(separator: ",")
        let body = (try? JSONSerialization.data(withJSONObject: r))
            .map { previewText($0, limit: 160) } ?? ""
        return "ok · [\(keys)] · \(body)"
    }

    private func report() -> String {
        var out: [String] = []
        out.append("旧聊 iOS 诊断")
        out.append("版本 \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"))")
        out.append("系统 iOS \(UIDevice.current.systemVersion)")
        out.append("入口 \(Prefs.entryHost)")
        out.append("接口 \(Prefs.apiHost.isEmpty ? "未解析" : Prefs.apiHost)")
        out.append("UID \(Prefs.uid) · 令牌 \(Prefs.token.isEmpty ? "无" : "有")")
        if !steps.isEmpty {
            out.append("—— 自检 ——")
            for s in steps { out.append("\(s.ok ? "[OK]" : "[!!]") \(s.title): \(s.detail)") }
        }
        let log = WireLog.shared.snapshot
        if !log.isEmpty {
            out.append("—— 最近请求 ——")
            out.append(contentsOf: log)
        }
        return out.joined(separator: "\n")
    }
}
