import Foundation
import XCTest
@testable import SkillCabinetKit

final class ParserTests: XCTestCase {
    private func fixture(_ name: String) throws -> String {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "txt"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    // MARK: Terminal text

    func testSpinnerFramesCollapseToTheLastFrame() {
        let raw = "◒  Fetching skills…\u{1B}[1G\u{1B}[J◐  Fetching skills…\u{1B}[1G\u{1B}[J◇  Found 9 skills\n"
        XCTAssertEqual(TerminalText.lines(raw).first, "◇  Found 9 skills")
    }

    func testColourAndCursorCodesAreStripped() {
        let raw = "\u{1B}[?25l│\n\u{1B}[36mvercel\u{1B}[39m done\u{1B}[?25h"
        XCTAssertEqual(TerminalText.lines(raw), ["│", "vercel done"])
    }

    // MARK: add --list

    func testAvailableSkillsFromRealListOutput() throws {
        let skills = AvailableSkillsParser.parse(try fixture("add-list"))
        XCTAssertEqual(skills.count, 9)
        XCTAssertEqual(skills.first?.name, "vercel-composition-patterns")
        XCTAssertTrue(skills.first?.summary.hasPrefix("React composition patterns that scale.") ?? false)
        XCTAssertTrue(skills.contains { $0.name == "web-design-guidelines" })
        XCTAssertFalse(skills.contains { $0.name.contains("Use --skill") })
    }

    func testAvailableSkillsKeepPluginGroups() {
        let output = """
        ◇  Available Skills
        Frontend
        │    react-tips
        │      Tips for React.
        │
        General
        │    misc
        │      Odds and ends
        │      over two lines.
        └  Use --skill <name> to install specific skills
        """
        let skills = AvailableSkillsParser.parse(output)
        XCTAssertEqual(skills, [
            AvailableSkill(name: "react-tips", summary: "Tips for React.", group: "Frontend"),
            AvailableSkill(name: "misc", summary: "Odds and ends over two lines.", group: nil),
        ])
    }

    // MARK: check

    func testCheckWithNoUpdatesFromRealOutput() throws {
        let report = CheckReport.parse(try fixture("check-global"))
        XCTAssertTrue(report.updates.isEmpty)
        XCTAssertTrue(report.allUpToDate)
        XCTAssertEqual(report.newSkills["citypaul/.dotfiles"], 50)
        XCTAssertEqual(report.newSkills["example-owner/session-browser"], 1)
    }

    func testCheckFindsUpdatesAndLocalChanges() {
        let output = """
        Checking for skill updates…
        Checking 3 skill(s)…
        ↑ agent-browser has an update
        ↑ tldr has an update
        ✎ my-notes has local changes
        2 skill(s) can be updated; run npx skills update to install
        """
        let report = CheckReport.parse(output)
        XCTAssertEqual(report.updates, ["agent-browser", "tldr"])
        XCTAssertEqual(report.localChanges, ["my-notes"])
        XCTAssertFalse(report.allUpToDate)
    }

    // MARK: list --json

    func testInstalledSkillsDecode() throws {
        let json = """
        [
          {"name": "anno", "path": "/Users/me/.agents/skills/anno", "scope": "global",
           "agents": ["Claude Code", "Codex"], "source": "example-owner/anno",
           "sourceUrl": "https://github.com/example-owner/anno.git", "sourceType": "github",
           "renamedFrom": null, "status": "tracked"},
          {"name": "gone", "path": null, "scope": "project", "agents": [], "source": "a/b",
           "sourceUrl": null, "sourceType": "github", "renamedFrom": null, "status": "missing"}
        ]
        """
        let skills = try InstalledSkill.decodeList(Data(json.utf8))
        XCTAssertEqual(skills.map(\.name), ["anno", "gone"])
        XCTAssertEqual(skills[0].agents, ["Claude Code", "Codex"])
        XCTAssertEqual(skills[0].skillFile?.path, "/Users/me/.agents/skills/anno/SKILL.md")
        XCTAssertTrue(skills[1].isMissing)
        XCTAssertNil(skills[1].skillFile)
    }

    func testWebURLPointsAtTheSkillFolder() {
        var skill = InstalledSkill(name: "tldr", path: nil, scope: "global", agents: [], source: "example-owner/skills",
                                   sourceType: "github")
        skill.lock = LockEntry(skillPath: "skills/tldr/SKILL.md")
        XCTAssertEqual(skill.webURL?.absoluteString, "https://github.com/example-owner/skills/tree/HEAD/skills/tldr")
    }

    func testLockFileReadsEntriesAndDates() throws {
        let json = """
        {"version": 3, "skills": {"anno": {"source": "example-owner/anno", "sourceType": "github",
          "sourceUrl": "https://github.com/example-owner/anno.git", "commit": "6bc3346f",
          "skillPath": "skills/anno/SKILL.md", "skillFolderHash": "7d3b",
          "installedAt": "2026-11-13T20:04:51.115Z", "updatedAt": "2026-12-05T19:28:00Z"}},
         "dismissed": {}}
        """
        let entries = LockFile.parse(Data(json.utf8))
        XCTAssertEqual(entries["anno"]?.commit, "6bc3346f")
        XCTAssertNotNil(entries["anno"]?.installedDate)
        XCTAssertNotNil(entries["anno"]?.updatedDate)
        XCTAssertTrue(LockFile.parse(Data("not json".utf8)).isEmpty)
    }

    func testGlobalLockHonoursXDGStateHome() {
        XCTAssertEqual(LockFile.globalURL(environment: ["XDG_STATE_HOME": "/tmp/state"]).path,
                       "/tmp/state/skills/.skill-lock.json")
        XCTAssertTrue(LockFile.globalURL(environment: [:]).path.hasSuffix("/.agents/.skill-lock.json"))
    }

    // MARK: Frontmatter

    func testFrontmatterPlainQuotedAndBlockValues() {
        let text = """
        ---
        name: tldr
        description: "Explain it \\"briefly\\""
        folded: >
          one
          two
        literal: |
          line one
          line two
        plain: starts here
          and carries on
        ---
        # Body
        """
        let values = Frontmatter.parse(text)
        XCTAssertEqual(values["name"], "tldr")
        XCTAssertEqual(values["description"], "Explain it \"briefly\"")
        XCTAssertEqual(values["folded"], "one two")
        XCTAssertEqual(values["literal"], "line one\nline two")
        XCTAssertEqual(values["plain"], "starts here and carries on")
        XCTAssertEqual(Frontmatter.body(text), "# Body")
    }

    func testReflowJoinsWrappedProseOnly() {
        let text = """
        # Title

        Build a page that explains the
        subject visually. It must work
        offline.

        - a list item that
          carries on
        - second

        ```
        keep
        these lines
        ```
        | a | b |
        """
        XCTAssertEqual(Frontmatter.reflow(text), """
        # Title

        Build a page that explains the subject visually. It must work offline.

        - a list item that carries on
        - second

        ```
        keep
        these lines
        ```
        | a | b |
        """)
    }

    func testNoFrontmatter() {
        XCTAssertTrue(Frontmatter.parse("# Just a heading").isEmpty)
        XCTAssertEqual(Frontmatter.body("# Just a heading"), "# Just a heading")
    }

    // MARK: Search

    func testSearchDecodesTheSkillsShResponse() throws {
        let json = """
        {"query":"swiftui","searchType":"fuzzy","skills":[
          {"id":"twostraws/swiftui-agent-skill/swiftui-pro","source":"twostraws/swiftui-agent-skill",
           "skillId":"swiftui-pro","name":"swiftui-pro","installs":40741},
          {"id":"expo/skills/expo-ui-swiftui","source":"expo/skills","name":"Expo UI SwiftUI","installs":999}]}
        """
        let hits = try SkillsSearch.decode(Data(json.utf8))
        XCTAssertEqual(hits.count, 2)
        XCTAssertEqual(hits[0].skillName, "swiftui-pro")
        XCTAssertEqual(hits[0].installsLabel, "40.7K")
        XCTAssertEqual(hits[1].skillName, "expo-ui-swiftui")
        XCTAssertEqual(hits[1].installsLabel, "999")
    }
}
