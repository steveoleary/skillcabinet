import SkillCabinetKit
import SwiftUI

/// Which agents the CLI will link skills into on this Mac, and how many each has.
struct AgentsView: View {
    @Environment(AppModel.self) private var model
    @State private var showAll = false
    @AppStorage(Prefs.defaultAgents) private var defaultAgents = "claude-code codex"

    private struct Row: Identifiable {
        let info: AgentInfo
        let homeExists: Bool
        let skillCount: Int
        var id: String { info.id }
    }

    private var rows: [Row] {
        let fm = FileManager.default
        let counts = Dictionary(model.skills.flatMap(\.agents).map { ($0, 1) }, uniquingKeysWith: +)
        return AgentCatalog.all.map { info in
            Row(info: info,
                homeExists: info.homeFolder.map { fm.fileExists(atPath: $0.path) } ?? false,
                skillCount: counts[info.name] ?? 0)
        }
        .filter { showAll || $0.homeExists || $0.skillCount > 0 || isDefault($0.info.id) }
        .sorted { (isDefault($0.id) ? 0 : 1, -$0.skillCount, $0.info.name) < (isDefault($1.id) ? 0 : 1, -$1.skillCount, $1.info.name) }
    }

    private func isDefault(_ id: String) -> Bool { Prefs.agents.contains(id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Agents").font(.title3.bold())
                Text("New installs go to the starred agents (change them in Settings). `skills update` re-links a changed skill into every agent whose home folder exists, which is why a skill can end up in dozens: the fix is removing the home folders of agents you don't use.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 760, alignment: .leading)
                Toggle("Show all \(AgentCatalog.all.count) agents the CLI knows", isOn: $showAll)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            Divider()
            Table(rows) {
                TableColumn("") { row in
                    Button {
                        toggleDefault(row.info.id)
                    } label: {
                        Image(systemName: isDefault(row.info.id) ? "star.fill" : "star")
                            .foregroundStyle(isDefault(row.info.id) ? .yellow : .secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("Install new skills to this agent")
                }
                .width(24)
                TableColumn("Agent") { row in Text(row.info.name).fontWeight(isDefault(row.info.id) ? .semibold : .regular) }
                TableColumn("--agent") { row in Text(row.info.id).monospaced().foregroundStyle(.secondary) }
                TableColumn("Skills folder") { row in
                    if let folder = row.info.globalSkillsFolder {
                        Button(row.info.globalPath ?? "") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
                            .buttonStyle(.link)
                            .disabled(!FileManager.default.fileExists(atPath: folder.path))
                    } else {
                        Text("project only").foregroundStyle(.tertiary)
                    }
                }
                TableColumn("Home on this Mac") { row in
                    Text(row.homeExists ? "yes" : "no").foregroundStyle(row.homeExists ? .primary : .tertiary)
                }
                .width(110)
                TableColumn("Skills") { row in
                    Text("\(row.skillCount)").monospacedDigit()
                }
                .width(50)
            }
        }
        .navigationTitle("Agents")
    }

    private func toggleDefault(_ id: String) {
        var list = Prefs.agents
        if let index = list.firstIndex(of: id) { list.remove(at: index) } else { list.append(id) }
        defaultAgents = list.joined(separator: " ")
    }
}
