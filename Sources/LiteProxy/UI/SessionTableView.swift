import AppKit
import SwiftUI

struct SessionTableView: View {
    @Bindable var store: TrafficStore
    @LocalState private var hoveredSessionID: UUID?

    private var strings: AppStrings {
        store.strings
    }

    private func isVisible(_ col: SessionColumn) -> Bool {
        store.visibleColumns.contains(col)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            tableColumnHeaderBar
            Divider()

            if store.filteredSessions.isEmpty {
                emptyTableState
            } else {
                ScrollViewReader { scrollProxy in
                    ScrollView(.vertical) {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(store.filteredSessions) { session in
                                tableRow(session)
                                    .id(session.id)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .subtleScrollbar()
                    }
                    .onAppear {
                        scrollToLatestIfNeeded(scrollProxy)
                    }
                    .onChange(of: store.filteredSessions.last?.id) { _, newID in
                        guard newID != nil else { return }
                        scrollToLatestIfNeeded(scrollProxy)
                    }
                    .onChange(of: store.autoScroll) { _, enabled in
                        if enabled {
                            scrollToLatestIfNeeded(scrollProxy)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .textBackgroundColor))
    }

    // MARK: - 表头栏（白底 36pt，零额外列宽占用）

    private var tableColumnHeaderBar: some View {
        HStack(spacing: 6) {
            if isVisible(.seq) {
                Text(verbatim: strings.columnTitle(.seq))
                    .frame(width: 36, alignment: .leading)
            }
            if isVisible(.status) {
                Text(verbatim: strings.columnTitle(.status))
                    .frame(width: 44, alignment: .leading)
            }
            if isVisible(.method) {
                Text(verbatim: strings.columnTitle(.method))
                    .frame(width: 48, alignment: .leading)
            }
            if isVisible(.proto) {
                Text(verbatim: strings.columnTitle(.proto))
                    .frame(width: 48, alignment: .leading)
            }
            if isVisible(.host) {
                Text(verbatim: strings.columnTitle(.host))
                    .frame(width: 118, alignment: .leading)
            }

            Text(verbatim: strings.columnTitle(.endpoint))
                .frame(maxWidth: .infinity, alignment: .leading)

            if isVisible(.type) {
                Text(verbatim: strings.columnTitle(.type))
                    .frame(width: 44, alignment: .leading)
            }
            if isVisible(.size) {
                Text(verbatim: strings.columnTitle(.size))
                    .frame(width: 56, alignment: .trailing)
            }
            if isVisible(.clientIP) {
                Text(verbatim: strings.columnTitle(.clientIP))
                    .frame(width: 100, alignment: .trailing)
            }
            if isVisible(.time) {
                Text(verbatim: strings.columnTitle(.time))
                    .frame(width: 56, alignment: .trailing)
            }
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .frame(height: 36)
        .background(Color(nsColor: .textBackgroundColor))
    }

    // MARK: - 列表数据行

    private func tableRow(_ session: TrafficSession) -> some View {
        let isSelected = store.selectedSessionID == session.id
        let isHovered = hoveredSessionID == session.id

        return HStack(spacing: 6) {
            if isVisible(.seq) {
                Text(verbatim: String(session.sequenceNumber))
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 36, alignment: .leading)
            }

            if isVisible(.status) {
                Text(verbatim: session.resultDisplay)
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(resultColor(session))
                    .lineLimit(1)
                    .frame(width: 44, alignment: .leading)
            }

            if isVisible(.method) {
                Text(verbatim: session.method)
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(methodColor(session.method))
                    .frame(width: 48, alignment: .leading)
            }

            if isVisible(.proto) {
                Text(verbatim: session.protocolDisplay)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(session.isSSE ? AppPalette.protoSSE : .secondary)
                    .frame(width: 48, alignment: .leading)
            }

            if isVisible(.host) {
                Text(verbatim: session.host)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(width: 118, alignment: .leading)
            }

            HStack(spacing: 0) {
                if !session.endpointPrefix.isEmpty {
                    Text(verbatim: session.endpointPrefix)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
                Text(verbatim: session.endpointName)
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .layoutPriority(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if isVisible(.type) {
                Text(verbatim: session.contentCategory.rawValue)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .leading)
            }

            if isVisible(.size) {
                Text(verbatim: session.formattedBodySize)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 56, alignment: .trailing)
            }

            if isVisible(.clientIP) {
                Text(verbatim: session.clientIP)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 100, alignment: .trailing)
            }

            if isVisible(.time) {
                Text(verbatim: session.formattedDuration)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(session.durationMs > 2000 ? AppPalette.status4xx : .secondary)
                    .frame(width: 56, alignment: .trailing)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            isSelected
                ? Color.primary.opacity(0.07)
                : (isHovered ? Color.primary.opacity(0.03) : Color.clear)
        )
        .overlay(alignment: .bottom) {
            Divider().opacity(0.45)
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            hoveredSessionID = hovering ? session.id : (hoveredSessionID == session.id ? nil : hoveredSessionID)
        }
        .onTapGesture {
            store.selectedSessionID = session.id
        }
        .contextMenu {
            sessionContextMenu(session)
        }
        .help(session.fullURL)
    }

    // MARK: - 右键菜单

    @ViewBuilder
    private func sessionContextMenu(_ session: TrafficSession) -> some View {
        Button(strings.ctxCopyUrl) {
            copyToClipboard(session.fullURL)
        }
        if session.state != .tunnel {
            Button(strings.ctxCopyCurl) {
                copyToClipboard(session.toCURL())
            }
            if !session.responseBody.isEmpty {
                Button(strings.ctxCopyResBody) {
                    copyToClipboard(String(decoding: session.responseBody, as: UTF8.self))
                }
            }
        }
        Divider()
        Button(strings.ctxFocusHost(session.host)) {
            if store.focusedHosts == [session.host] {
                store.clearFocusedHosts()
            } else {
                store.focusedHosts = [session.host]
            }
        }
        if !session.endpointPrefix.isEmpty && session.endpointPrefix.count > 1 {
            let prefixRule = String(session.endpointPrefix.dropLast())
            Button(strings.ctxMutePath(prefixRule)) {
                store.addNoisePattern(prefixRule)
            }
        }
        Button(strings.ctxMuteHost(session.host)) {
            store.addNoisePattern(session.host)
        }
        let bareHost = session.host.split(separator: ":").first.map(String.init) ?? session.host
        if !store.shouldBypassSSL(host: bareHost) {
            Divider()
            Button(strings.ctxBypassHost(bareHost)) {
                store.addBypassPattern(bareHost)
            }
        }
    }

    private var emptyTableState: some View {
        VStack(spacing: 10) {
            Text(verbatim: strings.emptyList)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            if !store.sessions.isEmpty {
                GhostTextButton(title: strings.resetFilters, isPrimaryText: true) {
                    store.searchText = ""
                    store.categoryFilter = .all
                    store.clearFocusedHosts()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor))
    }

    private func scrollToLatestIfNeeded(_ scrollProxy: ScrollViewProxy) {
        guard store.autoScroll, let lastID = store.filteredSessions.last?.id else { return }
        scrollProxy.scrollTo(lastID, anchor: .bottom)
        DispatchQueue.main.async {
            guard store.autoScroll, let currentLastID = store.filteredSessions.last?.id else { return }
            scrollProxy.scrollTo(currentLastID, anchor: .bottom)
        }
    }

    private func copyToClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func resultColor(_ session: TrafficSession) -> Color {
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

    private func methodColor(_ method: String) -> Color {
        switch method {
        case "GET": return AppPalette.methodGET
        case "POST": return AppPalette.methodPOST
        case "PUT", "PATCH": return AppPalette.methodPUT
        case "DELETE": return AppPalette.methodDELETE
        default: return .secondary
        }
    }
}

private struct ColumnToggleTile: View {
    let title: String
    let isChecked: Bool
    let isLocked: Bool
    let action: () -> Void

    @LocalState private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                ZStack {
                    if isLocked {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.primary.opacity(0.06))
                        Image(systemName: "lock.fill")
                            .font(.system(size: 7.5))
                            .foregroundStyle(.secondary)
                    } else if isChecked {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(AppPalette.status2xx)
                        Image(systemName: "checkmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(Color.white)
                    } else {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color(nsColor: .textBackgroundColor))
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(Color.primary.opacity(0.20), lineWidth: 1)
                    }
                }
                .frame(width: 14, height: 14)

                Text(verbatim: title)
                    .font(.system(size: 12))
                    .foregroundStyle((isLocked || !isChecked) ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                tileBackgroundColor,
                in: RoundedRectangle(cornerRadius: 6)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(
                        (!isLocked && isChecked) ? Color.primary.opacity(0.08) : Color.clear,
                        lineWidth: 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .disabled(isLocked)
        .onHover { hovering in
            isHovered = hovering
        }
    }

    private var tileBackgroundColor: Color {
        if isLocked {
            return Color.clear
        }
        if isChecked {
            return Color.primary.opacity(isHovered ? 0.055 : 0.025)
        }
        return isHovered ? Color.primary.opacity(0.045) : Color.clear
    }
}

struct ColumnCustomizationPopoverView: View {
    @Bindable var store: TrafficStore

    private var strings: AppStrings {
        store.strings
    }

    var body: some View {
        let minimalSet = Set(SessionColumn.allCases.filter(\.defaultVisible))
        let allSet = Set(SessionColumn.allCases)
        let isMinimal = store.visibleColumns == minimalSet
        let isAll = store.visibleColumns == allSet

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(verbatim: strings.colsTitle)
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                HStack(spacing: 2) {
                    SubtleSegmentButton(
                        title: strings.colsReset,
                        isActive: isMinimal,
                        fontSize: 11
                    ) {
                        store.resetDefaultColumns()
                    }
                    SubtleSegmentButton(
                        title: strings.colsAll,
                        isActive: isAll,
                        fontSize: 11
                    ) {
                        store.showAllColumns()
                    }
                }
                .padding(2)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 6))
            }

            Divider()

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 6),
                    GridItem(.flexible(), spacing: 6)
                ],
                spacing: 6
            ) {
                ForEach(SessionColumn.allCases) { col in
                    let isLocked = (col == .endpoint)
                    let isChecked = store.visibleColumns.contains(col)
                    ColumnToggleTile(
                        title: strings.columnTitle(col),
                        isChecked: isChecked,
                        isLocked: isLocked
                    ) {
                        store.toggleColumn(col)
                    }
                }
            }

            Divider()

            MinimalSwitchRow(title: strings.autoScroll, isOn: $store.autoScroll)
                .padding(.horizontal, -8)
        }
        .padding(14)
        .frame(width: 276)
        .background(Color(nsColor: .textBackgroundColor))
        .presentationBackground(Color(nsColor: .textBackgroundColor))
    }
}
