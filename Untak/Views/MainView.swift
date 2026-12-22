import SwiftData
import SwiftUI

enum SidebarSection: String, CaseIterable, Identifiable {
    case chat = "Chat", now = "Now", waiting = "Waiting", investigations = "Investigations", someday = "Someday", snoozed = "Snoozed", done = "Done"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .chat: "bubble.left.and.bubble.right"
        case .now: "bolt"
        case .waiting: "hourglass"
        case .investigations: "magnifyingglass"
        case .someday: "moon.zzz"
        case .snoozed: "clock"
        case .done: "checkmark.circle"
        }
    }

    func items(from all: [WorkItem], now: Date = .now) -> [WorkItem] {
        switch self {
        case .chat: []
        case .now: PrioritizationEngine.rank(all, now: now) + all.filter { $0.isBlocked && $0.status.isActive && !$0.isSnoozed(at: now) }
        case .waiting: all.filter { $0.status == .waiting }
        case .investigations: all.filter { $0.kind == .investigation && $0.status.isActive }
        case .someday: all.filter { $0.status == .someday }
        case .snoozed: all.filter { $0.status.isActive && $0.isSnoozed(at: now) }
        case .done: all.filter { !$0.status.isActive }
        }
    }

    /// The list to open to show this item.
    static func containing(_ item: WorkItem, now: Date = .now) -> SidebarSection {
        if !item.status.isActive { .done }
        else if item.isSnoozed(at: now) { .snoozed }
        else if item.status == .someday { .someday }
        else if item.status == .waiting { .waiting }
        else if item.kind == .investigation { .investigations }
        else { .now }
    }

    /// A blank item that belongs in this list; nil where adding makes no sense.
    func newItem() -> WorkItem? {
        let title = "New item"
        return switch self {
        case .now: WorkItem(title: title, status: .actionable)
        case .waiting: WorkItem(title: title, status: .waiting)
        case .investigations: WorkItem(title: title, kind: .investigation, status: .actionable)
        case .someday: WorkItem(title: title, kind: .idea, status: .someday)
        case .chat, .snoozed, .done: nil
        }
    }
}

struct MainView: View {
    @Query(sort: \WorkItem.updatedAt, order: .reverse) private var items: [WorkItem]
    @State private var section: SidebarSection? = .chat
    @State private var selection: WorkItem?
    @State private var pendingDelete: WorkItem?
    @Environment(\.modelContext) private var context

    var body: some View {
        NavigationSplitView {
            List(SidebarSection.allCases, selection: $section) { s in
                Label(s.rawValue, systemImage: s.symbol)
            }
            .navigationSplitViewColumnWidth(min: 150, ideal: 170)
            .safeAreaInset(edge: .top) { FocusControl() }
        } detail: {
            switch section ?? .chat {
            case .chat:
                ChatView(items: items) { item in
                    section = .containing(item)
                    selection = item
                }
            case let s:
                HSplitView {
                    List(s.items(from: items), selection: $selection) { item in
                        ItemRow(item: item).tag(item)
                            .contextMenu {
                                SnoozeMenu(item: item)
                                Button("Delete…", role: .destructive) { pendingDelete = item }
                            }
                    }
                    .frame(minWidth: 240, maxHeight: .infinity)
                    .onDeleteCommand { pendingDelete = selection }
                    if let selection {
                        // Per-item identity, so switching items isn't seen as a status change.
                        ItemDetailView(item: selection, onDelete: { pendingDelete = selection })
                            .id(selection.persistentModelID)
                            .frame(minWidth: 340, maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ContentUnavailableView("Select an item", systemImage: "tray")
                            .frame(minWidth: 340, maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                // Without this the split view shrinks to its content and floats mid-window.
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .toolbar {
            Button("New Item", systemImage: "plus", action: addItem)
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled((section ?? .chat).newItem() == nil)
        }
        .confirmationDialog("Delete \"\(pendingDelete?.title ?? "")\"?",
                            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            presenting: pendingDelete) { item in
            Button("Delete", role: .destructive) { delete(item) }
        } message: { _ in
            Text("The item and its log are removed permanently.")
        }
        .frame(minWidth: 820, minHeight: 520)
    }

    private func addItem() {
        guard let item = (section ?? .chat).newItem() else { return }
        context.insert(item)
        try? context.save()
        selection = item
    }

    private func delete(_ item: WorkItem) {
        if selection == item { selection = nil }
        context.delete(item)
        try? context.save()
    }
}

/// Which project gets the ranking boost.
struct FocusControl: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Project.name) private var projects: [Project]
    @State private var naming = false
    @State private var name = ""

    private var focused: Project? { projects.first(where: \.isCurrentFocus) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Current focus").font(.headline)
            Menu(focused?.name ?? "None") {
                Picker("Current focus", selection: Binding(get: { focused }, set: setFocus)) {
                    Text("None").tag(Project?.none)
                    ForEach(projects) { Text($0.name).tag(Optional($0)) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
                Divider()
                Button("New Project…") { naming = true }
            }
            Text("Boosts this project in What next?")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .alert("New Project", isPresented: $naming) {
            TextField("Name", text: $name)
            Button("Add and Focus") {
                if let project = Project.named(name, among: projects, in: context) {
                    // A just-created project isn't in the query results yet.
                    setFocus(project)
                    project.isCurrentFocus = true
                    try? context.save()
                }
                name = ""
            }
            Button("Cancel", role: .cancel) { name = "" }
        }
    }

    private func setFocus(_ project: Project?) {
        Project.setFocus(project, among: projects)
        try? context.save()
    }
}

struct SnoozeMenu: View {
    let item: WorkItem

    var body: some View {
        Menu("Snooze") {
            Button("Until tomorrow") { item.snooze(days: 1) }
            Button("For 3 days") { item.snooze(days: 3) }
            Button("For a week") { item.snooze(days: 7) }
            if item.isSnoozed() {
                Divider()
                Button("Wake now") { item.snoozeUntil = nil }
            }
        }
    }
}

struct ItemRow: View {
    let item: WorkItem
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.title).lineLimit(2)
            HStack(spacing: 6) {
                Text(item.status.rawValue)
                if let p = item.project { Text(p.name) }
                if item.isBlocked { Text("blocked").foregroundStyle(.red) }
                if let w = item.waitingOn { Text("on \(w)") }
                if item.isSnoozed(), let until = item.snoozeUntil { Text("until \(until.formatted(date: .abbreviated, time: .omitted))") }
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }
}
