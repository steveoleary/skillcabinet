import SkillCabinetKit
import SwiftUI

struct UpdatesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if let report = model.report {
                list(report)
            } else if model.isChecking {
                ProgressView("Checking every source for changes…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView {
                    Label("Not Checked Yet", systemImage: "arrow.down.circle")
                } description: {
                    Text("Ask each skill's source whether it has changed since it was installed. Nothing is installed until you say so.")
                } actions: {
                    Button("Check for Updates") { model.checkForUpdates() }.buttonStyle(.borderedProminent)
                }
            }
        }
        .navigationTitle("Updates")
    }

    private func list(_ report: CheckReport) -> some View {
        List {
            Section {
                HStack {
                    VStack(alignment: .leading) {
                        Text(report.updates.isEmpty ? "Everything is up to date" : "\(report.updates.count) skill\(report.updates.count == 1 ? " has" : "s have") an update")
                            .font(.title3.bold())
                        if let checked = model.lastChecked {
                            Text("Checked \(checked.formatted(.relative(presentation: .named)))")
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if model.isChecking { ProgressView().controlSize(.small) }
                    Button("Check Again") { model.checkForUpdates() }.disabled(model.isChecking)
                    if !report.updates.isEmpty {
                        Button("Update All") { model.update(report.updates) }.buttonStyle(.borderedProminent)
                    }
                }
                .padding(.vertical, 4)
            }

            if !report.updates.isEmpty {
                Section("Updates") {
                    ForEach(report.updates, id: \.self) { name in
                        row(name) {
                            Button("Update") { model.update([name]) }
                        }
                    }
                }
            }

            if !report.localChanges.isEmpty {
                Section {
                    ForEach(report.localChanges, id: \.self) { name in
                        row(name) { EmptyView() }
                    }
                } header: {
                    Text("Changed on disk")
                } footer: {
                    Text("These no longer match what was installed. An update replaces the local edits.")
                }
            }

            if !report.newSkills.isEmpty {
                Section {
                    ForEach(report.newSkills.sorted(by: { $0.key < $1.key }), id: \.key) { source, count in
                        HStack {
                            Label("\(count) more in \(source)", systemImage: "shippingbox")
                            Spacer()
                            Button("Browse") {
                                model.selection = .source(source)
                            }
                        }
                    }
                } header: {
                    Text("Not installed yet")
                } footer: {
                    Text("Skills in sources you already use that you haven't installed.")
                }
            }
        }
    }

    private func row(_ name: String, @ViewBuilder trailing: () -> some View) -> some View {
        let skill = model.skills.first { $0.name == name }
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).fontWeight(.medium)
                if let summary = skill?.summary {
                    Text(summary).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            if let source = skill?.source { Text(source).foregroundStyle(.secondary).font(.callout) }
            trailing()
        }
    }
}
