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
