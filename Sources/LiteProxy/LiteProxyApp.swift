import AppKit
import SwiftUI

final class LiteProxyAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        // 点击输入框以外的任意位置时，释放输入框焦点（不吞事件）
        NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            guard let window = event.window,
                  let editor = window.firstResponder as? NSTextView,
                  editor.isFieldEditor,
                  let content = window.contentView,
                  let hit = content.hitTest(event.locationInWindow) else { return event }
            let owner = editor.delegate as? NSView
            let clickedInside = hit === editor || hit.isDescendant(of: editor)
                || (owner != nil && (hit === owner || hit.isDescendant(of: owner!)))
            if !clickedInside {
                window.makeFirstResponder(nil)
            }
            return event
        }

        // 预初始化根证书并自动启动代理监听
        _ = CertificateManager.shared
        Task { @MainActor in
            ProxyServer.shared.start()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            ProxyServer.shared.stop()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
enum LiteProxyEntry {
    static func main() {
        let args = CommandLine.arguments
        if let idx = args.firstIndex(of: "--headless-test") {
            let port: Int = (idx + 1 < args.count ? Int(args[idx + 1]) : nil) ?? 18888
            let runDemo = args.contains("--run-demo")
            _ = CertificateManager.shared
            Task { @MainActor in
                ProxyServer.shared.start(port: port, persist: false)
                print("LITEPROXY_HEADLESS_READY port=\(port)")
                fflush(stdout)
                if runDemo {
                    try? await Task.sleep(for: .milliseconds(350))
                    await DemoTrafficGenerator.shared.runDemo(proxyPort: port)
                    try? await Task.sleep(for: .milliseconds(250))
                    print("TOTAL_SESSIONS=\(TrafficStore.shared.sessions.count)")
                    for s in TrafficStore.shared.sessions {
                        print("SESSION #\(s.sequenceNumber) \(s.method) \(s.path) -> status=\(s.statusCode.map(String.init) ?? "nil") state=\(s.state) sseFrames=\(s.sseFrames.count) mergedLen=\(s.sseMergedText.count)")
                    }
                    fflush(stdout)
                    ProxyServer.shared.stop()
                    exit(0)
                }
            }
            RunLoop.main.run()
        } else {
            LiteProxyGUIApp.main()
        }
    }
}

struct LiteProxyGUIApp: App {
    @NSApplicationDelegateAdaptor(LiteProxyAppDelegate.self) private var appDelegate

    private let store = TrafficStore.shared
    private let server = ProxyServer.shared

    var body: some Scene {
        WindowGroup("LiteProxy") {
            WorkspaceView(store: store, server: server)
                .frame(minWidth: 960, minHeight: 620)
        }
        .defaultSize(width: 1240, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu(store.language == .zh ? "抓包控制" : "Capture") {
                Button(store.isCapturing ? store.strings.paused : store.strings.capturing) {
                    store.isCapturing.toggle()
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])

                Button(store.strings.clear) {
                    store.clear()
                }
                .keyboardShortcut("k", modifiers: .command)
            }
        }
    }
}
