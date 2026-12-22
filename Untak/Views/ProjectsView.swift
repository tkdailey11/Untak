import SwiftData
import SwiftUI

struct ProjectsView: View {
    let items: [WorkItem]
    @Binding var selection: WorkItem?
    let onDelete: (WorkItem) -> Void

    @Environment(\.modelContext) private var context
    @Query(sort: \Project.name) private var projects: [Project]
    @State private var project: Project?
    @State private var name = ""
    @State private var creating = false
    @State private var renaming: Project?
    @State private var deleting: Project?

    var body: some View {
        HSplitView {
            projectList
            if let project {
                projectItems(project)
                if let selection, selection.project == project {
                    ItemDetailView(item: selection, onDelete: { onDelete(selection) })
                        .id(selection.persistentModelID)
                        .frame(minWidth: 340, maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ContentUnavailableView("Select an item", systemImage: "tray")
                        .frame(minWidth: 340, maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                ContentUnavailableView("Select a project", systemImage: "folder",
                                       description: Text("A project gathers its open, waiting and finished items."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .alert("New Project", isPresented: $creating) {
            TextField("Name", text: $name)
            Button("Create") {
                if let new = Project.named(name, among: projects, in: context) {
                    try? context.save()
                    project = new
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Rename Project", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }),
               presenting: renaming) { target in
            TextField("Name", text: $name)
            Button("Rename") { rename(target) }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete project \"\(deleting?.name ?? "")\"?",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            presenting: deleting) { target in
            Button("Delete Project", role: .destructive) { delete(target) }
        } message: { _ in
            Text("Its items are kept, without a project.")
        }
    }

    private var projectList: some View {
        VStack(spacing: 0) {
            List(projects, selection: $project) { p in
                HStack {
                    Text(p.name)
                    Spacer()
                    Text("\(items.filter { $0.project == p && $0.status.isActive }.count)").foregroundStyle(.secondary)
                    Button(p.isCurrentFocus ? "Clear focus" : "Focus", systemImage: p.isCurrentFocus ? "star.fill" : "star") {
                        toggleFocus(p)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("The focused project is boosted in What next?")
                }
                .tag(p)
                .contextMenu {
                    Button(p.isCurrentFocus ? "Clear Focus" : "Make Current Focus") { toggleFocus(p) }
                    Button("Rename…") { name = p.name; renaming = p }
                    Button("Delete…", role: .destructive) { deleting = p }
                }
            }
            Divider()
            HStack {
                Button("New Project", systemImage: "folder.badge.plus") { name = ""; creating = true }
                Spacer()
                if let project {
                    Menu("Edit", systemImage: "ellipsis.circle") {
                        Button("Rename…") { name = project.name; renaming = project }
                        Button("Delete…", role: .destructive) { deleting = project }
                    }
                    .fixedSize()
                }
            }
            .padding(8)
        }
        .frame(minWidth: 170, idealWidth: 200, maxWidth: 280, maxHeight: .infinity)
    }

    private func projectItems(_ project: Project) -> some View {
        let mine = items.filter { $0.project == project }
        let sections: [(String, [WorkItem])] = [
            ("Open", mine.filter { $0.status.isActive && $0.status != .waiting && $0.status != .someday }),
            ("Waiting", mine.filter { $0.status == .waiting }),
            ("Someday", mine.filter { $0.status == .someday }),
            ("Done", mine.filter { !$0.status.isActive }),
        ]
        return VStack(spacing: 0) {
            HStack {
                Text(project.name).font(.headline)
                Spacer()
                Button("New Item", systemImage: "plus") { addItem(to: project) }
            }
            .padding(8)
            List(selection: $selection) {
                ForEach(sections.filter { !$0.1.isEmpty }, id: \.0) { title, rows in
                    Section(title) {
                        ForEach(rows) { item in
                            ItemRow(item: item).tag(item)
                                .contextMenu {
                                    SnoozeMenu(item: item)
                                    Button("Delete…", role: .destructive) { onDelete(item) }
                                }
                        }
                    }
                }
            }
            Divider()
            ProjectCaptureBox(project: project)
                .id(project.persistentModelID)
        }
        .frame(minWidth: 240, maxHeight: .infinity)
    }

    private func addItem(to project: Project) {
        let item = WorkItem(title: "New item", status: .actionable)
        context.insert(item)
        item.project = project
        try? context.save()
        selection = item
    }

    private func toggleFocus(_ p: Project) {
        Project.setFocus(p.isCurrentFocus ? nil : p, among: projects)
        try? context.save()
    }

    private func rename(_ target: Project) {
        let new = name.trimmingCharacters(in: .whitespacesAndNewlines)
        // Two projects with one name couldn't be told apart in chat.
        guard !new.isEmpty, !projects.contains(where: { $0 !== target && $0.name.caseInsensitiveCompare(new) == .orderedSame }) else { return }
        target.name = new
        try? context.save()
    }

    private func delete(_ target: Project) {
        if project == target { project = nil }
        context.delete(target)
        try? context.save()
    }
}

/// Normal capture, filed under the open project.
private struct ProjectCaptureBox: View {
    let project: Project
    @Environment(\.modelContext) private var context
    @State private var input = ""
    @State private var busy = false
    @State private var last: Capture?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let last {
                Text(last.reply).font(.caption).foregroundStyle(.secondary)
                MergeButton(capture: last)
            }
            HStack {
                TextField("Add to \(project.name)…", text: $input, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(send)
                if busy { ProgressView().controlSize(.small) }
            }
        }
        .padding(8)
    }

    private func send() {
        let text = input
        input = ""
        busy = true
        Task {
            last = await CaptureService.capture(text, in: context, project: project)
            busy = false
        }
    }
}
