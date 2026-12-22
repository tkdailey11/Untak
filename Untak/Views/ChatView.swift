import SwiftData
import SwiftUI

struct ChatView: View {
    let items: [WorkItem]
    let onShow: (WorkItem) -> Void
    @Environment(\.modelContext) private var context
    @Query(sort: \Capture.createdAt) private var captures: [Capture]
    @State private var input = ""
    @State private var busy = false
    /// Messages still being processed, and button answers, which aren't saved.
    @State private var local: [Bubble] = []

    private struct Bubble: Identifiable {
        var id = UUID()
        var date = Date.now
        var text: String
        var mine = false
        var itemIDs: [UUID] = []
        var capture: Capture?
    }

    /// Saved and unsaved messages in the order they happened, so the newest is always last.
    private var timeline: [Bubble] {
        let saved = captures.flatMap { c in
            [Bubble(date: c.createdAt, text: c.text, mine: true),
             Bubble(date: c.createdAt, text: c.reply, itemIDs: c.itemIDs, capture: c)]
        }
        return (saved.filter { !$0.text.isEmpty } + local).enumerated()
            .sorted { ($0.element.date, $0.offset) < ($1.element.date, $1.offset) }
            .map(\.element)
    }

    var body: some View {
        VStack(spacing: 0) {
            if let msg = AIAvailability.message {
                Text(msg).font(.caption).padding(6).frame(maxWidth: .infinity).background(.yellow.opacity(0.2))
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        // By position: saved bubbles get fresh IDs on every redraw.
                        ForEach(Array(timeline.enumerated()), id: \.offset) { _, message in
                            bubble(message.text, mine: message.mine)
                            if let capture = message.capture { MergeButton(capture: capture) }
                            // Deleted items simply drop out.
                            ForEach(items.filter { message.itemIDs.contains($0.id) }) { item in
                                Button("Show \"\(item.title)\"", systemImage: "arrow.right.circle") { onShow(item) }
                                    .buttonStyle(.link)
                                    .font(.caption)
                                    .lineLimit(1)
                            }
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding()
                }
                .defaultScrollAnchor(.bottom)
                .onChange(of: captures.count) { proxy.scrollTo("end", anchor: .bottom) }
                .onChange(of: local.count) { proxy.scrollTo("end", anchor: .bottom) }
            }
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
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        busy = true
        // Shown right away; the saved copy replaces it once the model has answered.
        let pending = Bubble(text: text, mine: true)
        local.append(pending)
        Task {
            _ = await CaptureService.capture(text, in: context)
            local.removeAll { $0.id == pending.id }
            busy = false
        }
    }

    private func run(_ work: @escaping () async -> String) {
        busy = true
        Task {
            local.append(Bubble(text: await work()))
            busy = false
        }
    }
}
