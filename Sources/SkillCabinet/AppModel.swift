import AppKit
import Observation
import SkillCabinetKit
import SwiftUI

/// One run of the CLI (or a hook), kept for the Activity window.
@MainActor @Observable
final class Job: Identifiable {
    let id = UUID()
    let title: String
    let command: String
    let startedAt = Date()
    var lines: [String] = []
    var exitCode: Int32?
    var finishedAt: Date?
    var error: String?

    init(title: String, command: String) {
        self.title = title
        self.command = command
    }

    var isRunning: Bool { finishedAt == nil }
    var succeeded: Bool { exitCode == 0 && error == nil }
}

enum SidebarItem: Hashable {
    case installed
    case updates
    case discover
    case source(String)
    case agents
}

/// Settings, kept in UserDefaults so the Settings window's @AppStorage sees the same values.
enum Prefs {
    static let npxPath = "npxPath"
    static let package = "cliPackage"
    static let defaultAgents = "defaultAgents"
    static let disableTelemetry = "disableTelemetry"
    static let preHook = "preHook"
    static let postHook = "postHook"
    static let pinnedSources = "pinnedSources"
    static let recentProjects = "recentProjects"
    static let copyInstead = "copyInstead"
    static let checkOnOpen = "checkOnOpen"

    static func registerDefaults() {
        let loadout = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Projects/agent-loadout")
        let hasLoadout = FileManager.default.fileExists(atPath: loadout.path)
        UserDefaults.standard.register(defaults: [
            package: "skills",
            // Without -a the CLI links a skill into every agent it detects.
            defaultAgents: "claude-code codex",
            disableTelemetry: false,
            copyInstead: false,
            checkOnOpen: true,
            // Codex's explicit/auto choices live in each skill's agents/openai.yaml, which add
            // and update overwrite; agent-loadout saves and restores them (as topgrade does).
            preHook: hasLoadout ? #"uv run --directory "$HOME/Projects/agent-loadout" loadout skill-preferences capture"# : "",
            postHook: hasLoadout ? #"uv run --directory "$HOME/Projects/agent-loadout" loadout skill-preferences restore"# : "",
        ])
    }

    static var agents: [String] {
        (UserDefaults.standard.string(forKey: defaultAgents) ?? "")
            .split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
    }
}

@MainActor @Observable
final class AppModel {
    var scope: SkillScope = .global { didSet { if scope != oldValue { scopeChanged() } } }
    var selection: SidebarItem? = .installed

    var skills: [InstalledSkill] = []
    var installedSelection = Set<String>()
    var isLoading = false
    var loadError: String?

    var report: CheckReport?
    var lastChecked: Date?
    var isChecking = false

    /// `add <source> --list` results by source, fetched when a source page opens.
    var available: [String: [AvailableSkill]] = [:]
    var availableErrors: [String: String] = [:]
    var loadingSources: Set<String> = []

    var jobs: [Job] = []
    var busy: Job? { jobs.last(where: \.isRunning) }
    var alert: String?

    var pinnedSources: [String] = UserDefaults.standard.stringArray(forKey: Prefs.pinnedSources) ?? [] {
        didSet { UserDefaults.standard.set(pinnedSources, forKey: Prefs.pinnedSources) }
    }
    var recentProjects: [String] = UserDefaults.standard.stringArray(forKey: Prefs.recentProjects) ?? [] {
        didSet { UserDefaults.standard.set(recentProjects, forKey: Prefs.recentProjects) }
    }

    /// One CLI run at a time: the CLI takes a lock on the lock file anyway.
    private var queue: Task<Void, Never>?

    init() {
        Prefs.registerDefaults()
        // `open -a SkillCabinet --args -openSection discover` (or agents, updates, source:owner/repo).
        if let section = UserDefaults.standard.string(forKey: "openSection") {
            switch section {
            case "updates": selection = .updates
            case "discover": selection = .discover
            case "agents": selection = .agents
            case let s where s.hasPrefix("source:"): selection = .source(String(s.dropFirst(7)))
            default: break
            }
        }
        if let query = UserDefaults.standard.string(forKey: "openSearch") { discoverQuery = query }
        if let skill = UserDefaults.standard.string(forKey: "openSkill") { installedSelection = [skill] }
    }

    /// Kept here so the Discover search survives switching away and back.
    var discoverQuery = ""

    // MARK: Derived

    var sources: [String] {
        var seen = Set<String>()
        let fromSkills = skills.compactMap(\.source).filter { seen.insert($0).inserted }.sorted()
        return fromSkills + pinnedSources.filter { !seen.contains($0) }
    }

    func skills(from source: String) -> [InstalledSkill] { skills.filter { $0.source == source } }

    func hasUpdate(_ skill: InstalledSkill) -> Bool { report?.updates.contains(skill.name) ?? false }
    func hasLocalChanges(_ skill: InstalledSkill) -> Bool {
        skill.status == "modified" || (report?.localChanges.contains(skill.name) ?? false)
    }

    var updateCount: Int { report?.updates.count ?? 0 }

    func isInstalled(_ name: String) -> Bool { skills.contains { $0.name == name && !$0.isMissing } }

    // MARK: CLI plumbing

    func makeCLI() throws -> SkillsCLI {
        let defaults = UserDefaults.standard
        guard let npx = NodeLocator.findNpx(override: defaults.string(forKey: Prefs.npxPath)) else {
            throw CLIError.npxNotFound
        }
        return SkillsCLI(
            npx: npx, package: defaults.string(forKey: Prefs.package) ?? "skills",
            disableTelemetry: defaults.bool(forKey: Prefs.disableTelemetry))
    }

    /// Runs one command as a logged job. Throws when it fails.
    @discardableResult
    func run(_ title: String, _ args: [String], in scope: SkillScope? = nil, quiet: Bool = false) async throws -> CLIResult {
        let cli = try makeCLI()
        let job = Job(title: title, command: "npx skills " + args.map(Self.shellQuote).joined(separator: " "))
        if !quiet { jobs.append(job) }
        let result: CLIResult
        do {
            result = try await cli.run(args, in: SkillsCLI.directory(for: scope ?? self.scope)) { line in
                Task { @MainActor in job.lines.append(line) }
            }
        } catch {
            job.error = error.localizedDescription
            job.finishedAt = Date()
            throw error
        }
        job.exitCode = result.exitCode
        job.finishedAt = Date()
        if !result.succeeded {
            if quiet { jobs.append(job) }
            throw CLIError.failed(command: job.command, result: result)
        }
        return result
    }

    func runHook(_ key: String, label: String, scope: SkillScope) async {
        // The hooks look after the global stores; a project install doesn't touch them.
        guard scope.isGlobal else { return }
        let command = UserDefaults.standard.string(forKey: key)?.trimmingCharacters(in: .whitespaces) ?? ""
        guard !command.isEmpty, let cli = try? makeCLI() else { return }
        let job = Job(title: label, command: command)
        jobs.append(job)
        do {
            let result = try await cli.runShell(command, in: FileManager.default.homeDirectoryForCurrentUser) { line in
                Task { @MainActor in job.lines.append(line) }
            }
            job.exitCode = result.exitCode
        } catch {
            job.error = error.localizedDescription
        }
        job.finishedAt = Date()
    }

    /// Queues work behind whatever is running, so two installs never race.
    func enqueue(_ work: @escaping @MainActor () async -> Void) {
        let previous = queue
        queue = Task { @MainActor in
            await previous?.value
            await work()
        }
    }

    static func shellQuote(_ arg: String) -> String {
        arg.rangeOfCharacter(from: CharacterSet(charactersIn: " '\"*?$&;|<>()")) == nil
            ? arg : "'" + arg.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }

    // MARK: Reading

    func refresh() {
        enqueue { await self.load() }
    }

    /// First load: list, then (if the setting is on) a read-only update check.
    func start() {
        refresh()
        if UserDefaults.standard.bool(forKey: Prefs.checkOnOpen) { checkForUpdates() }
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        let scope = self.scope
        do {
            let result = try await run("List skills", SkillsCommand.list(scope), in: scope, quiet: true)
            var list = try InstalledSkill.decodeList(Data(result.stdout.utf8))
            let locks = LockFile.read(at: LockFile.url(for: scope))
            for index in list.indices {
                list[index].lock = locks[list[index].name]
                if let path = list[index].path { list[index].summary = SkillFile.summary(at: path) }
            }
            guard scope == self.scope else { return }
            skills = list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            loadError = nil
        } catch {
            guard scope == self.scope else { return }
            loadError = error.localizedDescription
        }
    }

    func checkForUpdates() {
        enqueue {
            self.isChecking = true
            defer { self.isChecking = false }
            let scope = self.scope
            do {
                // check exits 1 when something has an update, so read the output either way.
                let result: CLIResult
                do {
                    result = try await self.run("Check for updates", SkillsCommand.check(scope), in: scope)
                } catch CLIError.failed(_, let failed) {
                    result = failed
                }
                guard scope == self.scope else { return }
                self.report = CheckReport.parse(result.stdout + "\n" + result.stderr)
                self.lastChecked = Date()
            } catch {
                self.alert = error.localizedDescription
            }
        }
    }

    func loadAvailable(_ source: String, force: Bool = false) {
        guard force || (available[source] == nil && !loadingSources.contains(source)) else { return }
        loadingSources.insert(source)
        enqueue {
            defer { self.loadingSources.remove(source) }
            do {
                let result = try await self.run("List \(source)", SkillsCommand.listSource(source), in: .global)
                let list = AvailableSkillsParser.parse(result.stdout + "\n" + result.stderr)
                self.available[source] = list
                self.availableErrors[source] = list.isEmpty ? "No skills found in \(source)." : nil
            } catch {
                self.availableErrors[source] = error.localizedDescription
            }
        }
    }

    // MARK: Changing

    /// `skills add` from a folder inside a skills store has emptied that folder before, so refuse it.
    static func isInsideSkillsStore(_ source: String) -> Bool {
        let path = (source as NSString).expandingTildeInPath
        guard path.hasPrefix("/") else { return false }
        let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let stores = [".agents/skills", ".claude/skills", ".codex/skills"].map { "\(home)/\($0)" }
            + AgentCatalog.all.compactMap { $0.globalSkillsFolder?.path }
        return stores.contains { resolved == $0 || resolved.hasPrefix($0 + "/") }
            || resolved.contains("/.agents/skills") || resolved.contains("/.claude/skills")
    }

    func install(source: String, skills names: [String], agents: [String]? = nil) {
        guard !names.isEmpty else { return }
        if Self.isInsideSkillsStore(source) {
            alert = "\(source) is inside an installed-skills folder. Adding from there can empty it; add from the skill's repo instead."
            return
        }
        let scope = self.scope
        let agents = agents ?? Prefs.agents
        let copy = UserDefaults.standard.bool(forKey: Prefs.copyInstead)
        enqueue {
            await self.runHook(Prefs.preHook, label: "Save Codex skill preferences", scope: scope)
            do {
                let label = names.count == 1 ? "Install \(names[0])" : "Install \(names.count) skills from \(source)"
                try await self.run(label, SkillsCommand.add(source: source, skills: names, agents: agents, scope: scope, copy: copy), in: scope)
            } catch {
                self.alert = error.localizedDescription
            }
            await self.runHook(Prefs.postHook, label: "Restore Codex skill preferences", scope: scope)
            if !self.pinnedSources.contains(source) && !self.sources.contains(source) { self.pinnedSources.append(source) }
            await self.load()
        }
    }

    func update(_ names: [String]) {
        let scope = self.scope
        enqueue {
            await self.runHook(Prefs.preHook, label: "Save Codex skill preferences", scope: scope)
            do {
                let label = names.isEmpty ? "Update all skills" : names.count == 1 ? "Update \(names[0])" : "Update \(names.count) skills"
                try await self.run(label, SkillsCommand.update(scope, names: names), in: scope)
                if var report = self.report {
                    report.updates.removeAll { names.isEmpty || names.contains($0) }
                    self.report = report
                }
            } catch {
                self.alert = error.localizedDescription
            }
            await self.runHook(Prefs.postHook, label: "Restore Codex skill preferences", scope: scope)
            await self.load()
        }
    }

    func remove(_ names: [String]) {
        guard !names.isEmpty else { return }
        let scope = self.scope
        enqueue {
            do {
                let label = names.count == 1 ? "Remove \(names[0])" : "Remove \(names.count) skills"
                try await self.run(label, SkillsCommand.remove(scope, names: names), in: scope)
            } catch {
                self.alert = error.localizedDescription
            }
            await self.load()
        }
    }

    func restoreProject() {
        guard !scope.isGlobal else { return }
        let scope = self.scope
        enqueue {
            do {
                try await self.run("Restore from skills-lock.json", SkillsCommand.restore(), in: scope)
            } catch {
                self.alert = error.localizedDescription
            }
            await self.load()
        }
    }

    // MARK: Sources and projects

    func addSource(_ raw: String) -> String? {
        let source = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else { return nil }
        if Self.isInsideSkillsStore(source) {
            alert = "\(source) is inside an installed-skills folder. Add the skill's repo (owner/repo) or its working copy instead."
            return nil
        }
        if !sources.contains(source) { pinnedSources.append(source) }
        selection = .source(source)
        loadAvailable(source)
        return source
    }

    func unpin(_ source: String) {
        pinnedSources.removeAll { $0 == source }
        if selection == .source(source) { selection = .installed }
    }

    func openProject(_ url: URL) {
        recentProjects.removeAll { $0 == url.path }
        recentProjects.insert(url.path, at: 0)
        recentProjects = Array(recentProjects.prefix(8))
        scope = .project(url)
    }

    func chooseProject() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Use Project"
        panel.message = "Choose a project folder to manage its skills (skills-lock.json)"
        if panel.runModal() == .OK, let url = panel.url { openProject(url) }
    }

    private func scopeChanged() {
        skills = []
        report = nil
        lastChecked = nil
        refresh()
    }
}
