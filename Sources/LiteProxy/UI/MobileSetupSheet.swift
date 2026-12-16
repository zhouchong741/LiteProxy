import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct MobileSetupSheet: View {
    @Bindable var store: TrafficStore
    @Bindable var server: ProxyServer
    @Environment(\.dismiss) private var dismiss

    @LocalState private var newBypassHost: String = ""
    @LocalState private var portInputText: String = "8867"
    @LocalState private var demoRunning: Bool = false
    @LocalState private var copiedPortalURL: Bool = false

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
        let portDirty = portInputText.trimmingCharacters(in: .whitespacesAndNewlines) != String(server.port)
        let badgeColor = server.isRunning ? AppPalette.status2xx : AppPalette.status5xx
        let badgeTextColor = server.isRunning ? AppPalette.statusBadge2xx : AppPalette.status5xx

        VStack(alignment: .leading, spacing: 0) {
            // 顶部极简标题栏（含状态微胶囊与发送测试流量入口）
            HStack(spacing: 10) {
                Text(verbatim: strings.setupTitle)
                    .font(.system(size: 13.5, weight: .semibold))

                HStack(spacing: 5) {
                    Circle()
                        .fill(badgeColor)
                        .frame(width: 5, height: 5)
                    Text(verbatim: server.isRunning ? strings.proxyListeningBadge(server.port) : strings.proxyStoppedBadge)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(badgeTextColor)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(badgeColor.opacity(0.11), in: RoundedRectangle(cornerRadius: 5))

                Spacer()

                SubtleOutlineButton(
                    title: demoRunning ? strings.sendingDemo : strings.sendDemo,
                    dotColor: AppPalette.status3xx,
                    disabled: demoRunning || !server.isRunning,
                    fontSize: 11.5,
                    height: 25
                ) {
                    triggerDemoTraffic()
                }

                Divider()
                    .frame(height: 14)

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
                VStack(alignment: .leading, spacing: 14) {
                    // 第一部分：紧凑单行代理控制条
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 10) {
                            Text(verbatim: strings.proxyAddrLabel)
                                .font(.system(size: 12.5, weight: .semibold))
                                .fixedSize()

                            HStack(spacing: 4) {
                                Text(verbatim: primaryAddress)
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .fixedSize()
                                    .textSelection(.enabled)
                                GhostCopyIconButton(boxSize: 20, iconSize: 11.5) {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(primaryAddress, forType: .string)
                                }
                                .help(strings.copy)
                            }
                            .padding(.leading, 9)
                            .padding(.trailing, 4)
                            .padding(.vertical, 2.5)
                            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color.primary.opacity(0.09), lineWidth: 1)
                            )

                            Spacer(minLength: 8)

                            HStack(spacing: 7) {
                                Text(verbatim: strings.portLabel)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                    .fixedSize()

                                TextField("8867", text: $portInputText)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 12, design: .monospaced))
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 6)
                                    .frame(width: 56, height: 25)
                                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.14), lineWidth: 1))
                                    .onSubmit {
                                        applyPort()
                                    }

                                if portDirty || !server.isRunning {
                                    SolidMinimalButton(
                                        title: server.isRunning ? strings.applyAndRestart : strings.startProxy,
                                        height: 25
                                    ) {
                                        applyPort()
                                    }
                                } else {
                                    SubtleOutlineButton(title: strings.applyAndRestart, fontSize: 11.5, height: 25) {
                                        applyPort()
                                    }
                                }

                                if server.isRunning {
                                    SubtleOutlineButton(
                                        title: strings.stopProxy,
                                        destructiveHover: true,
                                        fontSize: 11.5,
                                        height: 25
                                    ) {
                                        server.stop()
                                    }
                                }
                            }
                        }

                        if lanIPs.count > 1 {
                            Text(verbatim: "\(strings.multiLanIPPrefix)\(lanIPs.joined(separator: ", "))")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(Color.primary.opacity(0.022), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.09), lineWidth: 1))

                    // 第二部分：左右顶底严丝合缝对齐且呼吸节奏均衡的证书引导卡
                    HStack(alignment: .top, spacing: 18) {
                        VStack(spacing: 0) {
                            if let qr = NetworkUtils.generateQRCode(from: portalURLString, dimension: 118) {
                                Image(nsImage: qr)
                                    .interpolation(.none)
                                    .resizable()
                                    .frame(width: 118, height: 118)
                                    .padding(8)
                                    .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10)
                                            .stroke(Color.black.opacity(0.10), lineWidth: 1)
                                    )
                            }

                            Spacer(minLength: 8)

                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(portalURLString, forType: .string)
                                copiedPortalURL = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) {
                                    copiedPortalURL = false
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(verbatim: copiedPortalURL ? strings.urlCopied : strings.scanToDownloadCA)
                                        .font(.system(size: 11))
                                        .foregroundStyle(copiedPortalURL ? AppPalette.statusBadge2xx : .secondary)
                                        .fixedSize()
                                    Image(systemName: copiedPortalURL ? "checkmark" : "doc.on.doc")
                                        .font(.system(size: 9.5, weight: .regular))
                                        .foregroundStyle(copiedPortalURL ? AppPalette.statusBadge2xx : .secondary)
                                }
                                .padding(.horizontal, 8)
                                .frame(minWidth: 134)
                                .frame(height: 26)
                                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 6))
                                .contentShape(RoundedRectangle(cornerRadius: 6))
                            }
                            .buttonStyle(.plain)
                            .help(portalURLString)
                        }
                        .frame(width: 140)
                        .frame(maxHeight: .infinity, alignment: .top)

                        VStack(alignment: .leading, spacing: 0) {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(verbatim: strings.certGuideTitle)
                                        .font(.system(size: 12.5, weight: .semibold))
                                    Spacer()
                                    Text(verbatim: strings.certFirstTimeTag)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.tertiary)
                                }

                                Text(verbatim: strings.certUrlHint)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            VStack(alignment: .leading, spacing: 10) {
                                platformGuideRow(tag: "iOS", text: strings.certIOSStepBody)
                                platformGuideRow(tag: "Android", text: strings.certAndroidStepBody)
                            }
                            .padding(.top, 12)

                            Spacer(minLength: 14)

                            HStack(spacing: 8) {
                                SubtleOutlineButton(
                                    title: strings.exportCert,
                                    systemIcon: "arrow.down.to.line",
                                    fontSize: 11.5,
                                    height: 26
                                ) {
                                    exportCertificate()
                                }
                                SubtleOutlineButton(
                                    title: strings.revealInFinder,
                                    systemIcon: "folder",
                                    fontSize: 11.5,
                                    height: 26
                                ) {
                                    NSWorkspace.shared.activateFileViewerSelecting([CertificateManager.shared.caCertDERURL])
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(14)
                    .background(Color.primary.opacity(0.022), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.09), lineWidth: 1))

                    // 第二部分：SSL 免解密白名单管理（紧凑 2 列网格）
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: strings.bypassTitle)
                                    .font(.system(size: 12.5, weight: .semibold))
                                Text(verbatim: strings.bypassDesc)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            GhostTextButton(title: strings.resetDefault, fontSize: 11.5, height: 22, horizontalPadding: 6) {
                                store.resetDefaultBypassPatterns()
                            }
                        }

                        HStack(spacing: 8) {
                            TextField(strings.bypassPlaceholder, text: $newBypassHost)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12))
                                .padding(.horizontal, 9)
                                .frame(height: 27)
                                .background(Color.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.14), lineWidth: 1))
                                .onSubmit {
                                    addBypassPattern()
                                }

                            SolidMinimalButton(
                                title: strings.add,
                                disabled: newBypassHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                height: 27
                            ) {
                                addBypassPattern()
                            }
                        }

                        if store.bypassPatterns.isEmpty {
                            Text(verbatim: strings.emptyBypassList)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.tertiary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                        } else {
                            LazyVGrid(
                                columns: [
                                    GridItem(.flexible(), spacing: 6),
                                    GridItem(.flexible(), spacing: 6)
                                ],
                                spacing: 6
                            ) {
                                ForEach(store.bypassPatterns, id: \.self) { pattern in
                                    HStack(spacing: 6) {
                                        Text(verbatim: pattern)
                                            .font(.system(size: 11.5, design: .monospaced))
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Spacer(minLength: 4)
                                        MinimalRemoveIconButton(helpText: strings.remove) {
                                            store.removeBypassPattern(pattern)
                                        }
                                    }
                                    .padding(.leading, 9)
                                    .padding(.trailing, 5)
                                    .padding(.vertical, 3.5)
                                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                                    )
                                }
                            }
                        }
                    }
                    .padding(14)
                    .background(Color.primary.opacity(0.022), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.09), lineWidth: 1))
                }
                .padding(18)
                .subtleScrollbar()
            }
        }
        .frame(width: 680, height: 552)
        .background(Color(nsColor: .textBackgroundColor))
        .onAppear {
            portInputText = String(server.port)
            DispatchQueue.main.async {
                NSApp.keyWindow?.makeFirstResponder(nil)
            }
        }
    }

    private func platformGuideRow(tag: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(verbatim: tag)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(.primary)
                .frame(width: 54)
                .padding(.vertical, 1.5)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 4))
                .padding(.top, 1)
            Text(verbatim: text)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func applyPort() {
        if let newPort = Int(portInputText), (1024...65535).contains(newPort) {
            server.start(port: newPort)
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
