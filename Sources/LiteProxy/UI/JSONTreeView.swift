import AppKit
import CoreFoundation
import SwiftUI

private enum JSONPrimitiveKind {
    case string
    case number
    case bool
    case null
}

private indirect enum JSONValueNode {
    case object([(key: String, value: JSONValueNode)])
    case array([JSONValueNode])
    case string(String)
    case number(String)
    case bool(Bool)
    case null

    static func parse(from data: Data) -> JSONValueNode? {
        guard !data.isEmpty else { return nil }
        guard let raw = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return nil
        }
        return convert(raw)
    }

    private static func convert(_ raw: Any) -> JSONValueNode {
        if raw is NSNull {
            return .null
        }
        if let dict = raw as? [String: Any] {
            let sorted = dict.sorted { $0.key < $1.key }.map { (key: $0.key, value: convert($0.value)) }
            return .object(sorted)
        }
        if let arr = raw as? [Any] {
            return .array(arr.map(convert))
        }
        if let str = raw as? String {
            return .string(str)
        }
        if let num = raw as? NSNumber {
            if CFGetTypeID(num) == CFBooleanGetTypeID() {
                return .bool(num.boolValue)
            }
            return .number(num.stringValue)
        }
        return .string(String(describing: raw))
    }

    var nodeCount: Int {
        switch self {
        case .object(let items):
            return 1 + items.reduce(0) { $0 + $1.value.nodeCount }
        case .array(let items):
            return 1 + items.reduce(0) { $0 + $1.nodeCount }
        case .string, .number, .bool, .null:
            return 1
        }
    }

    func collectContainerPaths(currentPath: String = "$", depth: Int = 0, minDepth: Int, into set: inout Set<String>) {
        switch self {
        case .object(let items):
            if depth >= minDepth && !items.isEmpty {
                set.insert(currentPath)
            }
            for (k, v) in items {
                v.collectContainerPaths(currentPath: "\(currentPath).\(k)", depth: depth + 1, minDepth: minDepth, into: &set)
            }
        case .array(let items):
            if depth >= minDepth && !items.isEmpty {
                set.insert(currentPath)
            }
            for (idx, v) in items.enumerated() {
                v.collectContainerPaths(currentPath: "\(currentPath)[\(idx)]", depth: depth + 1, minDepth: minDepth, into: &set)
            }
        default:
            break
        }
    }

    @discardableResult
    func collectMatchingAncestorPaths(
        currentPath: String = "$",
        query: String,
        into paths: inout Set<String>
    ) -> Bool {
        switch self {
        case .object(let items):
            var hasMatch = false
            for (k, v) in items {
                let keyMatches = k.localizedCaseInsensitiveContains(query)
                let childMatches = v.collectMatchingAncestorPaths(
                    currentPath: "\(currentPath).\(k)",
                    query: query,
                    into: &paths
                )
                if keyMatches || childMatches {
                    hasMatch = true
                }
            }
            if hasMatch {
                paths.insert(currentPath)
            }
            return hasMatch
        case .array(let items):
            var hasMatch = false
            for (idx, v) in items.enumerated() {
                if v.collectMatchingAncestorPaths(
                    currentPath: "\(currentPath)[\(idx)]",
                    query: query,
                    into: &paths
                ) {
                    hasMatch = true
                }
            }
            if hasMatch {
                paths.insert(currentPath)
            }
            return hasMatch
        case .string(let s):
            return s.localizedCaseInsensitiveContains(query)
        case .number(let n):
            return n.localizedCaseInsensitiveContains(query)
        case .bool(let b):
            return (b ? "true" : "false").localizedCaseInsensitiveContains(query)
        case .null:
            return "null".localizedCaseInsensitiveContains(query)
        }
    }
}

private enum JSONHitPart: Equatable {
    case key
    case value
}

private struct JSONSearchHit: Equatable {
    let lineID: String
    let part: JSONHitPart
    let rangeIndex: Int
}

private struct FlatJSONLine: Identifiable {
    let id: String
    let jsonPath: String
    let depth: Int
    let key: String?
    let isContainer: Bool
    let isClosingBrace: Bool
    let isCollapsed: Bool
    let summaryText: String
    let primitiveDisplay: String?
    let primitiveKind: JSONPrimitiveKind?
    let copyableValue: String
}

/// V5 极简无工具条 JSON 可折叠树视图（使用单向垂直 ScrollView，彻底解决横向挤压成竖条的问题）
struct JSONTreeView: View {
    let data: Data
    let searchQuery: String
    let emptyText: String
    let copiedLabel: String
    var activeMatchIndex: Int = 0
    var onMatchCountChange: ((Int) -> Void)? = nil

    @LocalState private var collapsedPaths: Set<String> = []
    @LocalState private var parsedNode: JSONValueNode?
    @LocalState private var loadedDataHash: Int = 0

    private var cleanSearch: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        Group {
            if data.isEmpty {
                emptyStateView
            } else if let node = parsedNode {
                let flatLines = buildFlatLines(node: node)
                let hits = collectHits(in: flatLines, query: cleanSearch)
                let totalHits = hits.count
                let normalizedIdx = totalHits > 0 ? ((activeMatchIndex % totalHits) + totalHits) % totalHits : -1
                let activeHit = normalizedIdx >= 0 ? hits[normalizedIdx] : nil

                ScrollViewReader { scrollProxy in
                    ScrollView(.vertical) {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(flatLines) { line in
                                let keyHitIdx = (activeHit?.lineID == line.id && activeHit?.part == .key) ? activeHit?.rangeIndex : nil
                                let valHitIdx = (activeHit?.lineID == line.id && activeHit?.part == .value) ? activeHit?.rangeIndex : nil
                                let isActiveRow = (activeHit?.lineID == line.id)

                                JSONTreeRowView(
                                    line: line,
                                    searchQuery: cleanSearch,
                                    activeKeyHitIndex: keyHitIdx,
                                    activeValueHitIndex: valHitIdx,
                                    isActiveMatchRow: isActiveRow,
                                    copiedLabel: copiedLabel,
                                    onToggle: {
                                        if collapsedPaths.contains(line.jsonPath) {
                                            collapsedPaths.remove(line.jsonPath)
                                        } else {
                                            collapsedPaths.insert(line.jsonPath)
                                        }
                                    },
                                    onCopyKey: { key in
                                        copyToClipboard(key)
                                    },
                                    onCopyValue: {
                                        copyToClipboard(line.copyableValue)
                                    }
                                )
                                .id(line.id)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .subtleScrollbar()
                    }
                    .background(Color(nsColor: .textBackgroundColor))
                    .onChange(of: totalHits, initial: true) { _, newCount in
                        DispatchQueue.main.async {
                            onMatchCountChange?(newCount)
                        }
                    }
                    .onChange(of: activeHit?.lineID) { _, targetID in
                        guard let targetID else { return }
                        withAnimation(.easeOut(duration: 0.16)) {
                            scrollProxy.scrollTo(targetID, anchor: .center)
                        }
                    }
                    .onChange(of: activeMatchIndex) { _, _ in
                        guard let targetID = activeHit?.lineID else { return }
                        withAnimation(.easeOut(duration: 0.16)) {
                            scrollProxy.scrollTo(targetID, anchor: .center)
                        }
                    }
                }
            } else {
                plainTextFallbackView
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            syncParsedStateIfNeeded()
        }
        .onChange(of: data) { _, _ in
            syncParsedStateIfNeeded()
        }
        .onChange(of: cleanSearch) { _, query in
            expandMatchingAncestorsIfNeeded(query: query)
        }
    }

    private var emptyStateView: some View {
        Text(verbatim: emptyText)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear {
                DispatchQueue.main.async {
                    onMatchCountChange?(0)
                }
            }
    }

    private var plainTextFallbackView: some View {
        let rawText = String(decoding: data, as: UTF8.self)
        let lines = rawText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let query = cleanSearch
        let hits = collectPlainTextHits(in: lines, query: query)
        let totalHits = hits.count
        let normalizedIdx = totalHits > 0 ? ((activeMatchIndex % totalHits) + totalHits) % totalHits : -1
        let activeHit = normalizedIdx >= 0 ? hits[normalizedIdx] : nil

        return ScrollViewReader { scrollProxy in
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { idx, lineText in
                        let lineID = "plain-\(idx)"
                        let isActiveRow = (activeHit?.lineID == lineID)
                        let activeRangeIdx = isActiveRow ? activeHit?.rangeIndex : nil
                        let displayText = highlightedJSONAttributedString(
                            lineText,
                            query: query,
                            baseColor: .primary,
                            baseWeight: .regular,
                            activeRangeIndex: activeRangeIdx
                        )

                        Text(displayText)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(
                                isActiveRow ? AppPalette.status4xx.opacity(0.038) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 4)
                            )
                            .overlay(alignment: .leading) {
                                if isActiveRow {
                                    RoundedRectangle(cornerRadius: 1)
                                        .fill(AppPalette.status4xx.opacity(0.55))
                                        .frame(width: 2)
                                        .padding(.vertical, 2)
                                }
                            }
                            .id(lineID)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .subtleScrollbar()
            }
            .background(Color(nsColor: .textBackgroundColor))
            .onChange(of: totalHits, initial: true) { _, newCount in
                DispatchQueue.main.async {
                    onMatchCountChange?(newCount)
                }
            }
            .onChange(of: activeHit?.lineID) { _, targetID in
                guard let targetID else { return }
                withAnimation(.easeOut(duration: 0.16)) {
                    scrollProxy.scrollTo(targetID, anchor: .center)
                }
            }
            .onChange(of: activeMatchIndex) { _, _ in
                guard let targetID = activeHit?.lineID else { return }
                withAnimation(.easeOut(duration: 0.16)) {
                    scrollProxy.scrollTo(targetID, anchor: .center)
                }
            }
        }
    }

    private func expandMatchingAncestorsIfNeeded(query: String) {
        guard !query.isEmpty, let node = parsedNode else { return }
        var ancestorPaths = Set<String>()
        node.collectMatchingAncestorPaths(query: query, into: &ancestorPaths)
        if !ancestorPaths.isEmpty {
            collapsedPaths.subtract(ancestorPaths)
        }
    }

    private func collectHits(in lines: [FlatJSONLine], query: String) -> [JSONSearchHit] {
        guard !query.isEmpty else { return [] }
        var result: [JSONSearchHit] = []
        for line in lines where !line.isClosingBrace {
            if let key = line.key {
                let count = occurrenceRanges(in: "\"\(key)\"", query: query).count
                for idx in 0..<count {
                    result.append(JSONSearchHit(lineID: line.id, part: .key, rangeIndex: idx))
                }
            }
            if let display = line.primitiveDisplay {
                let count = occurrenceRanges(in: display, query: query).count
                for idx in 0..<count {
                    result.append(JSONSearchHit(lineID: line.id, part: .value, rangeIndex: idx))
                }
            }
        }
        return result
    }

    private func collectPlainTextHits(in lines: [String], query: String) -> [JSONSearchHit] {
        guard !query.isEmpty else { return [] }
        var result: [JSONSearchHit] = []
        for (lineIdx, text) in lines.enumerated() {
            let count = occurrenceRanges(in: text, query: query).count
            for idx in 0..<count {
                result.append(JSONSearchHit(lineID: "plain-\(lineIdx)", part: .value, rangeIndex: idx))
            }
        }
        return result
    }

    private func syncParsedStateIfNeeded() {
        let hash = data.hashValue
        guard hash != loadedDataHash || (parsedNode == nil && !data.isEmpty) else { return }
        loadedDataHash = hash
        let node = JSONValueNode.parse(from: data)
        parsedNode = node
        collapsedPaths = []
        if let node, node.nodeCount > 250 {
            var initialCollapsed = Set<String>()
            node.collectContainerPaths(minDepth: 2, into: &initialCollapsed)
            collapsedPaths = initialCollapsed
        }
    }

    private func buildFlatLines(node: JSONValueNode) -> [FlatJSONLine] {
        var result: [FlatJSONLine] = []
        flatten(node: node, path: "$", depth: 0, key: nil, into: &result)
        return result
    }

    private func flatten(node: JSONValueNode, path: String, depth: Int, key: String?, into out: inout [FlatJSONLine]) {
        switch node {
        case .object(let entries):
            let collapsed = collapsedPaths.contains(path)
            if entries.isEmpty {
                out.append(FlatJSONLine(
                    id: path, jsonPath: path, depth: depth, key: key,
                    isContainer: false, isClosingBrace: false, isCollapsed: false,
                    summaryText: "{}", primitiveDisplay: "{}", primitiveKind: .null, copyableValue: "{}"
                ))
                return
            }
            out.append(FlatJSONLine(
                id: path, jsonPath: path, depth: depth, key: key,
                isContainer: true, isClosingBrace: false, isCollapsed: collapsed,
                summaryText: collapsed ? "{ \(entries.count) keys }" : "{",
                primitiveDisplay: nil, primitiveKind: nil,
                copyableValue: serializeNode(node)
            ))
            if !collapsed {
                for (k, v) in entries {
                    flatten(node: v, path: "\(path).\(k)", depth: depth + 1, key: k, into: &out)
                }
                out.append(FlatJSONLine(
                    id: "\(path).__close", jsonPath: path, depth: depth, key: nil,
                    isContainer: false, isClosingBrace: true, isCollapsed: false,
                    summaryText: "}", primitiveDisplay: nil, primitiveKind: nil, copyableValue: ""
                ))
            }

        case .array(let items):
            let collapsed = collapsedPaths.contains(path)
            if items.isEmpty {
                out.append(FlatJSONLine(
                    id: path, jsonPath: path, depth: depth, key: key,
                    isContainer: false, isClosingBrace: false, isCollapsed: false,
                    summaryText: "[]", primitiveDisplay: "[]", primitiveKind: .null, copyableValue: "[]"
                ))
                return
            }
            out.append(FlatJSONLine(
                id: path, jsonPath: path, depth: depth, key: key,
                isContainer: true, isClosingBrace: false, isCollapsed: collapsed,
                summaryText: collapsed ? "[ Array(\(items.count)) ]" : "[",
                primitiveDisplay: nil, primitiveKind: nil,
                copyableValue: serializeNode(node)
            ))
            if !collapsed {
                for (idx, item) in items.enumerated() {
                    flatten(node: item, path: "\(path)[\(idx)]", depth: depth + 1, key: nil, into: &out)
                }
                out.append(FlatJSONLine(
                    id: "\(path).__close", jsonPath: path, depth: depth, key: nil,
                    isContainer: false, isClosingBrace: true, isCollapsed: false,
                    summaryText: "]", primitiveDisplay: nil, primitiveKind: nil, copyableValue: ""
                ))
            }

        case .string(let s):
            out.append(FlatJSONLine(
                id: path, jsonPath: path, depth: depth, key: key,
                isContainer: false, isClosingBrace: false, isCollapsed: false,
                summaryText: "", primitiveDisplay: "\"\(s)\"", primitiveKind: .string, copyableValue: s
            ))

        case .number(let n):
            out.append(FlatJSONLine(
                id: path, jsonPath: path, depth: depth, key: key,
                isContainer: false, isClosingBrace: false, isCollapsed: false,
                summaryText: "", primitiveDisplay: n, primitiveKind: .number, copyableValue: n
            ))

        case .bool(let b):
            let str = b ? "true" : "false"
            out.append(FlatJSONLine(
                id: path, jsonPath: path, depth: depth, key: key,
                isContainer: false, isClosingBrace: false, isCollapsed: false,
                summaryText: "", primitiveDisplay: str, primitiveKind: .bool, copyableValue: str
            ))

        case .null:
            out.append(FlatJSONLine(
                id: path, jsonPath: path, depth: depth, key: key,
                isContainer: false, isClosingBrace: false, isCollapsed: false,
                summaryText: "", primitiveDisplay: "null", primitiveKind: .null, copyableValue: "null"
            ))
        }
    }

    private func serializeNode(_ node: JSONValueNode) -> String {
        func toAny(_ n: JSONValueNode) -> Any {
            switch n {
            case .object(let kvs):
                var dict: [String: Any] = [:]
                for (k, v) in kvs { dict[k] = toAny(v) }
                return dict
            case .array(let arr): return arr.map(toAny)
            case .string(let s): return s
            case .number(let num): return Double(num) ?? num
            case .bool(let b): return b
            case .null: return NSNull()
            }
        }
        if let d = try? JSONSerialization.data(withJSONObject: toAny(node), options: [.prettyPrinted, .sortedKeys]),
           let s = String(data: d, encoding: .utf8) {
            return s
        }
        return ""
    }

    private func copyToClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

private struct JSONTreeRowView: View {
    let line: FlatJSONLine
    let searchQuery: String
    let activeKeyHitIndex: Int?
    let activeValueHitIndex: Int?
    let isActiveMatchRow: Bool
    let copiedLabel: String
    let onToggle: () -> Void
    let onCopyKey: (String) -> Void
    let onCopyValue: () -> Void

    @LocalState private var isHovered: Bool = false
    @LocalState private var didCopyKey: Bool = false

    private let rowUnitHeight: CGFloat = 18

    var body: some View {
        if line.isContainer {
            rowBody
                .onTapGesture {
                    onToggle()
                }
        } else {
            rowBody
        }
    }

    private var rowBody: some View {
        HStack(alignment: .top, spacing: 0) {
            Spacer()
                .frame(width: CGFloat(line.depth) * 18)

            if line.isContainer {
                Text(verbatim: line.isCollapsed ? "▸" : "▾")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: rowUnitHeight, alignment: .leading)
            } else {
                Color.clear
                    .frame(width: 16, height: rowUnitHeight)
            }

            if line.isClosingBrace {
                Text(verbatim: line.summaryText)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(minHeight: rowUnitHeight, alignment: .leading)
            } else {
                if let key = line.key {
                    let keyAttr = highlightedJSONAttributedString(
                        "\"\(key)\"",
                        query: searchQuery,
                        baseColor: AppPalette.jsonKey,
                        baseWeight: .medium,
                        activeRangeIndex: activeKeyHitIndex
                    )
                    Text(keyAttr)
                        .fixedSize(horizontal: true, vertical: false)
                        .background {
                            if didCopyKey {
                                RoundedRectangle(cornerRadius: 3.5)
                                    .fill(Color.primary.opacity(0.048))
                                    .padding(.horizontal, -4)
                                    .padding(.vertical, -0.5)
                            }
                        }
                        .frame(minHeight: rowUnitHeight, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            onCopyKey(key)
                            didCopyKey = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                                didCopyKey = false
                            }
                        }
                    Text(verbatim: ": ")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(minHeight: rowUnitHeight, alignment: .leading)
                }

                if line.isContainer {
                    Text(verbatim: line.summaryText)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(minHeight: rowUnitHeight, alignment: .leading)
                } else if let display = line.primitiveDisplay, let kind = line.primitiveKind {
                    let valAttr = highlightedJSONAttributedString(
                        display,
                        query: searchQuery,
                        baseColor: color(for: kind),
                        baseWeight: .regular,
                        activeRangeIndex: activeValueHitIndex
                    )
                    HStack(alignment: .top, spacing: 6) {
                        Text(valAttr)
                            .textSelection(.enabled)
                            .multilineTextAlignment(.leading)
                            .frame(minHeight: rowUnitHeight, alignment: .leading)

                        GhostCopyIconButton(boxSize: rowUnitHeight, iconSize: 12.5) {
                            onCopyValue()
                        }
                        .frame(height: rowUnitHeight)
                        .opacity(isHovered ? 1 : 0)
                        .allowsHitTesting(isHovered)
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 6)
        .padding(.vertical, 1.5)
        .background(
            isActiveMatchRow
                ? AppPalette.status4xx.opacity(0.038)
                : (isHovered ? Color.primary.opacity(0.022) : Color.clear),
            in: RoundedRectangle(cornerRadius: 4)
        )
        .overlay(alignment: .leading) {
            if isActiveMatchRow {
                RoundedRectangle(cornerRadius: 1)
                    .fill(AppPalette.status4xx.opacity(0.55))
                    .frame(width: 2)
                    .padding(.vertical, 2)
            }
        }
        .overlay(alignment: .trailing) {
            if didCopyKey {
                Text(verbatim: "✓ \(copiedLabel)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(
                        Color(nsColor: .textBackgroundColor).opacity(0.92),
                        in: RoundedRectangle(cornerRadius: 4)
                    )
                    .padding(.trailing, 6)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
        }
    }

    private func color(for kind: JSONPrimitiveKind) -> Color {
        switch kind {
        case .string: return AppPalette.jsonString
        case .number: return AppPalette.jsonNumber
        case .bool: return AppPalette.jsonBool
        case .null: return AppPalette.jsonNull
        }
    }
}

private func occurrenceRanges(in raw: String, query: String) -> [Range<String.Index>] {
    guard !query.isEmpty else { return [] }
    var ranges: [Range<String.Index>] = []
    var start = raw.startIndex
    while start < raw.endIndex,
          let found = raw.range(of: query, options: [.caseInsensitive], range: start..<raw.endIndex) {
        ranges.append(found)
        start = found.upperBound
    }
    return ranges
}

private func highlightedJSONAttributedString(
    _ raw: String,
    query: String,
    baseColor: Color,
    baseWeight: Font.Weight,
    activeRangeIndex: Int?
) -> AttributedString {
    var attr = AttributedString(raw)
    attr.font = .system(size: 12, weight: baseWeight, design: .monospaced)
    attr.foregroundColor = baseColor

    let ranges = occurrenceRanges(in: raw, query: query)
    for (idx, strRange) in ranges.enumerated() {
        guard let attrRange = Range(strRange, in: attr) else { continue }
        if idx == activeRangeIndex {
            attr[attrRange].backgroundColor = AppPalette.status4xx.opacity(0.24)
            attr[attrRange].underlineStyle = Text.LineStyle(pattern: .solid, color: AppPalette.status4xx.opacity(0.55))
            attr[attrRange].font = .system(size: 12, weight: .semibold, design: .monospaced)
        } else {
            attr[attrRange].backgroundColor = AppPalette.status4xx.opacity(0.13)
        }
    }
    return attr
}
