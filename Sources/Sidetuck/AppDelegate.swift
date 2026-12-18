import AppKit
import SidetuckCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var store: TaskStore!
    private var settings: AppSettings!
    private var drawer: DrawerController!
    private var handle: HandleController!
    private var hotKey: HotKey!
    private var statusItem: NSStatusItem!
    private var sigterm: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Two copies would show two tabs and overwrite each other's tasks.json.
        if ProcessInfo.processInfo.environment["SIDETUCK_DATA_DIR"] == nil,
           let id = Bundle.main.bundleIdentifier,
           let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0 != .current }) {
            NSLog("Sidetuck is already running from %@", other.bundleURL?.path ?? "another location")
            exit(0)
        }

        store = TaskStore()
        settings = AppSettings()
        drawer = DrawerController(store: store, settings: settings)
        handle = HandleController(settings: settings)
        hotKey = HotKey { [weak self] in self?.drawer.toggle() }

        drawer.onVisibilityChange = { [weak self] open in self?.handle.setHidden(open) }
        drawer.model.registerShortcut = { [hotKey] in hotKey!.register($0) }
        drawer.model.onAmbientChange = { [weak self] in self?.updateAmbient() }
        handle.onOpen = { [weak self] peek in self?.drawer.open(peek: peek) }
        store.onChange = { [weak self] in self?.updateAmbient() }
        settings.observeVisualChanges { [weak self] in self?.updateAmbient() }

        drawer.model.activate(settings.shortcut)
        installMenus()
        updateAmbient()
        handle.show()
        if settings.autoArchive { store.archiveCompleted() }

        signal(SIGTERM, SIG_IGN)
        sigterm = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        sigterm?.setEventHandler { NSApp.terminate(nil) }
        sigterm?.resume()

        if CommandLine.arguments.contains("--open") { drawer.open() }
    }

    /// Launching the app again (Spotlight, Finder, `open -a`) opens the drawer.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        drawer.open()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) { store?.flush() }

    private func updateAmbient() {
        let model = drawer.model
        let focus = store.tasks.first { !$0.isDone && $0.isPinned }
        let timerLabel = model.focusTimerLabel
        handle.updateAmbient(
            count: store.activeCount,
            focusTitle: focus?.text,
            timerProgress: model.focusTimerProgress,
            timerLabel: timerLabel
        )
        updateStatusItem(focusTitle: focus?.text, timerLabel: timerLabel)
    }

    private func updateStatusItem(focusTitle: String?, timerLabel: String?) {
        guard let button = statusItem?.button else { return }
        if settings.showFocusInMenuBar, let focusTitle {
            let maxChars = 24
            let compact = focusTitle.count > maxChars ? String(focusTitle.prefix(maxChars - 1)) + "…" : focusTitle
            let suffix = timerLabel.map { " \($0) · \(compact)" } ?? " \(compact)"
            statusItem.length = NSStatusItem.variableLength
            button.imagePosition = .imageLeading
            button.attributedTitle = NSAttributedString(
                string: suffix,
                attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)]
            )
        } else if let timerLabel {
            statusItem.length = NSStatusItem.variableLength
            button.imagePosition = .imageLeading
            button.attributedTitle = NSAttributedString(
                string: " \(timerLabel)",
                attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)]
            )
        } else {
            statusItem.length = NSStatusItem.squareLength
            button.imagePosition = .imageOnly
            button.title = ""
        }
        var tip = "Sidetuck: \(store.activeCount) left"
        if let focusTitle { tip += "\nFocus: \(focusTitle)" }
        if let timerLabel { tip += " (\(timerLabel))" }
        button.toolTip = tip
    }

    private func installMenus() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let icon = Bundle.main.image(forResource: "MenuBarIcon") ?? NSImage(systemSymbolName: "checklist", accessibilityDescription: nil)
        icon?.size = NSSize(width: 18, height: 18)
        icon?.isTemplate = true
        statusItem.button?.image = icon
        statusItem.button?.setAccessibilityLabel("Sidetuck")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let shortcut = drawer.model.activeShortcut.map { "  (\($0.label))" } ?? ""
        menu.addItem(withTitle: "Open Sidetuck" + shortcut, action: #selector(openDrawer), keyEquivalent: "").target = self
        if !store.doneToday().isEmpty {
            menu.addItem(withTitle: "Copy Done Today", action: #selector(copyDoneToday), keyEquivalent: "").target = self
        }
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Sidetuck", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
    }

    @objc private func openDrawer() { drawer.open() }
    @objc private func copyDoneToday() { drawer.model.copyDoneToday() }
    @objc private func openSettings() {
        drawer.open()
        DispatchQueue.main.async { [drawer] in drawer?.model.openSettings() }
    }
}
