import Foundation

/// WebSocket 实时通道：握手后发 hello，45 秒一次 ping，收到的事件全部转给 Store。
final class Live {

    static let shared = Live()

    /// 事件回调，保证在主线程
    var onEvent: (([String: Any]) -> Void)?

    private var task: URLSessionWebSocketTask?
    private var timer: Timer?
    private var running = false
    private var attempt = 0
    private var generation = 0

    private init() {}

    var connected: Bool { task != nil && running }

    func start() {
        guard Prefs.loggedIn else { return }
        stop()
        running = true
        attempt = 0
        connect()
    }

    func stop() {
        running = false
        generation += 1
        timer?.invalidate()
        timer = nil
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
    }

    private func wsURL() -> URL? {
        let base = Prefs.baseURL.absoluteString
        var text = base
        if text.hasPrefix("https://") {
            text = "wss://" + text.dropFirst(8)
        } else if text.hasPrefix("http://") {
            text = "ws://" + text.dropFirst(7)
        }
        if text.hasSuffix("/") { text.removeLast() }
        return URL(string: text + "/v3/ws")
    }

    private func connect() {
        guard running, let url = wsURL() else { return }
        generation += 1
        let gen = generation

        let t = URLSession.shared.webSocketTask(with: url)
        task = t
        t.resume()
        sendHello(t)

        receive(t, gen: gen)

        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 45, repeats: true) { [weak self] _ in
            guard let self, let t = self.task, self.running else { return }
            self.send(["type": "ping"], on: t)
        }
    }

    private func sendHello(_ t: URLSessionWebSocketTask) {
        send(["type": "hello", "token": Prefs.token, "pts": Prefs.pts, "foreground": true], on: t)
    }

    private func send(_ obj: [String: Any], on t: URLSessionWebSocketTask) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj) else { return }
        Task {
            guard let frame = try? await Rpc.shared.sealWS(data) else { return }
            t.send(.data(frame)) { _ in }
        }
    }

    private func receive(_ t: URLSessionWebSocketTask, gen: Int) {
        t.receive { [weak self] result in
            guard let self, self.running, gen == self.generation else { return }
            switch result {
            case .success(let message):
                switch message {
                case .data(let frame):
                    Task {
                        guard let obj = try? await Rpc.shared.openWS(frame) else { return }
                        DispatchQueue.main.async { self.onEvent?(obj) }
                    }
                case .string(let text):
                    // 服务端只发二进制；万一收到文本，按明文 JSON 试一次
                    if let data = text.data(using: .utf8),
                       let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                        DispatchQueue.main.async { self.onEvent?(obj) }
                    }
                @unknown default:
                    break
                }
                self.receive(t, gen: gen)

            case .failure:
                self.handleDrop()
            }
        }
    }

    private func handleDrop() {
        guard running else { return }
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        timer?.invalidate()
        timer = nil
        attempt += 1
        let delay = min(pow(2.0, Double(min(attempt, 5))), 30)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.running, self.task == nil else { return }
            self.connect()
        }
    }
}
