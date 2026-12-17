import Foundation

public enum Tags {
    /// A tag is shown as first typed: `#Idea` and `#idea` stay one tag, spelled like the one already in use.
    static func canonical(_ raw: String, existing: [String]) -> String {
        existing.first { $0.lowercased() == raw.lowercased() } ?? raw
    }

    /// Stable across launches (unlike `hashValue`), so a custom tag keeps its color.
    public static func colorIndex(_ tag: String, count: Int) -> Int {
        tag.lowercased().unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFFFF } % count
    }
}

public struct ParsedTask: Equatable, Sendable {
    public var text: String
    /// nil when the line had no `#tag`.
    public var tag: String?
}

public enum TaskParser {
    // A tag starts with a letter, so "PR #111" stays plain text, and follows whitespace, so URL anchors do too.
    private static let tagRegex = try! NSRegularExpression(
        pattern: #"(?:^|(?<=\s))#(\p{L}[\p{L}\p{N}_-]*)(?=$|[\s,.;:!?)])"#)

    /// Accept the same names as quick-add, with or without a leading hash.
    public static func tagName(_ input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = trimmed.hasPrefix("#") ? trimmed : "#" + trimmed
        let full = NSRange(token.startIndex..., in: token)
        guard tagRegex.firstMatch(in: token, range: full)?.range == full else { return nil }
        return String(token.dropFirst())
    }

    // "- ", "* ", "• ", "1. ", "1) ", "[ ] ", in any combination. "•" needs no space; "1.5 hours" is untouched.
    private static let bulletRegex = try! NSRegularExpression(
        pattern: #"^\s*(?:(?:[-*+–—]|\d{1,3}[.)]|\[[ xX]?\])\s+|[•◦‣▪●]\s*)+"#)

    public static func parse(_ line: String, existingTags: [String] = []) -> ParsedTask {
        let full = NSRange(line.startIndex..., in: line)
        guard let match = tagRegex.firstMatch(in: line, range: full),
              let whole = Range(match.range, in: line),
              let name = Range(match.range(at: 1), in: line) else {
            return ParsedTask(text: tidy(line), tag: nil)
        }
        let tag = Tags.canonical(String(line[name]), existing: existingTags)
        return ParsedTask(text: tidy(line.replacingCharacters(in: whole, with: "")), tag: tag)
    }

    /// Splits pasted text into clean lines. A single line is returned as typed, bullets included.
    public static func splitLines(_ input: String) -> [String] {
        let lines = input.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard lines.count > 1 else { return lines }
        return lines.map(stripBullet).filter { !$0.isEmpty }
    }

    static func stripBullet(_ line: String) -> String {
        // Trailing space lets a bare "-" line match too, and then drop out as empty.
        let padded = line + " "
        return bulletRegex.stringByReplacingMatches(
            in: padded, range: NSRange(padded.startIndex..., in: padded), withTemplate: "")
            .trimmingCharacters(in: .whitespaces)
    }

    private static func tidy(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
