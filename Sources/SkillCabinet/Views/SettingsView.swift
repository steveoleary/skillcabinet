import SkillCabinetKit
import SwiftUI

struct SettingsView: View {
    @AppStorage(Prefs.npxPath) private var npxPath = ""
    @AppStorage(Prefs.package) private var package = "skills"
    @AppStorage(Prefs.defaultAgents) private var defaultAgents = "claude-code codex"
    @AppStorage(Prefs.copyInstead) private var copyInstead = false
    @AppStorage(Prefs.checkOnOpen) private var checkOnOpen = true
    @AppStorage(Prefs.disableTelemetry) private var disableTelemetry = false
    @AppStorage(Prefs.preHook) private var preHook = ""
    @AppStorage(Prefs.postHook) private var postHook = ""

    var body: some View {
        Form {
            Section("Skills CLI") {
                TextField("npx", text: $npxPath, prompt: Text(NodeLocator.findNpx()?.path ?? "not found"))
                Text(detected).font(.caption).foregroundStyle(.secondary)
                TextField("Package", text: $package, prompt: Text("skills"))
                Toggle("Check for updates when SkillCabinet opens", isOn: $checkOnOpen)
                Text("What runs is `npx -y <package> …`. Use skills@latest to always fetch the newest CLI, or pin a version like skills@1.10.1.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Installing") {
                TextField("Agents", text: $defaultAgents, prompt: Text("claude-code codex"))
                Text("--agent ids for new installs, space-separated. Without any the CLI links into every agent it detects. Known: \(knownSummary)")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Copy files instead of symlinking (--copy)", isOn: $copyInstead)
                Toggle("Turn off telemetry (DO_NOT_TRACK=1)", isOn: $disableTelemetry)
                Text("This also skips the skills.sh security audit the CLI runs before installing from public GitHub repos.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Around installs and updates") {
                TextField("Before", text: $preHook, prompt: Text("shell command, optional"))
                TextField("After", text: $postHook, prompt: Text("shell command, optional"))
                Text("Run with zsh before and after every install or update. An update overwrites each skill's agents/openai.yaml, so these save and put back Codex's explicit/auto choices, as topgrade does.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 560)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var detected: String {
        if let npx = NodeLocator.findNpx(override: npxPath) {
            return npxPath.isEmpty ? "Found \(npx.path)" : "Using \(npx.path)"
        }
        return npxPath.isEmpty ? "No npx found. Install Node 22.20 or later." : "Nothing runnable at that path."
    }

    private var knownSummary: String {
        let ids = defaultAgents.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
        let unknown = ids.filter { AgentCatalog.info(id: $0) == nil }
        let known = ids.compactMap { AgentCatalog.info(id: $0)?.name }
        var text = known.isEmpty ? "none" : known.joined(separator: ", ")
        if !unknown.isEmpty { text += ". Not an agent the CLI knows: \(unknown.joined(separator: ", "))" }
        return text
    }
}
