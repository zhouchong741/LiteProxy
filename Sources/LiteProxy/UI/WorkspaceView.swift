import AppKit
import SwiftUI

struct WorkspaceView: View {
    @Bindable var store: TrafficStore
    @Bindable var server: ProxyServer

    @LocalState private var showMobileSheet: Bool = false
    @LocalState private var showNoisePopover: Bool = false
    @LocalState private var newNoiseInput: String = ""
    @LocalState private var copiedAddress: Bool = false

    private var strings: AppStrings {
        store.strings
    }

    private var lanIP: String {
        NetworkUtils.primaryLANIP()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            topToolbar
            Divider()
            mainWorkspace
            Divider()
            bottomStatusBar
        }
        .background(Color(nsColor: .textBackgroundColor))
        .sheet(isPresented: $showMobileSheet) {
            MobileSetupSheet(store: store, server: server)
        }
    }

    // MARK: - V5 单行轻盈无框顶栏

    private var topToolbar: some View {
        HStack(spacing: 4) {
            // 左侧：抓包状态 + 清空 + 收起列表 + 搜索 + 类型筛选 + 过滤浮层
            HStack(spacing: 4) {
                GhostTextButton(
                    title: store.isCapturing ? strings.capturing : strings.paused,
                    widthPresets: [strings.capturing, strings.paused],
                    textAlignment: .leading,
                    dotColor: store.isCapturing ? AppPalette.status2xx : AppPalette.status4xx,
                    isPrimaryText: true
                ) {
                    store.isCapturing.toggle()
                }

                GhostTextButton(title: strings.clear) {
                    store.clear()
                }
                .keyboardShortcut("k", modifiers: .command)

                GhostTextButton(
                    title: store.isLeftCollapsed ? strings.showList : strings.hideList,
                    widthPresets: [strings.hideList, strings.showList],
                    textAlignment: .center
                ) {
                    store.isLeftCollapsed.toggle()
                }
                .keyboardShortcut("b", modifiers: .command)

                Divider()
                    .frame(height: 14)
                    .padding(.horizontal, 4)

                // 轻量细边搜索框（内置无框微胶囊「含报文/Body」开关，无放大镜、无原生紫色复选框）
                HStack(spacing: 4) {
                    TextField(strings.searchPlaceholder, text: $store.searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .frame(minWidth: 100)

                    if !store.searchText.isEmpty {
                        Button {
                            store.searchText = ""
                        } label: {
                            Text(verbatim: "×")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        store.searchInBody.toggle()
                    } label: {
                        Text(verbatim: strings.withBody)
                            .font(.system(size: 11, weight: .regular))
                            .foregroundStyle(store.searchInBody ? Color.primary : Color.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                store.searchInBody ? Color.primary.opacity(0.08) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 4)
                            )
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                }
                .padding(.horizontal, 8)
                .frame(minWidth: 150, maxWidth: 320)
                .frame(height: 26)
                .background(Color.primary.opacity(0.02), in: RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.primary.opacity(0.14), lineWidth: 1)
                )

                // 筛选设置：类型 + 域名聚焦 + 降噪，统一收纳到一个图标
                let activeFilterCount = store.noisePatterns.count + store.focusedHosts.count + (store.categoryFilter == .all ? 0 : 1)
                Button {
                    showNoisePopover.toggle()
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(showNoisePopover ? Color.primary : Color.secondary)
                        .frame(width: 26, height: 26)
                        .background(
                            showNoisePopover ? Color.primary.opacity(0.06) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6)
                        )
                        .overlay(alignment: .topTrailing) {
                            Circle()
                                .fill(AppPalette.status2xx)
                                .frame(width: 5, height: 5)
                                .opacity(activeFilterCount > 0 ? 1 : 0)
                                .padding(5)
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .help("\(strings.filters) (\(String(activeFilterCount)))")
                .popover(isPresented: $showNoisePopover, arrowEdge: .bottom) {
                    noiseAndHostPopover
                }
            }

            Spacer(minLength: 8)

            // 右侧：IP:Port 复制 + 代理配置 + 中英文微灰槽切换
            HStack(spacing: 4) {
                let addrText = "\(lanIP):\(String(server.port))"
                GhostTextButton(
                    title: copiedAddress ? strings.copied : addrText,
                    widthPresets: [addrText, strings.copied],
                    textAlignment: .center,
                    isPrimaryText: false,
                    forcePrimaryColor: copiedAddress,
                    isMonospaced: true
                ) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(addrText, forType: .string)
                    copiedAddress = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                        copiedAddress = false
                    }
                }

                GhostTextButton(title: strings.proxyAndCert) {
                    showMobileSheet = true
                }

                Divider()
                    .frame(height: 14)
                    .padding(.horizontal, 4)

                GhostTextButton(
                    title: store.language.label,
                    widthPresets: AppLanguage.allCases.map(\.label),
                    textAlignment: .center
                ) {
                    store.language = (store.language == .zh) ? .en : .zh
                }
            }
            .fixedSize()
        }
        .padding(.horizontal, 10)
        .frame(height: 40)
        .background(Color(nsColor: .textBackgroundColor))
    }

    // MARK: - 主工作台（黄金 38% : 62% 分栏，支持收起左栏）

    @ViewBuilder
    private var mainWorkspace: some View {
        if store.isLeftCollapsed {
            InspectorsView(session: store.selectedSession, strings: strings)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HSplitView {
                SessionTableView(store: store)
                    .frame(minWidth: 340, idealWidth: 465, maxWidth: 640)
                InspectorsView(session: store.selectedSession, strings: strings)
                    .frame(minWidth: 520, idealWidth: 775, maxWidth: .infinity)
            }
        }
    }

    // MARK: - 极简白底状态栏

    private var bottomStatusBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Circle()
                    .fill(server.isRunning ? AppPalette.status2xx : AppPalette.status5xx)
                    .frame(width: 6, height: 6)
                Text(verbatim: strings.footerStatus(running: server.isRunning, port: server.port, errorMessage: server.errorMessage))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(server.errorMessage != nil ? AppPalette.status5xx : .secondary)
                    .lineLimit(1)
            }

            Spacer()

            Text(verbatim: strings.footerCount(shown: store.filteredSessions.count, total: store.sessions.count))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .frame(height: 26)
        .background(Color(nsColor: .textBackgroundColor))
    }

    // MARK: - 域名聚焦与杂音降噪 Popover

    private var noiseAndHostPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(verbatim: strings.noiseTitle)
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                GhostTextButton(title: strings.resetDefault, fontSize: 11.5, height: 22, horizontalPadding: 6) {
                    store.resetDefaultNoisePatterns()
                    store.clearFocusedHosts()
                    store.categoryFilter = .all
                    store.hideTunnels = true
                    store.hideNoise = true
                }
            }

            Divider()

            // 类型筛选
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: strings.typeFilter)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                HStack(spacing: 2) {
                    ForEach(QuickFilter.allCases) { filter in
                        SubtleSegmentButton(
                            title: strings.filterTitle(filter),
                            isActive: store.categoryFilter == filter
                        ) {
                            store.categoryFilter = filter
                        }
                    }
                }
                .padding(2)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
            }

            Divider()

            // 域名聚焦
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: strings.hostFocus)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)

                let activeHosts = store.activeHostCounts.map(\.host)
                let extraSelected = store.focusedHosts.subtracting(activeHosts).sorted()
                let allItems: [String?] = [nil] + activeHosts + extraSelected

                WrappingFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                    ForEach(Array(allItems.enumerated()), id: \.offset) { _, host in
                        let isSelected = host.map { store.focusedHosts.contains($0) } ?? store.focusedHosts.isEmpty
                        let title = host ?? strings.allHosts
                        Button {
                            if let host {
                                store.toggleFocusedHost(host)
                            } else {
                                store.clearFocusedHosts()
                            }
                        } label: {
                            Text(verbatim: title)
                                .font(.system(size: 11.5, weight: .regular))
                                .lineLimit(1)
                                .foregroundStyle(isSelected ? Color(nsColor: .textBackgroundColor) : .secondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3.5)
                                .background(
                                    isSelected ? Color.primary : Color.primary.opacity(0.06),
                                    in: RoundedRectangle(cornerRadius: 5)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Toggle(strings.hideTunnels, isOn: $store.hideTunnels)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))
                Toggle(strings.hideNoise, isOn: $store.hideNoise)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))
            }

            HStack(spacing: 6) {
                TextField(strings.noisePlaceholder, text: $newNoiseInput)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.15), lineWidth: 1))
                    .onSubmit {
                        addNoisePattern()
                    }
                SolidMinimalButton(
                    title: strings.add,
                    disabled: newNoiseInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ) {
                    addNoisePattern()
                }
            }

            if store.noisePatterns.isEmpty {
                Text(verbatim: strings.emptyNoiseRules)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.vertical) {
                    VStack(spacing: 4) {
                        ForEach(store.noisePatterns, id: \.self) { rule in
                            HStack {
                                Text(verbatim: rule)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .lineLimit(1)
                                Spacer()
                                Button {
                                    store.removeNoisePattern(rule)
                                } label: {
                                    Text(verbatim: strings.remove)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(AppPalette.status5xx)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 5))
                        }
                    }
                    .subtleScrollbar()
                }
                .frame(maxHeight: 140)
            }
        }
        .padding(14)
        .frame(width: 320)
    }

    private func addNoisePattern() {
        store.addNoisePattern(newNoiseInput)
        newNoiseInput = ""
    }
}

private struct WrappingFlowLayout: Layout {
    var horizontalSpacing: CGFloat = 6
    var verticalSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0
        var maxUsedWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > 0 && currentX + size.width > maxWidth {
                currentX = 0
                currentY += lineHeight + verticalSpacing
                lineHeight = 0
            }
            maxUsedWidth = max(maxUsedWidth, currentX + size.width)
            lineHeight = max(lineHeight, size.height)
            currentX += size.width + horizontalSpacing
        }

        return CGSize(
            width: proposal.width ?? maxUsedWidth,
            height: subviews.isEmpty ? 0 : currentY + lineHeight
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var currentX: CGFloat = bounds.minX
        var currentY: CGFloat = bounds.minY
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > bounds.minX && currentX + size.width > bounds.maxX {
                currentX = bounds.minX
                currentY += lineHeight + verticalSpacing
                lineHeight = 0
            }
            subview.place(
                at: CGPoint(x: currentX, y: currentY),
                anchor: .topLeading,
                proposal: ProposedViewSize(size)
            )
            lineHeight = max(lineHeight, size.height)
            currentX += size.width + horizontalSpacing
        }
    }
}
