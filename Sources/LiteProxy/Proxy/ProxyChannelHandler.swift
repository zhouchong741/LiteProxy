import Foundation
import NIOCore
import NIOHTTP1
import NIOPosix
import NIOSSL

/// 双向 TCP 原始字节透传 Handler（用于 SSL Bypass 隧道与 WebSocket 升级后透传）
final class TunnelRelayHandler: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = ByteBuffer
    typealias OutboundOut = ByteBuffer

    private weak var peerChannel: Channel?

    func bindPeer(_ peer: Channel) {
        self.peerChannel = peer
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        guard let peer = peerChannel, peer.isActive else {
            context.close(promise: nil)
            return
        }
        peer.writeAndFlush(unwrapInboundIn(data), promise: nil)
    }

    func channelInactive(context: ChannelHandlerContext) {
        peerChannel?.close(promise: nil)
        peerChannel = nil
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        context.close(promise: nil)
        peerChannel?.close(promise: nil)
    }
}

/// 代理核心通道处理器：负责 HTTP、CONNECT 隧道、MITM TLS 升级、mitm.it 证书分发与 WebSocket 透传
final class ProxyChannelHandler: ChannelInboundHandler, RemovableChannelHandler, @unchecked Sendable {
    typealias InboundIn = HTTPServerRequestPart
    typealias OutboundOut = HTTPServerResponsePart

    private let isHTTPS: Bool
    private let defaultHost: String?
    private let listenPort: Int
    private let eventLoopGroup: EventLoopGroup
    private let clientIP: String

    private var currentHead: HTTPRequestHead?
    private var requestBodyBuffer = Data()

    init(
        isHTTPS: Bool,
        defaultHost: String? = nil,
        listenPort: Int,
        eventLoopGroup: EventLoopGroup,
        clientIP: String
    ) {
        self.isHTTPS = isHTTPS
        self.defaultHost = defaultHost
        self.listenPort = listenPort
        self.eventLoopGroup = eventLoopGroup
        self.clientIP = clientIP
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let part = unwrapInboundIn(data)
        switch part {
        case .head(let head):
            currentHead = head
            requestBodyBuffer.removeAll(keepingCapacity: true)
        case .body(var buffer):
            if let bytes = buffer.readBytes(length: buffer.readableBytes) {
                requestBodyBuffer.append(contentsOf: bytes)
            }
        case .end:
            guard let head = currentHead else { return }
            let body = requestBodyBuffer
            currentHead = nil
            requestBodyBuffer.removeAll(keepingCapacity: false)

            if head.method == .CONNECT {
                handleConnect(head: head, context: context)
            } else {
                handleHTTPRequest(head: head, body: body, context: context)
            }
        }
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        context.close(promise: nil)
    }

    // MARK: - CONNECT 隧道与 MITM 动态升级

    private func handleConnect(head: HTTPRequestHead, context: ChannelHandlerContext) {
        let (targetHost, targetPort) = parseHostAndPort(head.uri, defaultPort: 443)
        let channel = context.channel
        let pipeline = context.pipeline

        // 暂停读取，防止移除 HTTP 编解码器期间客户端发来的 TLS ClientHello 错位
        _ = channel.setOption(ChannelOptions.autoRead, value: false)

        // 先移除 HTTP 解码器、编码器与当前外层 ProxyChannelHandler，避免新旧同名 handler 冲突或裸字节误入旧 HTTP 状态机
        let removePipeline = pipeline.removeHandler(name: "httpDecoder").flatMap {
            channel.pipeline.removeHandler(name: "httpEncoder")
        }.flatMap {
            channel.pipeline.removeHandler(self)
        }

        removePipeline.whenComplete { [self] result in
            switch result {
            case .failure:
                channel.close(promise: nil)
            case .success:
                var established = channel.allocator.buffer(capacity: 48)
                established.writeString("HTTP/1.1 200 Connection Established\r\n\r\n")
                channel.writeAndFlush(established).whenComplete { writeResult in
                    switch writeResult {
                    case .failure:
                        channel.close(promise: nil)
                    case .success:
                        if BypassRegistry.shared.shouldBypassSSL(host: targetHost) {
                            self.establishBypassTunnel(
                                clientChannel: channel,
                                host: targetHost,
                                port: targetPort
                            )
                        } else {
                            self.upgradeToMITM(
                                clientChannel: channel,
                                host: targetHost,
                                rawAuthority: head.uri
                            )
                        }
                    }
                }
            }
        }
    }

    private func establishBypassTunnel(
        clientChannel: Channel,
        host: String,
        port: Int
    ) {
        let ip = self.clientIP
        Task { @MainActor in
            TrafficStore.shared.recordTunnelSession(clientIP: ip, host: host, port: port)
        }

        let clientRelay = TunnelRelayHandler()
        let upstreamRelay = TunnelRelayHandler()

        ClientBootstrap(group: eventLoopGroup)
            .connect(host: host, port: port)
            .whenComplete { result in
                switch result {
                case .failure:
                    clientChannel.close(promise: nil)
                case .success(let upstreamChannel):
                    clientRelay.bindPeer(upstreamChannel)
                    upstreamRelay.bindPeer(clientChannel)

                    let addUpstream = upstreamChannel.pipeline.addHandler(upstreamRelay)
                    let addClient = clientChannel.pipeline.addHandler(clientRelay)

                    addUpstream.and(addClient).whenComplete { setupResult in
                        switch setupResult {
                        case .failure:
                            clientChannel.close(promise: nil)
                            upstreamChannel.close(promise: nil)
                        case .success:
                            clientChannel.setOption(ChannelOptions.autoRead, value: true).whenComplete { _ in
                                clientChannel.read()
                            }
                        }
                    }
                }
            }
    }

    private func upgradeToMITM(
        clientChannel: Channel,
        host: String,
        rawAuthority: String
    ) {
        do {
            let sslContext = try CertificateManager.shared.sslContext(for: host)
            let sslHandler = NIOSSLServerHandler(context: sslContext)
            let decoder = ByteToMessageHandler(HTTPRequestDecoder(leftOverBytesStrategy: .forwardBytes))
            let encoder = HTTPResponseEncoder()
            let innerHandler = ProxyChannelHandler(
                isHTTPS: true,
                defaultHost: rawAuthority,
                listenPort: listenPort,
                eventLoopGroup: eventLoopGroup,
                clientIP: clientIP
            )

            clientChannel.pipeline.addHandlers(
                [
                    (sslHandler, "sslServer"),
                    (decoder, "httpDecoder"),
                    (encoder, "httpEncoder"),
                    (innerHandler, "proxyHandler")
                ]
            ).whenComplete { result in
                switch result {
                case .failure:
                    clientChannel.close(promise: nil)
                case .success:
                    clientChannel.setOption(ChannelOptions.autoRead, value: true).whenComplete { _ in
                        clientChannel.read()
                    }
                }
            }
        } catch {
            clientChannel.close(promise: nil)
        }
    }

    // MARK: - 明文 HTTP / 解密后 HTTPS 请求处理

    private func handleHTTPRequest(head: HTTPRequestHead, body: Data, context: ChannelHandlerContext) {
        let keepAlive = head.isKeepAlive
        let resolved = resolveURL(head: head)
        let hostHeader = head.headers.first(name: "Host") ?? defaultHost ?? resolved.host ?? "localhost"
        let (bareHost, parsedPort) = parseHostAndPort(hostHeader, defaultPort: isHTTPS ? 443 : 80)

        // 1. 拦截手机证书安装短链 http://mitm.it 或直连本机代理端口的浏览器请求
        let isLocalPortalHost = bareHost.lowercased() == "mitm.it" ||
            bareHost.lowercased() == "cert.liteproxy" ||
            (!isHTTPS && parsedPort == listenPort && isOwnHost(bareHost))

        if isLocalPortalHost {
            serveMobileCertPortal(head: head, context: context, keepAlive: keepAlive)
            return
        }

        // 2. WebSocket 升级握手透传，保证手机 App 长连接不断线
        if head.headers.first(name: "Upgrade")?.lowercased() == "websocket" {
            establishWebSocketRelay(
                head: head,
                body: body,
                host: bareHost,
                port: parsedPort,
                context: context
            )
            return
        }

        // 3. 常规 HTTP / HTTPS / SSE 流式转发并记录
        guard let targetURL = resolved.url else {
            sendSimpleResponse(
                context: context,
                status: .badRequest,
                contentType: "text/plain; charset=utf-8",
                body: Data("Invalid Request URL".utf8),
                keepAlive: false
            )
            return
        }

        let scheme = isHTTPS ? "https" : (targetURL.scheme ?? "http")
        let displayHost = targetURL.host ?? bareHost
        let displayPath = resolved.displayPath
        let fullURLString = targetURL.absoluteString
        let headerItems = head.headers.map { KeyValueItem(name: $0.name, value: $0.value) }
        let ip = self.clientIP
        let channel = context.channel
        let method = head.method.rawValue
        let headers = head.headers

        Task { @MainActor in
            let session = TrafficStore.shared.createSession(
                clientIP: ip,
                scheme: scheme,
                method: method,
                host: displayHost,
                path: displayPath,
                fullURL: fullURLString,
                isHTTPS: self.isHTTPS,
                requestHeaders: headerItems,
                requestBody: body
            )
            UpstreamForwarder.shared.forward(
                method: method,
                url: targetURL,
                headers: headers,
                body: body,
                keepAlive: keepAlive,
                channel: channel,
                session: session
            )
        }
    }

    private func serveMobileCertPortal(head: HTTPRequestHead, context: ChannelHandlerContext, keepAlive: Bool) {
        let reqPath = URL(string: head.uri)?.path ?? head.uri
        if reqPath == "/cert.cer" || reqPath == "/cert.pem" || reqPath.hasSuffix(".cer") {
            let data = reqPath.hasSuffix(".pem")
                ? CertificateManager.shared.caPEMData
                : CertificateManager.shared.caDERData
            sendSimpleResponse(
                context: context,
                status: .ok,
                contentType: "application/x-x509-ca-cert",
                extraHeaders: [
                    ("Content-Disposition", "attachment; filename=\"LiteProxy-Root-CA.cer\"")
                ],
                body: data,
                keepAlive: keepAlive
            )
        } else {
            let html = CertificateManager.shared.mobilePortalHTML(
                proxyHost: NetworkUtils.primaryLANIP(),
                proxyPort: listenPort
            )
            sendSimpleResponse(
                context: context,
                status: .ok,
                contentType: "text/html; charset=utf-8",
                body: Data(html.utf8),
                keepAlive: keepAlive
            )
        }
    }

    private func establishWebSocketRelay(
        head: HTTPRequestHead,
        body: Data,
        host: String,
        port: Int,
        context: ChannelHandlerContext
    ) {
        let channel = context.channel
        _ = channel.setOption(ChannelOptions.autoRead, value: false)

        let rawReq = serializeHTTPRequest(head: head, body: body)
        let clientRelay = TunnelRelayHandler()
        let upstreamRelay = TunnelRelayHandler()

        let bootstrap = ClientBootstrap(group: eventLoopGroup)
            .channelInitializer { [isHTTPS] upstreamChannel in
                if isHTTPS {
                    do {
                        let tlsConfig = TLSConfiguration.makeClientConfiguration()
                        let sslCtx = try NIOSSLContext(configuration: tlsConfig)
                        let sslClient = try NIOSSLClientHandler(context: sslCtx, serverHostname: host)
                        return upstreamChannel.pipeline.addHandlers([sslClient, upstreamRelay])
                    } catch {
                        return upstreamChannel.eventLoop.makeFailedFuture(error)
                    }
                } else {
                    return upstreamChannel.pipeline.addHandler(upstreamRelay)
                }
            }

        bootstrap.connect(host: host, port: port).whenComplete { result in
            switch result {
            case .failure:
                channel.close(promise: nil)
            case .success(let upstreamChannel):
                clientRelay.bindPeer(upstreamChannel)
                upstreamRelay.bindPeer(channel)

                var reqBuf = upstreamChannel.allocator.buffer(capacity: rawReq.count)
                reqBuf.writeBytes(rawReq)
                upstreamChannel.writeAndFlush(reqBuf, promise: nil)

                channel.pipeline.removeHandler(name: "httpDecoder").flatMap {
                    channel.pipeline.removeHandler(name: "httpEncoder")
                }.flatMap {
                    channel.pipeline.addHandler(clientRelay)
                }.flatMap {
                    channel.pipeline.removeHandler(self)
                }.whenComplete { setupResult in
                    switch setupResult {
                    case .failure:
                        channel.close(promise: nil)
                        upstreamChannel.close(promise: nil)
                    case .success:
                        channel.setOption(ChannelOptions.autoRead, value: true).whenComplete { _ in
                            channel.read()
                        }
                    }
                }
            }
        }
    }

    // MARK: - 辅助方法

    private func serializeHTTPRequest(head: HTTPRequestHead, body: Data) -> Data {
        var text = "\(head.method.rawValue) \(head.uri) HTTP/1.1\r\n"
        for header in head.headers {
            if header.name.lowercased() == "proxy-connection" { continue }
            text += "\(header.name): \(header.value)\r\n"
        }
        text += "\r\n"
        var data = Data(text.utf8)
        data.append(body)
        return data
    }

    private func sendSimpleResponse(
        context: ChannelHandlerContext,
        status: HTTPResponseStatus,
        contentType: String,
        extraHeaders: [(String, String)] = [],
        body: Data,
        keepAlive: Bool
    ) {
        var headers = HTTPHeaders()
        headers.add(name: "Content-Type", value: contentType)
        headers.add(name: "Content-Length", value: "\(body.count)")
        headers.add(name: "Connection", value: keepAlive ? "keep-alive" : "close")
        for (k, v) in extraHeaders {
            headers.add(name: k, value: v)
        }
        let head = HTTPResponseHead(version: .http1_1, status: status, headers: headers)
        context.write(wrapOutboundOut(.head(head)), promise: nil)
        var buffer = context.channel.allocator.buffer(capacity: body.count)
        buffer.writeBytes(body)
        context.write(wrapOutboundOut(.body(.byteBuffer(buffer))), promise: nil)
        let future = context.writeAndFlush(wrapOutboundOut(.end(nil)))
        if !keepAlive {
            future.whenComplete { _ in
                context.close(promise: nil)
            }
        }
    }

    private func resolveURL(head: HTTPRequestHead) -> (url: URL?, host: String?, displayPath: String) {
        let uri = head.uri
        if uri.hasPrefix("http://") || uri.hasPrefix("https://"), let url = URL(string: uri) {
            let queryPart = url.query.map { "?\($0)" } ?? ""
            let path = (url.path.isEmpty ? "/" : url.path) + queryPart
            return (url, url.host, path)
        }

        let scheme = isHTTPS ? "https" : "http"
        let hostVal = head.headers.first(name: "Host") ?? defaultHost ?? "localhost"
        let normalizedPath = uri.hasPrefix("/") ? uri : "/\(uri)"
        let url = URL(string: "\(scheme)://\(hostVal)\(normalizedPath)")
        return (url, url?.host, normalizedPath)
    }

    private func parseHostAndPort(_ authority: String, defaultPort: Int) -> (String, Int) {
        let trimmed = authority.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("["), let closeBracket = trimmed.firstIndex(of: "]") {
            let host = String(trimmed[trimmed.index(after: trimmed.startIndex)..<closeBracket])
            let remainder = trimmed[trimmed.index(after: closeBracket)...]
            if remainder.hasPrefix(":"), let port = Int(remainder.dropFirst()) {
                return (host, port)
            }
            return (host, defaultPort)
        }
        let parts = trimmed.split(separator: ":", maxSplits: 1).map(String.init)
        if parts.count == 2, let port = Int(parts[1]) {
            return (parts[0], port)
        }
        return (parts.first ?? "localhost", defaultPort)
    }

    private func isOwnHost(_ host: String) -> Bool {
        let lower = host.lowercased()
        if lower == "127.0.0.1" || lower == "localhost" { return true }
        return NetworkUtils.getLANIPAddresses().contains(lower)
    }
}

private extension ChannelPipeline {
    func addHandlers(_ handlers: [(ChannelHandler, String)]) -> EventLoopFuture<Void> {
        var future: EventLoopFuture<Void> = eventLoop.makeSucceededVoidFuture()
        for (handler, name) in handlers {
            future = future.flatMap {
                self.addHandler(handler, name: name)
            }
        }
        return future
    }
}
