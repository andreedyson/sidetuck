import Foundation
import Observation

public struct TagStyle: Codable, Equatable, Sendable {
    public var color: UInt32
    public var isPinned: Bool

    public init(color: UInt32, isPinned: Bool) {
        self.color = color
        self.isPinned = isPinned
    }
}

/// All task state and its JSON file. Main-thread only. `tasks` order is the user's order.
@Observable
public final class TaskStore {
    public private(set) var tasks: [TaskItem] = []
    public private(set) var tagStyles: [String: TagStyle] = [:]
    /// Set when the last disk write failed, so the UI can say so instead of losing tasks quietly.
    public private(set) var saveError: String?

    @ObservationIgnored public var onChange: (() -> Void)?
    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let saveDelay: TimeInterval
    @ObservationIgnored private var pendingSave: DispatchWorkItem?

    private struct Document: Codable {
        var version = 1
        var tasks: [TaskItem]
        var tagStyles: [String: TagStyle]?
    }

    public static var defaultDirectory: URL {
        if let override = ProcessInfo.processInfo.environment["SIDETUCK_DATA_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return URL.applicationSupportDirectory.appending(path: "Sidetuck", directoryHint: .isDirectory)
    }

    public init(directory: URL = TaskStore.defaultDirectory, saveDelay: TimeInterval = 0.25,
                now: @escaping () -> Date = Date.init) {
        self.fileURL = directory.appending(path: "tasks.json")
        self.saveDelay = saveDelay
        self.now = now
        load()
    }

    // MARK: Reading

    public var activeCount: Int { tasks.lazy.filter { !$0.isDone }.count }

    /// Saved tags and tags in use. Alphabetical, so tabs don't move around as tasks come and go.
    public var allTags: [String] {
        Set(tasks.compactMap(\.tag)).union(tagStyles.keys).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    public func activeCount(tag: String?) -> Int {
        tasks.lazy.filter { !$0.isDone && (tag == nil || $0.tag == tag) }.count
    }

    /// Most recently finished first.
    public func completed(tag: String?) -> [TaskItem] {
        tasks.filter { $0.isDone && (tag == nil || $0.tag == tag) }
            .sorted { $0.completedAt! > $1.completedAt! }
    }

    /// Tasks completed on the current calendar day, most recently finished first.
    public func doneToday(tag: String? = nil, calendar: Calendar = .current) -> [TaskItem] {
        let today = now()
        return completed(tag: tag).filter {
            guard let completedAt = $0.completedAt else { return false }
            return calendar.isDate(completedAt, inSameDayAs: today)
        }
    }

    /// Clean Markdown bullet list of tasks finished today, ready for standups or end-of-day recaps.
    public func doneTodayMarkdown(tag: String? = nil, calendar: Calendar = .current) -> String {
        let items = doneToday(tag: tag, calendar: calendar).reversed()
        guard !items.isEmpty else { return "" }
        return items.map { item in
            if tag == nil, let t = item.tag {
                return "- [x] \(item.text) (#\(t))"
            }
            return "- [x] \(item.text)"
        }.joined(separator: "\n")
    }

    // MARK: Tags

    public func availableTagName(_ input: String, replacing original: String? = nil) -> String? {
        guard let name = TaskParser.tagName(input),
              !allTags.contains(where: { $0 != original && $0.lowercased() == name.lowercased() })
        else { return nil }
        return name
    }

    /// A saved tag stays available for reuse even after its last task is archived.
    @discardableResult
    public func saveTag(_ input: String, replacing original: String? = nil, style: TagStyle) -> String? {
        guard let name = availableTagName(input, replacing: original) else { return nil }
        if let original {
            guard allTags.contains(original) else { return nil }
            if original != name { replaceTag(original, with: name) }
        }
        tagStyles[name] = style
        changed()
        return name
    }

    public func deleteTag(_ name: String) {
        replaceTag(name, with: nil)
        changed()
    }

    private func replaceTag(_ name: String, with replacement: String?) {
        tagStyles.removeValue(forKey: name)
        var updated = tasks
        for index in updated.indices where updated[index].tag == name {
            updated[index].tag = replacement
        }
        tasks = updated
    }

    public func setTag(_ tag: String?, for id: UUID) {
        guard let tag else {
            update(id) { $0.tag = nil }
            return
        }
        guard let name = TaskParser.tagName(tag) else { return }
        let canonical = Tags.canonical(name, existing: allTags)
        update(id) { $0.tag = canonical }
    }

    // MARK: Changing

    /// Adds one task per non-empty line at the top, keeping the pasted order.
    @discardableResult
    public func add(_ input: String, defaultTag: String? = nil) -> [TaskItem] {
        var known = allTags
        var new: [TaskItem] = []
        for line in TaskParser.splitLines(input) {
            let parsed = TaskParser.parse(line, existingTags: known)
            guard !parsed.text.isEmpty else { continue }
            let tag = parsed.tag ?? defaultTag.map { Tags.canonical($0, existing: known) }
            if let tag, !known.contains(tag) { known.append(tag) }
            new.append(TaskItem(text: parsed.text, tag: tag, createdAt: now()))
        }
        guard !new.isEmpty else { return [] }
        tasks.insert(contentsOf: new, at: 0)
        changed()
        return new
    }

    public func toggleDone(_ id: UUID) {
        update(id) {
            $0.completedAt = $0.isDone ? nil : now()
            if $0.isDone { $0.isPinned = false }
        }
    }

    /// At most one task is the focus; pinning another moves the pin.
    public func togglePin(_ id: UUID) {
        guard let target = tasks.first(where: { $0.id == id }), !target.isDone else { return }
        let pin = !target.isPinned
        for i in tasks.indices { tasks[i].isPinned = pin && tasks[i].id == id }
        changed()
    }

    /// Replaces the text. A `#tag` in it changes the tag; without one the tag stays. Blank text is ignored.
    public func edit(_ id: UUID, text: String) {
        let parsed = TaskParser.parse(text, existingTags: allTags)
        guard !parsed.text.isEmpty else { return }
        update(id) {
            $0.text = parsed.text
            if let tag = parsed.tag { $0.tag = tag }
        }
    }

    /// Moves a task into another task's slot. Works by id, so it stays right while a filter hides rows.
    public func move(_ id: UUID, toSlotOf target: UUID) {
        guard id != target,
              let from = tasks.firstIndex(where: { $0.id == id }),
              let to = tasks.firstIndex(where: { $0.id == target }) else { return }
        tasks.insert(tasks.remove(at: from), at: to)
        changed()
    }

    /// What was removed and where it was, for undo.
    public typealias Removed = [(index: Int, task: TaskItem)]

    @discardableResult
    public func delete(_ id: UUID) -> Removed { remove { $0.id == id } }

    @discardableResult
    public func clearCompleted(tag: String? = nil) -> Removed {
        remove { $0.isDone && (tag == nil || $0.tag == tag) }
    }

    public func restore(_ removed: Removed) {
        guard !removed.isEmpty else { return }
        let known = allTags
        let hasPin = tasks.contains { $0.isPinned }
        for (index, var task) in removed where !tasks.contains(where: { $0.id == task.id }) {
            if hasPin { task.isPinned = false }
            task.tag = task.tag.map { Tags.canonical($0, existing: known) }
            tasks.insert(task, at: min(index, tasks.count))
        }
        changed()
    }

    /// Moves tasks finished more than `age` ago to `archive.json`. Keeps them if the archive can't be written.
    @discardableResult
    public func archiveCompleted(olderThan age: TimeInterval = 24 * 3600) -> Int {
        let cutoff = now().addingTimeInterval(-age)
        let stale = tasks.filter { $0.completedAt.map { $0 < cutoff } ?? false }
        guard !stale.isEmpty else { return 0 }
        let url = fileURL.deletingLastPathComponent().appending(path: "archive.json")
        do {
            var archive: [TaskItem] = []
            if FileManager.default.fileExists(atPath: url.path) {
                archive = try Self.decoder.decode(Document.self, from: Data(contentsOf: url)).tasks
            }
            try write(Document(tasks: archive + stale), to: url)
        } catch {
            saveError = "Couldn't archive: \(error.localizedDescription)"
            return 0
        }
        let ids = Set(stale.map(\.id))
        remove { ids.contains($0.id) }
        return stale.count
    }

    public func markdown() -> String {
        var out = "# Sidetuck\n"
        for tag in [nil] + allTags.map(Optional.some) {
            let group = tasks.filter { $0.tag == tag }
            guard !group.isEmpty else { continue }
            out += tag.map { "\n## \($0)\n\n" } ?? "\n"
            for t in group.filter({ !$0.isDone }) { out += "- [ ] \(t.text)\(t.isPinned ? " (focus next)" : "")\n" }
            for t in group.filter(\.isDone) { out += "- [x] \(t.text)\n" }
        }
        return out
    }

    // MARK: Persistence

    /// Writes any pending change now.
    public func flush() {
        guard let pending = pendingSave else { return }
        pending.cancel()
        pendingSave = nil
        do {
            try write(Document(tasks: tasks, tagStyles: tagStyles), to: fileURL)
            if saveError != nil { saveError = nil }
        } catch {
            saveError = "Couldn't save: \(error.localizedDescription)"
        }
    }

    private func update(_ id: UUID, _ body: (inout TaskItem) -> Void) {
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { return }
        body(&tasks[i])
        changed()
    }

    @discardableResult
    private func remove(where match: (TaskItem) -> Bool) -> Removed {
        let removed = tasks.enumerated().filter { match($0.element) }.map { (index: $0.offset, task: $0.element) }
        guard !removed.isEmpty else { return [] }
        tasks.removeAll(where: match)
        changed()
        return removed
    }

    private func changed() {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.flush() }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + saveDelay, execute: work)
        onChange?()
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let document = try Self.decoder.decode(Document.self, from: Data(contentsOf: fileURL))
            tasks = document.tasks
            tagStyles = document.tagStyles ?? [:]
        } catch {
            // Never overwrite a file we couldn't read: set it aside and start fresh.
            let backup = fileURL.deletingLastPathComponent()
                .appending(path: "tasks.unreadable-\(Int(now().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: fileURL, to: backup)
            saveError = "tasks.json was unreadable. Kept as \(backup.lastPathComponent)"
        }
    }

    private func write(_ document: Document, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.encoder.encode(document).write(to: url, options: .atomic)
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
