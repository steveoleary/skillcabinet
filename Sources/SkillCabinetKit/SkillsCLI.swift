import Foundation

/// Finds `npx`. A Mac app does not get the terminal's PATH (and nvm only exists once a
/// shell has loaded it), so look where Node installs usually live.
public enum NodeLocator {
    public static func findNpx(override: String? = nil, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL? {
        let fm = FileManager.default
        if let override, !override.isEmpty {
            let url = URL(fileURLWithPath: (override as NSString).expandingTildeInPath)
            return fm.isExecutableFile(atPath: url.path) ? url : nil
        }
        return candidates(home: home).first { fm.isExecutableFile(atPath: $0.path) }
    }

    static func candidates(home: URL) -> [URL] {
        var list: [URL] = []
        let nvm = home.appendingPathComponent(".nvm/versions/node")
        let versions = ((try? FileManager.default.contentsOfDirectory(atPath: nvm.path)) ?? [])
            .filter { $0.hasPrefix("v") }
        // nvm's default alias ("22", "lts/*" or "v22.23.5") picks the version a new shell gets.
        let alias = (try? String(contentsOf: home.appendingPathComponent(".nvm/alias/default"), encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let sorted = versions.sorted { compareVersions($0, $1) == .orderedDescending }
        if let alias, let chosen = sorted.first(where: { $0 == alias || $0 == "v\(alias)" || $0.hasPrefix("v\(alias).") }) {
            list.append(nvm.appendingPathComponent("\(chosen)/bin/npx"))
        }
        list += sorted.map { nvm.appendingPathComponent("\($0)/bin/npx") }
        list += [
            "/opt/homebrew/bin/npx",
            "/usr/local/bin/npx",
            home.appendingPathComponent(".volta/bin/npx").path,
            home.appendingPathComponent(".local/share/mise/shims/npx").path,
            home.appendingPathComponent(".asdf/shims/npx").path,
        ].map { URL(fileURLWithPath: $0) }
        return list
    }

    static func compareVersions(_ a: String, _ b: String) -> ComparisonResult {
        let pa = a.dropFirst().split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.dropFirst().split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0, y = i < pb.count ? pb[i] : 0
            if x != y { return x < y ? .orderedAscending : .orderedDescending }
        }
        return .orderedSame
    }
}

/// The arguments for each `skills` command the app runs. Every mutating command gets `-y`:
/// there is no terminal to answer a prompt, and stdin is closed so a prompt fails fast.
public enum SkillsCommand {
    static func scopeFlag(_ scope: SkillScope) -> [String] { scope.isGlobal ? ["-g"] : [] }

    public static func list(_ scope: SkillScope) -> [String] {
        ["list", "--json"] + scopeFlag(scope)
    }

    public static func check(_ scope: SkillScope) -> [String] {
        ["check", scope.isGlobal ? "-g" : "-p"]
    }

    public static func update(_ scope: SkillScope, names: [String] = []) -> [String] {
        ["update", scope.isGlobal ? "-g" : "-p", "-y"] + names
    }

    public static func remove(_ scope: SkillScope, names: [String]) -> [String] {
        ["remove"] + scopeFlag(scope) + ["-y"] + names
    }

    public static func add(source: String, skills: [String], agents: [String], scope: SkillScope, copy: Bool = false) -> [String] {
        var args = ["add", source] + scopeFlag(scope)
        for skill in skills { args += ["--skill", skill] }
        for agent in agents { args += ["--agent", agent] }
        if copy { args.append("--copy") }
        args.append("-y")
        return args
    }

    public static func listSource(_ source: String) -> [String] {
        ["add", source, "--list"]
    }

    public static func restore() -> [String] { ["install"] }

    public static func initSkill(name: String) -> [String] { ["init", name] }
}

public struct CLIResult: Sendable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
    public var succeeded: Bool { exitCode == 0 }

    /// The last few meaningful lines, for an error message.
    public var tail: String {
        let lines = TerminalText.lines(stderr + "\n" + stdout)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "│◇◆●■▲└┌ ")) }
            .filter { !$0.isEmpty }
        return lines.suffix(6).joined(separator: "\n")
    }
}

public enum CLIError: LocalizedError {
    case npxNotFound
    case failed(command: String, result: CLIResult)
    case badOutput(String)

    public var errorDescription: String? {
        switch self {
        case .npxNotFound:
            "Couldn't find npx. Install Node 22.20 or later, or set the npx path in Settings."
        case .failed(let command, let result):
            "\(command) failed (exit \(result.exitCode)).\n\(result.tail)"
        case .badOutput(let detail):
            "The skills CLI gave output SkillCabinet couldn't read: \(detail)"
        }
    }
}

/// Runs `npx -y <package> <args>` and streams cleaned output lines as they arrive.
public struct SkillsCLI: Sendable {
    public let npx: URL
    public let package: String
    public let environment: [String: String]

    public init(npx: URL, package: String = "skills", disableTelemetry: Bool = false,
                base: [String: String] = ProcessInfo.processInfo.environment) {
        self.npx = npx
        self.package = package
        self.environment = SkillsCLI.environment(npxFolder: npx.deletingLastPathComponent(), disableTelemetry: disableTelemetry, base: base)
    }

    /// The child's environment: ours, with Node's folder first on PATH, colour off, and
    /// the markers that make the CLI think an AI agent is driving it removed.
    static func environment(npxFolder: URL, disableTelemetry: Bool, base: [String: String]) -> [String: String] {
        let agentMarkers = ["AI_AGENT", "CLAUDE", "CODEX", "CURSOR", "GEMINI_CLI", "OPENCODE", "REPLIT",
                            "AUGMENT", "ANTIGRAVITY", "COPILOT_AGENT", "DEVIN", "COWORK"]
        var env = base.filter { key, _ in
            !agentMarkers.contains { key.hasPrefix($0) } && key != "CI" && key != "GITHUB_ACTIONS"
        }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let path = [npxFolder.path, "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.local/bin",
                    "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        env["PATH"] = path.joined(separator: ":")
        env["NO_COLOR"] = "1"
        env["FORCE_COLOR"] = "0"
        env["npm_config_yes"] = "true"
        if disableTelemetry { env["DO_NOT_TRACK"] = "1" }
        return env
    }

    public var displayPrefix: String { "npx skills" }

    public func run(_ args: [String], in directory: URL, onLine: @escaping @Sendable (String) -> Void = { _ in }) async throws -> CLIResult {
        try await ProcessRunner.run(
            executable: npx, arguments: ["-y", package] + args, directory: directory,
            environment: environment, onLine: onLine)
    }

    /// Runs a shell command (a pre/post hook) with the same environment.
    public func runShell(_ command: String, in directory: URL, onLine: @escaping @Sendable (String) -> Void = { _ in }) async throws -> CLIResult {
        try await ProcessRunner.run(
            executable: URL(fileURLWithPath: "/bin/zsh"), arguments: ["-c", command], directory: directory,
            environment: environment, onLine: onLine)
    }

    /// A folder with no `skills-lock.json` or `package.json` above it, so global commands
    /// never mistake where they run for a project.
    public static var neutralDirectory: URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("SkillCabinet-global", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    public static func directory(for scope: SkillScope) -> URL {
        scope.projectURL ?? neutralDirectory
    }
}

enum ProcessRunner {
    final class Collector: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        private var pending = Data()
        private let onLine: @Sendable (String) -> Void

        init(onLine: @escaping @Sendable (String) -> Void) { self.onLine = onLine }

        func append(_ chunk: Data) {
            lock.lock()
            data.append(chunk)
            pending.append(chunk)
            var lines: [String] = []
            while let newline = pending.firstIndex(of: 0x0A) {
                let lineData = pending[pending.startIndex..<newline]
                pending = Data(pending[(newline + 1)...])
                lines.append(String(decoding: lineData, as: UTF8.self))
            }
            lock.unlock()
            for line in lines { emit(line) }
        }

        func finish() -> String {
            lock.lock()
            let rest = pending
            pending = Data()
            let all = data
            lock.unlock()
            if !rest.isEmpty { emit(String(decoding: rest, as: UTF8.self)) }
            return String(decoding: all, as: UTF8.self)
        }

        private func emit(_ raw: String) {
            let line = TerminalText.clean(raw)
            if !line.trimmingCharacters(in: .whitespaces).isEmpty { onLine(line) }
        }
    }

    static func run(executable: URL, arguments: [String], directory: URL, environment: [String: String],
                    onLine: @escaping @Sendable (String) -> Void) async throws -> CLIResult {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.environment = environment
        process.standardInput = FileHandle.nullDevice

        let outPipe = Pipe(), errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        let out = Collector(onLine: onLine), err = Collector(onLine: onLine)
        outPipe.fileHandleForReading.readabilityHandler = { out.append($0.availableData) }
        errPipe.fileHandleForReading.readabilityHandler = { err.append($0.availableData) }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<CLIResult, Error>) in
                process.terminationHandler = { process in
                    outPipe.fileHandleForReading.readabilityHandler = nil
                    errPipe.fileHandleForReading.readabilityHandler = nil
                    out.append(outPipe.fileHandleForReading.readDataToEndOfFile())
                    err.append(errPipe.fileHandleForReading.readDataToEndOfFile())
                    continuation.resume(returning: CLIResult(
                        exitCode: process.terminationStatus, stdout: out.finish(), stderr: err.finish()))
                }
                do {
                    try process.run()
                } catch {
                    process.terminationHandler = nil
                    outPipe.fileHandleForReading.readabilityHandler = nil
                    errPipe.fileHandleForReading.readabilityHandler = nil
                    continuation.resume(throwing: error)
                }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }
}
