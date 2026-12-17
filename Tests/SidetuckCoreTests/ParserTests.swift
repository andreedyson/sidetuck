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
}
