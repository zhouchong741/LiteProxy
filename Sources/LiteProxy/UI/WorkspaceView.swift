import AppKit
import SwiftUI

private enum SearchPaneTarget {
    case list
    case response
}

struct WorkspaceView: View {
    @Bindable var store: TrafficStore
    @Bindable var server: ProxyServer

    @LocalState private var showMobileSheet: Bool = false
    @LocalState private var showNoisePopover: Bool = false
    @LocalState private var showColumnPopover: Bool = false
    @LocalState private var newNoiseInput: String = ""
    @LocalState private var activeSearchPane: SearchPaneTarget = .list
    @LocalState private var listSearchFocusToken: Int = 0
    @LocalState private var isListSearchFocused: Bool = false

    private var strings: AppStrings {
        store.strings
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
        .onReceive(NotificationCenter.default.publisher(for: .triggerFind)) { _ in
            let canSearchResponse = store.selectedSession.map { $0.state != .tunnel && !$0.isSSE } ?? false
            if (activeSearchPane == .response || store.isLeftCollapsed) && canSearchResponse {
                NotificationCenter.default.post(name: .focusResponseSearch, object: nil)
            } else {
                listSearchFocusToken += 1
            }
        }
        .onAppear {
            let clearInitialFocus = {
                guard listSearchFocusToken == 0 else { return }
                for window in NSApp.windows {
                    window.initialFirstResponder = nil
                    window.makeFirstResponder(nil)
                }
            }
            DispatchQueue.main.async(execute: clearInitialFocus)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: clearInitialFocus)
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

                // 极浅无跳跃列表搜索框（内置 ⌘F 提示与「含报文/Body」开关）
                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10.5, weight: .regular))
                        .foregroundStyle(Color.secondary.opacity(isListSearchFocused ? 0.72 : 0.48))

                    StableSearchField(
                        text: $store.searchText,
                        placeholder: strings.searchPlaceholder,
                        fontSize: 12,
                        focusToken: listSearchFocusToken,
                        onFocusChange: { focused in
                            isListSearchFocused = focused
                        }
                    )
                    .frame(minWidth: 86, maxWidth: .infinity, maxHeight: .infinity)

                    if store.searchText.isEmpty {
                        Text(verbatim: "⌘F")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(Color.secondary.opacity(0.50))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 3.5))
                            .fixedSize()
                    } else {
                        Button {
                            store.searchText = ""
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 15, height: 16)
                                .contentShape(Rectangle())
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
                .padding(.horizontal, 7)
                .frame(minWidth: 168, maxWidth: 320)
                .frame(height: 26)
                .background(Color.primary.opacity(0.022), in: RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(
                            Color.primary.opacity(isListSearchFocused ? 0.16 : 0.09),
                            lineWidth: 1
                        )
                )
                .animation(.easeOut(duration: 0.12), value: isListSearchFocused)
                .help("\(strings.searchPlaceholder) (⌘F)")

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

                // 自定义列设置：紧邻筛选图标，列表收起时自动隐藏，彻底释放列表宽度
                if !store.isLeftCollapsed {
                    Button {
                        showColumnPopover.toggle()
                    } label: {
                        Image(systemName: "rectangle.split.3x1")
                            .font(.system(size: 12.5, weight: .regular))
                            .foregroundStyle(showColumnPopover ? Color.primary : Color.secondary)
                            .frame(width: 26, height: 26)
                            .background(
                                showColumnPopover ? Color.primary.opacity(0.06) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 6)
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .help(strings.colsTitle)
                    .popover(isPresented: $showColumnPopover, arrowEdge: .bottom) {
                        ColumnCustomizationPopoverView(store: store)
                    }
                }
            }

            Spacer(minLength: 8)

            // 右侧：代理配置 + 中英文切换
            HStack(spacing: 4) {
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
        .onHover { hovering in
            if hovering {
                activeSearchPane = .list
            }
        }
    }

    // MARK: - 主工作台（黄金 38% : 62% 分栏，支持收起左栏）

    @ViewBuilder
    private var mainWorkspace: some View {
        if store.isLeftCollapsed {
            InspectorsView(session: store.selectedSession, strings: strings)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onHover { hovering in
                    if hovering {
                        activeSearchPane = .response
                    }
                }
        } else {
            HSplitView {
                SessionTableView(store: store)
                    .frame(minWidth: 340, idealWidth: 465, maxWidth: 640)
                    .onHover { hovering in
                        if hovering {
                            activeSearchPane = .list
                        }
                    }
                InspectorsView(session: store.selectedSession, strings: strings)
                    .frame(minWidth: 520, idealWidth: 775, maxWidth: .infinity)
                    .onHover { hovering in
                        if hovering {
                            activeSearchPane = .response
                        }
                    }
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
        let activeHosts = store.activeHostCounts.map(\.host)
        let extraSelected = store.focusedHosts.subtracting(activeHosts).sorted()
        let allItems: [String?] = [nil] + activeHosts + extraSelected

        return VStack(alignment: .leading, spacing: 12) {
            // 标题栏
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

            // 类型筛选（等宽撑满微灰槽分段器）
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: strings.typeFilter)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                HStack(spacing: 3) {
                    ForEach(QuickFilter.allCases) { filter in
                        SubtleSegmentButton(
                            title: strings.filterTitle(filter),
                            isActive: store.categoryFilter == filter,
                            expandWidth: true
                        ) {
                            store.categoryFilter = filter
                        }
                    }
                }
                .padding(3)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 7))
            }

            Divider()

            // 域名聚焦（柔和浅雾绿选中胶囊）
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(verbatim: strings.hostFocus)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !store.focusedHosts.isEmpty {
                        HStack(spacing: 5) {
                            Text(verbatim: strings.selectedCount(store.focusedHosts.count))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(AppPalette.statusBadge2xx)
                            Text(verbatim: "·")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                            Button {
                                store.clearFocusedHosts()
                            } label: {
                                Text(verbatim: strings.clearSelection)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                ViewThatFits(in: .vertical) {
                    hostChipsFlow(allItems)
                    ScrollView(.vertical) {
                        hostChipsFlow(allItems)
                            .subtleScrollbar()
                    }
                    .frame(height: 152)
                }
            }

            Divider()

            // 开关与杂音降噪规则
            VStack(alignment: .leading, spacing: 2) {
                MinimalSwitchRow(title: strings.hideTunnels, isOn: $store.hideTunnels)
                MinimalSwitchRow(title: strings.hideNoise, isOn: $store.hideNoise)
            }
            .padding(.horizontal, -8)

            HStack(spacing: 6) {
                TextField(strings.noisePlaceholder, text: $newNoiseInput)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .padding(.horizontal, 9)
                    .frame(height: 27)
                    .background(Color.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.14), lineWidth: 1))
                    .onSubmit {
                        addNoisePattern()
                    }
                SolidMinimalButton(
                    title: strings.add,
                    disabled: newNoiseInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    height: 27
                ) {
                    addNoisePattern()
                }
            }

            if store.noisePatterns.isEmpty {
                Text(verbatim: strings.emptyNoiseRules)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(Color.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 6))
            } else {
                ScrollView(.vertical) {
                    VStack(spacing: 4) {
                        ForEach(store.noisePatterns, id: \.self) { rule in
                            HStack(spacing: 8) {
                                Text(verbatim: rule)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 4)
                                MinimalRemoveIconButton(helpText: strings.remove) {
                                    store.removeNoisePattern(rule)
                                }
                            }
                            .padding(.leading, 9)
                            .padding(.trailing, 5)
                            .padding(.vertical, 3)
                            .background(Color.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 6))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                            )
                        }
                    }
                    .subtleScrollbar()
                }
                .frame(maxHeight: 120)
            }
        }
        .padding(14)
        .frame(width: 360)
        .background(Color(nsColor: .textBackgroundColor))
        .presentationBackground(Color(nsColor: .textBackgroundColor))
    }

    private func hostChipsFlow(_ allItems: [String?]) -> some View {
        WrappingFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
            ForEach(Array(allItems.enumerated()), id: \.offset) { _, host in
                let isSelected = host.map { store.focusedHosts.contains($0) } ?? store.focusedHosts.isEmpty
                let title = host ?? strings.allHosts
                HostFilterChip(title: title, isSelected: isSelected) {
                    if let host {
                        store.toggleFocusedHost(host)
                    } else {
                        store.clearFocusedHosts()
                    }
                }
            }
        }
    }

    private func addNoisePattern() {
        store.addNoisePattern(newNoiseInput)
        newNoiseInput = ""
    }
}

private struct HostFilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    @LocalState private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if isSelected {
                    Circle()
                        .fill(AppPalette.status2xx)
                        .frame(width: 5, height: 5)
                }
                Text(verbatim: title)
                    .font(.system(size: 11.5, weight: isSelected ? .medium : .regular))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(isSelected ? Color.primary : (isHovered ? Color.primary : Color.secondary))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                isSelected
                    ? AppPalette.status2xx.opacity(0.12)
                    : Color.primary.opacity(isHovered ? 0.075 : 0.04),
                in: RoundedRectangle(cornerRadius: 6)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(
                        isSelected ? AppPalette.status2xx.opacity(0.40) : Color.clear,
                        lineWidth: 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .help(title)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

private struct WrappingFlowLayout: Layout {
    var horizontalSpacing: CGFloat = 6
    var verticalSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let itemProposal = ProposedViewSize(width: maxWidth.isFinite ? maxWidth : nil, height: nil)
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0
        var maxUsedWidth: CGFloat = 0

        for subview in subviews {
            let rawSize = subview.sizeThatFits(itemProposal)
            let itemWidth = min(rawSize.width, maxWidth)
            if currentX > 0 && currentX + itemWidth > maxWidth {
                currentX = 0
                currentY += lineHeight + verticalSpacing
                lineHeight = 0
            }
            maxUsedWidth = max(maxUsedWidth, currentX + itemWidth)
            lineHeight = max(lineHeight, rawSize.height)
            currentX += itemWidth + horizontalSpacing
        }

        return CGSize(
            width: proposal.width ?? maxUsedWidth,
            height: subviews.isEmpty ? 0 : currentY + lineHeight
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let itemProposal = ProposedViewSize(width: bounds.width, height: nil)
        var currentX: CGFloat = bounds.minX
        var currentY: CGFloat = bounds.minY
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let rawSize = subview.sizeThatFits(itemProposal)
            let itemWidth = min(rawSize.width, bounds.width)
            if currentX > bounds.minX && currentX + itemWidth > bounds.maxX {
                currentX = bounds.minX
                currentY += lineHeight + verticalSpacing
                lineHeight = 0
            }
            subview.place(
                at: CGPoint(x: currentX, y: currentY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: itemWidth, height: rawSize.height)
            )
            lineHeight = max(lineHeight, rawSize.height)
            currentX += itemWidth + horizontalSpacing
        }
    }
}
