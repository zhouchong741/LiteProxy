import AppKit
import Foundation
import SwiftUI

enum JSONHighlighter {
    private static let maxHighlightBytes = 256_000

    /// 无损字符级 JSON 美化：保留原始字段顺序与大数字精度，不会因 JSONSerialization 丢精度或乱序
    static func prettyPrint(_ data: Data) -> String? {
        guard !data.isEmpty,
              let raw = String(data: data, encoding: .utf8) else {
            return nil
        }
        return prettyPrint(raw)
    }

    static func prettyPrint(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) ||
              (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")) else {
            return nil
        }
        // 校验为合法 JSON
        guard let checkData = trimmed.data(using: .utf8),
              (try? JSONSerialization.jsonObject(with: checkData, options: [.fragmentsAllowed])) != nil else {
            return nil
        }

        var result = String()
        result.reserveCapacity(trimmed.count + trimmed.count / 4)

        var indentLevel = 0
        var inString = false
        var isEscaped = false

        let scalars = Array(trimmed.unicodeScalars)
        var i = 0
        while i < scalars.count {
            let ch = scalars[i]
            if inString {
                result.unicodeScalars.append(ch)
                if isEscaped {
                    isEscaped = false
                } else if ch == "\\" {
                    isEscaped = true
                } else if ch == "\"" {
                    inString = false
                }
                i += 1
                continue
            }

            switch ch {
            case "\"":
                inString = true
                result.unicodeScalars.append(ch)
            case "{", "[":
                result.unicodeScalars.append(ch)
                // 检查是否为空对象/空数组 {} 或 []
                var j = i + 1
                while j < scalars.count && (scalars[j] == " " || scalars[j] == "\t" || scalars[j] == "\n" || scalars[j] == "\r") {
                    j += 1
                }
                if j < scalars.count && ((ch == "{" && scalars[j] == "}") || (ch == "[" && scalars[j] == "]")) {
                    result.unicodeScalars.append(scalars[j])
                    i = j
                } else {
                    indentLevel += 1
                    result.append("\n")
                    result.append(String(repeating: "  ", count: indentLevel))
                }
            case "}", "]":
                indentLevel = max(0, indentLevel - 1)
                result.append("\n")
                result.append(String(repeating: "  ", count: indentLevel))
                result.unicodeScalars.append(ch)
            case ",":
                result.append(",\n")
                result.append(String(repeating: "  ", count: indentLevel))
            case ":":
                result.append(": ")
            case " ", "\t", "\n", "\r":
                break
            default:
                result.unicodeScalars.append(ch)
            }
            i += 1
        }

        return result
    }

    /// 轻量级 JSON 词法高亮，超过阈值时退化为等宽纯文本以保障 UI 流畅
    static func highlight(_ jsonText: String) -> AttributedString {
        var output = AttributedString()
        let baseFont = Font.system(size: 12, design: .monospaced)

        guard jsonText.utf8.count <= maxHighlightBytes else {
            var plain = AttributedString(jsonText)
            plain.font = baseFont
            plain.foregroundColor = .primary
            return plain
        }

        let keyColor = AppPalette.jsonKey
        let stringColor = AppPalette.jsonString
        let numberColor = AppPalette.jsonNumber
        let boolColor = AppPalette.jsonBool
        let nullColor = AppPalette.jsonNull
        let punctColor = Color.secondary

        let chars = Array(jsonText)
        let count = chars.count
        var i = 0

        func append(_ str: String, color: Color) {
            var attr = AttributedString(str)
            attr.font = baseFont
            attr.foregroundColor = color
            output.append(attr)
        }

        while i < count {
            let c = chars[i]

            if c == "\"" {
                let start = i
                i += 1
                var escaped = false
                while i < count {
                    let cur = chars[i]
                    if escaped {
                        escaped = false
                    } else if cur == "\\" {
                        escaped = true
                    } else if cur == "\"" {
                        i += 1
                        break
                    }
                    i += 1
                }
                let token = String(chars[start..<i])
                // 向后跳过空白判断是否为 Key (后接 ':')
                var lookahead = i
                while lookahead < count && (chars[lookahead] == " " || chars[lookahead] == "\t" || chars[lookahead] == "\n" || chars[lookahead] == "\r") {
                    lookahead += 1
                }
                let isKey = lookahead < count && chars[lookahead] == ":"
                append(token, color: isKey ? keyColor : stringColor)
            } else if c == "-" || c.isNumber {
                let start = i
                i += 1
                while i < count && (chars[i].isNumber || chars[i] == "." || chars[i] == "e" || chars[i] == "E" || chars[i] == "+" || chars[i] == "-") {
                    i += 1
                }
                append(String(chars[start..<i]), color: numberColor)
            } else if c.isLetter {
                let start = i
                i += 1
                while i < count && chars[i].isLetter {
                    i += 1
                }
                let word = String(chars[start..<i])
                let color: Color = {
                    if word == "true" || word == "false" { return boolColor }
                    if word == "null" { return nullColor }
                    return Color.primary
                }()
                append(word, color: color)
            } else if c == "{" || c == "}" || c == "[" || c == "]" || c == ":" || c == "," {
                append(String(c), color: punctColor)
                i += 1
            } else {
                let start = i
                while i < count && chars[i] != "\"" && !chars[i].isNumber && chars[i] != "-" && !chars[i].isLetter && !"{}[]:,".contains(chars[i]) {
                    i += 1
                }
                append(String(chars[start..<i]), color: .primary)
            }
        }

        return output
    }
}
