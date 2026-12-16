import Foundation

/// 单个 SSE 事件帧模型
struct SSEEventFrame: Identifiable, Hashable, Sendable {
    let id: UUID
    let index: Int
    let relativeTimeMs: Int
    let eventType: String
    let eventId: String?
    let rawData: String
    let extractedText: String?

    init(
        id: UUID = UUID(),
        index: Int,
        relativeTimeMs: Int,
        eventType: String = "message",
        eventId: String? = nil,
        rawData: String,
        extractedText: String? = nil
    ) {
        self.id = id
        self.index = index
        self.relativeTimeMs = relativeTimeMs
        self.eventType = eventType
        self.eventId = eventId
        self.rawData = rawData
        self.extractedText = extractedText
    }
}

/// Server-Sent Events (text/event-stream) 增量状态机解析器
final class SSEStreamParser {
    private var buffer: String = ""
    private var nextIndex: Int = 1

    func appendChunk(_ data: Data, startTime: Date) -> [SSEEventFrame] {
        guard !data.isEmpty else { return [] }
        let chunk = String(decoding: data, as: UTF8.self)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        buffer.append(chunk)
        return drainCompleteBlocks(startTime: startTime)
    }

    func finish(startTime: Date) -> [SSEEventFrame] {
        var frames = drainCompleteBlocks(startTime: startTime)
        let trailing = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trailing.isEmpty {
            if let frame = parseEventBlock(trailing, startTime: startTime) {
                frames.append(frame)
            }
        }
        buffer = ""
        return frames
    }

    private func drainCompleteBlocks(startTime: Date) -> [SSEEventFrame] {
        var frames: [SSEEventFrame] = []
        while let range = buffer.range(of: "\n\n") {
            let block = String(buffer[..<range.lowerBound])
            buffer.removeSubrange(..<range.upperBound)
            if let frame = parseEventBlock(block, startTime: startTime) {
                frames.append(frame)
            }
        }
        return frames
    }

    private func parseEventBlock(_ block: String, startTime: Date) -> SSEEventFrame? {
        let lines = block.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var eventType = "message"
        var eventId: String?
        var dataLines: [String] = []
        var hasContent = false

        for line in lines {
            if line.isEmpty || line.hasPrefix(":") {
                continue
            }
            hasContent = true
            if let colonIndex = line.firstIndex(of: ":") {
                let field = String(line[..<colonIndex])
                var value = String(line[line.index(after: colonIndex)...])
                if value.hasPrefix(" ") {
                    value.removeFirst()
                }
                switch field {
                case "event":
                    eventType = value.isEmpty ? "message" : value
                case "data":
                    dataLines.append(value)
                case "id":
                    eventId = value
                default:
                    break
                }
            } else {
                switch line {
                case "data":
                    dataLines.append("")
                default:
                    break
                }
            }
        }

        guard hasContent || !dataLines.isEmpty else { return nil }
        let rawData = dataLines.joined(separator: "\n")
        guard !rawData.isEmpty || eventType != "message" || eventId != nil else { return nil }

        let elapsedMs = max(0, Int(Date().timeIntervalSince(startTime) * 1000))
        let extracted = Self.extractDeltaText(from: rawData)
        let frame = SSEEventFrame(
            index: nextIndex,
            relativeTimeMs: elapsedMs,
            eventType: eventType,
            eventId: eventId,
            rawData: rawData,
            extractedText: extracted
        )
        nextIndex += 1
        return frame
    }

    /// 兼容提取 OpenAI / Anthropic / Gemini / 通用 SSE JSON 增量文本
    static func extractDeltaText(from rawData: String) -> String? {
        let trimmed = rawData.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "[DONE]" {
            return nil
        }

        guard let jsonData = trimmed.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            return trimmed
        }

        // OpenAI / DeepSeek / 通义 / vLLM 兼容格式
        if let choices = obj["choices"] as? [[String: Any]], let first = choices.first {
            if let delta = first["delta"] as? [String: Any] {
                if let content = delta["content"] as? String, !content.isEmpty {
                    return content
                }
                if let reasoning = delta["reasoning_content"] as? String, !reasoning.isEmpty {
                    return reasoning
                }
            }
            if let message = first["message"] as? [String: Any],
               let content = message["content"] as? String, !content.isEmpty {
                return content
            }
            if let text = first["text"] as? String, !text.isEmpty {
                return text
            }
        }

        // Anthropic Claude SSE 格式
        if let delta = obj["delta"] as? [String: Any] {
            if let text = delta["text"] as? String, !text.isEmpty {
                return text
            }
            if let thinking = delta["thinking"] as? String, !thinking.isEmpty {
                return thinking
            }
        }

        // Google Gemini SSE 格式
        if let candidates = obj["candidates"] as? [[String: Any]],
           let first = candidates.first,
           let content = first["content"] as? [String: Any],
           let parts = content["parts"] as? [[String: Any]] {
            let joined = parts.compactMap { $0["text"] as? String }.joined()
            if !joined.isEmpty {
                return joined
            }
        }

        // 通用字段回退
        for key in ["content", "text", "delta", "message"] {
            if let str = obj[key] as? String, !str.isEmpty {
                return str
            }
        }

        return nil
    }
}
