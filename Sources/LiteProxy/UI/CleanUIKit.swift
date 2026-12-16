import AppKit
import QuartzCore
import SwiftUI

/// 全界面统一低饱和柔和色彩体系（方案 A · 柔和浅雾彩，支持明暗模式自适应）
enum AppPalette {
    private static func adaptive(light: (Int, Int, Int), dark: (Int, Int, Int)) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let rgb = isDark ? dark : light
            return NSColor(
                srgbRed: CGFloat(rgb.0) / 255.0,
                green: CGFloat(rgb.1) / 255.0,
                blue: CGFloat(rgb.2) / 255.0,
                alpha: 1.0
            )
        })
    }

    // 状态码与指示色
    static let status2xx = adaptive(light: (90, 154, 120), dark: (118, 181, 147))        // #5A9A78
    static let statusBadge2xx = adaptive(light: (78, 140, 107), dark: (128, 190, 156))   // #4E8C6B
    static let status3xx = adaptive(light: (100, 143, 168), dark: (127, 169, 194))       // #648FA8
    static let status4xx = adaptive(light: (196, 132, 69), dark: (217, 155, 94))         // #C48445
    static let status5xx = adaptive(light: (201, 100, 94), dark: (223, 125, 119))        // #C9645E
    static let statusStreaming = adaptive(light: (100, 136, 172), dark: (130, 165, 200)) // #6488AC

    // 请求方法与协议标签色
    static let methodGET = adaptive(light: (104, 132, 166), dark: (134, 161, 194))       // #6884A6
    static let methodPOST = adaptive(light: (94, 148, 122), dark: (124, 176, 151))       // #5E947A
    static let methodPUT = adaptive(light: (186, 135, 82), dark: (209, 160, 109))        // #BA8752
    static let methodDELETE = adaptive(light: (196, 107, 102), dark: (219, 133, 128))    // #C46B66
    static let protoSSE = adaptive(light: (123, 116, 158), dark: (155, 148, 190))        // #7B749E

    // JSON 语法高亮色
    static let jsonKey = adaptive(light: (92, 102, 138), dark: (149, 160, 196))          // #5C668A
    static let jsonString = adaptive(light: (78, 141, 108), dark: (120, 181, 148))       // #4E8D6C
    static let jsonNumber = adaptive(light: (181, 123, 66), dark: (212, 155, 99))        // #B57B42
    static let jsonBool = adaptive(light: (123, 116, 158), dark: (162, 155, 196))        // #7B749E
    static let jsonNull = adaptive(light: (163, 170, 181), dark: (125, 133, 144))        // #A3AAB5
}

/// 隐形粗体占位标签：点击激活加粗时，按钮或 Tab 宽度零位移
struct StableBoldLabel: View {
    let title: String
    let isBold: Bool
    var fontSize: CGFloat = 12
    var color: Color = .primary

    var body: some View {
        ZStack {
            Text(verbatim: title)
                .font(.system(size: fontSize, weight: .semibold))
                .opacity(0)
            Text(verbatim: title)
                .font(.system(size: fontSize, weight: isBold ? .semibold : .regular))
                .foregroundStyle(color)
        }
        .fixedSize()
    }
}

/// V5 无框透明幽灵按钮（去除灰底与外框，仅悬停浮现淡灰底）
struct GhostTextButton: View {
    let title: String
    var widthPresets: [String] = []
    var textAlignment: Alignment = .center
    var dotColor: Color? = nil
    var isPrimaryText: Bool = false
    var forcePrimaryColor: Bool = false
    var isMonospaced: Bool = false
    var fontSize: CGFloat = 12
    var height: CGFloat = 26
    var horizontalPadding: CGFloat = 8
    let action: () -> Void

    @LocalState private var isHovered: Bool = false

    var body: some View {
        let textFont = Font.system(
            size: fontSize,
            weight: isPrimaryText ? .medium : .regular,
            design: isMonospaced ? .monospaced : .default
        )
        let fgColor = (isPrimaryText || forcePrimaryColor || isHovered) ? Color.primary : Color.secondary

        Button(action: action) {
            HStack(spacing: 6) {
                if let dotColor {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 6, height: 6)
                }
                if widthPresets.isEmpty {
                    Text(verbatim: title)
                        .font(textFont)
                        .foregroundStyle(fgColor)
                } else {
                    ZStack(alignment: textAlignment) {
                        ForEach(widthPresets, id: \.self) { preset in
                            Text(verbatim: preset)
                                .font(textFont)
                                .opacity(0)
                                .accessibilityHidden(true)
                        }
                        Text(verbatim: title)
                            .font(textFont)
                            .foregroundStyle(fgColor)
                    }
                }
            }
            .padding(.horizontal, horizontalPadding)
            .frame(height: height)
            .background(
                isHovered ? Color.primary.opacity(0.06) : Color.clear,
                in: RoundedRectangle(cornerRadius: 6)
            )
            .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

/// V5 微灰槽浮起卡片分段项（macOS 风格，无刺眼亮紫填充，零位移）
struct SubtleSegmentButton: View {
    let title: String
    let isActive: Bool
    var fontSize: CGFloat = 11.5
    let action: () -> Void

    @LocalState private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.system(size: fontSize, weight: .regular))
                .foregroundStyle(isActive || isHovered ? Color.primary : Color.secondary)
                .fixedSize()
                .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Group {
                    if isActive {
                        RoundedRectangle(cornerRadius: 5)
                            .fill(Color(nsColor: .textBackgroundColor))
                            .shadow(color: .black.opacity(0.08), radius: 1, x: 0, y: 0.5)
                            .overlay(
                                RoundedRectangle(cornerRadius: 5)
                                    .stroke(Color.primary.opacity(0.06), lineWidth: 0.5)
                            )
                    } else {
                        Color.clear
                    }
                }
            )
            .contentShape(RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

/// V5 下划线 Tab 按钮（固定高度 36pt，点击加粗零位移）
struct StableUnderlineTabButton: View {
    let title: String
    let isActive: Bool
    let action: () -> Void

    @LocalState private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(isActive || isHovered ? Color.primary : Color.secondary)
                .fixedSize()
                .frame(height: 36)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(isActive ? Color.primary : Color.clear)
                        .frame(height: 1.5)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

/// 全界面统一的 14x14 单色线性双框复制图标（点击原位变为对勾 1.2s，无框无灰底）
struct GhostCopyIconButton: View {
    var boxSize: CGFloat = 24
    var iconSize: CGFloat = 14
    let onCopy: () -> Void

    @LocalState private var didCopy: Bool = false
    @LocalState private var isHovered: Bool = false

    var body: some View {
        Button {
            onCopy()
            didCopy = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                didCopy = false
            }
        } label: {
            Canvas { context, size in
                let scale = min(size.width, size.height) / 24.0
                if didCopy {
                    var checkPath = Path()
                    checkPath.move(to: CGPoint(x: 20 * scale, y: 6 * scale))
                    checkPath.addLine(to: CGPoint(x: 9 * scale, y: 17 * scale))
                    checkPath.addLine(to: CGPoint(x: 4 * scale, y: 12 * scale))
                    context.stroke(
                        checkPath,
                        with: .color(AppPalette.status2xx),
                        style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round)
                    )
                } else {
                    let frontRect = CGRect(x: 9 * scale, y: 9 * scale, width: 12.5 * scale, height: 12.5 * scale)
                    let frontPath = Path(roundedRect: frontRect, cornerRadius: 2.2 * scale)

                    var backPath = Path()
                    backPath.move(to: CGPoint(x: 5 * scale, y: 15 * scale))
                    backPath.addLine(to: CGPoint(x: 4 * scale, y: 15 * scale))
                    backPath.addQuadCurve(to: CGPoint(x: 2.5 * scale, y: 13.5 * scale), control: CGPoint(x: 2.5 * scale, y: 15 * scale))
                    backPath.addLine(to: CGPoint(x: 2.5 * scale, y: 4 * scale))
                    backPath.addQuadCurve(to: CGPoint(x: 4 * scale, y: 2.5 * scale), control: CGPoint(x: 2.5 * scale, y: 2.5 * scale))
                    backPath.addLine(to: CGPoint(x: 13.5 * scale, y: 2.5 * scale))
                    backPath.addQuadCurve(to: CGPoint(x: 15 * scale, y: 4 * scale), control: CGPoint(x: 15 * scale, y: 2.5 * scale))
                    backPath.addLine(to: CGPoint(x: 15 * scale, y: 5 * scale))

                    let strokeColor: Color = isHovered ? .primary : .secondary
                    let style = StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
                    context.stroke(frontPath, with: .color(strokeColor), style: style)
                    context.stroke(backPath, with: .color(strokeColor), style: style)
                }
            }
            .frame(width: iconSize, height: iconSize)
            .frame(width: boxSize, height: boxSize)
            .background(
                isHovered ? Color.primary.opacity(0.06) : Color.clear,
                in: RoundedRectangle(cornerRadius: 5)
            )
            .contentShape(RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

/// 沉稳黑灰极简确认按钮（仅用于弹窗内主要操作）
struct SolidMinimalButton: View {
    let title: String
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color(nsColor: .textBackgroundColor))
                .padding(.horizontal, 12)
                .frame(height: 26)
                .background(
                    Color.primary.opacity(disabled ? 0.35 : 0.9),
                    in: RoundedRectangle(cornerRadius: 6)
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

/// 极细清浅滚动条：隐藏系统粗深灰滑块图层，仅渲染 3pt 宽极浅微灰圆角胶囊
final class SubtleThinScroller: NSScroller {
    private let customKnobLayer = CALayer()
    private var isPointerInside: Bool = false
    private var trackingAreaRef: NSTrackingArea?

    override class var isCompatibleWithOverlayScrollers: Bool { true }

    override class func scrollerWidth(
        for controlSize: NSControl.ControlSize,
        scrollerStyle: NSScroller.Style
    ) -> CGFloat {
        7
    }

    override var floatValue: Float {
        didSet { syncCustomKnob() }
    }

    override var knobProportion: CGFloat {
        didSet { syncCustomKnob() }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingAreaRef {
            removeTrackingArea(trackingAreaRef)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isPointerInside = true
        syncCustomKnob()
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isPointerInside = false
        syncCustomKnob()
    }

    override func draw(_ dirtyRect: NSRect) {
        syncCustomKnob()
    }

    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}

    override func layout() {
        super.layout()
        syncCustomKnob()
    }

    func syncCustomKnob() {
        wantsLayer = true
        guard let rootLayer = self.layer else { return }
        rootLayer.backgroundColor = NSColor.clear.cgColor

        for sub in rootLayer.sublayers ?? [] where sub !== customKnobLayer {
            sub.isHidden = true
        }

        if customKnobLayer.superlayer !== rootLayer {
            let noAnim: [String: CAAction] = [
                "position": NSNull(),
                "bounds": NSNull(),
                "frame": NSNull(),
                "hidden": NSNull(),
                "backgroundColor": NSNull(),
                "cornerRadius": NSNull()
            ]
            customKnobLayer.actions = noAnim
            rootLayer.addSublayer(customKnobLayer)
        }

        let r = rect(for: .knob)
        guard usableParts == .allScrollerParts, r.width > 0, r.height > 0 else {
            customKnobLayer.isHidden = true
            return
        }

        customKnobLayer.isHidden = false
        let thickness: CGFloat = isPointerInside ? 4.0 : 3.0
        let isHorizontal = bounds.width > bounds.height

        if isHorizontal {
            let insetX: CGFloat = 2.0
            let w = max(18.0, r.width - insetX * 2)
            customKnobLayer.frame = CGRect(
                x: r.minX + insetX,
                y: bounds.maxY - thickness - 1.5,
                width: w,
                height: thickness
            )
        } else {
            let insetY: CGFloat = 2.0
            let h = max(18.0, r.height - insetY * 2)
            customKnobLayer.frame = CGRect(
                x: bounds.maxX - thickness - 1.5,
                y: r.minY + insetY,
                width: thickness,
                height: h
            )
        }
        customKnobLayer.cornerRadius = thickness / 2.0

        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let alpha: CGFloat = isDark
            ? (isPointerInside ? 0.28 : 0.16)
            : (isPointerInside ? 0.24 : 0.14)
        let baseColor: NSColor = isDark ? .white : .black
        customKnobLayer.backgroundColor = baseColor.withAlphaComponent(alpha).cgColor
    }
}

private struct SubtleScrollConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> ScrollPatchProbeView {
        ScrollPatchProbeView()
    }

    func updateNSView(_ nsView: ScrollPatchProbeView, context: Context) {
        nsView.applyIfNeeded()
    }

    final class ScrollPatchProbeView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            applyIfNeeded()
            DispatchQueue.main.async { [weak self] in
                self?.applyIfNeeded()
            }
        }

        func applyIfNeeded() {
            guard let sv = enclosingScrollView else { return }
            var changed = false
            if sv.hasVerticalScroller && !(sv.verticalScroller is SubtleThinScroller) {
                let custom = SubtleThinScroller(frame: sv.verticalScroller?.frame ?? .zero)
                sv.verticalScroller = custom
                changed = true
            }
            if sv.hasHorizontalScroller && !(sv.horizontalScroller is SubtleThinScroller) {
                let customH = SubtleThinScroller(frame: sv.horizontalScroller?.frame ?? .zero)
                sv.horizontalScroller = customH
                changed = true
            }
            if changed {
                sv.scrollerStyle = .overlay
                sv.tile()
                sv.reflectScrolledClipView(sv.contentView)
            }
            (sv.verticalScroller as? SubtleThinScroller)?.syncCustomKnob()
            (sv.horizontalScroller as? SubtleThinScroller)?.syncCustomKnob()
        }
    }
}

extension View {
    /// 挂载在 ScrollView 内部的内容视图上，使外层 NSScrollView 使用极细浅色滚动条
    func subtleScrollbar() -> some View {
        background(SubtleScrollConfigurator().frame(width: 0, height: 0))
    }
}
