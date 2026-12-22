import SwiftData
import SwiftUI

struct ItemDetailView: View {
    @Bindable var item: WorkItem
    let onDelete: () -> Void
    @Environment(\.modelContext) private var context
    @Query(sort: \Project.name) private var projects: [Project]
    @State private var note = ""
    @State private var newProject = ""
    @State private var noteType = EntryType.note

    var body: some View {
        Form {
            TextField("Title", text: $item.title)
            TextField("Summary", text: $item.summary, axis: .vertical)
            Picker("Status", selection: $item.status) { ForEach(ItemStatus.allCases, id: \.self) { Text($0.rawValue) } }
            Picker("Kind", selection: $item.kind) { ForEach(ItemKind.allCases, id: \.self) { Text($0.rawValue) } }
            Picker("Priority", selection: $item.priority) { ForEach(ItemPriority.allCases, id: \.self) { Text("\($0)") } }
            Toggle("Blocked", isOn: $item.isBlocked)
            TextField("Waiting on", text: Binding(get: { item.waitingOn ?? "" }, set: { item.waitingOn = $0.isEmpty ? nil : $0 }))
            // A picker alone would show today for items that have no date.
            Toggle("Has due date", isOn: Binding(get: { item.dueDate != nil },
                                                 set: { item.dueDate = $0 ? Calendar.current.startOfDay(for: .now) : nil }))
            if item.dueDate != nil {
                DatePicker("Due", selection: Binding(get: { item.dueDate ?? .now }, set: { item.dueDate = $0 }), displayedComponents: .date)
            }

            Picker("Project", selection: $item.project) {
                Text("None").tag(Project?.none)
                ForEach(projects) { Text($0.name).tag(Optional($0)) }
            }
            TextField("New project", text: $newProject, prompt: Text("Name, then Return"))
                .onSubmit(addProject)

            LabeledContent("Snoozed") {
                Text(item.isSnoozed() ? "Until \(item.snoozeUntil!.formatted(date: .abbreviated, time: .omitted))" : "No")
                SnoozeMenu(item: item).fixedSize()
            }

            Section("Log") {
                HStack {
                    Picker("", selection: $noteType) { ForEach(EntryType.allCases, id: \.self) { Text($0.rawValue) } }.labelsHidden().frame(width: 110)
                    TextField("Add a note…", text: $note).onSubmit(addNote)
                }
                ForEach(item.entries.sorted { $0.createdAt > $1.createdAt }) { e in
                    VStack(alignment: .leading) {
                        Text(e.text)
                        Text("\(e.type.rawValue) · \(e.createdAt.formatted(.relative(presentation: .named)))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            Button("Delete Item…", role: .destructive, action: onDelete)
        }
        .formStyle(.grouped)
        .onChange(of: item.status) { item.touch() }
    }

    private func addProject() {
        guard let project = Project.named(newProject, among: projects, in: context) else { return }
        item.project = project
        newProject = ""
    }

    private func addNote() {
        guard !note.isEmpty else { return }
        item.addEntry(note, type: noteType)
        note = ""
    }
}
