import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct MobileSetupSheet: View {
    @Bindable var store: TrafficStore
    @Bindable var server: ProxyServer
    @Environment(\.dismiss) private var dismiss

    @LocalState private var newBypassHost: String = ""
    @LocalState private var portInputText: String = "8867"
    @LocalState private var copiedAddress: Bool = false
    @LocalState private var demoRunning: Bool = false

    private var strings: AppStrings {
        store.strings
    }

    private var lanIPs: [String] {
        NetworkUtils.getLANIPAddresses()
    }

    private var primaryAddress: String {
        "\(lanIPs.first ?? "127.0.0.1"):\(String(server.port))"
    }

    private var portalURLString: String {
        "http://\(lanIPs.first ?? "127.0.0.1"):\(String(server.port))/"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 顶部极简标题栏
            HStack {
                Text(verbatim: strings.setupTitle)
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                GhostTextButton(title: strings.done, isPrimaryText: true) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 18)
            .frame(height: 44)
            .background(Color(nsColor: .textBackgroundColor))

            Divider()

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 18) {
                    // 第一部分：二维码 + 代理地址 + 端口设置 + 证书引导
                    HStack(alignment: .top, spacing: 18) {
                        VStack(spacing: 8) {
                            if let qr = NetworkUtils.generateQRCode(from: portalURLString, dimension: 148) {
                                Image(nsImage: qr)
                                    .interpolation(.none)
                                    .resizable()
                                    .frame(width: 148, height: 148)
                                    .padding(8)
                                    .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10)
                                            .stroke(Color.primary.opacity(0.12), lineWidth: 1)
                                    )
                            }
                            Text(verbatim: portalURLString)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }

                        VStack(alignment: .leading, spacing: 10) {
                            Text(verbatim: strings.proxyAddrLabel)
                                .font(.system(size: 12.5, weight: .semibold))

                            HStack(spacing: 8) {
                                Text(verbatim: primaryAddress)
                                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))

                                GhostTextButton(
                                    title: copiedAddress ? strings.copied : strings.copy,
                                    widthPresets: [strings.copy, strings.copied],
                                    isPrimaryText: true
                                ) {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(primaryAddress, forType: .string)
                                    copiedAddress = true
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                                        copiedAddress = false
                                    }
                                }
                            }

                            if lanIPs.count > 1 {
                                Text(verbatim: "\(strings.multiLanIPPrefix)\(lanIPs.joined(separator: ", "))")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }

                            // 监听端口设置
                            HStack(spacing: 8) {
                                Text(verbatim: strings.portLabel)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)

                                TextField("8867", text: $portInputText)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 12, design: .monospaced))
                                    .padding(.horizontal, 8)
                                    .frame(width: 72, height: 24)
                                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.primary.opacity(0.15), lineWidth: 1))

                                SolidMinimalButton(title: server.isRunning ? strings.applyAndRestart : strings.startProxy) {
                                    if let newPort = Int(portInputText), (1024...65535).contains(newPort) {
                                        server.start(port: newPort)
                                    }
                                }

                                if server.isRunning {
                                    GhostTextButton(title: strings.stopProxy) {
                                        server.stop()
                                    }
                                }
                            }

                            Divider()

                            Text(verbatim: strings.certGuideTitle)
                                .font(.system(size: 12.5, weight: .semibold))

                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: strings.certUrlHint)
                                Text(verbatim: strings.certIOSStep)
                                Text(verbatim: strings.certAndroidStep)
                            }
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                            HStack(spacing: 10) {
                                GhostTextButton(title: strings.exportCert, isPrimaryText: true) {
                                    exportCertificate()
                                }
                                GhostTextButton(title: strings.revealInFinder) {
                                    NSWorkspace.shared.activateFileViewerSelecting([CertificateManager.shared.caCertDERURL])
                                }
                                Spacer()
                                SolidMinimalButton(
                                    title: demoRunning ? strings.sendingDemo : strings.sendDemo,
                                    disabled: demoRunning || !server.isRunning
                                ) {
                                    triggerDemoTraffic()
                                }
                            }
                            .padding(.top, 2)
                        }
                    }
                    .padding(14)
                    .background(Color.primary.opacity(0.02), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.08), lineWidth: 1))

                    // 第二部分：SSL 免解密白名单管理
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: strings.bypassTitle)
                                    .font(.system(size: 12.5, weight: .semibold))
                                Text(verbatim: strings.bypassDesc)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            GhostTextButton(title: strings.resetDefault, fontSize: 11.5) {
                                store.resetDefaultBypassPatterns()
                            }
                        }

                        HStack(spacing: 8) {
                            TextField(strings.bypassPlaceholder, text: $newBypassHost)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12))
                                .padding(.horizontal, 8)
                                .frame(height: 26)
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.15), lineWidth: 1))
                                .onSubmit {
                                    addBypassPattern()
                                }

                            SolidMinimalButton(
                                title: strings.add,
                                disabled: newBypassHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ) {
                                addBypassPattern()
                            }
                        }

                        LazyVStack(spacing: 4) {
                            ForEach(store.bypassPatterns, id: \.self) { pattern in
                                HStack {
                                    Text(verbatim: pattern)
                                        .font(.system(size: 12, design: .monospaced))
                                    Spacer()
                                    Button {
                                        store.removeBypassPattern(pattern)
                                    } label: {
                                        Text(verbatim: strings.remove)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(.red)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 6))
                            }
                        }
                    }
                    .padding(14)
                    .background(Color.primary.opacity(0.02), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.08), lineWidth: 1))
                }
                .padding(18)
                .subtleScrollbar()
            }
        }
        .frame(width: 720, height: 560)
        .background(Color(nsColor: .textBackgroundColor))
        .onAppear {
            portInputText = String(server.port)
        }
    }

    private func addBypassPattern() {
        store.addBypassPattern(newBypassHost)
        newBypassHost = ""
    }

    private func triggerDemoTraffic() {
        guard !demoRunning else { return }
        demoRunning = true
        if !store.isCapturing {
            store.isCapturing = true
        }
        let port = server.port
        Task {
            await DemoTrafficGenerator.shared.runDemo(proxyPort: port)
            demoRunning = false
            dismiss()
        }
    }

    private func exportCertificate() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "LiteProxy-Root-CA.cer"
        panel.allowedContentTypes = [UTType(filenameExtension: "cer") ?? .data]
        panel.begin { response in
            if response == .OK, let destURL = panel.url {
                try? CertificateManager.shared.caDERData.write(to: destURL)
            }
        }
    }
}
