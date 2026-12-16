import AppKit
import SwiftUI

struct SSEInspectorView: View {
    let session: TrafficSession
    let strings: AppStrings

    @LocalState private var selectedFrameID: UUID?

    private var selectedFrame: SSEEventFrame? {
        if let id = selectedFrameID, let found = session.sseFrames.first(where: { $0.id == id }) {
            return found
        }
        return session.sseFrames.last
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 顶部实时流式拼接卡片（无图标、白底细边框）
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(session.state.isStreaming ? AppPalette.status2xx : Color.secondary.opacity(0.5))
                        .frame(width: 6, height: 6)

                    Text(verbatim: strings.sseMergedTitle)
                        .font(.system(size: 12, weight: .semibold))

                    if let first = session.sseFrames.first {
                        Text(verbatim: "(\(strings.ttft) +\(String(first.relativeTimeMs))ms · \(String(session.sseFrames.count)) \(strings.framesUnit))")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    } else {
                        Text(verbatim: session.state.isStreaming ? strings.sseStreaming : strings.sseEnded)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if !session.sseMergedText.isEmpty {
                        GhostCopyIconButton {
                            copyText(session.sseMergedText)
                        }
                        .help(strings.copy)
                    }
                }

                ScrollView(.vertical) {
                    Group {
                        if session.sseMergedText.isEmpty {
                            Text(verbatim: session.sseFrames.isEmpty ? strings.waitingFirstFrame : strings.noDeltaExtracted)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            Text(verbatim: session.sseMergedText + (session.state.isStreaming ? " ▍" : ""))
                                .font(.system(size: 12.5))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .subtleScrollbar()
                }
                .frame(minHeight: 54, maxHeight: 115)
            }
            .padding(10)
            .background(Color.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.primary.opacity(0.1), lineWidth: 1)
            )

            // 下方事件帧列表 + 选中帧载荷
            HSplitView {
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(session.sseFrames) { frame in
                            let isSelected = selectedFrame?.id == frame.id
                            HStack(spacing: 10) {
                                Text(verbatim: "#\(String(frame.index))")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 34, alignment: .leading)

                                Text(verbatim: "+\(String(frame.relativeTimeMs))ms")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(frame.index == 1 ? .primary : .secondary)
                                    .frame(width: 58, alignment: .trailing)

                                Text(verbatim: frame.eventType)
                                    .font(.system(size: 11, design: .monospaced))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 3))

                                Text(verbatim: frame.rawData.replacingOccurrences(of: "\n", with: " "))
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .foregroundStyle(frame.rawData == "[DONE]" ? AppPalette.status4xx : .primary)

                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(isSelected ? Color.primary.opacity(0.06) : Color.clear)
                            .overlay(alignment: .bottom) { Divider().opacity(0.4) }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                selectedFrameID = frame.id
                            }
                        }
                    }
                    .subtleScrollbar()
                }
                .frame(minWidth: 240)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.primary.opacity(0.1), lineWidth: 1)
                )

                VStack(alignment: .leading, spacing: 0) {
                    if let frame = selectedFrame {
                        HStack {
                            Text(verbatim: "#\(String(frame.index)) · +\(String(frame.relativeTimeMs))ms · \(frame.eventType)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                            Spacer()
                            GhostCopyIconButton(boxSize: 22) {
                                copyText(frame.rawData)
                            }
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 30)

                        Divider()

                        ScrollView(.vertical) {
                            let formatted = JSONHighlighter.prettyPrint(frame.rawData)
                            Text(verbatim: formatted ?? frame.rawData)
                                .font(.system(size: 12, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .subtleScrollbar()
                        }
                    } else {
                        Text(verbatim: strings.noFramesYet)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(minWidth: 200)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.primary.opacity(0.1), lineWidth: 1)
                )
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .textBackgroundColor))
    }

    private func copyText(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
