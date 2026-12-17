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
        handle.onOpen = { [weak self] peek in self?.drawer.open(peek: peek) }
        store.onChange = { [weak self] in self?.updateCount() }

        drawer.model.activate(settings.shortcut)
        installMenus()
        updateCount()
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

    private func updateCount() {
        handle.setCount(store.activeCount)
        statusItem?.button?.toolTip = "Sidetuck: \(store.activeCount) left"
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
        for (title, action) in [("Open Sidetuck" + shortcut, #selector(openDrawer)), ("Settings…", #selector(openSettings))] {
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Sidetuck", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
    }

    @objc private func openDrawer() { drawer.open() }
    @objc private func openSettings() {
        drawer.open()
        DispatchQueue.main.async { [drawer] in drawer?.model.openSettings() }
    }
}
