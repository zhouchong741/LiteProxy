import Foundation
import NIOCore
import NIOHTTP1

final class UpstreamForwarder: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static let shared = UpstreamForwarder()

    private final class TaskContext {
        let session: TrafficSession?
        let channel: Channel
        let keepAlive: Bool
        let method: String
        let startTime: Date
        var didSendHead: Bool = false
        var isSSE: Bool = false
        let sseParser = SSEStreamParser()

        init(session: TrafficSession?, channel: Channel, keepAlive: Bool, method: String, startTime: Date) {
            self.session = session
            self.channel = channel
            self.keepAlive = keepAlive
            self.method = method
            self.startTime = startTime
        }
    }

    private lazy var urlSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        // 显式清空代理配置，防止与本机代理产生死循环
        config.connectionProxyDictionary = [:]
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 300
        config.timeoutIntervalForResource = 600
        let queue = OperationQueue()
        queue.name = "LiteProxy.UpstreamForwarder"
        queue.maxConcurrentOperationCount = 32
        return URLSession(configuration: config, delegate: self, delegateQueue: queue)
    }()

    private let lock = NSLock()
    private var contexts: [Int: TaskContext] = [:]

    func forward(
        method: String,
        url: URL,
        headers: HTTPHeaders,
        body: Data,
        keepAlive: Bool,
        channel: Channel,
        session: TrafficSession?
    ) {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 300

        let hopByHopOrManaged: Set<String> = [
            "host", "content-length", "connection", "proxy-connection",
            "keep-alive", "transfer-encoding", "upgrade", "te", "trailer",
            "accept-encoding"
        ]
        for header in headers {
            if !hopByHopOrManaged.contains(header.name.lowercased()) {
                request.addValue(header.value, forHTTPHeaderField: header.name)
            }
        }
        // 让 URLSession 统一请求并透明解压 gzip/deflate/br，避免透传压缩字节
        request.setValue("gzip, deflate, br", forHTTPHeaderField: "Accept-Encoding")

        if !body.isEmpty && method != "GET" && method != "HEAD" {
            request.httpBody = body
        }

        let task = urlSession.dataTask(with: request)
        let context = TaskContext(
            session: session,
            channel: channel,
            keepAlive: keepAlive,
            method: method.uppercased(),
            startTime: Date()
        )
        lock.lock()
        contexts[task.taskIdentifier] = context
        lock.unlock()
        task.resume()
    }

    private func context(for taskIdentifier: Int) -> TaskContext? {
        lock.lock()
        defer { lock.unlock() }
        return contexts[taskIdentifier]
    }

    private func removeContext(for taskIdentifier: Int) -> TaskContext? {
        lock.lock()
        defer { lock.unlock() }
        return contexts.removeValue(forKey: taskIdentifier)
    }

    // MARK: - URLSessionDataDelegate

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        // 禁止自动跟随重定向，原样将 301/302/307/308 透传给客户端并记录
        completionHandler(nil)
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let host = challenge.protectionSpace.host.lowercased()
        let isLocalTarget = host == "localhost" || host == "127.0.0.1" || host == "::1" || NetworkUtils.isPrivateIPv4(host)
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           isLocalTarget,
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
            return
        }
        completionHandler(.performDefaultHandling, nil)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let ctx = context(for: dataTask.taskIdentifier) else {
            completionHandler(.cancel)
            return
        }
        guard let httpRes = response as? HTTPURLResponse else {
            completionHandler(.allow)
            return
        }

        ctx.didSendHead = true
        let statusCode = httpRes.statusCode
        let statusText = HTTPURLResponse.localizedString(forStatusCode: statusCode)

        var nioHeaders = HTTPHeaders()
        var recordedHeaders: [KeyValueItem] = []

        // 剥离 URLSession 已解压缩或按帧重组的冲突头
        let stripSet: Set<String> = [
            "content-encoding", "content-length", "transfer-encoding",
            "connection", "proxy-connection", "keep-alive", "te", "trailer"
        ]

        var contentType = ""
        for (rawKey, rawVal) in httpRes.allHeaderFields {
            let key = String(describing: rawKey)
            let value = String(describing: rawVal)
            recordedHeaders.append(KeyValueItem(name: key, value: value))
            let lower = key.lowercased()
            if lower == "content-type" {
                contentType = value.lowercased()
            }
            if !stripSet.contains(lower) {
                nioHeaders.add(name: key, value: value)
            }
        }

        let isSSE = contentType.contains("text/event-stream")
        ctx.isSSE = isSSE

        let hasNoBody = ctx.method == "HEAD" || statusCode == 204 || statusCode == 304 || (100...199).contains(statusCode)
        if !hasNoBody {
            nioHeaders.replaceOrAdd(name: "Transfer-Encoding", value: "chunked")
        }
        nioHeaders.replaceOrAdd(name: "Connection", value: ctx.keepAlive ? "keep-alive" : "close")

        let head = HTTPResponseHead(
            version: .http1_1,
            status: HTTPResponseStatus(statusCode: statusCode, reasonPhrase: statusText),
            headers: nioHeaders
        )

        // 第一时间写回下游 Channel，确保零阻塞
        ctx.channel.eventLoop.execute {
            ctx.channel.writeAndFlush(HTTPServerResponsePart.head(head), promise: nil)
        }

        if let record = ctx.session {
            let sortedHeaders = recordedHeaders.sorted { $0.name.lowercased() < $1.name.lowercased() }
            let category = TrafficSession.detectCategory(headers: sortedHeaders)
            Task { @MainActor in
                record.statusCode = statusCode
                record.statusReason = statusText
                record.responseHeaders = sortedHeaders
                record.isSSE = isSSE
                record.contentCategory = isSSE ? .sse : category
                record.state = .streaming
                record.refreshDuration()
            }
        }

        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let ctx = context(for: dataTask.taskIdentifier), !data.isEmpty else { return }

        // 1. 同一毫秒内立刻 flush 回下游客户端（保证手机端 SSE 逐字实时渲染）
        ctx.channel.eventLoop.execute {
            var buffer = ctx.channel.allocator.buffer(capacity: data.count)
            buffer.writeBytes(data)
            ctx.channel.writeAndFlush(HTTPServerResponsePart.body(.byteBuffer(buffer)), promise: nil)
        }

        // 2. 更新捕获存储与增量解析 SSE 帧
        guard let record = ctx.session else { return }
        let newFrames = ctx.isSSE ? ctx.sseParser.appendChunk(data, startTime: ctx.startTime) : []
        let addedDeltaText = newFrames.compactMap(\.extractedText).joined()

        Task { @MainActor in
            if record.responseBody.isEmpty && !record.isSSE {
                record.contentCategory = TrafficSession.detectCategory(
                    headers: record.responseHeaders,
                    bodyPrefix: data
                )
            }
            record.responseBody.append(data)
            record.responseBodySize += data.count
            record.refreshDuration()
            if !newFrames.isEmpty {
                record.sseFrames.append(contentsOf: newFrames)
                if !addedDeltaText.isEmpty {
                    record.sseMergedText.append(addedDeltaText)
                }
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let ctx = removeContext(for: task.taskIdentifier) else { return }

        let trailingFrames = ctx.isSSE ? ctx.sseParser.finish(startTime: ctx.startTime) : []
        let trailingText = trailingFrames.compactMap(\.extractedText).joined()
        let keepAlive = ctx.keepAlive
        let didSendHead = ctx.didSendHead

        ctx.channel.eventLoop.execute {
            if didSendHead {
                let promise = ctx.channel.eventLoop.makePromise(of: Void.self)
                ctx.channel.writeAndFlush(HTTPServerResponsePart.end(nil), promise: promise)
                if !keepAlive {
                    promise.futureResult.whenComplete { _ in
                        ctx.channel.close(promise: nil)
                    }
                }
            } else {
                let errText = error?.localizedDescription ?? "Upstream connection failed"
                let bodyData = Data("LiteProxy 502 Bad Gateway: \(errText)\n".utf8)
                var headers = HTTPHeaders()
                headers.add(name: "Content-Type", value: "text/plain; charset=utf-8")
                headers.add(name: "Content-Length", value: "\(bodyData.count)")
                headers.add(name: "Connection", value: "close")
                let head = HTTPResponseHead(version: .http1_1, status: .badGateway, headers: headers)
                var buf = ctx.channel.allocator.buffer(capacity: bodyData.count)
                buf.writeBytes(bodyData)
                ctx.channel.write(HTTPServerResponsePart.head(head), promise: nil)
                ctx.channel.write(HTTPServerResponsePart.body(.byteBuffer(buf)), promise: nil)
                ctx.channel.writeAndFlush(HTTPServerResponsePart.end(nil)).whenComplete { _ in
                    ctx.channel.close(promise: nil)
                }
            }
        }

        if let record = ctx.session {
            Task { @MainActor in
                if !trailingFrames.isEmpty {
                    record.sseFrames.append(contentsOf: trailingFrames)
                    if !trailingText.isEmpty {
                        record.sseMergedText.append(trailingText)
                    }
                }
                record.refreshDuration()
                if let error {
                    record.state = .failed(error.localizedDescription)
                } else {
                    record.state = .completed
                }
            }
        }
    }
}
