import Foundation
import Testing
@testable import SidetuckCore

@Suite final class StoreTests {
    let dir = FileManager.default.temporaryDirectory.appending(path: "SidetuckTests-\(UUID())")
    var clock = Date(timeIntervalSince1970: 1_800_000_000)

    deinit { try? FileManager.default.removeItem(at: dir) }

    // Long delay: only flush() writes, so nothing races the debounce.
    func makeStore() -> TaskStore { TaskStore(directory: dir, saveDelay: 60, now: { self.clock }) }
    func texts(_ s: TaskStore) -> [String] { s.tasks.map(\.text) }

    @Test func persistsAcrossReload() {
        let store = makeStore()
        store.add("One #work\nTwo #Idea\nThree")
        store.togglePin(store.tasks[1].id)
        store.toggleDone(store.tasks[2].id)
        store.flush()
        let reloaded = makeStore()
        #expect(reloaded.tasks == store.tasks)
        #expect(reloaded.tasks.map(\.tag) == ["work", "Idea", nil])
        #expect(reloaded.allTags == ["Idea", "work"])
    }

    @Test func debouncedSaveWritesByItself() async throws {
        let store = TaskStore(directory: dir, saveDelay: 0.02)
        await MainActor.run { _ = store.add("Auto") }
        try await Task.sleep(for: .milliseconds(400))
        #expect(texts(makeStore()) == ["Auto"])
    }

    @Test func unreadableFileIsKeptNotOverwritten() throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: dir.appending(path: "tasks.json"))
        let store = makeStore()
        #expect(store.tasks.isEmpty && store.saveError != nil)
        store.add("New"); store.flush()
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        let backup = try #require(files.first { $0.hasPrefix("tasks.unreadable-") })
        #expect(try String(contentsOf: dir.appending(path: backup), encoding: .utf8) == "not json")
    }

    @Test func addGoesOnTopInPasteOrderWithDefaultTag() {
        let store = makeStore()
        store.add("Older")
        store.add("- A\n- B #work\n- #home", defaultTag: "Idea")
        #expect(texts(store) == ["A", "B", "Older"])
        #expect(store.tasks.map(\.tag) == ["Idea", "work", nil])
    }

    @Test func onlyOnePinAndDoneClearsIt() {
        let store = makeStore()
        store.add("A\nB")
        let (a, b) = (store.tasks[0].id, store.tasks[1].id)
        store.togglePin(a); store.togglePin(b)
        #expect(store.tasks.filter(\.isPinned).map(\.id) == [b])
        store.togglePin(b)
        #expect(store.tasks.allSatisfy { !$0.isPinned })
        store.togglePin(a); store.toggleDone(a)
        #expect(!store.tasks[0].isPinned && store.tasks[0].isDone)
        store.togglePin(a)
        #expect(!store.tasks[0].isPinned)
    }

    @Test func reordersBothWaysAndPersists() {
        let store = makeStore()
        store.add("A\nB\nC\nD")
        let ids = store.tasks.map(\.id)
        store.move(ids[0], toSlotOf: ids[2])
        #expect(texts(store) == ["B", "C", "A", "D"])
        store.move(ids[3], toSlotOf: ids[1])
        #expect(texts(store) == ["D", "B", "C", "A"])
        store.flush()
        #expect(texts(makeStore()) == ["D", "B", "C", "A"])
    }

    @Test func editKeepsTagUnlessGiven() {
        let store = makeStore()
        store.add("A #work")
        let id = store.tasks[0].id
        store.edit(id, text: "B")
        #expect(store.tasks[0].text == "B" && store.tasks[0].tag == "work")
        store.edit(id, text: "C #home")
        #expect(store.tasks[0].text == "C" && store.tasks[0].tag == "home")
        store.edit(id, text: "   ")
        #expect(store.tasks[0].text == "C")
    }

    @Test func deleteAndClearCanBeUndone() {
        let store = makeStore()
        store.add("A\nB\nC\nD")
        let before = store.tasks
        store.restore(store.delete(before[1].id))
        #expect(store.tasks == before)
        store.toggleDone(before[0].id); store.toggleDone(before[2].id)
        let withDone = store.tasks
        let removed = store.clearCompleted()
        #expect(texts(store) == ["B", "D"])
        store.restore(removed)
        #expect(store.tasks == withDone)
    }

    @Test func undoNeverCreatesASecondPin() {
        let store = makeStore()
        store.add("A\nB")
        store.togglePin(store.tasks[0].id)
        let removed = store.delete(store.tasks[0].id)
        store.togglePin(store.tasks[0].id)
        store.restore(removed)
        #expect(store.tasks.filter(\.isPinned).map(\.text) == ["B"])
    }

    @Test func archivesOnlyDoneTasksOlderThan24Hours() throws {
        let store = makeStore()
        store.add("Old\nRecent\nActive")
        store.toggleDone(store.tasks[0].id)
        clock += 2 * 3600
        store.toggleDone(store.tasks[1].id)
        clock += 22 * 3600
        #expect(store.archiveCompleted() == 0) // exactly 24h is not older than 24h
        clock += 1
        #expect(store.archiveCompleted() == 1)
        #expect(texts(store) == ["Recent", "Active"])
        clock += 24 * 3600
        #expect(store.archiveCompleted() == 1)
        let archive = try String(contentsOf: dir.appending(path: "archive.json"), encoding: .utf8)
        #expect(archive.contains("Old") && archive.contains("Recent") && !archive.contains("Active"))
    }

    @Test func unreadableArchiveKeepsTasks() throws {
        let store = makeStore()
        store.add("Old")
        store.toggleDone(store.tasks[0].id)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("broken".utf8).write(to: dir.appending(path: "archive.json"))
        clock += 25 * 3600
        #expect(store.archiveCompleted() == 0)
        #expect(texts(store) == ["Old"])
    }

    @Test func markdownGroupsByTag() {
        let store = makeStore()
        store.add("A #work\nB #work\nC")
        store.toggleDone(store.tasks[1].id)
        #expect(store.markdown() == "# Sidetuck\n\n- [ ] C\n\n## work\n\n- [ ] A\n- [x] B\n")
    }
}
