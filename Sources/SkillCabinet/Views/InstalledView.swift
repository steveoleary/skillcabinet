import SkillCabinetKit
import SwiftUI

struct InstalledView: View {
    @Environment(AppModel.self) private var model
    @State private var search = ""
    @State private var confirmRemove: [String] = []
    @State private var showInspector = true

    private var rows: [InstalledSkill] {
        guard !search.isEmpty else { return model.skills }
        return model.skills.filter {
            $0.name.localizedCaseInsensitiveContains(search)
                || ($0.source ?? "").localizedCaseInsensitiveContains(search)
                || ($0.summary ?? "").localizedCaseInsensitiveContains(search)
        }
    }

    private var selection: Set<String> { model.installedSelection }

    var body: some View {
        @Bindable var model = model
        Group {
            if model.skills.isEmpty {
                emptyState
            } else {
                table
            }
        }
        .searchable(text: $search, placement: .toolbar, prompt: "Filter skills")
        .inspector(isPresented: $showInspector) {
            inspector
                .inspectorColumnWidth(min: 300, ideal: 380, max: 600)
        }
        .toolbar {
            ToolbarItem {
                Button { showInspector.toggle() } label: { Label("Details", systemImage: "sidebar.trailing") }
            }
        }
        .removeConfirmation($confirmRemove, scope: model.scope)
    }

    private var table: some View {
        Table(rows, selection: Bindable(model).installedSelection) {
            TableColumn("Skill") { skill in
                HStack(spacing: 6) {
                    Text(skill.name).fontWeight(.medium)
                    SkillBadges(skill: skill, model: model)
                }
                .help(skill.summary ?? "")
            }
            .width(min: 140, ideal: 190)
            TableColumn("Description") { skill in
                Text(skill.summary ?? "").foregroundStyle(.secondary).lineLimit(1)
            }
            .width(min: 180, ideal: 360)
            TableColumn("Source") { skill in
                Text(skill.source ?? "—").foregroundStyle(.secondary).lineLimit(1)
            }
            .width(min: 100, ideal: 150)
            TableColumn("Agents") { skill in
                Text("\(skill.agents.count)").monospacedDigit().foregroundStyle(.secondary)
                    .help(skill.agents.joined(separator: ", "))
            }
            .width(56)
            TableColumn("Updated") { skill in
                Text(skill.lock?.updatedDate.map { $0.formatted(.relative(presentation: .named)) } ?? "—")
                    .foregroundStyle(.secondary)
            }
            .width(min: 80, ideal: 100)
        }
        .contextMenu(forSelectionType: String.self) { ids in
            SkillActions(model: model, names: Array(ids), confirmRemove: $confirmRemove)
        } primaryAction: { ids in
            if let name = ids.first, let file = model.skills.first(where: { $0.name == name })?.skillFile {
                NSWorkspace.shared.open(file)
            }
        }
        .overlay(alignment: .bottom) { loadErrorBanner }
    }

    @ViewBuilder private var inspector: some View {
        let chosen = model.skills.filter { selection.contains($0.name) }
        if chosen.count == 1, let skill = chosen.first {
            SkillDetailView(skill: skill, confirmRemove: $confirmRemove)
        } else if chosen.count > 1 {
            VStack(spacing: 14) {
                Text("\(chosen.count) skills selected").font(.title3.bold())
                HStack {
                    Button("Update") { model.update(chosen.map(\.name)) }
                    Button("Remove…", role: .destructive) { confirmRemove = chosen.map(\.name) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ContentUnavailableView("No Skill Selected", systemImage: "book.closed",
                                   description: Text("Pick a skill to see what it does and where it's linked."))
        }
    }

    @ViewBuilder private var emptyState: some View {
        if model.isLoading {
            ProgressView("Reading installed skills…").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = model.loadError {
            ContentUnavailableView {
                Label("Couldn't list skills", systemImage: "exclamationmark.triangle")
            } description: {
                Text(error)
            } actions: {
                Button("Try Again") { model.refresh() }
                SettingsLink { Text("Settings…") }
            }
        } else {
            ContentUnavailableView {
                Label("No Skills Here Yet", systemImage: "books.vertical")
            } description: {
                Text(model.scope.isGlobal
                     ? "Find skills in Discover, or add a source repo from the sidebar."
                     : "This project has no skills installed.")
            } actions: {
                Button("Discover Skills") { model.selection = .discover }
                if !model.scope.isGlobal,
                   let root = model.scope.projectURL,
                   FileManager.default.fileExists(atPath: root.appendingPathComponent("skills-lock.json").path) {
                    Button("Restore from skills-lock.json") { model.restoreProject() }
                }
            }
        }
    }

    @ViewBuilder private var loadErrorBanner: some View {
        if let error = model.loadError, !model.skills.isEmpty {
            Text(error).font(.callout).padding(8)
                .background(.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 6))
                .padding()
        }
    }
}

/// Takes the model directly: Table cells don't always get the environment (the source page crashed).
struct SkillBadges: View {
    let skill: InstalledSkill
    let model: AppModel

    var body: some View {
        if model.hasUpdate(skill) { Chip("update", color: .blue) }
        if model.hasLocalChanges(skill) { Chip("modified", color: .orange) }
        if skill.status == "untracked" { Chip("untracked", color: .gray) }
        if skill.isMissing { Chip("missing", color: .red) }
        if let renamed = skill.renamedFrom, renamed != skill.name { Chip("was \(renamed)", color: .purple) }
    }
}

struct Chip: View {
    let text: String
    let color: Color
    init(_ text: String, color: Color) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}

/// The menu items shared by the context menu and the detail pane.
struct SkillActions: View {
    let model: AppModel
    let names: [String]
    @Binding var confirmRemove: [String]

    var body: some View {
        let chosen = model.skills.filter { names.contains($0.name) }
        if !chosen.isEmpty {
            Button(chosen.count == 1 ? "Update" : "Update \(chosen.count) Skills") { model.update(chosen.map(\.name)) }
            if chosen.count == 1, let skill = chosen.first {
                Divider()
                if let file = skill.skillFile {
                    Button("Open SKILL.md") { NSWorkspace.shared.open(file) }
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                }
                if let web = skill.webURL {
                    Button("Open Source on GitHub") { NSWorkspace.shared.open(web) }
                }
                if let source = skill.source {
                    Button("Show Source \(source)") { model.selection = .source(source) }
                }
            }
            Divider()
            Button(chosen.count == 1 ? "Remove…" : "Remove \(chosen.count) Skills…", role: .destructive) {
                confirmRemove = chosen.map(\.name)
            }
        }
    }
}

extension View {
    /// Asks before `skills remove`, naming what goes and where.
    func removeConfirmation(_ names: Binding<[String]>, scope: SkillScope) -> some View {
        modifier(RemoveConfirmation(names: names, scope: scope))
    }
}

private struct RemoveConfirmation: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var names: [String]
    let scope: SkillScope

    func body(content: Content) -> some View {
        content.confirmationDialog(
            names.count == 1 ? "Remove \(names.first ?? "")?" : "Remove \(names.count) skills?",
            isPresented: Binding(get: { !names.isEmpty }, set: { if !$0 { names = [] } })
        ) {
            Button("Remove", role: .destructive) {
                model.remove(names)
                names = []
            }
        } message: {
            Text(scope.isGlobal
                 ? "Removes it from every agent it's linked into and from the global lock. You can add it again from its source."
                 : "Removes it from this project's agent folders and skills-lock.json.")
        }
    }
}
