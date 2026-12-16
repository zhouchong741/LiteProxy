import Foundation
import NIOCore
import NIOHTTP1
import NIOPosix
import NIOSSL

/// 本地微型 HTTPS + SSE 演示服务器与过代理触发器，用于一键验收真实抓包闭环
@MainActor
final class DemoTrafficGenerator {
    static let shared = DemoTrafficGenerator()

    private final class DemoHTTPHandler: ChannelInboundHandler, @unchecked Sendable {
        typealias InboundIn = HTTPServerRequestPart
        typealias OutboundOut = HTTPServerResponsePart

        private var head: HTTPRequestHead?
        private var bodyData = Data()

        func channelRead(context: ChannelHandlerContext, data: NIOAny) {
            let part = unwrapInboundIn(data)
            switch part {
            case .head(let h):
                head = h
                bodyData.removeAll(keepingCapacity: true)
            case .body(var buf):
                if let bytes = buf.readBytes(length: buf.readableBytes) {
                    bodyData.append(contentsOf: bytes)
                }
            case .end:
                guard let reqHead = head else { return }
                let reqBody = bodyData
                head = nil
                bodyData.removeAll(keepingCapacity: false)
                route(head: reqHead, body: reqBody, context: context)
            }
        }

        private func route(head: HTTPRequestHead, body: Data, context: ChannelHandlerContext) {
            let path = URL(string: head.uri)?.path ?? head.uri
            switch path {
            case "/api/v1/user/profile":
                let json = """
                {
                  "code": 0,
                  "message": "ok",
                  "data": {
                    "uid": 8848,
                    "nickname": "周先生",
                    "device": "iPhone 16 Pro",
                    "osVersion": "iOS 19.2",
                    "vipLevel": "Pro",
                    "features": ["https-mitm", "sse-stream", "mobile-capture"]
                  }
                }
                """
                sendJSON(context: context, status: .ok, body: json)

            case "/api/v1/orders/create":
                let json = """
                {
                  "code": 0,
                  "orderId": "ORD-20261215-9042",
                  "status": "CREATED",
                  "amountCents": 12900,
                  "currency": "CNY",
                  "receivedPayloadBytes": \(body.count)
                }
                """
                sendJSON(context: context, status: .created, body: json)

            case "/v1/chat/completions":
                streamSSE(context: context)

            case "/api/v1/auth/verify":
                let json = """
                {
                  "code": 40101,
                  "error": "UNAUTHORIZED",
                  "message": "Access token expired, please refresh OAuth session."
                }
                """
                sendJSON(context: context, status: .unauthorized, body: json)

            default:
                sendJSON(context: context, status: .notFound, body: "{\"error\":\"Not Found\"}")
            }
        }

        private func sendJSON(context: ChannelHandlerContext, status: HTTPResponseStatus, body: String) {
            let data = Data(body.utf8)
            var headers = HTTPHeaders()
            headers.add(name: "Content-Type", value: "application/json; charset=utf-8")
            headers.add(name: "Content-Length", value: "\(data.count)")
            headers.add(name: "X-Demo-Server", value: "LiteProxy-Target/1.0")
            headers.add(name: "Connection", value: "close")

            let resHead = HTTPResponseHead(version: .http1_1, status: status, headers: headers)
            let channel = context.channel
            context.write(wrapOutboundOut(.head(resHead)), promise: nil)
            var buf = channel.allocator.buffer(capacity: data.count)
            buf.writeBytes(data)
            context.write(wrapOutboundOut(.body(.byteBuffer(buf))), promise: nil)
            context.writeAndFlush(wrapOutboundOut(.end(nil))).whenComplete { _ in
                channel.close(promise: nil)
            }
        }

        private func streamSSE(context: ChannelHandlerContext) {
            var headers = HTTPHeaders()
            headers.add(name: "Content-Type", value: "text/event-stream; charset=utf-8")
            headers.add(name: "Cache-Control", value: "no-cache")
            headers.add(name: "Transfer-Encoding", value: "chunked")
            headers.add(name: "X-Accel-Buffering", value: "no")
            headers.add(name: "Connection", value: "close")

            let resHead = HTTPResponseHead(version: .http1_1, status: .ok, headers: headers)
            context.writeAndFlush(wrapOutboundOut(.head(resHead)), promise: nil)

            let tokens = [
                "你好！", "这是 ", "LiteProxy ", "的实时 ", "SSE ", "流式抓包演示。\n\n",
                "每一帧数据", "都会在离开上游服务器后的", "同一毫秒内", "直接透传给客户端，",
                "不会产生整包阻塞。\n\n",
                "你可以点击下方事件列表中的任意一帧，", "查看它的增量 ", "delta JSON ", "与首字延迟（TTFT）。"
            ]

            let channel = context.channel
            let eventLoop = context.eventLoop

            for (idx, token) in tokens.enumerated() {
                let delayMs = 90 * (idx + 1)
                eventLoop.scheduleTask(in: .milliseconds(Int64(delayMs))) {
                    let payloadObj: [String: Any] = [
                        "id": "chatcmpl-demo-2026",
                        "object": "chat.completion.chunk",
                        "index": idx + 1,
                        "choices": [
                            [
                                "index": 0,
                                "delta": ["content": token]
                            ]
                        ]
                    ]
                    if let jsonData = try? JSONSerialization.data(withJSONObject: payloadObj),
                       let jsonStr = String(data: jsonData, encoding: .utf8) {
                        let eventText = "event: message\nid: \(idx + 1)\ndata: \(jsonStr)\n\n"
                        var buf = channel.allocator.buffer(capacity: eventText.utf8.count)
                        buf.writeString(eventText)
                        channel.writeAndFlush(HTTPServerResponsePart.body(.byteBuffer(buf)), promise: nil)
                    }
                }
            }

            let endDelayMs = 90 * (tokens.count + 1)
            eventLoop.scheduleTask(in: .milliseconds(Int64(endDelayMs))) {
                let doneText = "event: message\ndata: [DONE]\n\n"
                var buf = channel.allocator.buffer(capacity: doneText.utf8.count)
                buf.writeString(doneText)
                channel.write(HTTPServerResponsePart.body(.byteBuffer(buf)), promise: nil)
                channel.writeAndFlush(HTTPServerResponsePart.end(nil)).whenComplete { _ in
                    channel.close(promise: nil)
                }
            }
        }
    }

    private(set) var isRunning = false

    func runDemo(proxyPort: Int) async {
        guard !isRunning else { return }
        isRunning = true
        defer { isRunning = false }

        let targetHost = "localhost"
        let demoGroup = MultiThreadedEventLoopGroup(numberOfThreads: 1)
        var serverChannel: Channel?

        do {
            let sslCtx = try CertificateManager.shared.sslContext(for: targetHost)
            let bootstrap = ServerBootstrap(group: demoGroup)
                .serverChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
                .childChannelInitializer { channel in
                    let ssl = NIOSSLServerHandler(context: sslCtx)
                    let dec = ByteToMessageHandler(HTTPRequestDecoder(leftOverBytesStrategy: .forwardBytes))
                    let enc = HTTPResponseEncoder()
                    return channel.pipeline.addHandler(ssl).flatMap {
                        channel.pipeline.addHandler(dec)
                    }.flatMap {
                        channel.pipeline.addHandler(enc)
                    }.flatMap {
                        channel.pipeline.addHandler(DemoHTTPHandler())
                    }
                }

            let boundChannel = try await bootstrap.bind(host: "127.0.0.1", port: 0).get()
            serverChannel = boundChannel
            guard let demoPort = boundChannel.localAddress?.port else {
                try? await boundChannel.close().get()
                try? await demoGroup.shutdownGracefully()
                return
            }

            let base = "https://\(targetHost):\(demoPort)"

            // 1. GET JSON 接口
            try await execCurl(
                proxyPort: proxyPort,
                args: [
                    "-H", "User-Agent: LiteProxy-Demo-iOS/2.0",
                    "-H", "Authorization: Bearer demo_token_2026",
                    "\(base)/api/v1/user/profile?uid=8848&device=iPhone16Pro"
                ]
            )

            // 2. POST JSON 接口
            try await execCurl(
                proxyPort: proxyPort,
                args: [
                    "-X", "POST",
                    "-H", "Content-Type: application/json",
                    "--data-raw", "{\"skuId\":\"PRO-2026\",\"quantity\":1,\"coupon\":\"LITE100\"}",
                    "\(base)/api/v1/orders/create"
                ]
            )

            // 3. POST SSE 流式接口（逐帧到达，自动选中体验最佳效果）
            let selectTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(200))
                if let sseSession = TrafficStore.shared.sessions.last(where: { $0.path.contains("/v1/chat/completions") }) {
                    TrafficStore.shared.selectedSessionID = sseSession.id
                }
            }

            try await execCurl(
                proxyPort: proxyPort,
                args: [
                    "-X", "POST",
                    "-H", "Content-Type: application/json",
                    "-H", "Accept: text/event-stream",
                    "--data-raw", "{\"model\":\"deepseek-chat\",\"stream\":true,\"messages\":[{\"role\":\"user\",\"content\":\"演示一下 LiteProxy 的实时 SSE 抓包效果\"}]}",
                    "\(base)/v1/chat/completions"
                ]
            )
            _ = await selectTask.result

            // 4. POST 401 异常接口
            try await execCurl(
                proxyPort: proxyPort,
                args: [
                    "-X", "POST",
                    "-H", "Content-Type: application/json",
                    "--data-raw", "{\"refreshToken\":\"expired_tk_001\"}",
                    "\(base)/api/v1/auth/verify"
                ]
            )
        } catch {
            print("DEMO_ERROR: \(error)")
        }

        if let serverChannel {
            try? await serverChannel.close().get()
        }
        try? await demoGroup.shutdownGracefully()
    }

    private func execCurl(proxyPort: Int, args: [String]) async throws {
        let caPath = CertificateManager.shared.caCertPEMURL.path
        let fullArgs = [
            "-sS", "-N",
            "--noproxy", "",
            "-x", "http://127.0.0.1:\(proxyPort)",
            "--cacert", caPath
        ] + args

        try await Task.detached(priority: .userInitiated) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
            proc.arguments = fullArgs
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            try proc.run()
            proc.waitUntilExit()
        }.value
    }
}
