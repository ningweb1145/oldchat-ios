//
//  Http12.swift
//  iOS 12 上的同步 HTTP：URLSession + 信号量。
//  这个分支不用 async/await（Swift 并发要 iOS 13+），所有网络调用都跑在后台队列上，
//  界面层用 DispatchQueue.main.async 回主线程。
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum HTTP12 {

    enum Failure: LocalizedError {
        case status(Int, String)
        case transport(String)

        var errorDescription: String? {
            switch self {
            case .status(let code, let text): return text.isEmpty ? "HTTP \(code)" : text
            case .transport(let message): return message
            }
        }
    }

    static func get(_ url: URL, timeout: TimeInterval = 12) throws -> Data {
        var req = URLRequest(url: url)
        req.timeoutInterval = timeout
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        return try run(req)
    }

    static func post(_ url: URL, body: Data, contentType: String, timeout: TimeInterval = 30) throws -> Data {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = timeout
        req.httpBody = body
        req.setValue(contentType, forHTTPHeaderField: "Content-Type")
        return try run(req)
    }

    static func upload(_ req: URLRequest, from body: Data, timeout: TimeInterval = 120) throws -> Data {
        var request = req
        request.timeoutInterval = timeout
        return try run(request, body: body)
    }

    private static func run(_ req: URLRequest, body: Data? = nil) throws -> Data {
        var result: Result<Data, Error>?
        let sem = DispatchSemaphore(value: 0)

        let task: URLSessionDataTask
        if let body = body {
            task = URLSession.shared.uploadTask(with: req, from: body) { data, response, error in
                result = HTTP12.finish(data: data, response: response, error: error)
                sem.signal()
            }
        } else {
            task = URLSession.shared.dataTask(with: req) { data, response, error in
                result = HTTP12.finish(data: data, response: response, error: error)
                sem.signal()
            }
        }
        task.resume()
        // 超时由 URLRequest.timeoutInterval 控制，这里多给 5 秒兜底，避免信号量永远等下去
        _ = sem.wait(timeout: .now() + (req.timeoutInterval + 5))
        guard let value = result else {
            task.cancel()
            throw Failure.transport("请求超时")
        }
        switch value {
        case .success(let data): return data
        case .failure(let error): throw error
        }
    }

    private static func finish(data: Data?, response: URLResponse?, error: Error?) -> Result<Data, Error> {
        if let error = error {
            return .failure(Failure.transport(error.localizedDescription))
        }
        guard let http = response as? HTTPURLResponse else {
            return .failure(Failure.transport("没有响应"))
        }
        let payload = data ?? Data()
        if (200..<300).contains(http.statusCode) {
            return .success(payload)
        }
        let text = String(data: payload, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return .failure(Failure.status(http.statusCode, text))
    }
}
