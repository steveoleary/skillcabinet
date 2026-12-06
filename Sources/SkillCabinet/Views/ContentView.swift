import SkillCabinetKit
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var addingSource = false

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            Sidebar(addingSource: $addingSource)
                .navigationSplitViewColumnWidth(min: 200, ideal: 230)
        } detail: {
            detail
        }
        .navigationTitle(model.scope.isGlobal ? "Global Skills" : model.scope.title)
        .navigationSubtitle(model.scope.projectURL.map { ($0.path as NSString).abbreviatingWithTildeInPath } ?? "~/.agents/skills")
        .toolbar {
            ToolbarItem(placement: .navigation) { ScopeMenu() }
            ToolbarItemGroup(placement: .primaryAction) {
                ActivityIndicator()
                Button { model.checkForUpdates() } label: {
                    Label("Check for Updates", systemImage: "arrow.triangle.2.circlepath")
                }
                .help("Ask the CLI whether any installed skill has changed upstream (⌘U)")
                .disabled(model.isChecking)
                Button { model.refresh() } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                    .help("Re-read installed skills (⌘R)")
            }
        }
        .sheet(isPresented: $addingSource) { AddSourceSheet() }
        .alert("Something went wrong", isPresented: Binding(get: { model.alert != nil }, set: { if !$0 { model.alert = nil } })) {
            Button("Show Activity") { openWindow(id: "activity") }
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.alert ?? "")
        }
    }

    @ViewBuilder private var detail: some View {
        switch model.selection ?? .installed {
        case .installed: InstalledView()
        case .updates: UpdatesView()
        case .discover: DiscoverView()
        case .agents: AgentsView()
        case .source(let source): SourceView(source: source).id(source)
        }
    }
}

struct Sidebar: View {
    @Environment(AppModel.self) private var model
    @Binding var addingSource: Bool

    var body: some View {
        @Bindable var model = model
        List(selection: $model.selection) {
            Section("Skills") {
                Label("Installed", systemImage: "books.vertical")
                    .badge(model.skills.count)
                    .tag(SidebarItem.installed)
                Label("Updates", systemImage: "arrow.down.circle")
                    .badge(model.updateCount)
                    .tag(SidebarItem.updates)
                Label("Discover", systemImage: "sparkle.magnifyingglass")
                    .tag(SidebarItem.discover)
                Label("Agents", systemImage: "person.2")
                    .tag(SidebarItem.agents)
            }
            Section("Sources") {
                ForEach(model.sources, id: \.self) { source in
                    Label(source, systemImage: "shippingbox")
                        .badge(model.skills(from: source).count)
                        .tag(SidebarItem.source(source))
                        .contextMenu {
                            if let url = githubURL(source) {
                                Button("Open on GitHub") { NSWorkspace.shared.open(url) }
                            }
                            if model.pinnedSources.contains(source) {
                                Button("Remove from Sidebar") { model.unpin(source) }
                            }
                        }
                }
                Button { addingSource = true } label: {
                    Label("Add Source…", systemImage: "plus")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .listStyle(.sidebar)
    }
}

struct ScopeMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Menu {
            Button { model.scope = .global } label: {
                Label("Global (~/.agents/skills)", systemImage: model.scope.isGlobal ? "checkmark" : "globe")
            }
            if !model.recentProjects.isEmpty {
                Section("Projects") {
                    ForEach(model.recentProjects, id: \.self) { path in
                        let url = URL(fileURLWithPath: path)
                        Button { model.openProject(url) } label: {
                            Label((path as NSString).abbreviatingWithTildeInPath,
                                  systemImage: model.scope.projectURL?.path == path ? "checkmark" : "folder")
                        }
                    }
                }
            }
            Divider()
            Button("Open Project…") { model.chooseProject() }
        } label: {
            Label(model.scope.title, systemImage: model.scope.isGlobal ? "globe" : "folder")
                .labelStyle(.titleAndIcon)
        }
        .help("Global skills, or the skills of one project folder")
    }
}

struct ActivityIndicator: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button { openWindow(id: "activity") } label: {
            if let job = model.busy {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(job.title).lineLimit(1).frame(maxWidth: 220)
                }
            } else if let last = model.jobs.last, !last.succeeded {
                Label("Last command failed", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            } else {
                Label("Activity", systemImage: "terminal")
            }
        }
        .help("Every command SkillCabinet runs, with its output (⇧⌘L)")
    }
}

struct AddSourceSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add a Source").font(.title2.bold())
            Text("A GitHub repo (owner/repo), a git or GitHub URL, a website that publishes skills, or a local folder. SkillCabinet lists what it offers; nothing is installed until you pick.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("owner/repo", text: $text)
                .textFieldStyle(.roundedBorder)
                .onSubmit(add)
            HStack {
                Button("Choose Folder…") {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    if panel.runModal() == .OK, let url = panel.url { text = url.path }
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Add", action: add)
                    .keyboardShortcut(.defaultAction)
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    private func add() {
        if model.addSource(text) != nil { dismiss() }
    }
}

func githubURL(_ source: String) -> URL? {
    if source.hasPrefix("https://") { return URL(string: source) }
    let parts = source.split(separator: "/")
    guard parts.count == 2, !source.contains(":"), !source.hasPrefix(".") else { return nil }
    return URL(string: "https://github.com/\(source)")
}
