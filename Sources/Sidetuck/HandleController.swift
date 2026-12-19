import AppKit

/// The slim tab on the left or right screen edge. Plain AppKit, so SwiftUI isn't loaded until the drawer first opens.
final class HandleController {
    /// `true` means hover-to-peek: show without taking keyboard focus.
    var onOpen: ((_ peek: Bool) -> Void)?

    private static let size = NSSize(width: 26, height: 92)
    private let panel: NSPanel
    private let view: HandleView
    private let settings: AppSettings
    private var hoverWork: DispatchWorkItem?
    private var drawerOpen = false
    private var dragGrabY: CGFloat = 0

    init(settings: AppSettings) {
        self.settings = settings
        view = HandleView(frame: NSRect(origin: .zero, size: Self.size), edge: settings.edge, accent: settings.accent.nsColor)
        panel = NSPanel(contentRect: view.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.configureFloating()
        panel.appearance = settings.appearance.nsAppearance
        panel.contentView = view

        view.onClick = { [weak self] in self?.open(peek: false) }
        view.onHover = { [weak self] inside in self?.hoverChanged(inside) }
        view.onDragStart = { [weak self] in self?.dragStarted() }
        view.onDrag = { [weak self] in self?.dragged() }

        settings.observeVisualChanges { [weak self] in self?.applySettings() }

        let reposition: (Notification) -> Void = { [weak self] _ in self?.reposition() }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main, using: reposition)
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main, using: reposition)
        }
    }

    func show() {
        reposition()
        let shouldShow = settings.showEdgeTab && !drawerOpen
        panel.ignoresMouseEvents = !shouldShow
        panel.alphaValue = shouldShow ? 1 : 0
        if shouldShow { panel.orderFrontRegardless() }
    }

    func setCount(_ count: Int) { view.setCount(count) }

    func updateAmbient(count: Int, focusTitle: String?, timerProgress: Double?, timerLabel: String?) {
        view.updateAmbient(count: count, focusTitle: focusTitle, timerProgress: timerProgress, timerLabel: timerLabel)
    }

    func setHidden(_ hide: Bool) {
        drawerOpen = hide
        applyVisibility(animated: true)
    }

    private func applySettings() {
        panel.appearance = settings.appearance.nsAppearance
        view.setAccent(settings.accent.nsColor)
        view.setEdge(settings.edge)
        reposition()
        applyVisibility(animated: true)
    }

    private func applyVisibility(animated: Bool) {
        let hide = drawerOpen || !settings.showEdgeTab
        hoverWork?.cancel()
        panel.ignoresMouseEvents = hide
        if !hide {
            reposition()
            panel.orderFrontRegardless()
        }
        if animated {
            NSAnimationContext.runAnimationGroup {
                $0.duration = 0.2
                panel.animator().alphaValue = hide ? 0 : 1
            }
        } else {
            panel.alphaValue = hide ? 0 : 1
        }
    }

    private func open(peek: Bool) {
        hoverWork?.cancel()
        onOpen?(peek)
    }

    private func hoverChanged(_ inside: Bool) {
        hoverWork?.cancel()
        guard inside, settings.hoverToPeek, settings.showEdgeTab, !drawerOpen else { return }
        let work = DispatchWorkItem { [weak self] in self?.open(peek: true) }
        hoverWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
    }

    private func dragStarted() {
        hoverWork?.cancel()
        dragGrabY = NSEvent.mouseLocation.y - panel.frame.minY
    }

    private func dragged() {
        guard let area = panel.screen?.visibleFrame else { return }
        let range = area.height - Self.size.height
        settings.handlePosition = min(max((NSEvent.mouseLocation.y - dragGrabY - area.minY) / range, 0), 1)
        reposition(on: panel.screen)
    }

    private func reposition(on screen: NSScreen? = .main) {
        guard let area = (screen ?? NSScreen.screens.first)?.visibleFrame else { return }
        let x = settings.edge == .right ? area.maxX - Self.size.width : area.minX
        let y = area.minY + (area.height - Self.size.height) * settings.handlePosition
        let target = NSRect(origin: NSPoint(x: x, y: y), size: Self.size)
        guard panel.frame != target else { return }
        panel.setFrame(target, display: true)
    }
}

private final class HandleView: NSView {
    var onClick: (() -> Void)?
    var onHover: ((Bool) -> Void)?
    var onDragStart: (() -> Void)?
    var onDrag: (() -> Void)?

    private static let idleWidth: CGFloat = 17
    private let tab = NSVisualEffectView()
    private let border = CAShapeLayer()
    private let barTrack = CALayer()
    private let bar = CALayer()
    private let focusDot = CALayer()
    private let count = NSTextField(labelWithString: "")
    private var edge: ScreenEdge
    private var accentColor: NSColor
    private var taskCount = 0
    private var hasFocus = false
    private var timerProgress: Double?
    private var expanded = false
    private var downPoint: NSPoint?
    private var dragging = false

    init(frame: NSRect, edge: ScreenEdge, accent: NSColor) {
        self.edge = edge
        self.accentColor = accent
        super.init(frame: frame)
        wantsLayer = true
        tab.material = .popover
        tab.state = .active
        tab.blendingMode = .behindWindow
        tab.maskImage = .roundedMask(radius: 10, side: edge == .right ? .left : .right)
        tab.wantsLayer = true
        addSubview(tab)

        border.fillColor = nil
        border.lineWidth = 1
        tab.layer?.addSublayer(border)

        barTrack.cornerRadius = 1.5
        barTrack.isHidden = true
        tab.layer?.addSublayer(barTrack)

        bar.backgroundColor = accent.cgColor
        bar.cornerRadius = 1.5
        bar.shadowColor = accent.cgColor
        bar.shadowOpacity = 0.7
        bar.shadowRadius = 4
        bar.shadowOffset = .zero
        tab.layer?.addSublayer(bar)

        focusDot.backgroundColor = accent.cgColor
        focusDot.cornerRadius = 2.25
        focusDot.isHidden = true
        tab.layer?.addSublayer(focusDot)

        count.font = .monospacedDigitSystemFont(ofSize: 9.5, weight: .bold)
        count.alignment = .center
        count.textColor = .labelColor
        tab.addSubview(count)

        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        layoutTab(width: Self.idleWidth, animated: false)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func setAccent(_ color: NSColor) {
        accentColor = color
        applyBarStyle()
    }

    func setEdge(_ newEdge: ScreenEdge) {
        guard edge != newEdge else { return }
        edge = newEdge
        tab.maskImage = .roundedMask(radius: 10, side: edge == .right ? .left : .right)
        layoutTab(width: expanded ? bounds.width : Self.idleWidth, animated: false)
    }

    func setCount(_ n: Int) {
        updateAmbient(count: n, focusTitle: hasFocus ? "" : nil, timerProgress: timerProgress, timerLabel: nil)
    }

    func updateAmbient(count n: Int, focusTitle: String?, timerProgress progress: Double?, timerLabel: String?) {
        taskCount = n
        hasFocus = focusTitle != nil
        timerProgress = progress
        count.stringValue = n == 0 ? "" : n > 99 ? "99" : "\(n)"
        var lines: [String] = []
        if let title = focusTitle, !title.isEmpty {
            let short = title.count > 44 ? String(title.prefix(43)) + "…" : title
            if let timerLabel {
                lines.append("Focus (\(timerLabel)): \(short)")
            } else {
                lines.append("Focus: \(short)")
            }
        }
        lines.append(n == 0 ? "All clear. Click to open, drag to move" : "\(n) left. Click to open, drag to move")
        toolTip = lines.joined(separator: "\n")
        setAccessibilityLabel(n == 0 ? "Open Sidetuck, all clear" : "Open Sidetuck, \(n) left")
        applyBarStyle()
        layoutTab(width: tab.frame.width, animated: false)
    }

    private func applyBarStyle() {
        let allClear = taskCount == 0 && timerProgress == nil
        let emerald = NSColor(srgbRed: 16 / 255, green: 185 / 255, blue: 129 / 255, alpha: 0.78)
        let color = allClear ? emerald : accentColor
        bar.backgroundColor = color.cgColor
        bar.shadowColor = color.cgColor
        bar.shadowOpacity = allClear ? 0.35 : 0.7
        focusDot.backgroundColor = accentColor.cgColor
        focusDot.isHidden = !hasFocus || timerProgress != nil
        barTrack.isHidden = timerProgress == nil
    }

    override func accessibilityPerformPress() -> Bool { onClick?(); return true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { bounds.contains(point) ? self : nil }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateBorderColor()
    }

    private func updateBorderColor() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            border.strokeColor = NSColor.labelColor.withAlphaComponent(0.16).cgColor
            barTrack.backgroundColor = NSColor.labelColor.withAlphaComponent(0.16).cgColor
        }
    }

    private func layoutTab(width: CGFloat, animated: Bool = true) {
        let h = bounds.height
        let barHeight: CGFloat = 28
        let hasCount = !count.stringValue.isEmpty
        let barY = hasCount ? h / 2 - 5 : (h - barHeight) / 2
        let tabFrame = NSRect(x: edge == .right ? bounds.width - width : 0, y: 0, width: width, height: h)
        let countFrame = NSRect(x: -4, y: barY - 20, width: width + 8, height: 14)
        let fullBarFrame = NSRect(x: (width - 3) / 2, y: barY, width: 3, height: barHeight)
        let fillHeight = timerProgress.map { max(3, barHeight * CGFloat(min(max($0, 0), 1))) } ?? barHeight
        let barFrame = NSRect(x: fullBarFrame.minX, y: fullBarFrame.minY, width: 3, height: fillHeight)
        let dotFrame = NSRect(x: (width - 4.5) / 2, y: fullBarFrame.maxY + 5, width: 4.5, height: 4.5)
        let borderPath: CGPath = edge == .right
            ? .sideRounded(CGRect(x: 0.5, y: 0.5, width: width + 2, height: h - 1), radius: 9.5, side: .left)
            : .sideRounded(CGRect(x: -2.5, y: 0.5, width: width + 2, height: h - 1), radius: 9.5, side: .right)

        if animated {
            tab.animator().frame = tabFrame
            count.animator().frame = countFrame
            barTrack.frame = fullBarFrame
            bar.frame = barFrame
            focusDot.frame = dotFrame
            border.path = borderPath
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            tab.frame = tabFrame
            count.frame = countFrame
            barTrack.frame = fullBarFrame
            bar.frame = barFrame
            focusDot.frame = dotFrame
            border.path = borderPath
            CATransaction.commit()
        }
        updateBorderColor()
    }

    private func setExpanded(_ isExpanded: Bool) {
        expanded = isExpanded
        NSAnimationContext.runAnimationGroup {
            $0.duration = 0.18
            $0.timingFunction = .edgeOut
            $0.allowsImplicitAnimation = true
            layoutTab(width: isExpanded ? bounds.width : Self.idleWidth, animated: true)
        }
    }

    override func mouseEntered(with event: NSEvent) { setExpanded(true); onHover?(true) }
    override func mouseExited(with event: NSEvent) { setExpanded(false); onHover?(false) }

    override func mouseDown(with event: NSEvent) {
        downPoint = NSEvent.mouseLocation
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let downPoint else { return }
        if !dragging, abs(NSEvent.mouseLocation.y - downPoint.y) > 4 {
            dragging = true
            onDragStart?()
        }
        if dragging { onDrag?() }
    }

    override func mouseUp(with event: NSEvent) {
        if !dragging { onClick?() }
        downPoint = nil
    }
}

// MARK: - Shared AppKit helpers

enum RoundedSide { case all, left, right }

extension NSPanel {
    func configureFloating() {
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
    }
}

extension CAMediaTimingFunction {
    /// The mockup's curve.
    static let edgeOut = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
}

extension CGPath {
    static func sideRounded(_ r: CGRect, radius: CGFloat, side: RoundedSide) -> CGPath {
        let p = CGMutablePath()
        switch side {
        case .left:
            p.move(to: CGPoint(x: r.maxX, y: r.minY))
            p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.minX, y: r.maxY), radius: radius)
            p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.maxX, y: r.maxY), radius: radius)
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        case .right:
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.maxY), radius: radius)
            p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY), radius: radius)
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        case .all:
            p.addRoundedRect(in: r, cornerWidth: radius, cornerHeight: radius)
        }
        return p
    }
}

extension NSImage {
    /// Stretchable mask; also gives the window shadow its rounded shape.
    static func roundedMask(radius: CGFloat, side: RoundedSide = .all) -> NSImage {
        let sideLength = radius * 2 + 1
        let image = NSImage(size: NSSize(width: sideLength, height: sideLength), flipped: false) { rect in
            let shape: NSRect
            switch side {
            case .all: shape = rect
            case .left: shape = NSRect(x: 0, y: 0, width: rect.width + radius, height: rect.height)
            case .right: shape = NSRect(x: -radius, y: 0, width: rect.width + radius, height: rect.height)
            }
            NSColor.black.set()
            NSBezierPath(roundedRect: shape, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(
            top: radius,
            left: side == .right ? 0 : radius,
            bottom: radius,
            right: side == .left ? 0 : radius
        )
        image.resizingMode = .stretch
        return image
    }
}
