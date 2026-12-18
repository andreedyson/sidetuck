import AppKit
import SidetuckCore
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

/// Owns the slide-out panel: when it shows, where it sits, and what closes it.
final class DrawerController: NSObject, NSWindowDelegate {
    let model: DrawerModel
    var onVisibilityChange: ((Bool) -> Void)?

    private static let inset: CGFloat = 12
    private static let heightFraction: CGFloat = 0.8

    private let store: TaskStore
    private let settings: AppSettings
    private var panel: DrawerPanel?
    private(set) var isOpen = false
    /// Opened by hover and not used yet: closes when the pointer leaves.
    private var isPeeking = false
    private var suspendAutoTuck = false
    private var outsideClicks: Any?
    private var leaveWork: DispatchWorkItem?

    init(store: TaskStore, settings: AppSettings) {
        self.store = store
        self.settings = settings
        model = DrawerModel(store: store, settings: settings)
        super.init()
        model.onTuck = { [weak self] in self?.tuck() }
        model.onExport = { [weak self] in self?.exportMarkdown() }
        settings.observeVisualChanges { [weak self] in self?.applySettings() }
    }

    func toggle() {
        // A peeked drawer has no focus yet, so the hotkey means "let me type", not "close".
        if isOpen, !isPeeking { tuck() } else { open() }
    }

    func open(peek: Bool = false) {
        let panel = self.panel ?? makePanel()
        isPeeking = peek
        if !isOpen {
            isOpen = true
            if settings.autoArchive { store.archiveCompleted() }
            let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? .main ?? NSScreen.screens[0]
            let target = frame(on: screen)
            if !panel.isVisible {
                panel.alphaValue = 0
                panel.setFrame(target.offsetBy(dx: slideOffset(on: screen), dy: 0), display: true)
            }
            panel.ignoresMouseEvents = false
            panel.orderFrontRegardless()
            animate(to: target, alpha: 1, duration: 0.34, timing: .edgeOut)
            // Only listening while open keeps the tucked app fully idle.
            outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                self?.clickedOutside()
            }
            onVisibilityChange?(true)
        }
        if !peek {
            panel.makeKey()
            model.focusQuickAdd()
        }
    }

    func tuck() {
        guard isOpen, let panel else { return }
        isOpen = false
        isPeeking = false
        leaveWork?.cancel()
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        outsideClicks = nil
        model.didTuck()
        store.flush()
        panel.ignoresMouseEvents = true
        let target = panel.frame.offsetBy(dx: slideOffset(on: panel.screen ?? .main), dy: 0)
        animate(to: target, alpha: 0, duration: 0.22, timing: CAMediaTimingFunction(controlPoints: 0.4, 0, 0.9, 0.6)) { [weak self] in
            // Reopened mid-slide: leave it up.
            if self?.isOpen == false { panel.orderOut(nil) }
        }
        onVisibilityChange?(false)
    }

    private func applySettings() {
        guard let panel else { return }
        panel.appearance = settings.appearance.nsAppearance
        guard isOpen else { return }
        let screen = panel.screen ?? .main ?? NSScreen.screens[0]
        let target = frame(on: screen)
        if panel.frame != target {
            animate(to: target, alpha: 1, duration: 0.26, timing: .edgeOut)
        }
    }

    private func clickedOutside() {
        if !settings.keepOpen, !suspendAutoTuck { tuck() }
    }

    // MARK: Panel

    private func makePanel() -> DrawerPanel {
        let panel = DrawerPanel(contentRect: NSRect(x: 0, y: 0, width: settings.drawerWidth.points, height: 600),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.configureFloating()
        panel.appearance = settings.appearance.nsAppearance
        panel.delegate = self
        panel.onEscape = { [weak self] in self?.model.escape() }
        panel.onListKey = { [weak self] event in self?.model.handleListKey(event) ?? false }
        panel.onFilterSlot = { [weak self] slot in self?.model.selectFilter(slot: slot) }
        panel.onUndo = { [weak self] in self?.model.undoLast() ?? false }
        panel.onRecord = { [weak self] event in
            guard let model = self?.model, model.isRecordingShortcut else { return false }
            model.record(event)
            return true
        }
        panel.onUse = { [weak self] in self?.isPeeking = false }

        let effect = HoverEffectView()
        effect.material = .popover
        effect.state = .active
        effect.blendingMode = .behindWindow
        effect.maskImage = .roundedMask(radius: 16)
        effect.onHover = { [weak self] inside in self?.pointerChanged(inside: inside) }

        let host = FirstMouseHostingView(rootView: DrawerView(model: model))
        host.sizingOptions = []
        host.frame = effect.bounds
        host.autoresizingMask = [.width, .height]
        effect.addSubview(host)
        panel.contentView = effect
        self.panel = panel
        return panel
    }

    private func pointerChanged(inside: Bool) {
        leaveWork?.cancel()
        guard !inside, isPeeking, !settings.keepOpen else { return }
        let work = DispatchWorkItem { [weak self] in if self?.isPeeking == true { self?.tuck() } }
        leaveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    private func frame(on screen: NSScreen) -> NSRect {
        let area = screen.visibleFrame
        let width = settings.drawerWidth.points
        let height = min((area.height * Self.heightFraction).rounded(), area.height - Self.inset * 2)
        let x = settings.edge == .right ? area.maxX - width - Self.inset : area.minX + Self.inset
        return NSRect(x: x, y: (area.midY - height / 2).rounded(), width: width, height: height)
    }

    /// Slides fully off the active edge, or just a little when another display sits on that side.
    private func slideOffset(on screen: NSScreen?) -> CGFloat {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return 0 }
        let width = settings.drawerWidth.points
        let sign: CGFloat = settings.edge == .right ? 1 : -1
        guard let screen else { return sign * width }
        let hasNeighbor: Bool
        if settings.edge == .right {
            hasNeighbor = NSScreen.screens.contains { $0 != screen && abs($0.frame.minX - screen.frame.maxX) < 2 }
        } else {
            hasNeighbor = NSScreen.screens.contains { $0 != screen && abs($0.frame.maxX - screen.frame.minX) < 2 }
        }
        return sign * (hasNeighbor ? Self.inset : width + Self.inset)
    }

    private func animate(to frame: NSRect, alpha: CGFloat, duration: TimeInterval, timing: CAMediaTimingFunction,
                         then done: (() -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({
            $0.duration = duration
            $0.timingFunction = timing
            panel?.animator().setFrame(frame, display: true)
            panel?.animator().alphaValue = alpha
        }, completionHandler: done)
    }

    // MARK: Export

    private func exportMarkdown() {
        suspendAutoTuck = true
        let save = NSSavePanel()
        save.nameFieldStringValue = "Sidetuck.md"
        save.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        save.level = .modalPanel
        NSApp.activate()
        save.begin { [weak self] response in
            guard let self else { return }
            suspendAutoTuck = false
            guard response == .OK, let url = save.url else { return }
            do {
                try store.markdown().write(to: url, atomically: true, encoding: .utf8)
                model.show("Exported to \(url.lastPathComponent)")
            } catch {
                model.show("Export failed: \(error.localizedDescription)")
            }
        }
    }
}

/// A borderless panel that can take typing without activating the app.
private final class DrawerPanel: NSPanel {
    var onEscape: (() -> Void)?
    var onUse: (() -> Void)?
    var onListKey: ((NSEvent) -> Bool)?
    var onFilterSlot: ((Int) -> Void)?
    var onUndo: (() -> Bool)?
    /// Returns true when the key press was taken as the new shortcut.
    var onRecord: ((NSEvent) -> Bool)?

    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, onRecord?(event) == true { return }
        // Esc has one owner. Left to the responder chain, SwiftUI and the panel both act on the same press.
        // An input method still gets it first while composing.
        if event.type == .keyDown, event.keyCode == 53, (firstResponder as? NSTextView)?.hasMarkedText() != true {
            onEscape?()
            return
        }
        if event.type == .keyDown, !(firstResponder is NSTextView), onListKey?(event) == true {
            return
        }
        if event.type == .leftMouseDown || event.type == .keyDown { onUse?() }
        super.sendEvent(event)
    }

    /// A menu-less app has no Edit menu to provide these.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if onRecord?(event) == true { return true }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if flags == .command, let ch = event.charactersIgnoringModifiers, let digit = Int(ch), (0...9).contains(digit) {
            onFilterSlot?(digit)
            return true
        }
        if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "z" {
            // Let an active text editor undo its own typing first; otherwise undo the last task delete/clear.
            if let tv = firstResponder as? NSTextView, tv.undoManager?.canUndo == true {
                return tv.tryToPerform(Selector(("undo:")), with: self)
            }
            if onUndo?() == true { return true }
        }
        if super.performKeyEquivalent(with: event) { return true }
        let action: Selector
        switch (flags, event.charactersIgnoringModifiers?.lowercased()) {
        case (.command, "v"): action = #selector(NSText.paste(_:))
        case (.command, "c"): action = #selector(NSText.copy(_:))
        case (.command, "x"): action = #selector(NSText.cut(_:))
        case (.command, "a"): action = #selector(NSText.selectAll(_:))
        case (.command, "z"): action = Selector(("undo:"))
        case ([.command, .shift], "z"): action = Selector(("redo:"))
        case (.command, "w"): onEscape?(); return true
        default: return false
        }
        // Straight to this panel's responders: NSApp.sendAction finds no target while another app is active.
        return (firstResponder ?? self).tryToPerform(action, with: self)
    }
}

private final class HoverEffectView: NSVisualEffectView {
    var onHover: ((Bool) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }
}

/// Lets the first click on a peeked drawer do its job instead of only focusing the window.
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
