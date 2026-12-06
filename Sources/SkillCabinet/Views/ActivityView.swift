import SkillCabinetKit
import SwiftUI

/// Every command SkillCabinet ran and what it printed, newest first.
struct ActivityView: View {
    @Environment(AppModel.self) private var model
    @State private var selected: UUID?

    var body: some View {
        NavigationSplitView {
            List(model.jobs.reversed(), selection: $selected) { job in
                HStack(spacing: 8) {
                    status(job)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(job.title).lineLimit(1)
                        Text(job.startedAt.formatted(date: .omitted, time: .standard))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .tag(job.id)
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 240)
            .overlay {
                if model.jobs.isEmpty {
                    ContentUnavailableView("Nothing Run Yet", systemImage: "terminal")
                }
            }
        } detail: {
            if let job = model.jobs.first(where: { $0.id == (selected ?? model.jobs.last?.id) }) {
                JobOutput(job: job)
            } else {
                ContentUnavailableView("No Command Selected", systemImage: "terminal")
            }
        }
    }

    @ViewBuilder private func status(_ job: Job) -> some View {
        if job.isRunning {
            ProgressView().controlSize(.small)
        } else if job.succeeded {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        } else {
            Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
        }
    }
}

private struct JobOutput: View {
    let job: Job

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(job.command).monospaced().textSelection(.enabled).lineLimit(2)
                Spacer()
                if let code = job.exitCode { Text("exit \(code)").foregroundStyle(code == 0 ? Color.secondary : Color.red) }
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(job.command + "\n\n" + job.lines.joined(separator: "\n"), forType: .string)
                } label: { Label("Copy", systemImage: "doc.on.doc") }
            }
            .padding(10)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(job.lines.enumerated()), id: \.offset) { index, line in
                            Text(line).monospaced().font(.callout).textSelection(.enabled).id(index)
                        }
                        if let error = job.error {
                            Text(error).monospaced().foregroundStyle(.red)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: job.lines.count) { _, count in
                    proxy.scrollTo(count - 1, anchor: .bottom)
                }
            }
        }
    }
}
