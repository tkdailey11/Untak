import SwiftData
import SwiftUI

struct ItemDetailView: View {
    @Bindable var item: WorkItem
    let onDelete: () -> Void
    @State private var note = ""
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
            DatePicker("Due", selection: Binding(get: { item.dueDate ?? .now }, set: { item.dueDate = $0 }), displayedComponents: .date)
            if item.dueDate != nil { Button("Clear due date") { item.dueDate = nil } }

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

    private func addNote() {
        guard !note.isEmpty else { return }
        item.addEntry(note, type: noteType)
        note = ""
    }
}
