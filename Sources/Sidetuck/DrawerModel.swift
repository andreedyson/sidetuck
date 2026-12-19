import AppKit
import SidetuckCore
import Observation
import ServiceManagement
import SwiftUI

/// Isolated observable state for the 1-second focus timer so ticks only redraw the timer pill.
@Observable
final class FocusTimerState {
    var duration: TimeInterval = 25 * 60
    var remaining: TimeInterval?
    var isPaused = false

    var progress: Double? {
        guard let remaining, duration > 0 else { return nil }
        return min(max(remaining / duration, 0), 1)
    }

    var label: String? {
        guard let remaining else { return nil }
        let total = max(0, Int(ceil(remaining)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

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
    var selectedTaskID: UUID?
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
    var quickAddTagSuggestions: [String] = []
    var quickAddSuggestionIndex = 0
    /// Focus timer for the pinned Focus Next task (isolated so 1s ticks don't redraw the task list).
    let focusTimerState = FocusTimerState()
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
    @ObservationIgnored var onAmbientChange: () -> Void = {}
    /// Registers a shortcut, or turns it off with nil. Returns false when another app holds it.
    @ObservationIgnored var registerShortcut: (Shortcut?) -> Bool = { _ in false }
    @ObservationIgnored weak var quickAddField: NSTextField?
    @ObservationIgnored var applyQuickAddTag: ((String) -> Void)?
    @ObservationIgnored private var lastUndo: (() -> Void)?
    @ObservationIgnored private var focusTimer: Timer?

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
    var navigableTasks: [TaskItem] { (focusTask.map { [$0] } ?? []) + activeTasks }

    var doneTodayCount: Int { store.doneToday(tag: filter).count }

    /// `0...1` progress of tasks finished today vs total open + finished today in the current filter.
    var todayProgress: Double? {
        let done = doneTodayCount
        let open = store.activeCount(tag: filter)
        let total = done + open
        guard total > 0, done > 0 else { return nil }
        return Double(done) / Double(total)
    }

    var focusTimerProgress: Double? { focusTimerState.progress }
    var focusTimerLabel: String? { focusTimerState.label }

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
        if task.isPinned { stopFocusTimer() }
        let wasLastOpen = store.activeCount == 1
        playCompletionSound(allClear: wasLastOpen)
        if selectedTaskID == task.id { advanceSelectionAfterRemoving(task.id) }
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
        if task.isPinned { stopFocusTimer() }
        animate {
            store.togglePin(task.id)
            if !task.isPinned { scrollToTop += 1 }
        }
    }

    func delete(_ task: TaskItem) {
        if task.isPinned { stopFocusTimer() }
        if selectedTaskID == task.id { advanceSelectionAfterRemoving(task.id) }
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
        else if !quickAddTagSuggestions.isEmpty { clearQuickAddSuggestions() }
        else if selectedTaskID != nil { selectedTaskID = nil; focusQuickAdd() }
        else { onTuck() }
    }

    // MARK: Keyboard Navigation & Filters

    /// Selects a filter pill by 1-based index (`0` or `1` = All, `2` = first tag, etc.).
    func selectFilter(slot: Int) {
        guard showingTasks, editingID == nil else { return }
        let tags = filterTags
        let target: String?
        if slot <= 1 {
            target = nil
        } else if slot - 2 < tags.count {
            target = tags[slot - 2]
        } else {
            return
        }
        withAnimation(.easeOut(duration: 0.16)) {
            filter = target
            selectedTaskID = nil
        }
    }

    func moveSelection(delta: Int) {
        guard showingTasks, editingID == nil else { return }
        let items = navigableTasks
        guard !items.isEmpty else { return }
        if let current = selectedTaskID, let idx = items.firstIndex(where: { $0.id == current }) {
            let next = idx + delta
            if next < 0 {
                selectedTaskID = nil
                focusQuickAdd()
            } else if next < items.count {
                selectedTaskID = items[next].id
            }
        } else if delta > 0 {
            selectedTaskID = items.first?.id
            quickAddField?.window?.makeFirstResponder(nil)
        } else if delta < 0 {
            selectedTaskID = items.last?.id
            quickAddField?.window?.makeFirstResponder(nil)
        }
    }

    func handleListKey(_ event: NSEvent) -> Bool {
        guard showingTasks, editingID == nil else { return false }
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let chars = event.charactersIgnoringModifiers?.lowercased()

        // Arrow keys work when a task is selected (Quick Add handles Down when focused).
        if event.keyCode == 125, mods.isEmpty { moveSelection(delta: 1); return true }
        if event.keyCode == 126, mods.isEmpty { moveSelection(delta: -1); return true }

        guard let id = selectedTaskID, let task = navigableTasks.first(where: { $0.id == id }) else {
            return false
        }
        switch (event.keyCode, mods, chars) {
        case (49, [], _): // Space
            toggleDone(task)
            return true
        case (36, [], _), (76, [], _), (_, [], "e"): // Return / Enter / E
            editingID = task.id
            return true
        case (_, [], "p"): // Pin / Focus Next
            togglePin(task)
            return true
        case (51, [], _), (51, .command, _), (117, [], _): // Backspace / Cmd+Backspace / Forward Delete
            delete(task)
            return true
        default:
            return false
        }
    }

    private func advanceSelectionAfterRemoving(_ id: UUID) {
        let items = navigableTasks
        guard let idx = items.firstIndex(where: { $0.id == id }) else {
            selectedTaskID = nil
            return
        }
        if idx + 1 < items.count {
            selectedTaskID = items[idx + 1].id
        } else if idx > 0 {
            selectedTaskID = items[idx - 1].id
        } else {
            selectedTaskID = nil
            focusQuickAdd()
        }
    }

    // MARK: Focus Timer

    func startFocusTimer(minutes: Int = 25) {
        guard focusTask != nil else { return }
        focusTimer?.invalidate()
        focusTimerState.duration = TimeInterval(minutes * 60)
        focusTimerState.remaining = focusTimerState.duration
        focusTimerState.isPaused = false
        scheduleFocusTick()
        onAmbientChange()
    }

    func toggleFocusTimerPause() {
        guard focusTimerState.remaining != nil else { return }
        focusTimerState.isPaused.toggle()
        if focusTimerState.isPaused {
            focusTimer?.invalidate()
            focusTimer = nil
        } else {
            scheduleFocusTick()
        }
        onAmbientChange()
    }

    func stopFocusTimer() {
        guard focusTimerState.remaining != nil || focusTimer != nil else { return }
        focusTimer?.invalidate()
        focusTimer = nil
        focusTimerState.remaining = nil
        focusTimerState.isPaused = false
        onAmbientChange()
    }

    private func scheduleFocusTick() {
        focusTimer?.invalidate()
        focusTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, let remaining = self.focusTimerState.remaining, !self.focusTimerState.isPaused else { return }
            if remaining <= 1 {
                self.stopFocusTimer()
                self.playCompletionSound(allClear: true)
                self.show("Focus session complete")
            } else {
                self.focusTimerState.remaining = remaining - 1
                self.onAmbientChange()
            }
        }
    }

    // MARK: Tag Autocomplete

    func updateQuickAddSuggestions(for text: String, cursorUTF16: Int) {
        guard let match = TaskParser.activeTagPrefix(in: text, cursorUTF16: cursorUTF16) else {
            clearQuickAddSuggestions()
            return
        }
        let matches = TaskParser.matchingTags(prefix: match.query, from: store.allTags)
        quickAddTagSuggestions = Array(matches.prefix(6))
        if quickAddSuggestionIndex >= quickAddTagSuggestions.count {
            quickAddSuggestionIndex = 0
        }
    }

    func clearQuickAddSuggestions() {
        if !quickAddTagSuggestions.isEmpty {
            quickAddTagSuggestions = []
            quickAddSuggestionIndex = 0
        }
    }

    func moveQuickAddSuggestion(delta: Int) {
        guard !quickAddTagSuggestions.isEmpty else { return }
        let count = quickAddTagSuggestions.count
        quickAddSuggestionIndex = (quickAddSuggestionIndex + delta + count) % count
    }

    func acceptQuickAddSuggestion(_ tag: String? = nil) -> Bool {
        guard !quickAddTagSuggestions.isEmpty else { return false }
        let chosen = tag ?? quickAddTagSuggestions[min(quickAddSuggestionIndex, quickAddTagSuggestions.count - 1)]
        clearQuickAddSuggestions()
        applyQuickAddTag?(chosen)
        return true
    }

    // MARK: Sounds

    private func playCompletionSound(allClear: Bool) {
        guard settings.completionSounds else { return }
        let name = NSSound.Name(allClear ? "Glass" : "Pop")
        guard let sound = NSSound(named: name) else { return }
        sound.volume = allClear ? 0.3 : 0.22
        sound.play()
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
        selectedTaskID = nil
        clearQuickAddSuggestions()
        toast = nil
    }

    func focusQuickAdd() {
        // Next turn, so a just-created or just-updated view tree is in the window.
        DispatchQueue.main.async { [weak self] in
            guard self?.showingTasks == true, self?.editingID == nil, self?.selectedTaskID == nil,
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

    func copyDoneToday() {
        let md = store.doneTodayMarkdown(tag: filter)
        guard !md.isEmpty else {
            show("No tasks completed today yet")
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(md, forType: .string)
        animate {
            showSettings = false
            let count = store.doneToday(tag: filter).count
            show("Copied \(count) done today")
        }
        focusQuickAdd()
    }

    func show(_ message: String, undo: (() -> Void)? = nil) {
        if let undo { lastUndo = undo }
        let new = Toast(message: message, undo: undo)
        animate { toast = new }
        DispatchQueue.main.asyncAfter(deadline: .now() + (undo == nil ? 2.5 : 6)) { [weak self] in
            guard let self, toast?.id == new.id else { return }
            animate { self.toast = nil }
        }
    }

    func undoToast() {
        let action = toast?.undo ?? lastUndo
        guard let action else { return }
        lastUndo = nil
        animate {
            action()
            toast = nil
        }
    }

    @discardableResult
    func undoLast() -> Bool {
        guard let action = toast?.undo ?? lastUndo else { return false }
        lastUndo = nil
        animate {
            action()
            toast = nil
        }
        return true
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
