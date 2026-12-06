import SkillCabinetKit
import SwiftUI

/// Everything one source offers, with what's installed ticked: the CLI's picker, as a window.
struct SourceView: View {
    @Environment(AppModel.self) private var model
    let source: String
    @State private var selection = Set<String>()
    @State private var filter = ""
    @State private var confirmRemove: [String] = []

    private struct Row: Identifiable {
        let id: String
        let summary: String
        let group: String?
        let installed: InstalledSkill?
        let listed: Bool
    }

    private var rows: [Row] {
        let installed = model.skills(from: source)
        var rows = (model.available[source] ?? []).map { skill in
            Row(id: skill.name, summary: skill.summary, group: skill.group,
                installed: installed.first { $0.name == skill.name || $0.renamedFrom == skill.name }, listed: true)
        }
        // Installed from this source but no longer offered by it (moved or deleted upstream).
        let offered = Set(rows.map(\.id))
        for skill in installed where !offered.contains(skill.name) && !offered.contains(skill.renamedFrom ?? "") {
            rows.append(Row(id: skill.name, summary: skill.summary ?? "", group: nil, installed: skill,
                            listed: model.available[source] == nil))
        }
        guard !filter.isEmpty else { return rows }
        return rows.filter { $0.id.localizedCaseInsensitiveContains(filter) || $0.summary.localizedCaseInsensitiveContains(filter) }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
        }
        .navigationTitle(source)
        .searchable(text: $filter, placement: .toolbar, prompt: "Filter \(source)")
        .onAppear { model.loadAvailable(source) }
        .removeConfirmation($confirmRemove, scope: model.scope)
    }

    private var header: some View {
        let all = rows
        let picked = all.filter { selection.contains($0.id) }
        let toInstall = picked.filter { $0.installed == nil }.map(\.id)
        let toRemove = picked.compactMap { $0.installed?.name }
        let installedCount = all.filter { $0.installed != nil }.count
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(source).font(.title3.bold())
                    if let url = githubURL(source) {
                        Link(destination: url) { Image(systemName: "arrow.up.right.square") }
                            .help("Open on GitHub")
                    }
                }
                Text(model.available[source] == nil
                     ? "\(installedCount) installed"
                     : "\(installedCount) of \(model.available[source]?.count ?? 0) installed · new installs go to \(Prefs.agents.joined(separator: ", "))")
                    .foregroundStyle(.secondary).font(.callout)
            }
            Spacer()
            if model.loadingSources.contains(source) { ProgressView().controlSize(.small) }
            Button { model.loadAvailable(source, force: true) } label: { Label("Reload", systemImage: "arrow.clockwise") }
                .help("Fetch the source again to see what it offers now")
                .disabled(model.loadingSources.contains(source))
            if !toRemove.isEmpty {
                Button("Remove \(toRemove.count)…", role: .destructive) { confirmRemove = toRemove }
            }
            Button(toInstall.isEmpty ? "Install" : "Install \(toInstall.count)") {
                model.install(source: source, skills: toInstall)
                selection = []
            }
            .buttonStyle(.borderedProminent)
            .disabled(toInstall.isEmpty)
        }
        .padding(12)
    }

    @ViewBuilder private var content: some View {
        if model.available[source] == nil, model.loadingSources.contains(source), model.skills(from: source).isEmpty {
            ProgressView("Fetching \(source)…").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = model.availableErrors[source], model.available[source]?.isEmpty ?? true, model.skills(from: source).isEmpty {
            ContentUnavailableView {
                Label("Couldn't read \(source)", systemImage: "exclamationmark.triangle")
            } description: {
                Text(error)
            } actions: {
                Button("Try Again") { model.loadAvailable(source, force: true) }
            }
        } else {
            let hasGroups = rows.contains { $0.group != nil }
            Table(rows, selection: $selection) {
                TableColumn("") { row in
                    if row.installed != nil {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).help("Installed")
                    } else {
                        Image(systemName: "circle").foregroundStyle(.tertiary)
                    }
                }
                .width(22)
                TableColumn("Skill") { row in
                    HStack(spacing: 6) {
                        Text(row.id).fontWeight(.medium)
                        if let skill = row.installed { SkillBadges(skill: skill, model: model) }
                        if !row.listed { Chip("not in source", color: .orange) }
                        if hasGroups, let group = row.group { Chip(group, color: .secondary) }
                    }
                }
                .width(min: 150, ideal: 220, max: 320)
                TableColumn("What it does") { row in
                    Text(row.summary).foregroundStyle(.secondary).lineLimit(2).help(row.summary)
                }
                TableColumn("") { row in
                    if let skill = row.installed {
                        Button("Remove…") { confirmRemove = [skill.name] }
                            .buttonStyle(.borderless)
                    } else {
                        Button("Install") { model.install(source: source, skills: [row.id]) }
                            .buttonStyle(.borderless)
                    }
                }
                .width(70)
            }
            .contextMenu(forSelectionType: String.self) { ids in
                let installed = rows.filter { ids.contains($0.id) }.compactMap(\.installed)
                let notInstalled = rows.filter { ids.contains($0.id) && $0.installed == nil }.map(\.id)
                if !notInstalled.isEmpty {
                    Button(notInstalled.count == 1 ? "Install" : "Install \(notInstalled.count)") {
                        model.install(source: source, skills: notInstalled)
                    }
                }
                if !installed.isEmpty {
                    SkillActions(model: model, names: installed.map(\.name), confirmRemove: $confirmRemove)
                }
            }
        }
    }
}
