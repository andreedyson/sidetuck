import Foundation

public struct TaskItem: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var text: String
    public var tag: String?
    public var isPinned: Bool
    public var createdAt: Date
    /// Non-nil means done. One field, so "done" and "when" can never disagree.
    public var completedAt: Date?

    public var isDone: Bool { completedAt != nil }

    /// Returns a compact age badge like `"2d"` for open tasks carried over from an earlier calendar day.
    public func ageLabel(relativeTo now: Date = Date(), calendar: Calendar = .current) -> String? {
        guard !isDone else { return nil }
        let start = calendar.startOfDay(for: createdAt)
        let today = calendar.startOfDay(for: now)
        let days = calendar.dateComponents([.day], from: start, to: today).day ?? 0
        guard days >= 1 else { return nil }
        return "\(days)d"
    }

    public init(id: UUID = UUID(), text: String, tag: String? = nil, isPinned: Bool = false,
                createdAt: Date, completedAt: Date? = nil) {
        self.id = id
        self.text = text
        self.tag = tag
        self.isPinned = isPinned
        self.createdAt = createdAt
        self.completedAt = completedAt
    }
}
