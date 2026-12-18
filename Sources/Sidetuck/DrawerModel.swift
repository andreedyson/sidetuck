import AppKit
import SidetuckCore
import Observation
import ServiceManagement
import SwiftUI

/// What the drawer is showing right now. Nothing here is saved.
@Observable
final class DrawerModel {
    struct Toast: Identifiable {
        let id = UUID()
        var message: String
        var undo: (() -> Void)?
    }

    let store: TaskStore
    let settings: AppSettings

    var filter: String? // nil is All
    var editingID: UUID?
    var showAllCompleted = false
    var showSettings = false
    var showTags = false
    struct TagEditor: Identifiable {
        let id = UUID()
        var original: String?
        var taskID: UUID?
    }
    var tagEditor: TagEditor?
    var showingTasks: Bool { !showSettings && !showTags && tagEditor == nil }
    var quickAddFocused = false
    var quickAddEmpty = true
    /// nil when the saved shortcut couldn't be registered.
    var activeShortcut: Shortcut?
    var isRecordingShortcut = false
    private(set) var toast: Toast?
    private(set) var scrollToTop = 0
    /// Just ticked: saved as done, but still shown in place so the check can be seen.
    private(set) var settling: Set<UUID> = []
    private(set) var launchAtLogin = false

    @ObservationIgnored var onTuck: () -> Void = {}
    @ObservationIgnored var onExport: () -> Void = {}
    /// Registers a shortcut, or turns it off with nil. Returns false when another app holds it.
    @ObservationIgnored var registerShortcut: (Shortcut?) -> Bool = { _ in false }
    @ObservationIgnored weak var quickAddField: NSTextField?

    init(store: TaskStore, settings: AppSettings) {
        self.store = store
        self.settings = settings
    }

    static let spring = Animation.spring(response: 0.36, dampingFraction: 0.86)

    // MARK: Lists

    private var visibleActive: [TaskItem] {
        store.tasks.filter { (!$0.isDone || settling.contains($0.id)) && (filter == nil || $0.tag == filter) }
    }
    var focusTask: TaskItem? { visibleActive.first(where: \.isPinned) }
    var activeTasks: [TaskItem] { visibleActive.filter { !$0.isPinned } }
    var completedTasks: [TaskItem] { store.completed(tag: filter).filter { !settling.contains($0.id) } }

    /// Pinned filters stay available even with no open tasks.
    var filterTags: [String] {
        let active = Set(store.tasks.lazy.filter { !$0.isDone }.compactMap(\.tag))
        return store.allTags.filter { $0 == filter || active.contains($0) || store.tagStyles[$0]?.isPinned == true }
    }

    func tagColor(_ tag: String) -> Color {
        Color(hex: store.tagStyles[tag]?.color ?? TagPalette.defaultColor(tag))
    }

    func assignTag(_ name: String?, to id: UUID) {
        animate {
            store.setTag(name, for: id)
            if filter != nil && filter != name { filter = nil }
        }
    }

    func manageTags() {
        animate {
            stopRecording()
            showTags = true
            quickAddField?.window?.makeFirstResponder(nil)
        }
    }

    func editTag(_ name: String? = nil, for taskID: UUID? = nil) {
        animate {
            tagEditor = TagEditor(original: name, taskID: taskID)
            quickAddField?.window?.makeFirstResponder(nil)
        }
    }

    func saveTag(_ input: String, style: TagStyle) {
        animate {
            guard let editor = tagEditor,
                  let name = store.saveTag(input, replacing: editor.original, style: style) else { return }
            if let original = editor.original, filter == original { filter = name }
            if let id = editor.taskID { assignTag(name, to: id) }
            toast = nil
            backFromTags()
        }
    }

    func deleteTag() {
        guard let name = tagEditor?.original else { return }
        animate {
            store.deleteTag(name)
            if filter == name { filter = nil }
            toast = nil
            backFromTags()
        }
    }

    func backFromTags() {
        animate(.easeOut(duration: 0.14)) {
            if tagEditor != nil { tagEditor = nil } else { showTags = false }
        }
        if showingTasks { focusQuickAdd() }
    }

    // MARK: Actions

    /// Runs one user action as one animated transaction. Every action must change state through here, once:
    /// a second `withAnimation` in the same turn makes SwiftUI redraw while `@Observable` is still in `willSet`,
    /// so it reads the old value and the later change never shows. Nested calls join the outer transaction.
    func animate(_ animation: Animation = DrawerModel.spring, _ body: () -> Void) {
        if isAnimating { return body() }
        isAnimating = true
        defer { isAnimating = false }
        withAnimation(animation, body)
    }
    @ObservationIgnored private var isAnimating = false

    func add(_ text: String) {
        animate {
            quickAddEmpty = true
            let added = store.add(text, defaultTag: filter)
            guard !added.isEmpty else { return }
            // Never let a new task land where it can't be seen.
            if let filter, added.contains(where: { $0.tag != filter }) { self.filter = nil }
            if added.count > 1 {
                show("Added \(added.count) tasks") { [store] in added.forEach { store.delete($0.id) } }
            }
            scrollToTop += 1
        }
    }

    func toggleDone(_ task: TaskItem) {
        if task.isDone {
            animate {
                settling.remove(task.id)
                store.toggleDone(task.id)
            }
            return
        }
        animate(.spring(response: 0.28, dampingFraction: 0.6)) {
            settling.insert(task.id)
            store.toggleDone(task.id)
        }
        let finishedAt = store.tasks.first { $0.id == task.id }?.completedAt
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { [self] in
            // Unticked and ticked again meanwhile: the later tick owns the move.
            guard store.tasks.first(where: { $0.id == task.id })?.completedAt == finishedAt else { return }
            animate { settling.remove(task.id) }
        }
    }

    func togglePin(_ task: TaskItem) {
        animate {
            store.togglePin(task.id)
            if !task.isPinned { scrollToTop += 1 }
        }
    }

    func delete(_ task: TaskItem) {
        animate {
            let removed = store.delete(task.id)
            show("Task deleted") { [store] in store.restore(removed) }
        }
    }

    func clearCompleted() {
        animate {
            let removed = store.clearCompleted(tag: filter)
            guard !removed.isEmpty else { return }
            show("Cleared \(removed.count) done") { [store] in store.restore(removed) }
        }
    }

    func commitEdit(_ task: TaskItem, text: String) {
        guard editingID == task.id else { return }
        animate {
            editingID = nil
            store.edit(task.id, text: text)
            if let filter, let now = store.tasks.first(where: { $0.id == task.id }), now.tag != filter { self.filter = nil }
        }
        focusQuickAdd()
    }

    func cancelEdit() {
        editingID = nil
        focusQuickAdd()
    }

    func escape() {
        if tagEditor != nil || showTags { backFromTags() }
        else if isRecordingShortcut { stopRecording() }
        else if showSettings { closeSettings() }
        else if editingID != nil { cancelEdit() }
        else { onTuck() }
    }

    func openSettings() {
        animate(.spring(response: 0.26, dampingFraction: 0.9)) {
            refreshLaunchAtLogin()
            showSettings = true
            showTags = false
            tagEditor = nil
            quickAddField?.window?.makeFirstResponder(nil)
        }
    }

    func closeSettings() {
        stopRecording()
        animate(.easeOut(duration: 0.14)) {
            showSettings = false
            showTags = false
            tagEditor = nil
        }
        focusQuickAdd()
    }

    func didTuck() {
        stopRecording()
        showSettings = false
        showTags = false
        tagEditor = nil
        editingID = nil
        toast = nil
    }

    func focusQuickAdd() {
        // Next turn, so a just-created or just-updated view tree is in the window.
        DispatchQueue.main.async { [weak self] in
            guard self?.showingTasks == true, self?.editingID == nil,
                  let field = self?.quickAddField, let window = field.window,
                  field.currentEditor() == nil else { return }
            window.makeFirstResponder(field)
        }
    }

    func copyMarkdown() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(store.markdown(), forType: .string)
        animate {
            showSettings = false
            show("Copied all tasks as Markdown")
        }
        focusQuickAdd()
    }

    func show(_ message: String, undo: (() -> Void)? = nil) {
        let new = Toast(message: message, undo: undo)
        animate { toast = new }
        DispatchQueue.main.asyncAfter(deadline: .now() + (undo == nil ? 2.5 : 6)) { [weak self] in
            guard let self, toast?.id == new.id else { return }
            animate { self.toast = nil }
        }
    }

    func undoToast() {
        animate {
            toast?.undo?()
            toast = nil
        }
    }

    func setAutoArchive(_ on: Bool) {
        animate {
            settings.autoArchive = on
            if on { store.archiveCompleted() }
        }
    }

    // MARK: Shortcut

    /// The current shortcut is off while recording, so pressing it records it instead of closing the drawer.
    func startRecording() {
        _ = registerShortcut(nil)
        animate { isRecordingShortcut = true }
    }

    func stopRecording() {
        guard isRecordingShortcut else { return }
        activate(settings.shortcut)
        animate { isRecordingShortcut = false }
    }

    func record(_ event: NSEvent) {
        if event.keyCode == 53 { return stopRecording() }
        guard let new = Shortcut(event) else { return show("Add ⌃ or ⌥ to the shortcut") }
        animate {
            isRecordingShortcut = false
            if registerShortcut(new) {
                settings.shortcut = new
                activeShortcut = new
            } else {
                activate(settings.shortcut)
                show("\(new.label) is used by another app")
            }
        }
    }

    func activate(_ shortcut: Shortcut) { activeShortcut = registerShortcut(shortcut) ? shortcut : nil }

    private func refreshLaunchAtLogin() { launchAtLogin = SMAppService.mainApp.status == .enabled }

    func setLaunchAtLogin(_ on: Bool) {
        animate {
            do {
                if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                if on, SMAppService.mainApp.status == .requiresApproval {
                    show("Allow Sidetuck in System Settings → Login Items")
                }
            } catch {
                show("Launch at Login failed: \(error.localizedDescription)")
            }
            refreshLaunchAtLogin()
        }
    }
}
