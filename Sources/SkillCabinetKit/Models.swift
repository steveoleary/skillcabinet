import Foundation

/// Where a command acts: the user-wide install (`-g`) or one project folder.
public enum SkillScope: Hashable, Sendable {
    case global
    case project(URL)

    public var isGlobal: Bool { if case .global = self { true } else { false } }

    public var title: String {
        switch self {
        case .global: "Global"
        case .project(let url): url.lastPathComponent
        }
    }

    public var projectURL: URL? {
        if case .project(let url) = self { url } else { nil }
    }
}

/// One row of `skills list --json`.
public struct InstalledSkill: Identifiable, Hashable, Sendable, Decodable {
    public var id: String { name }

    public let name: String
    public let path: String?
    public let scope: String
    /// Agent display names, as the CLI prints them ("Claude Code").
    public let agents: [String]
    public let source: String?
    public let sourceUrl: String?
    public let sourceType: String?
    public let renamedFrom: String?
    /// `tracked`, `modified`, `untracked` or `missing` for project skills; global skills may have none.
    public let status: String?

    // Filled in after decoding, from SKILL.md and the lock file.
    public var summary: String?
    public var lock: LockEntry?

    enum CodingKeys: String, CodingKey {
        case name, path, scope, agents, source, sourceUrl, sourceType, renamedFrom, status
    }

    public init(
        name: String, path: String?, scope: String, agents: [String], source: String?,
        sourceUrl: String? = nil, sourceType: String? = nil, renamedFrom: String? = nil,
        status: String? = nil, summary: String? = nil, lock: LockEntry? = nil
    ) {
        self.name = name
        self.path = path
        self.scope = scope
        self.agents = agents
        self.source = source
        self.sourceUrl = sourceUrl
        self.sourceType = sourceType
        self.renamedFrom = renamedFrom
        self.status = status
        self.summary = summary
        self.lock = lock
    }

    public var isMissing: Bool { status == "missing" }

    /// The SKILL.md on disk, if the skill is installed.
    public var skillFile: URL? {
        guard let path else { return nil }
        return URL(fileURLWithPath: path).appendingPathComponent("SKILL.md")
    }

    /// A browser link to where the skill came from, when the source is a GitHub repo.
    public var webURL: URL? {
        guard let source, sourceType == "github" else { return nil }
        var string = "https://github.com/\(source)"
        if let skillPath = lock?.skillPath {
            let folder = (skillPath as NSString).deletingLastPathComponent
            string += "/tree/\(lock?.ref ?? "HEAD")/\(folder)"
        }
        return URL(string: string)
    }

    public static func decodeList(_ data: Data) throws -> [InstalledSkill] {
        try JSONDecoder().decode([InstalledSkill].self, from: data)
    }
}

/// An entry of the global lock (`~/.agents/.skill-lock.json`) or a project's `skills-lock.json`.
/// Every field is optional: the two files differ and older versions leave fields out.
public struct LockEntry: Hashable, Sendable, Decodable {
    public let source: String?
    public let sourceType: String?
    public let sourceUrl: String?
    public let ref: String?
    public let commit: String?
    public let skillPath: String?
    public let skillName: String?
    public let installedAt: String?
    public let updatedAt: String?

    public init(
        source: String? = nil, sourceType: String? = nil, sourceUrl: String? = nil, ref: String? = nil,
        commit: String? = nil, skillPath: String? = nil, skillName: String? = nil,
        installedAt: String? = nil, updatedAt: String? = nil
    ) {
        self.source = source
        self.sourceType = sourceType
        self.sourceUrl = sourceUrl
        self.ref = ref
        self.commit = commit
        self.skillPath = skillPath
        self.skillName = skillName
        self.installedAt = installedAt
        self.updatedAt = updatedAt
    }

    public var installedDate: Date? { installedAt.flatMap(LockEntry.parseDate) }
    public var updatedDate: Date? { updatedAt.flatMap(LockEntry.parseDate) }

    static func parseDate(_ string: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFraction.date(from: string) { return date }
        return ISO8601DateFormatter().date(from: string)
    }
}

public enum LockFile {
    struct File: Decodable {
        let skills: [String: LockEntry]?
    }

    /// The global lock: `$XDG_STATE_HOME/skills/.skill-lock.json`, else `~/.agents/.skill-lock.json`.
    public static func globalURL(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        if let state = environment["XDG_STATE_HOME"], !state.isEmpty {
            return URL(fileURLWithPath: state).appendingPathComponent("skills/.skill-lock.json")
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".agents/.skill-lock.json")
    }

    public static func url(for scope: SkillScope) -> URL {
        switch scope {
        case .global: globalURL()
        case .project(let root): root.appendingPathComponent("skills-lock.json")
        }
    }

    /// Entries by skill name; empty when the file is missing or unreadable.
    public static func read(at url: URL) -> [String: LockEntry] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        return parse(data)
    }

    public static func parse(_ data: Data) -> [String: LockEntry] {
        (try? JSONDecoder().decode(File.self, from: data))?.skills ?? [:]
    }
}

/// A skill a source offers, from `skills add <source> --list`.
public struct AvailableSkill: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public let name: String
    public let summary: String
    /// The plugin group heading it was listed under, if the source groups its skills.
    public let group: String?

    public init(name: String, summary: String, group: String? = nil) {
        self.name = name
        self.summary = summary
        self.group = group
    }
}

/// A hit from the skills.sh search API (what `skills find` shows).
public struct SearchHit: Identifiable, Hashable, Sendable, Decodable {
    public let id: String
    public let source: String
    public let skillId: String?
    public let name: String
    public let installs: Int

    /// The name to pass to `--skill`: the id's last component, which the CLI matches on.
    public var skillName: String { skillId ?? String(id.split(separator: "/").last ?? Substring(name)) }

    public var installsLabel: String {
        switch installs {
        case 1_000_000...: String(format: "%.1fM", Double(installs) / 1_000_000).replacingOccurrences(of: ".0M", with: "M")
        case 1_000...: String(format: "%.1fK", Double(installs) / 1_000).replacingOccurrences(of: ".0K", with: "K")
        default: "\(installs)"
        }
    }
}

public struct AgentInfo: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let projectPath: String
    /// `~/...` path, or nil for project-only agents.
    public let globalPath: String?

    public init(id: String, name: String, projectPath: String, globalPath: String?) {
        self.id = id
        self.name = name
        self.projectPath = projectPath
        self.globalPath = globalPath
    }

    /// The agent's home folder (the parent of its global skills folder), expanded.
    public var homeFolder: URL? {
        guard let globalPath else { return nil }
        let expanded = (globalPath as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded).deletingLastPathComponent()
    }

    public var globalSkillsFolder: URL? {
        globalPath.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
    }
}

public enum AgentCatalog {
    public static func info(id: String) -> AgentInfo? { all.first { $0.id == id } }
    public static func info(displayName: String) -> AgentInfo? { all.first { $0.name == displayName } }
}
