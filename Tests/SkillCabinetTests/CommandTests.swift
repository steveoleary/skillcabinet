import Foundation
import XCTest
@testable import SkillCabinetKit

final class CommandTests: XCTestCase {
    let project = SkillScope.project(URL(fileURLWithPath: "/tmp/proj"))

    func testListAndCheck() {
        XCTAssertEqual(SkillsCommand.list(.global), ["list", "--json", "-g"])
        XCTAssertEqual(SkillsCommand.list(project), ["list", "--json"])
        XCTAssertEqual(SkillsCommand.check(.global), ["check", "-g"])
        XCTAssertEqual(SkillsCommand.check(project), ["check", "-p"])
    }

    func testAddNamesEverySkillAndAgentAndNeverPrompts() {
        XCTAssertEqual(
            SkillsCommand.add(source: "example-owner/skills", skills: ["tldr", "yolo"], agents: ["claude-code", "codex"], scope: .global),
            ["add", "example-owner/skills", "-g", "--skill", "tldr", "--skill", "yolo",
             "--agent", "claude-code", "--agent", "codex", "-y"])
        XCTAssertEqual(
            SkillsCommand.add(source: "a/b", skills: ["x"], agents: [], scope: project, copy: true),
            ["add", "a/b", "--skill", "x", "--copy", "-y"])
    }

    func testUpdateAndRemove() {
        XCTAssertEqual(SkillsCommand.update(.global), ["update", "-g", "-y"])
        XCTAssertEqual(SkillsCommand.update(project, names: ["tldr"]), ["update", "-p", "-y", "tldr"])
        XCTAssertEqual(SkillsCommand.remove(.global, names: ["a", "b"]), ["remove", "-g", "-y", "a", "b"])
        XCTAssertEqual(SkillsCommand.remove(project, names: ["a"]), ["remove", "-y", "a"])
    }

    func testEnvironmentDropsAgentMarkersAndPutsNodeFirst() {
        let env = SkillsCLI.environment(
            npxFolder: URL(fileURLWithPath: "/node/bin"), disableTelemetry: true,
            base: ["CLAUDECODE": "1", "AI_AGENT": "claude", "CODEX_SANDBOX": "x", "CI": "true",
                   "HOME": "/Users/me", "SSH_AUTH_SOCK": "/sock", "GH_TOKEN": "t"])
        XCTAssertNil(env["CLAUDECODE"])
        XCTAssertNil(env["AI_AGENT"])
        XCTAssertNil(env["CODEX_SANDBOX"])
        XCTAssertNil(env["CI"])
        XCTAssertEqual(env["SSH_AUTH_SOCK"], "/sock")
        XCTAssertEqual(env["GH_TOKEN"], "t")
        XCTAssertEqual(env["DO_NOT_TRACK"], "1")
        XCTAssertEqual(env["NO_COLOR"], "1")
        XCTAssertTrue(env["PATH"]?.hasPrefix("/node/bin:") ?? false)
    }

    func testNpxPrefersNvmDefaultThenNewest() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        for version in ["v20.1.0", "v22.23.5", "v22.9.0"] {
            let bin = home.appendingPathComponent(".nvm/versions/node/\(version)/bin")
            try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
            let npx = bin.appendingPathComponent("npx")
            try "#!/bin/sh\n".write(to: npx, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: npx.path)
        }
        XCTAssertEqual(NodeLocator.findNpx(home: home)?.path,
                       home.appendingPathComponent(".nvm/versions/node/v22.23.5/bin/npx").path)

        try FileManager.default.createDirectory(at: home.appendingPathComponent(".nvm/alias"), withIntermediateDirectories: true)
        try "20".write(to: home.appendingPathComponent(".nvm/alias/default"), atomically: true, encoding: .utf8)
        XCTAssertEqual(NodeLocator.findNpx(home: home)?.path,
                       home.appendingPathComponent(".nvm/versions/node/v20.1.0/bin/npx").path)
    }

    func testRunnerStreamsLinesAndReportsExitCode() async throws {
        let lines = LineBox()
        let result = try await ProcessRunner.run(
            executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", "printf 'one\\ntwo'; echo oops >&2; exit 3"],
            directory: FileManager.default.temporaryDirectory, environment: [:],
            onLine: { lines.append($0) })
        XCTAssertEqual(result.exitCode, 3)
        XCTAssertEqual(result.stdout, "one\ntwo")
        XCTAssertEqual(result.stderr, "oops\n")
        XCTAssertEqual(Set(lines.all), ["one", "two", "oops"])
    }

    func testAgentCatalogKnowsTheAgentsWeInstallTo() {
        XCTAssertEqual(AgentCatalog.info(id: "claude-code")?.name, "Claude Code")
        XCTAssertEqual(AgentCatalog.info(displayName: "Codex")?.id, "codex")
        XCTAssertEqual(AgentCatalog.info(id: "claude-code")?.homeFolder?.lastPathComponent, ".claude")
    }
}

final class LineBox: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    func append(_ line: String) { lock.lock(); lines.append(line); lock.unlock() }
    var all: [String] { lock.lock(); defer { lock.unlock() }; return lines }
}
