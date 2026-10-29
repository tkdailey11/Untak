import SwiftData
import SwiftUI
import UntakCore

enum SidebarSection: String, CaseIterable, Identifiable {
    case chat = "Chat", now = "Now", waiting = "Waiting", investigations = "Investigations", someday = "Someday", done = "Done"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .chat: "bubble.left.and.bubble.right"
        case .now: "bolt"
        case .waiting: "hourglass"
        case .investigations: "magnifyingglass"
        case .someday: "moon.zzz"
        case .done: "checkmark.circle"
        }
    }
}

struct MainView: View {
    @Query(sort: \WorkItem.updatedAt, order: .reverse) private var items: [WorkItem]
    @State private var section: SidebarSection? = .chat
    @State private var selection: WorkItem?

    var body: some View {
        NavigationSplitView {
            List(SidebarSection.allCases, selection: $section) { s in
                Label(s.rawValue, systemImage: s.symbol)
            }
            .navigationSplitViewColumnWidth(min: 150, ideal: 170)
        } detail: {
            switch section ?? .chat {
            case .chat:
                ChatView(items: items)
            case let s:
                HSplitView {
                    List(filtered(s), selection: $selection) { item in
                        ItemRow(item: item).tag(item)
                    }
                    .frame(minWidth: 240)
                    if let selection {
                        ItemDetailView(item: selection)
                    } else {
                        ContentUnavailableView("Select an item", systemImage: "tray")
                    }
                }
            }
        }
        .frame(minWidth: 820, minHeight: 520)
    }

    private func filtered(_ s: SidebarSection) -> [WorkItem] {
        switch s {
        case .chat: []
        case .now: PrioritizationEngine.rank(items) + items.filter { $0.isBlocked && $0.status.isActive }
        case .waiting: items.filter { $0.status == .waiting }
        case .investigations: items.filter { $0.kind == .investigation && $0.status.isActive }
        case .someday: items.filter { $0.status == .someday }
        case .done: items.filter { !$0.status.isActive }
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
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }
}
