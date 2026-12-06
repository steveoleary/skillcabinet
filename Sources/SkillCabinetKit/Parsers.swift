import Foundation

/// Turns the CLI's terminal output into plain lines. The CLI draws spinners with
/// `ESC[1G ESC[J` (back to column 1, clear) between frames, so those count as a carriage
/// return and only the last frame of a line survives.
public enum TerminalText {
    public static func clean(_ raw: String) -> String {
        var text = raw.replacingOccurrences(of: "\u{1B}[1G", with: "\r")
        text = text.replacingOccurrences(of: "\u{1B}[G", with: "\r")
        text = text.replacingOccurrences(
            of: "\u{1B}\\][^\u{07}\u{1B}]*(\u{07}|\u{1B}\\\\)", with: "", options: .regularExpression)
        text = text.replacingOccurrences(
            of: "\u{1B}\\[[0-9;?]*[ -/]*[@-~]", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "\r\n", with: "\n")
        return text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { line -> String in
                let frames = line.split(separator: "\r", omittingEmptySubsequences: true)
                return String(frames.last ?? "")
            }
            .joined(separator: "\n")
    }

    public static func lines(_ raw: String) -> [String] {
        clean(raw).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }
}

/// What `skills check` reported.
public struct CheckReport: Equatable, Sendable {
    public var updates: [String] = []
    public var localChanges: [String] = []
    /// Skills a tracked source has that are not installed: source to count.
    public var newSkills: [String: Int] = [:]
    public var allUpToDate = false

    public init() {}

    public static func parse(_ output: String) -> CheckReport {
        var report = CheckReport()
        for raw in TerminalText.lines(output) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if let name = line.between(prefix: "↑ ", suffix: " has an update") {
                report.updates.append(name)
            } else if let name = line.between(prefix: "✎ ", suffix: " has local changes") {
                report.localChanges.append(name)
            } else if let match = line.firstMatch(of: #/^(\d+) new skills? available from (\S+?):/#) {
                report.newSkills[String(match.2)] = Int(match.1) ?? 0
            } else if line.contains("are up to date") || line.contains("is up to date") {
                report.allUpToDate = true
            }
        }
        return report
    }
}

/// Reads `skills add <source> --list`: after "Available Skills", each skill is
/// `│    name` then `│      description`; a plugin group heading is a bare line.
public enum AvailableSkillsParser {
    public static func parse(_ output: String) -> [AvailableSkill] {
        var skills: [AvailableSkill] = []
        var started = false
        var group: String?
        var name: String?
        var summary: [String] = []

        func flush() {
            if let name {
                skills.append(AvailableSkill(name: name, summary: summary.joined(separator: " "), group: group))
            }
            name = nil
            summary = []
        }

        for line in TerminalText.lines(output) {
            if !started {
                if line.contains("Available Skills") { started = true }
                continue
            }
            if line.hasPrefix("└") { break }
            if line.hasPrefix("│") {
                let body = line.dropFirst()
                let indent = body.prefix { $0 == " " }.count
                let text = body.trimmingCharacters(in: .whitespaces)
                guard !text.isEmpty else { continue }
                if indent >= 6, name != nil {
                    summary.append(text)
                } else if indent >= 3 {
                    flush()
                    name = text
                }
            } else {
                let text = line.trimmingCharacters(in: .whitespaces)
                guard !text.isEmpty else { continue }
                flush()
                group = text == "General" ? nil : text
            }
        }
        flush()
        return skills
    }
}

/// Just enough YAML frontmatter reading for SKILL.md: top-level `key: value` pairs,
/// quoted values, block scalars (`>`, `|`) and plain values continued on indented lines.
public enum Frontmatter {
    public static func parse(_ text: String) -> [String: String] {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map {
            String($0).trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
        }
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---" else { return [:] }

        var values: [String: String] = [:]
        var key: String?
        var parts: [String] = []
        var folded = true

        func flush() {
            guard let key else { return }
            let joined = folded ? parts.joined(separator: " ") : parts.joined(separator: "\n")
            values[key] = unquote(joined.trimmingCharacters(in: .whitespaces))
        }

        for line in lines.dropFirst() {
            if line.trimmingCharacters(in: .whitespaces) == "---" { break }
            let indented = line.first == " " || line.first == "\t"
            if !indented, let colon = line.firstIndex(of: ":") {
                flush()
                key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
                let rest = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                parts = []
                folded = true
                if rest.hasPrefix("|") {
                    folded = false
                } else if rest.hasPrefix(">") {
                    folded = true
                } else if !rest.isEmpty {
                    parts.append(rest)
                }
            } else if key != nil {
                let text = line.trimmingCharacters(in: .whitespaces)
                if !text.isEmpty { parts.append(text) }
            }
        }
        flush()
        return values
    }

    /// The text after the closing `---`.
    public static func body(_ text: String) -> String {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---",
              let end = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" })
        else { return text }
        return lines[(end + 1)...].joined(separator: "\n").trimmingCharacters(in: .newlines)
    }

    /// Joins hard-wrapped lines into paragraphs so they wrap to the window, leaving
    /// headings, lists, tables, quotes and fenced code as they are.
    public static func reflow(_ markdown: String) -> String {
        var out: [String] = []
        var paragraph: [String] = []
        var inFence = false

        func flush() {
            if !paragraph.isEmpty { out.append(paragraph.joined(separator: " ")) }
            paragraph = []
        }

        for line in markdown.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                flush()
                inFence.toggle()
                out.append(line)
                continue
            }
            if inFence { out.append(line); continue }
            let structural = trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed.hasPrefix("|") || trimmed.hasPrefix(">")
                || trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ")
                || trimmed.firstMatch(of: #/^\d+[.)] /#) != nil || line.hasPrefix("    ") || line.hasPrefix("\t")
            if structural {
                flush()
                out.append(line)
            } else if paragraph.isEmpty, let last = out.last, isListItem(last), line.hasPrefix(" ") {
                out[out.count - 1] = last + " " + trimmed
            } else {
                paragraph.append(trimmed)
            }
        }
        flush()
        return out.joined(separator: "\n")
    }

    static func isListItem(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.firstMatch(of: #/^\d+[.)] /#) != nil
    }

    static func unquote(_ value: String) -> String {
        guard value.count >= 2, let first = value.first, first == value.last, first == "\"" || first == "'" else {
            return value
        }
        let inner = String(value.dropFirst().dropLast())
        return first == "\"" ? inner.replacingOccurrences(of: "\\\"", with: "\"") : inner.replacingOccurrences(of: "''", with: "'")
    }
}

extension String {
    func between(prefix: String, suffix: String) -> String? {
        guard hasPrefix(prefix), hasSuffix(suffix), count > prefix.count + suffix.count else { return nil }
        return String(dropFirst(prefix.count).dropLast(suffix.count))
    }
}
