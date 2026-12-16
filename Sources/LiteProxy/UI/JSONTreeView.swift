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

    @LocalState private var collapsedPaths: Set<String> = []
    @LocalState private var parsedNode: JSONValueNode?
    @LocalState private var loadedDataHash: Int = 0

    private var cleanSearch: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        Group {
            if data.isEmpty {
                Text(verbatim: emptyText)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let node = parsedNode {
                let flatLines = buildFlatLines(node: node)
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(flatLines) { line in
                            JSONTreeRowView(
                                line: line,
                                searchQuery: cleanSearch,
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
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .subtleScrollbar()
                }
                .background(Color(nsColor: .textBackgroundColor))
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
    }

    private var plainTextFallbackView: some View {
        let rawText = String(decoding: data, as: UTF8.self)
        let lines = rawText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let query = cleanSearch

        return ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, lineText in
                    let isMatch = !query.isEmpty && lineText.localizedCaseInsensitiveContains(query)
                    Text(verbatim: lineText)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(isMatch ? Color.yellow.opacity(0.22) : Color.clear, in: RoundedRectangle(cornerRadius: 3))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .subtleScrollbar()
        }
        .background(Color(nsColor: .textBackgroundColor))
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
    let copiedLabel: String
    let onToggle: () -> Void
    let onCopyKey: (String) -> Void
    let onCopyValue: () -> Void

    @LocalState private var isHovered: Bool = false
    @LocalState private var didCopyKey: Bool = false

    private let rowUnitHeight: CGFloat = 18

    private var matchesSearch: Bool {
        guard !searchQuery.isEmpty, !line.isClosingBrace else { return false }
        if let k = line.key, k.localizedCaseInsensitiveContains(searchQuery) { return true }
        if let p = line.primitiveDisplay, p.localizedCaseInsensitiveContains(searchQuery) { return true }
        return false
    }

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
                    Text(verbatim: "\"\(key)\"")
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(AppPalette.jsonKey)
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
                    HStack(alignment: .top, spacing: 6) {
                        Text(verbatim: display)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(color(for: kind))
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
        .padding(.horizontal, 4)
        .padding(.vertical, 1.5)
        .background(
            matchesSearch
                ? Color.yellow.opacity(0.22)
                : (isHovered ? Color.primary.opacity(0.022) : Color.clear),
            in: RoundedRectangle(cornerRadius: 4)
        )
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
