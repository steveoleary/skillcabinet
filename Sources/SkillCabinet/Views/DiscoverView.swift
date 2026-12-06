import SkillCabinetKit
import SwiftUI

struct DiscoverView: View {
    @Environment(AppModel.self) private var model
    @State private var owner = ""
    @State private var hits: [SearchHit] = []
    @State private var searching = false
    @State private var error: String?

    private var query: String { model.discoverQuery }

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search skills.sh — try \"swiftui\", \"testing\", \"pdf\"", text: $model.discoverQuery)
                    .textFieldStyle(.plain)
                    .font(.title3)
                TextField("owner (optional)", text: $owner)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 150)
                    .help("Only repos from this GitHub owner")
                if searching { ProgressView().controlSize(.small) }
            }
            .padding(12)
            Divider()
            results
        }
        .navigationTitle("Discover")
        .task(id: "\(query)|\(owner)") {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await search()
        }
    }

    @ViewBuilder private var results: some View {
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            ContentUnavailableView("Find Skills", systemImage: "sparkle.magnifyingglass",
                                   description: Text("Searches the skills.sh directory, the same as `npx skills find`. Installs go to \(model.scope.isGlobal ? "your global skills" : model.scope.title) for \(Prefs.agents.joined(separator: ", "))."))
        } else if let error {
            ContentUnavailableView("Search Failed", systemImage: "wifi.exclamationmark", description: Text(error))
        } else if hits.isEmpty && !searching {
            ContentUnavailableView.search(text: query)
        } else {
            List(hits) { hit in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(hit.name).fontWeight(.medium)
                        Button(hit.source) {
                            _ = model.addSource(hit.source)
                        }
                        .buttonStyle(.link)
                        .font(.callout)
                        .help("Browse everything in \(hit.source)")
                    }
                    Spacer()
                    Label(hit.installsLabel, systemImage: "arrow.down.circle")
                        .labelStyle(.titleAndIcon)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    if model.isInstalled(hit.skillName) {
                        Label("Installed", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .frame(width: 96)
                    } else {
                        Button("Install") { model.install(source: hit.source, skills: [hit.skillName]) }
                            .frame(width: 96)
                    }
                }
                .padding(.vertical, 2)
                .contextMenu {
                    Button("Browse \(hit.source)") { _ = model.addSource(hit.source) }
                    Button("Open on skills.sh") {
                        if let url = URL(string: "https://skills.sh/\(hit.id)") { NSWorkspace.shared.open(url) }
                    }
                }
            }
        }
    }

    private func search() async {
        let q = query, o = owner
        guard !q.trimmingCharacters(in: .whitespaces).isEmpty else {
            hits = []
            return
        }
        searching = true
        defer { searching = false }
        do {
            let found = try await SkillsSearch.search(q, owner: o.isEmpty ? nil : o)
            guard q == query, o == owner else { return }
            hits = found.sorted { $0.installs > $1.installs }
            error = nil
        } catch is CancellationError {
        } catch let urlError as URLError where urlError.code == .cancelled {
        } catch {
            self.error = error.localizedDescription
        }
    }
}
