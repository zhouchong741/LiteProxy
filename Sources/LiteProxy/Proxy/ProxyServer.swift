import Foundation
import NIOCore
import NIOHTTP1
import NIOPosix
import Observation

private final class ActiveChannelBag: @unchecked Sendable {
    private let lock = NSLock()
    private var channels: [ObjectIdentifier: Channel] = [:]

    func track(_ channel: Channel) {
        let key = ObjectIdentifier(channel)
        lock.lock()
        channels[key] = channel
        lock.unlock()

        channel.closeFuture.whenComplete { [weak self] _ in
            guard let self else { return }
            self.lock.lock()
            self.channels.removeValue(forKey: key)
            self.lock.unlock()
        }
    }

    func closeAll() {
        lock.lock()
        let snapshot = Array(channels.values)
        channels.removeAll()
        lock.unlock()

        for ch in snapshot {
            ch.close(promise: nil)
        }
    }
}

@MainActor
@Observable
final class ProxyServer {
    static let shared = ProxyServer()

    private let portDefaultsKey = "LiteProxy.ListenPort.v1"
    static let defaultPort = 8867

    var port: Int
    var isRunning: Bool = false
    var statusMessage: String = "未启动"
    var errorMessage: String?

    private var group: MultiThreadedEventLoopGroup?
    private var serverChannel: Channel?
    private let activeChannels = ActiveChannelBag()

    init() {
        let saved = UserDefaults.standard.integer(forKey: portDefaultsKey)
        self.port = (1024...65535).contains(saved) ? saved : Self.defaultPort
    }

    func start(port newPort: Int? = nil, persist: Bool = true) {
        if let newPort {
            self.port = newPort
            if persist {
                UserDefaults.standard.set(newPort, forKey: portDefaultsKey)
            }
        }

        let targetPort = self.port
        let previousChannel = serverChannel
        stop()

        if let previousChannel {
            previousChannel.closeFuture.whenComplete { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.group == nil, self.port == targetPort else { return }
                    self.bindServer(targetPort: targetPort)
                }
            }
        } else {
            bindServer(targetPort: targetPort)
        }
    }

    private func bindServer(targetPort: Int) {
        let eventLoopGroup = MultiThreadedEventLoopGroup(numberOfThreads: System.coreCount)
        self.group = eventLoopGroup
        let channelBag = self.activeChannels

        let bootstrap = ServerBootstrap(group: eventLoopGroup)
            .serverChannelOption(ChannelOptions.backlog, value: 256)
            .serverChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .childChannelInitializer { channel in
                channelBag.track(channel)
                let clientIP = channel.remoteAddress?.ipAddress ?? "127.0.0.1"
                let decoder = ByteToMessageHandler(HTTPRequestDecoder(leftOverBytesStrategy: .forwardBytes))
                let encoder = HTTPResponseEncoder()
                let handler = ProxyChannelHandler(
                    isHTTPS: false,
                    defaultHost: nil,
                    listenPort: targetPort,
                    eventLoopGroup: eventLoopGroup,
                    clientIP: clientIP
                )
                return channel.pipeline.addHandler(decoder, name: "httpDecoder").flatMap {
                    channel.pipeline.addHandler(encoder, name: "httpEncoder")
                }.flatMap {
                    channel.pipeline.addHandler(handler, name: "proxyHandler")
                }
            }
            .childChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .childChannelOption(ChannelOptions.maxMessagesPerRead, value: 16)
            .childChannelOption(ChannelOptions.recvAllocator, value: AdaptiveRecvByteBufferAllocator())

        bootstrap.bind(host: "0.0.0.0", port: targetPort).whenComplete { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                switch result {
                case .success(let channel):
                    self.serverChannel = channel
                    self.isRunning = true
                    self.errorMessage = nil
                    self.statusMessage = "Listening 0.0.0.0:\(targetPort)"
                case .failure(let error):
                    self.isRunning = false
                    self.errorMessage = "端口 \(targetPort) 启动失败：\(error.localizedDescription)"
                    self.statusMessage = "启动失败"
                    eventLoopGroup.shutdownGracefully(queue: DispatchQueue.global(qos: .utility)) { _ in }
                    if self.group === eventLoopGroup {
                        self.group = nil
                    }
                }
            }
        }
    }

    func stop() {
        isRunning = false
        statusMessage = "已停止"
        let channelToClose = serverChannel
        let groupToShutdown = group
        serverChannel = nil
        group = nil

        channelToClose?.close(promise: nil)
        activeChannels.closeAll()
        groupToShutdown?.shutdownGracefully(queue: DispatchQueue.global(qos: .utility)) { _ in }
    }
}
