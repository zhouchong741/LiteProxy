import AppKit
import SwiftUI

private enum RequestInspectorTab: String, CaseIterable, Identifiable {
    case headers
    case params
    case body
    case raw

    var id: String { rawValue }
}

private enum ResponseInspectorTab: String, CaseIterable, Identifiable {
    case sse
    case body
    case headers
    case raw

    var id: String { rawValue }
}

struct InspectorsView: View {
    let session: TrafficSession?
    let strings: AppStrings

    @LocalState private var reqTab: RequestInspectorTab = .headers
    @LocalState private var resTab: ResponseInspectorTab = .body
    @LocalState private var reqSearchQuery: String = ""
    @LocalState private var resSearchQuery: String = ""
    @LocalState private var reqMatchIndex: Int = 0
    @LocalState private var reqMatchCount: Int = 0
    @LocalState private var resMatchIndex: Int = 0
    @LocalState private var resMatchCount: Int = 0
    @LocalState private var resSearchFocusToken: Int = 0
    @LocalState private var isReqSearchFocused: Bool = false
    @LocalState private var isResSearchFocused: Bool = false
    @LocalState private var lastAutoSessionID: UUID?
    @LocalState private var lastAutoWasSSE: Bool = false

    var body: some View {
        Group {
            if let session {
                VStack(alignment: .leading, spacing: 0) {
                    sessionSummaryHeader(session)
                    Divider()

                    if session.state == .tunnel {
                        tunnelPlaceholder(session)
                    } else {
                        VSplitView {
                            requestInspectorPane(session)
                                .frame(minHeight: 160, idealHeight: 240)
                                .clipped()
                            responseInspectorPane(session)
                                .frame(minHeight: 210, idealHeight: 400)
                                .clipped()
                        }
                    }
                }
                .onChange(of: session.id, initial: true) { _, _ in
                    reqSearchQuery = ""
                    resSearchQuery = ""
                    reqMatchIndex = 0
                    reqMatchCount = 0
                    resMatchIndex = 0
                    resMatchCount = 0
                    autoSelectBestTabs(for: session, force: true)
                }
                .onChange(of: reqSearchQuery) { _, _ in
                    reqMatchIndex = 0
                }
                .onChange(of: resSearchQuery) { _, _ in
                    resMatchIndex = 0
                }
                .onChange(of: session.isSSE) { _, newValue in
                    if newValue && !lastAutoWasSSE {
                        resTab = .sse
                        lastAutoWasSSE = true
                    }
                }
                .onChange(of: session.contentCategory) { _, _ in
                    autoSelectBestTabs(for: session, force: false)
                }
            } else {
                emptyPlaceholder
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
        .background(Color(nsColor: .textBackgroundColor))
        .onReceive(NotificationCenter.default.publisher(for: .focusResponseSearch)) { _ in
            guard let session, session.state != .tunnel, !session.isSSE else { return }
            if resTab != .body {
                resTab = .body
            }
            resSearchFocusToken += 1
        }
    }

    private func autoSelectBestTabs(for session: TrafficSession, force: Bool) {
        if force || lastAutoSessionID != session.id {
            lastAutoSessionID = session.id
            lastAutoWasSSE = session.isSSE

            if !session.requestBody.isEmpty {
                reqTab = .body
            } else if !session.queryParams.isEmpty {
                reqTab = .params
            } else {
                reqTab = .headers
            }
        }

        if session.isSSE {
            resTab = .sse
            lastAutoWasSSE = true
        } else if force {
            switch session.contentCategory {
            case .sse: resTab = .sse
            case .json, .image, .html, .text, .form: resTab = .body
            case .binary, .tunnel: resTab = .headers
            }
        }
    }

    // MARK: - 顶部摘要栏：只保留拷贝 URL 复制图标 + 无边框淡色状态胶囊

    private func sessionSummaryHeader(_ session: TrafficSession) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Text(verbatim: session.method)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 4))
                    .foregroundStyle(.primary)
                    .fixedSize()

                Text(verbatim: session.fullURL)
                    .font(.system(size: 12, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .help(session.fullURL)

                GhostCopyIconButton {
                    copyToClipboard(session.fullURL)
                }
                .help(strings.copyUrl)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(verbatim: session.resultDisplay)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(statusColor(session).opacity(0.10), in: RoundedRectangle(cornerRadius: 4))
                .foregroundStyle(statusTextColor(session))
                .fixedSize()
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
        .background(Color(nsColor: .textBackgroundColor))
    }

    // MARK: - 上半区 Request 检查器（固定 36pt 白底标题栏 + 下划线 Tab）

    private func requestInspectorPane(_ session: TrafficSession) -> some View {
        let tabs: [RequestInspectorTab] = [
            .headers,
            session.queryParams.isEmpty ? nil : .params,
            session.requestBody.isEmpty ? nil : .body,
            .raw
        ].compactMap { $0 }

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                HStack(spacing: 14) {
                    Text(verbatim: strings.requestTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)

                    HStack(spacing: 14) {
                        ForEach(tabs) { tab in
                            let title: String = {
                                switch tab {
                                case .headers: return "\(strings.reqHeadersTab) (\(String(session.requestHeaders.count)))"
                                case .params: return "\(strings.paramsTab) (\(String(session.queryParams.count)))"
                                case .body: return strings.reqBodyTab
                                case .raw: return strings.rawTab
                                }
                            }()
                            StableUnderlineTabButton(title: title, isActive: reqTab == tab) {
                                reqTab = tab
                            }
                        }
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(2)

                Spacer(minLength: 6)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        if !(reqTab == .body && !session.requestBody.isEmpty) {
                            Text(verbatim: "\(String(session.requestHeaders.count)) headers")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .fixedSize()
                        }
                        requestRightControls(session)
                    }
                    requestRightControls(session)
                }
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 36)
            .background(Color(nsColor: .textBackgroundColor))

            Divider()

            Group {
                switch reqTab {
                case .headers:
                    KeyValueTableView(
                        items: [
                            KeyValueItem(name: "Method", value: session.method),
                            KeyValueItem(name: "URL", value: session.fullURL),
                            KeyValueItem(name: "Client IP", value: session.clientIP)
                        ] + session.requestHeaders,
                        emptyText: strings.noReqHeaders,
                        copiedLabel: strings.copied
                    )
                case .params:
                    KeyValueTableView(
                        items: session.queryParams,
                        emptyText: strings.noParams,
                        copiedLabel: strings.copied
                    )
                case .body:
                    JSONTreeView(
                        data: session.requestBody,
                        searchQuery: reqSearchQuery,
                        emptyText: strings.noReqBody,
                        copiedLabel: strings.copied,
                        activeMatchIndex: reqMatchIndex,
                        onMatchCountChange: { count in
                            reqMatchCount = count
                        }
                    )
                case .raw:
                    MonospaceScrollView(text: session.rawRequestText())
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(nsColor: .textBackgroundColor))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - 下半区 Response 检查器（固定 36pt 白底标题栏 + 下划线 Tab）

    private func responseInspectorPane(_ session: TrafficSession) -> some View {
        let tabs: [ResponseInspectorTab] = session.isSSE
            ? [.sse, .headers, .raw]
            : [.body, .headers, .raw]

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                HStack(spacing: 14) {
                    Text(verbatim: strings.responseTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)

                    HStack(spacing: 14) {
                        ForEach(tabs) { tab in
                            let title: String = {
                                switch tab {
                                case .sse: return "\(strings.streamTab) (\(String(session.sseFrames.count)))"
                                case .body: return strings.resBodyTab
                                case .headers: return "\(strings.resHeadersTab) (\(String(session.responseHeaders.count)))"
                                case .raw: return strings.rawTab
                                }
                            }()
                            StableUnderlineTabButton(title: title, isActive: resTab == tab) {
                                resTab = tab
                            }
                        }
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(2)

                Spacer(minLength: 6)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        Text(verbatim: "\(session.formattedBodySize) · \(session.formattedDuration)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .fixedSize()
                        responseRightControls(session)
                    }
                    responseRightControls(session)
                }
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 36)
            .background(Color(nsColor: .textBackgroundColor))

            Divider()

            Group {
                switch resTab {
                case .sse:
                    SSEInspectorView(session: session, strings: strings)
                case .body:
                    if session.contentCategory == .image, let nsImage = NSImage(data: session.responseBody) {
                        ScrollView([.vertical, .horizontal]) {
                            Image(nsImage: nsImage)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: 640, maxHeight: 420)
                                .padding(16)
                                .subtleScrollbar()
                        }
                    } else {
                        JSONTreeView(
                            data: session.responseBody,
                            searchQuery: resSearchQuery,
                            emptyText: responseEmptyMessage(session),
                            copiedLabel: strings.copied,
                            activeMatchIndex: resMatchIndex,
                            onMatchCountChange: { count in
                                resMatchCount = count
                            }
                        )
                    }
                case .headers:
                    KeyValueTableView(
                        items: [
                            KeyValueItem(name: "Status", value: "\(session.statusCode.map(String.init) ?? "-") \(session.statusReason)"),
                            KeyValueItem(name: "Duration", value: session.formattedDuration),
                            KeyValueItem(name: "Size", value: session.formattedBodySize)
                        ] + session.responseHeaders,
                        emptyText: strings.waitingResHeaders,
                        copiedLabel: strings.copied
                    )
                case .raw:
                    MonospaceScrollView(text: session.rawResponseText())
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(nsColor: .textBackgroundColor))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func requestRightControls(_ session: TrafficSession) -> some View {
        HStack(spacing: 8) {
            if reqTab == .body && !session.requestBody.isEmpty {
                inlineSearchField(
                    text: $reqSearchQuery,
                    placeholder: strings.inPageSearch,
                    width: 176,
                    isFocused: $isReqSearchFocused,
                    matchIndex: $reqMatchIndex,
                    matchCount: reqMatchCount
                )
            }

            GhostCopyIconButton {
                if reqTab == .body && !session.requestBody.isEmpty {
                    let text = JSONHighlighter.prettyPrint(session.requestBody)
                        ?? String(decoding: session.requestBody, as: UTF8.self)
                    copyToClipboard(text)
                } else {
                    copyToClipboard(session.rawRequestText())
                }
            }
            .help(strings.copy)
        }
        .fixedSize()
    }

    private func responseRightControls(_ session: TrafficSession) -> some View {
        HStack(spacing: 8) {
            if resTab == .body && !session.isSSE {
                inlineSearchField(
                    text: $resSearchQuery,
                    placeholder: strings.inPageSearch,
                    width: 192,
                    shortcutHint: "⌘F",
                    focusToken: resSearchFocusToken,
                    isFocused: $isResSearchFocused,
                    matchIndex: $resMatchIndex,
                    matchCount: resMatchCount
                )
                .help("\(strings.inPageSearch) (⌘F)")
            }

            GhostCopyIconButton {
                if resTab == .body && !session.isSSE {
                    let text = JSONHighlighter.prettyPrint(session.responseBody)
                        ?? String(decoding: session.responseBody, as: UTF8.self)
                    copyToClipboard(text)
                } else if session.isSSE && resTab == .sse {
                    copyToClipboard(session.sseMergedText.isEmpty ? session.rawResponseText() : session.sseMergedText)
                } else {
                    copyToClipboard(session.rawResponseText())
                }
            }
            .help(strings.copy)
        }
        .fixedSize()
    }

    private func inlineSearchField(
        text: Binding<String>,
        placeholder: String,
        width: CGFloat = 192,
        shortcutHint: String? = nil,
        focusToken: Int = 0,
        isFocused: Binding<Bool>,
        matchIndex: Binding<Int>,
        matchCount: Int
    ) -> some View {
        let hasQuery = !text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let displayIdx = matchCount > 0 ? ((matchIndex.wrappedValue % matchCount) + matchCount) % matchCount + 1 : 0

        let stepNext = {
            guard matchCount > 0 else { return }
            matchIndex.wrappedValue = (matchIndex.wrappedValue + 1) % matchCount
        }
        let stepPrev = {
            guard matchCount > 0 else { return }
            matchIndex.wrappedValue = (matchIndex.wrappedValue - 1 + matchCount) % matchCount
        }

        return HStack(spacing: 4) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10.5, weight: .regular))
                .foregroundStyle(Color.secondary.opacity(isFocused.wrappedValue ? 0.72 : 0.48))

            StableSearchField(
                text: text,
                placeholder: placeholder,
                fontSize: 11.5,
                focusToken: focusToken,
                onFocusChange: { focused in
                    isFocused.wrappedValue = focused
                },
                onSubmit: stepNext,
                onShiftSubmit: stepPrev
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !text.wrappedValue.isEmpty {
                if hasQuery {
                    Text(verbatim: matchCount > 0 ? "\(displayIdx)/\(matchCount)" : "0")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(matchCount > 0 ? AnyShapeStyle(.tertiary) : AnyShapeStyle(AppPalette.status5xx))
                        .fixedSize()

                    HStack(spacing: 0) {
                        Button(action: stepPrev) {
                            Image(systemName: "chevron.up")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(width: 15, height: 16)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(matchCount == 0)
                        .opacity(matchCount == 0 ? 0.35 : 1)

                        Button(action: stepNext) {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(.secondary)
                                .frame(width: 15, height: 16)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(matchCount == 0)
                        .opacity(matchCount == 0 ? 0.35 : 1)
                    }
                }

                Button {
                    text.wrappedValue = ""
                    matchIndex.wrappedValue = 0
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 15, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else if let shortcutHint {
                Text(verbatim: shortcutHint)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(Color.secondary.opacity(0.50))
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 3.5))
                    .fixedSize()
            }
        }
        .padding(.horizontal, 7)
        .frame(width: width, height: 24)
        .background(
            Color.primary.opacity(0.022),
            in: RoundedRectangle(cornerRadius: 6)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(
                    Color.primary.opacity(isFocused.wrappedValue ? 0.14 : 0.08),
                    lineWidth: 1
                )
        )
        .animation(.easeOut(duration: 0.12), value: isFocused.wrappedValue)
    }

    private func responseEmptyMessage(_ session: TrafficSession) -> String {
        switch session.state {
        case .pending: return strings.requestingUpstream
        case .streaming: return strings.receivingRes
        case .failed(let err): return strings.failedMessage(err)
        case .completed, .tunnel: return strings.emptyResBody
        }
    }

    private func tunnelPlaceholder(_ session: TrafficSession) -> some View {
        VStack(spacing: 8) {
            Text(verbatim: strings.tunnelTitle)
                .font(.system(size: 14, weight: .semibold))
            Text(verbatim: strings.tunnelDesc(session.host))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyPlaceholder: some View {
        Text(verbatim: strings.emptySelection)
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func copyToClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func statusColor(_ session: TrafficSession) -> Color {
        if session.state == .tunnel { return .secondary }
        if case .failed = session.state { return AppPalette.status5xx }
        guard let code = session.statusCode else { return .secondary }
        switch code {
        case 200..<300: return session.isSSE && session.state.isStreaming ? AppPalette.statusStreaming : AppPalette.status2xx
        case 300..<400: return AppPalette.status3xx
        case 400..<500: return AppPalette.status4xx
        default: return AppPalette.status5xx
        }
    }

    private func statusTextColor(_ session: TrafficSession) -> Color {
        if let code = session.statusCode, (200..<300).contains(code), !(session.isSSE && session.state.isStreaming) {
            return AppPalette.statusBadge2xx
        }
        return statusColor(session)
    }
}

// MARK: - 无框轻量键值表（双击字段名或字段值即可自动复制）

private enum CopiedPart: Equatable {
    case key(UUID)
    case value(UUID)
}

struct KeyValueTableView: View {
    let items: [KeyValueItem]
    let emptyText: String
    let copiedLabel: String

    @LocalState private var copiedPart: CopiedPart?
    @LocalState private var hoveredItemID: UUID?

    var body: some View {
        if items.isEmpty {
            Text(verbatim: emptyText)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(items) { item in
                        let isKeyCopied = copiedPart == .key(item.id)
                        let isValCopied = copiedPart == .value(item.id)

                        HStack(alignment: .top, spacing: 14) {
                            Text(verbatim: item.name)
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .background {
                                    if isKeyCopied {
                                        RoundedRectangle(cornerRadius: 4)
                                            .fill(Color.primary.opacity(0.048))
                                            .padding(.horizontal, -5)
                                            .padding(.vertical, -1.5)
                                    }
                                }
                                .frame(width: 156, alignment: .trailing)
                                .contentShape(Rectangle())
                                .onTapGesture(count: 2) {
                                    copyString(item.name, target: .key(item.id))
                                }

                            Text(verbatim: item.value)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(.primary)
                                .background {
                                    if isValCopied {
                                        RoundedRectangle(cornerRadius: 4)
                                            .fill(Color.primary.opacity(0.048))
                                            .padding(.horizontal, -5)
                                            .padding(.vertical, -1.5)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                                .onTapGesture(count: 2) {
                                    copyString(item.value, target: .value(item.id))
                                }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(hoveredItemID == item.id ? Color.primary.opacity(0.022) : Color.clear)
                        .overlay(alignment: .trailing) {
                            if isKeyCopied || isValCopied {
                                Text(verbatim: "✓ \(copiedLabel)")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(
                                        Color(nsColor: .textBackgroundColor).opacity(0.92),
                                        in: RoundedRectangle(cornerRadius: 4)
                                    )
                                    .padding(.trailing, 12)
                                    .allowsHitTesting(false)
                            }
                        }
                        .overlay(alignment: .bottom) {
                            Divider().opacity(0.45)
                        }
                        .contentShape(Rectangle())
                        .onHover { hovering in
                            hoveredItemID = hovering ? item.id : (hoveredItemID == item.id ? nil : hoveredItemID)
                        }
                        .contextMenu {
                            Button("\(copiedLabel): \(item.name)") {
                                copyString(item.name, target: .key(item.id))
                            }
                            Button("\(copiedLabel): \(item.value)") {
                                copyString(item.value, target: .value(item.id))
                            }
                            Button("\(item.name): \(item.value)") {
                                copyString("\(item.name): \(item.value)", target: .value(item.id))
                            }
                        }
                    }
                }
                .padding(.vertical, 6)
                .subtleScrollbar()
            }
        }
    }

    private func copyString(_ text: String, target: CopiedPart) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copiedPart = target
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            if copiedPart == target {
                copiedPart = nil
            }
        }
    }
}

struct MonospaceScrollView: View {
    let text: String

    var body: some View {
        ScrollView(.vertical) {
            Text(verbatim: text)
                .font(.system(size: 12, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .subtleScrollbar()
        }
    }
}
