import SwiftData
import SwiftUI

struct ChatView: View {
    let items: [WorkItem]
    let onShow: (WorkItem) -> Void
    @Environment(\.modelContext) private var context
    @Query(sort: \Capture.createdAt) private var captures: [Capture]
    @State private var input = ""
    @State private var busy = false
    @State private var adhoc: [String] = []

    var body: some View {
        VStack(spacing: 0) {
            if let msg = AIAvailability.message {
                Text(msg).font(.caption).padding(6).frame(maxWidth: .infinity).background(.yellow.opacity(0.2))
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(captures) { c in
                        bubble(c.text, mine: true)
                        if !c.reply.isEmpty { bubble(c.reply, mine: false) }
                        // Deleted items simply drop out.
                        ForEach(items.filter { c.itemIDs.contains($0.id) }) { item in
                            Button("Show \"\(item.title)\"", systemImage: "arrow.right.circle") { onShow(item) }
                                .buttonStyle(.link)
                                .font(.caption)
                                .lineLimit(1)
                        }
                    }
                    ForEach(adhoc, id: \.self) { bubble($0, mine: false) }
                }
                .padding()
            }
            .defaultScrollAnchor(.bottom)
            HStack {
                Button("What next?") { run { await AdvisorService.whatNext(items: items) } }
                Button("Forgetting?") { run { await AdvisorService.forgetting(items: items) } }
                Button("Daily") { run { await AdvisorService.checkpoint(items: items, days: 1) } }
                Button("Weekly") { run { await AdvisorService.checkpoint(items: items, days: 7) } }
                if busy { ProgressView().controlSize(.small) }
                Spacer()
            }
            .padding(.horizontal).padding(.top, 8)
            TextField("Tell me anything…", text: $input, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .padding()
                .onSubmit(send)
        }
    }

    private func bubble(_ text: String, mine: Bool) -> some View {
        Text(text)
            .textSelection(.enabled)
            .padding(8)
            .background(mine ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.15), in: .rect(cornerRadius: 10))
            .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
    }

    private func send() {
        let text = input
        input = ""
        busy = true
        Task {
            _ = await CaptureService.capture(text, in: context)
            busy = false
        }
    }

    private func run(_ work: @escaping () async -> String) {
        busy = true
        Task {
            adhoc.append(await work())
            busy = false
        }
    }
}
