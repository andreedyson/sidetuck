import Foundation
import Testing
@testable import SidetuckCore

@Suite struct ParserTests {
    @Test(arguments: [
        ("Review pull request #work", "Review pull request", "work"),
        ("#Home water the plants", "water the plants", "Home"),
        ("Call #family mum", "Call mum", "family"),
        ("Réserver #été", "Réserver", "été"),
        ("Fix bug #api, then deploy", "Fix bug , then deploy", "api"),
    ])
    func extractsTag(input: String, text: String, tag: String) {
        #expect(TaskParser.parse(input) == ParsedTask(text: text, tag: tag))
    }

    @Test(arguments: ["Review PR #111 today", "Open https://x.dev/a#me now", "Learn C# basics", "# Heading", "Plain"])
    func leavesNonTagsAlone(input: String) {
        #expect(TaskParser.parse(input) == ParsedTask(text: input, tag: nil))
    }

    @Test func tagReusesExistingSpelling() {
        #expect(TaskParser.parse("x #IDEA", existingTags: ["Idea"]).tag == "Idea")
    }

    @Test func splitsBulletedPaste() {
        let paste = "- One\n* Two\r\n• Three\n\n  1. Four\n2) Five\n- [ ] Six\n•Seven\n-\nEight"
        #expect(TaskParser.splitLines(paste) == ["One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight"])
    }

    @Test func keepsNumbersThatAreNotBullets() {
        #expect(TaskParser.splitLines("1.5 hours of work\n-5 degrees\n2026 plan") == ["1.5 hours of work", "-5 degrees", "2026 plan"])
    }

    @Test func singleLineIsUntouched() {
        #expect(TaskParser.splitLines("- just this") == ["- just this"])
        #expect(TaskParser.splitLines(" \n ") == [])
    }

    @Test func colorIndexIsStable() {
        #expect(Tags.colorIndex("Idea", count: 5) == Tags.colorIndex("idea", count: 5))
        #expect((0..<5).contains(Tags.colorIndex("😀 long name", count: 5)))
    }

    @Test func extractsHttpLinksAndCleansText() {
        let extracted = TaskParser.extractLinks(from: "Review PR https://www.github.com/org/repo/pull/42 before lunch")
        #expect(extracted.displayText == "Review PR before lunch")
        #expect(extracted.links.map(\.label) == ["github.com"])
        #expect(extracted.links.first?.url.absoluteString == "https://www.github.com/org/repo/pull/42")

        let plain = TaskParser.extractLinks(from: "Just a regular task with no links")
        #expect(plain.displayText == "Just a regular task with no links")
        #expect(plain.links.isEmpty)
    }

    @Test func detectsActiveTagPrefix() {
        let bare = TaskParser.activeTagPrefix(in: "Ship release #", cursorUTF16: 14)
        #expect(bare == TagPrefixMatch(query: "", rangeUTF16: NSRange(location: 13, length: 1)))

        let partial = TaskParser.activeTagPrefix(in: "Ship #wo", cursorUTF16: 8)
        #expect(partial == TagPrefixMatch(query: "wo", rangeUTF16: NSRange(location: 5, length: 3)))

        #expect(TaskParser.activeTagPrefix(in: "C#", cursorUTF16: 2) == nil)
        #expect(TaskParser.activeTagPrefix(in: "PR #123", cursorUTF16: 7) == nil)
        #expect(TaskParser.activeTagPrefix(in: "Ship #work ", cursorUTF16: 11) == nil)
    }

    @Test func matchesTagsPrefixFirst() {
        let tags = ["home", "network", "work", "workout"]
        #expect(TaskParser.matchingTags(prefix: "wo", from: tags) == ["work", "workout", "network"])
        #expect(TaskParser.matchingTags(prefix: "", from: tags) == tags)
    }
}
