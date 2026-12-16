import Foundation
import Observation

enum SessionState: Equatable, Sendable {
    case pending
    case streaming
    case completed
    case failed(String)
    case tunnel

    var isStreaming: Bool {
        if case .streaming = self { return true }
        return false
    }
}

enum ContentCategory: String, Sendable {
    case json = "JSON"
    case sse = "SSE"
    case html = "HTML"
    case text = "Text"
    case form = "Form"
    case image = "Image"
    case binary = "Data"
    case tunnel = "Tunnel"
}

struct KeyValueItem: Identifiable, Hashable, Sendable {
    let id: UUID
    let name: String
    let value: String

    init(id: UUID = UUID(), name: String, value: String) {
        self.id = id
        self.name = name
        self.value = value
    }
}

@MainActor
@Observable
final class TrafficSession: Identifiable {
    let id: UUID
    let sequenceNumber: Int
    let startTime: Date
    let clientIP: String
    let scheme: String
    let method: String
    let host: String
    let path: String
    let fullURL: String
    let isHTTPS: Bool

    var requestHeaders: [KeyValueItem]
    var queryParams: [KeyValueItem]
    var requestBody: Data

    var statusCode: Int?
    var statusReason: String
    var responseHeaders: [KeyValueItem]
    var responseBody: Data
    var responseBodySize: Int
    var durationMs: Int
    var state: SessionState
    var contentCategory: ContentCategory

    var isSSE: Bool
    var sseFrames: [SSEEventFrame]
    var sseMergedText: String
    var isStarred: Bool = false

    init(
        id: UUID = UUID(),
        sequenceNumber: Int,
        startTime: Date = Date(),
        clientIP: String,
        scheme: String,
        method: String,
        host: String,
        path: String,
        fullURL: String,
        isHTTPS: Bool,
        requestHeaders: [KeyValueItem] = [],
        requestBody: Data = Data(),
        state: SessionState = .pending,
        contentCategory: ContentCategory = .text
    ) {
        self.id = id
        self.sequenceNumber = sequenceNumber
        self.startTime = startTime
        self.clientIP = clientIP
        self.scheme = scheme
        self.method = method.uppercased()
        self.host = host
        self.path = path
        self.fullURL = fullURL
        self.isHTTPS = isHTTPS
        self.requestHeaders = requestHeaders
        self.queryParams = Self.parseParams(fullURL: fullURL, headers: requestHeaders, body: requestBody)
        self.requestBody = requestBody
        self.statusCode = nil
        self.statusReason = ""
        self.responseHeaders = []
        self.responseBody = Data()
        self.responseBodySize = 0
        self.durationMs = 0
        self.state = state
        self.contentCategory = contentCategory
        self.isSSE = false
        self.sseFrames = []
        self.sseMergedText = ""
    }

    var protocolDisplay: String {
        if state == .tunnel { return "TCP" }
        if isSSE { return "SSE" }
        return isHTTPS ? "HTTPS" : "HTTP"
    }

    var resultDisplay: String {
        if state == .tunnel { return "Tunnel" }
        if case .failed = state {
            return statusCode.map { "\($0)" } ?? "Error"
        }
        if let code = statusCode {
            return isSSE && state.isStreaming ? "\(code) · Live" : "\(code)"
        }
        return "..."
    }

    var formattedDuration: String {
        if state == .tunnel { return "-" }
        if durationMs >= 1000 {
            return String(format: "%.2f s", Double(durationMs) / 1000.0)
        }
        return "\(durationMs) ms"
    }

    var formattedBodySize: String {
        if state == .tunnel { return "-" }
        if responseBodySize < 1024 {
            return "\(responseBodySize) B"
        } else if responseBodySize < 1024 * 1024 {
            return "\(Int((Double(responseBodySize) / 1024.0).rounded())) KB"
        }
        return String(format: "%.1f MB", Double(responseBodySize) / (1024.0 * 1024.0))
    }

    func updateRequestBody(_ data: Data) {
        self.requestBody = data
        self.queryParams = Self.parseParams(fullURL: fullURL, headers: requestHeaders, body: data)
    }

    func refreshDuration() {
        durationMs = max(0, Int(Date().timeIntervalSince(startTime) * 1000))
    }

    nonisolated static func parseParams(fullURL: String, headers: [KeyValueItem], body: Data) -> [KeyValueItem] {
        var items: [KeyValueItem] = []

        // 1. 解析 URL Query（若 URL 含非标准字符使 URLComponents 返回 nil，则回退手动安全拆分）
        if let components = URLComponents(string: fullURL) {
            if let queryItems = components.queryItems {
                for q in queryItems {
                    items.append(KeyValueItem(name: q.name, value: q.value ?? ""))
                }
            }
        } else if let qIndex = fullURL.firstIndex(of: "?") {
            let afterQ = fullURL[fullURL.index(after: qIndex)...]
            let rawQuery = afterQ.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
            items.append(contentsOf: parseURLEncodedPairs(rawQuery, plusAsSpace: false))
        }

        // 2. 安全解析 application/x-www-form-urlencoded（绝不使用会触发 fatalError 的 URLComponents.percentEncodedQuery）
        let contentType = headers.first { $0.name.lowercased() == "content-type" }?.value.lowercased() ?? ""
        if contentType.contains("application/x-www-form-urlencoded"), !body.isEmpty {
            let slice = body.prefix(256_000)
            let trimmed = String(decoding: slice, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            // 兼容部分客户端误挂 form-urlencoded 头但实际发送 JSON 报文的情况
            let looksLikeJSON = (trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) ||
                (trimmed.hasPrefix("[") && trimmed.hasSuffix("]"))
            if !trimmed.isEmpty && !looksLikeJSON {
                items.append(contentsOf: parseURLEncodedPairs(trimmed, plusAsSpace: true))
            }
        }

        return items
    }

    nonisolated private static func parseURLEncodedPairs(_ raw: String, plusAsSpace: Bool) -> [KeyValueItem] {
        guard !raw.isEmpty else { return [] }
        var result: [KeyValueItem] = []
        for pair in raw.split(separator: "&", omittingEmptySubsequences: true) {
            let eqIndex = pair.firstIndex(of: "=")
            let rawKey = eqIndex.map { String(pair[..<$0]) } ?? String(pair)
            let rawVal = eqIndex.map { String(pair[pair.index(after: $0)...]) } ?? ""
            let decodedKey = decodeFormComponent(rawKey, plusAsSpace: plusAsSpace)
            let decodedVal = decodeFormComponent(rawVal, plusAsSpace: plusAsSpace)
            if !decodedKey.isEmpty || !decodedVal.isEmpty {
                result.append(KeyValueItem(name: decodedKey, value: decodedVal))
            }
        }
        return result
    }

    nonisolated private static func decodeFormComponent(_ text: String, plusAsSpace: Bool) -> String {
        let normalized = plusAsSpace ? text.replacingOccurrences(of: "+", with: " ") : text
        return normalized.removingPercentEncoding ?? normalized
    }

    nonisolated static func detectCategory(headers: [KeyValueItem], bodyPrefix: Data = Data()) -> ContentCategory {
        let ct = headers.first { $0.name.lowercased() == "content-type" }?.value.lowercased() ?? ""
        if ct.contains("text/event-stream") { return .sse }
        if ct.contains("json") || ct.contains("+json") { return .json }
        if ct.contains("html") { return .html }
        if ct.contains("image/") { return .image }
        if ct.contains("x-www-form-urlencoded") || ct.contains("multipart/form-data") { return .form }
        if ct.contains("text/") || ct.contains("xml") || ct.contains("javascript") { return .text }
        if !bodyPrefix.isEmpty,
           let text = String(data: bodyPrefix.prefix(512), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
           text.hasPrefix("{") || text.hasPrefix("[") {
            return .json
        }
        return ct.isEmpty ? .text : .binary
    }

    var pathWithoutQuery: String {
        if let qIdx = path.firstIndex(of: "?") {
            return String(path[..<qIdx])
        }
        return path
    }

    var queryDisplay: String {
        if let qIdx = path.firstIndex(of: "?") {
            return String(path[qIdx...])
        }
        return ""
    }

    /// 提取路径末尾接口名称，用于高可读性高亮展示（与 endpointPrefix 拼接完整还原 pathWithoutQuery）
    var endpointName: String {
        let base = pathWithoutQuery
        guard base.count > 1 else { return base }
        let trimmedEnd = base.hasSuffix("/") ? String(base.dropLast()) : base
        guard let lastSlash = trimmedEnd.lastIndex(of: "/") else {
            return base
        }
        let afterSlash = String(base[base.index(after: lastSlash)...])
        return afterSlash.isEmpty ? base : afterSlash
    }

    var endpointPrefix: String {
        let base = pathWithoutQuery
        let name = endpointName
        guard base.count > name.count, base.hasSuffix(name) else {
            return ""
        }
        return String(base.dropLast(name.count))
    }

    func matchesBodySearch(_ query: String) -> Bool {
        if !sseMergedText.isEmpty && sseMergedText.localizedCaseInsensitiveContains(query) {
            return true
        }
        if !requestBody.isEmpty {
            let reqSlice = requestBody.prefix(1_000_000)
            if String(decoding: reqSlice, as: UTF8.self).localizedCaseInsensitiveContains(query) {
                return true
            }
        }
        if !responseBody.isEmpty {
            let resSlice = responseBody.prefix(1_000_000)
            if String(decoding: resSlice, as: UTF8.self).localizedCaseInsensitiveContains(query) {
                return true
            }
        }
        return false
    }

    /// 导出可直接粘贴到飞书/钉钉/GitLab 的 Markdown 接口联调文档
    func toMarkdownSummary() -> String {
        var lines: [String] = []
        lines.append("### `\(method) \(pathWithoutQuery)`")
        lines.append("- **URL**: `\(fullURL)`")
        lines.append("- **状态**: \(resultDisplay) | **耗时**: \(formattedDuration) | **大小**: \(formattedBodySize)")
        lines.append("")

        if !queryParams.isEmpty {
            lines.append("#### Query / Form 参数")
            for p in queryParams {
                lines.append("- `\(p.name)`: `\(p.value)`")
            }
            lines.append("")
        }

        let importantHeaders = requestHeaders.filter {
            let lower = $0.name.lowercased()
            return lower != "accept-encoding" && lower != "connection" && lower != "content-length"
        }
        if !importantHeaders.isEmpty {
            lines.append("#### Request Headers")
            lines.append("```http")
            for h in importantHeaders {
                lines.append("\(h.name): \(h.value)")
            }
            lines.append("```")
            lines.append("")
        }

        if !requestBody.isEmpty {
            let bodyText = JSONHighlighter.prettyPrint(requestBody) ?? String(decoding: requestBody, as: UTF8.self)
            lines.append("#### Request Body")
            lines.append("```json")
            lines.append(bodyText)
            lines.append("```")
            lines.append("")
        }

        if isSSE && !sseMergedText.isEmpty {
            lines.append("#### Response (SSE 拼接文本 · \(sseFrames.count) 帧)")
            lines.append("```text")
            lines.append(sseMergedText)
            lines.append("```")
        } else if !responseBody.isEmpty {
            let resText = JSONHighlighter.prettyPrint(responseBody) ?? String(decoding: responseBody, as: UTF8.self)
            lines.append("#### Response Body")
            lines.append("```\(contentCategory == .json ? "json" : "text")")
            lines.append(resText)
            lines.append("```")
        }

        return lines.joined(separator: "\n")
    }

    /// 导出可直接复现的 cURL 命令
    func toCURL() -> String {
        var parts: [String] = ["curl -X \(method) '\(shellEscape(fullURL))'"]
        let skipHeaders: Set<String> = ["content-length", "host", "connection", "proxy-connection", "accept-encoding"]
        for header in requestHeaders where !skipHeaders.contains(header.name.lowercased()) {
            parts.append("  -H '\(shellEscape("\(header.name): \(header.value)"))'")
        }
        if !requestBody.isEmpty, let bodyStr = String(data: requestBody, encoding: .utf8) {
            parts.append("  --data-raw '\(shellEscape(bodyStr))'")
        }
        return parts.joined(separator: " \\\n")
    }

    func rawRequestText() -> String {
        var lines: [String] = ["\(method) \(path) HTTP/1.1"]
        for h in requestHeaders {
            lines.append("\(h.name): \(h.value)")
        }
        lines.append("")
        if !requestBody.isEmpty {
            if let str = String(data: requestBody, encoding: .utf8) {
                lines.append(str)
            } else {
                lines.append("<Binary Request Body: \(requestBody.count) bytes>")
            }
        }
        return lines.joined(separator: "\n")
    }

    func rawResponseText() -> String {
        if state == .tunnel {
            return "CONNECT \(host) HTTP/1.1\n\n<Bypassed TLS/TCP Tunnel>"
        }
        if case .failed(let msg) = state, statusCode == nil {
            return "Error: \(msg)"
        }
        var lines: [String] = ["HTTP/1.1 \(statusCode ?? 0) \(statusReason)"]
        for h in responseHeaders {
            lines.append("\(h.name): \(h.value)")
        }
        lines.append("")
        if !responseBody.isEmpty {
            if let str = String(data: responseBody, encoding: .utf8) {
                lines.append(str)
            } else {
                lines.append("<Binary Response Body: \(responseBody.count) bytes>")
            }
        }
        return lines.joined(separator: "\n")
    }

    private func shellEscape(_ value: String) -> String {
        value.replacingOccurrences(of: "'", with: "'\"'\"'")
    }
}
