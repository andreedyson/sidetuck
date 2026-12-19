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

public struct TaskLink: Equatable, Hashable, Sendable {
    public let url: URL
    public let label: String

    public init(url: URL, label: String) {
        self.url = url
        self.label = label
    }
}

public struct TagPrefixMatch: Equatable, Sendable {
    public let query: String
    public let rangeUTF16: NSRange

    public init(query: String, rangeUTF16: NSRange) {
        self.query = query
        self.rangeUTF16 = rangeUTF16
    }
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

    private static let linkDetector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    /// Extracts HTTP(S) links from task text and returns cleaned display text alongside compact link chips.
    public static func extractLinks(from text: String) -> (displayText: String, links: [TaskLink]) {
        // Fast path: skip NSDataDetector for plain tasks with no URL or domain-like characters.
        guard text.contains(".") || text.contains("://"), let detector = linkDetector else { return (text, []) }
        let full = NSRange(text.startIndex..., in: text)
        let matches = detector.matches(in: text, options: [], range: full)
        guard !matches.isEmpty else { return (text, []) }

        var links: [TaskLink] = []
        var rangesToRemove: [Range<String.Index>] = []
        for match in matches {
            guard let url = match.url,
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  let range = Range(match.range, in: text) else { continue }
            // Only treat explicit URLs (with scheme or domain) as chips; avoid bare words.
            let raw = String(text[range])
            guard raw.contains("://") || raw.contains(".") else { continue }
            let host = (url.host ?? raw).replacingOccurrences(of: #"^www\."#, with: "", options: .regularExpression)
            links.append(TaskLink(url: url, label: host))
            rangesToRemove.append(range)
        }
        guard !links.isEmpty else { return (text, []) }

        var cleaned = text
        for range in rangesToRemove.reversed() {
            cleaned.removeSubrange(range)
        }
        return (tidy(cleaned), links)
    }

    /// Detects an in-progress `#tag` token immediately before `cursorUTF16` (for autocomplete).
    public static func activeTagPrefix(in text: String, cursorUTF16: Int) -> TagPrefixMatch? {
        let ns = text as NSString
        guard cursorUTF16 >= 1, cursorUTF16 <= ns.length else { return nil }
        let before = ns.substring(to: cursorUTF16)
        guard let hashIndex = before.lastIndex(of: "#") else { return nil }
        // Must be at start of string or preceded by whitespace.
        if hashIndex > before.startIndex {
            let prev = before[before.index(before: hashIndex)]
            guard prev.isWhitespace else { return nil }
        }
        let query = String(before[before.index(after: hashIndex)...])
        // Only valid tag characters (or empty right after `#`).
        if !query.isEmpty {
            guard let first = query.first, first.isLetter else { return nil }
            guard query.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }) else { return nil }
        }
        let startUTF16 = before[..<hashIndex].utf16.count
        return TagPrefixMatch(query: query, rangeUTF16: NSRange(location: startUTF16, length: cursorUTF16 - startUTF16))
    }

    /// Returns existing tags matching a typed prefix (prefix matches first, then substring matches).
    public static func matchingTags(prefix: String, from tags: [String]) -> [String] {
        guard !prefix.isEmpty else { return tags }
        let needle = prefix.lowercased()
        let starts = tags.filter { $0.lowercased().hasPrefix(needle) }
        let contains = tags.filter { !$0.lowercased().hasPrefix(needle) && $0.lowercased().contains(needle) }
        return starts + contains
    }

    private static func tidy(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
