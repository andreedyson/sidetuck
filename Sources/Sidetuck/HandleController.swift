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
        panel.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: Self.size), display: true)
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
    private let bar = CALayer()
    private let count = NSTextField(labelWithString: "")
    private var edge: ScreenEdge
    private var expanded = false
    private var downPoint: NSPoint?
    private var dragging = false

    init(frame: NSRect, edge: ScreenEdge, accent: NSColor) {
        self.edge = edge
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

        bar.backgroundColor = accent.cgColor
        bar.cornerRadius = 1.5
        bar.shadowColor = accent.cgColor
        bar.shadowOpacity = 0.7
        bar.shadowRadius = 4
        bar.shadowOffset = .zero
        tab.layer?.addSublayer(bar)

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
        bar.backgroundColor = color.cgColor
        bar.shadowColor = color.cgColor
    }

    func setEdge(_ newEdge: ScreenEdge) {
        guard edge != newEdge else { return }
        edge = newEdge
        tab.maskImage = .roundedMask(radius: 10, side: edge == .right ? .left : .right)
        layoutTab(width: expanded ? bounds.width : Self.idleWidth, animated: false)
    }

    func setCount(_ n: Int) {
        count.stringValue = n == 0 ? "" : n > 99 ? "99" : "\(n)"
        toolTip = "\(n) left. Click to open, drag to move"
        setAccessibilityLabel("Open Sidetuck, \(n) left")
        layoutTab(width: tab.frame.width, animated: false)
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
        }
    }

    private func layoutTab(width: CGFloat, animated: Bool = true) {
        let h = bounds.height
        let barHeight: CGFloat = 28
        let hasCount = !count.stringValue.isEmpty
        let barY = hasCount ? h / 2 - 5 : (h - barHeight) / 2
        let tabFrame = NSRect(x: edge == .right ? bounds.width - width : 0, y: 0, width: width, height: h)
        let countFrame = NSRect(x: -4, y: barY - 20, width: width + 8, height: 14)
        let barFrame = NSRect(x: (width - 3) / 2, y: barY, width: 3, height: barHeight)
        let borderPath: CGPath = edge == .right
            ? .sideRounded(CGRect(x: 0.5, y: 0.5, width: width + 2, height: h - 1), radius: 9.5, side: .left)
            : .sideRounded(CGRect(x: -2.5, y: 0.5, width: width + 2, height: h - 1), radius: 9.5, side: .right)

        if animated {
            tab.animator().frame = tabFrame
            count.animator().frame = countFrame
            bar.frame = barFrame
            border.path = borderPath
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            tab.frame = tabFrame
            count.frame = countFrame
            bar.frame = barFrame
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
