import SkillCabinetKit
import SwiftUI

struct SkillDetailView: View {
    @Environment(AppModel.self) private var model
    let skill: InstalledSkill
    @Binding var confirmRemove: [String]
    @State private var body_: String?
    @State private var showAllAgents = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                actions
                facts
                agents
                skillText
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: skill.path) {
            body_ = skill.path.flatMap(SkillFile.read).map(Frontmatter.body).map(Frontmatter.reflow)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(skill.name).font(.title2.bold()).textSelection(.enabled)
                SkillBadges(skill: skill, model: model)
            }
            if let summary = skill.summary {
                Text(summary).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
    }

    private var actions: some View {
        HStack {
            if model.hasUpdate(skill) {
                Button("Update") { model.update([skill.name]) }.buttonStyle(.borderedProminent)
            } else {
                Button("Update") { model.update([skill.name]) }
                    .help("Reinstall from its source if it has changed")
            }
            if let file = skill.skillFile {
                Button("Open SKILL.md") { NSWorkspace.shared.open(file) }
            }
            Menu {
                SkillActions(model: model, names: [skill.name], confirmRemove: $confirmRemove)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }

    private var facts: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 6) {
            if let source = skill.source {
                GridRow {
                    label("Source")
                    if let web = skill.webURL {
                        Link(source, destination: web)
                    } else {
                        Text(source).textSelection(.enabled)
                    }
                }
            }
            if let path = skill.path {
                GridRow {
                    label("Folder")
                    Button((path as NSString).abbreviatingWithTildeInPath) {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                    }
                    .buttonStyle(.link)
                }
            }
            if let date = skill.lock?.installedDate {
                GridRow { label("Installed"); Text(date.formatted(date: .abbreviated, time: .shortened)) }
            }
            if let date = skill.lock?.updatedDate {
                GridRow { label("Updated"); Text(date.formatted(date: .abbreviated, time: .shortened)) }
            }
            if let commit = skill.lock?.commit {
                GridRow { label("Commit"); Text(String(commit.prefix(10))).monospaced().textSelection(.enabled) }
            }
            if let type = skill.sourceType {
                GridRow { label("Kind"); Text(type) }
            }
        }
        .font(.callout)
    }

    private var agents: some View {
        VStack(alignment: .leading, spacing: 6) {
            let known = Set(Prefs.agents.compactMap { AgentCatalog.info(id: $0)?.name })
            let sorted = skill.agents.sorted { (known.contains($0) ? 0 : 1, $0) < (known.contains($1) ? 0 : 1, $1) }
            let shown = showAllAgents ? sorted : Array(sorted.prefix(8))
            HStack {
                Text("Linked into \(skill.agents.count) agent\(skill.agents.count == 1 ? "" : "s")").font(.headline)
                Spacer()
                if sorted.count > 8 {
                    Button(showAllAgents ? "Show fewer" : "Show all") { showAllAgents.toggle() }
                        .buttonStyle(.link)
                }
            }
            FlowLayout(spacing: 4) {
                ForEach(shown, id: \.self) { name in
                    Chip(name, color: known.contains(name) ? .accentColor : .secondary)
                }
            }
            if skill.agents.count > 12 {
                Text("The CLI links into every agent whose home folder exists. See Agents for which ones are on this Mac.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var skillText: some View {
        if let text = body_, !text.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("SKILL.md").font(.headline)
                Text(markdown(text))
                    .font(.callout)
                    .textSelection(.enabled)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
    }

    private func markdown(_ text: String) -> AttributedString {
        let clipped = text.count > 12_000 ? String(text.prefix(12_000)) + "\n…" : text
        return (try? AttributedString(markdown: clipped, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(clipped)
    }
}

/// Lays chips out in rows, wrapping at the available width.
struct FlowLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxX, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
