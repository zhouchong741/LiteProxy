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
    var expandWidth: Bool = false
    let action: () -> Void

    @LocalState private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.system(size: fontSize, weight: isActive ? .medium : .regular))
                .foregroundStyle(isActive || isHovered ? Color.primary : Color.secondary)
                .lineLimit(1)
                .modifier(SegmentWidthModifier(expandWidth: expandWidth))
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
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

private struct SegmentWidthModifier: ViewModifier {
    let expandWidth: Bool

    func body(content: Content) -> some View {
        if expandWidth {
            content.frame(maxWidth: .infinity)
        } else {
            content.fixedSize()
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
    var height: CGFloat = 26
    let action: () -> Void

    @LocalState private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(
                    disabled
                        ? Color.primary.opacity(0.36)
                        : Color(nsColor: .textBackgroundColor)
                )
                .padding(.horizontal, 12)
                .frame(height: height)
                .background(
                    disabled
                        ? Color.primary.opacity(0.12)
                        : Color.primary.opacity(isHovered ? 0.98 : 0.88),
                    in: RoundedRectangle(cornerRadius: 6)
                )
                .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

/// 轻描边次级按钮（用于弹窗内显性次级操作）
struct SubtleOutlineButton: View {
    let title: String
    var dotColor: Color? = nil
    var systemIcon: String? = nil
    var destructiveHover: Bool = false
    var disabled: Bool = false
    var fontSize: CGFloat = 12
    var height: CGFloat = 26
    var horizontalPadding: CGFloat = 10
    let action: () -> Void

    @LocalState private var isHovered: Bool = false

    var body: some View {
        let isDestructiveActive = destructiveHover && isHovered && !disabled
        let fgColor: Color = isDestructiveActive
            ? AppPalette.status5xx
            : (destructiveHover ? .secondary : .primary)
        let bgColor: Color = isDestructiveActive
            ? AppPalette.status5xx.opacity(0.10)
            : ((isHovered && !disabled) ? Color.primary.opacity(0.05) : Color(nsColor: .textBackgroundColor))
        let borderColor: Color = isDestructiveActive
            ? AppPalette.status5xx.opacity(0.35)
            : Color.primary.opacity((isHovered && !disabled) ? 0.28 : (destructiveHover ? 0.10 : 0.14))

        Button(action: action) {
            HStack(spacing: 5.5) {
                if let dotColor {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 6, height: 6)
                }
                if let systemIcon {
                    Image(systemName: systemIcon)
                        .font(.system(size: fontSize - 0.5, weight: .regular))
                        .foregroundStyle(isDestructiveActive ? AppPalette.status5xx : Color.secondary)
                }
                Text(verbatim: title)
                    .font(.system(size: fontSize, weight: .medium))
                    .foregroundStyle(fgColor)
            }
            .padding(.horizontal, horizontalPadding)
            .frame(height: height)
            .background(bgColor, in: RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(borderColor, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
        .fixedSize()
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

/// 整行可点击的极简拨动开关行（替代原生高饱和蓝色复选框）
struct MinimalSwitchRow: View {
    let title: String
    @Binding var isOn: Bool

    @LocalState private var isHovered: Bool = false

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            HStack(spacing: 10) {
                Text(verbatim: title)
                    .font(.system(size: 12))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer(minLength: 8)

                ZStack(alignment: isOn ? .trailing : .leading) {
                    Capsule()
                        .fill(isOn ? AppPalette.status2xx : Color.primary.opacity(0.15))
                        .frame(width: 28, height: 16)

                    Circle()
                        .fill(Color.white)
                        .frame(width: 12, height: 12)
                        .shadow(color: .black.opacity(0.18), radius: 1, x: 0, y: 0.5)
                        .padding(2)
                }
                .animation(.easeOut(duration: 0.14), value: isOn)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                isHovered ? Color.primary.opacity(0.045) : Color.clear,
                in: RoundedRectangle(cornerRadius: 6)
            )
            .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

/// 统一柔和移除按钮（静默浅灰 ×，悬停浮现柔和珊瑚红）
struct MinimalRemoveIconButton: View {
    var helpText: String = ""
    let action: () -> Void

    @LocalState private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(isHovered ? AppPalette.status5xx : Color.secondary.opacity(0.65))
                .frame(width: 20, height: 20)
                .background(
                    isHovered ? AppPalette.status5xx.opacity(0.12) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 4)
                )
                .contentShape(RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
        .help(helpText)
        .onHover { hovering in
            isHovered = hovering
        }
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

extension Notification.Name {
    static let triggerFind = Notification.Name("LiteProxy.TriggerFind")
    static let focusResponseSearch = Notification.Name("LiteProxy.FocusResponseSearch")
}

/// 保证非编辑态、占位符、编辑态（Field Editor）绘制矩形完全一致，聚焦时零像素偏移
private final class VerticallyCenteredTextFieldCell: NSTextFieldCell {
    private func adjustedRect(for rect: NSRect) -> NSRect {
        let ascender = font?.ascender ?? 10
        let descender = font?.descender ?? -3
        let leading = font?.leading ?? 0
        let lineHeight = ceil(ascender - descender + leading)
        // 幂等保护：select(withFrame:) 可能接收已经被 drawingRect 裁剪过的矩形，仅在高度确实大于单行时才垂直居中
        guard rect.height > lineHeight + 3 else {
            return rect
        }
        let dy = floor(max(0, (rect.height - lineHeight) / 2.0))
        return NSRect(
            x: rect.origin.x,
            y: rect.origin.y + dy,
            width: rect.width,
            height: min(rect.height, lineHeight + 2)
        )
    }

    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        adjustedRect(for: rect)
    }

    override func edit(
        withFrame rect: NSRect,
        in controlView: NSView,
        editor textObj: NSText,
        delegate: Any?,
        event: NSEvent?
    ) {
        super.edit(withFrame: adjustedRect(for: rect), in: controlView, editor: textObj, delegate: delegate, event: event)
        configureFieldEditor(textObj)
    }

    override func select(
        withFrame rect: NSRect,
        in controlView: NSView,
        editor textObj: NSText,
        delegate: Any?,
        start selStart: Int,
        length selLength: Int
    ) {
        super.select(withFrame: adjustedRect(for: rect), in: controlView, editor: textObj, delegate: delegate, start: selStart, length: selLength)
        configureFieldEditor(textObj)
    }

    private func configureFieldEditor(_ textObj: NSText) {
        guard let tv = textObj as? NSTextView else { return }
        tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 2
    }
}

private final class FocusableSearchTextField: NSTextField {
    var pendingFocus: Bool = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard pendingFocus, let window else { return }
        pendingFocus = false
        DispatchQueue.main.async { [weak self, weak window] in
            guard let self, let window else { return }
            window.makeKey()
            window.makeFirstResponder(self)
            if !self.stringValue.isEmpty {
                self.currentEditor()?.selectAll(nil)
            }
        }
    }
}

/// 聚焦零位移单行搜索输入框（支持外部 focusToken 编程式拉起焦点及 Enter/Shift+Enter 导航）
struct StableSearchField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    var fontSize: CGFloat = 11.5
    var focusToken: Int = 0
    var onFocusChange: ((Bool) -> Void)? = nil
    var onSubmit: (() -> Void)? = nil
    var onShiftSubmit: (() -> Void)? = nil
    var onEscape: (() -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = FocusableSearchTextField()
        let cell = VerticallyCenteredTextFieldCell(textCell: "")
        cell.isEditable = true
        cell.isSelectable = true
        cell.isScrollable = true
        cell.wraps = false
        cell.usesSingleLineMode = true
        cell.lineBreakMode = .byTruncatingTail
        field.cell = cell

        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: fontSize)
        field.textColor = .labelColor
        field.stringValue = text
        field.placeholderAttributedString = makePlaceholder(placeholder)
        field.delegate = context.coordinator

        context.coordinator.applyFocusIfNeeded(focusToken: focusToken, field: field)
        return field
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {
        context.coordinator.parent = self
        if nsView.stringValue != text {
            nsView.stringValue = text
        }
        if nsView.placeholderAttributedString?.string != placeholder {
            nsView.placeholderAttributedString = makePlaceholder(placeholder)
        }
        context.coordinator.applyFocusIfNeeded(focusToken: focusToken, field: nsView)
    }

    private func makePlaceholder(_ value: String) -> NSAttributedString {
        NSAttributedString(
            string: value,
            attributes: [
                .font: NSFont.systemFont(ofSize: fontSize),
                .foregroundColor: NSColor.tertiaryLabelColor
            ]
        )
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: StableSearchField
        var lastHandledFocusToken: Int = 0

        init(_ parent: StableSearchField) {
            self.parent = parent
        }

        func applyFocusIfNeeded(focusToken: Int, field: NSTextField) {
            guard focusToken > 0, focusToken != lastHandledFocusToken else { return }
            guard let focusField = field as? FocusableSearchTextField else { return }
            if focusField.window == nil {
                focusField.pendingFocus = true
                return
            }
            lastHandledFocusToken = focusToken
            focusField.pendingFocus = false
            DispatchQueue.main.async { [weak focusField] in
                guard let focusField, let window = focusField.window else { return }
                window.makeKey()
                window.makeFirstResponder(focusField)
                if !focusField.stringValue.isEmpty {
                    focusField.currentEditor()?.selectAll(nil)
                }
            }
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            if parent.text != field.stringValue {
                parent.text = field.stringValue
            }
        }

        func controlTextDidBeginEditing(_ obj: Notification) {
            parent.onFocusChange?(true)
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            parent.onFocusChange?(false)
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                let isShift = NSApp.currentEvent?.modifierFlags.contains(.shift) == true
                if isShift {
                    parent.onShiftSubmit?()
                } else {
                    parent.onSubmit?()
                }
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                if let onEscape = parent.onEscape {
                    onEscape()
                } else {
                    control.window?.makeFirstResponder(nil)
                }
                return true
            }
            return false
        }
    }
}
