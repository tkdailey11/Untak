import SwiftData
import SwiftUI

/// "Add to X instead", shown under a reply that created an item related to X.
struct MergeButton: View {
    let capture: Capture
    @Environment(\.modelContext) private var context
    @Query private var items: [WorkItem]

    var body: some View {
        if let offer = CaptureApplier.mergeOffer(for: capture, in: items) {
            Button("Add to \"\(offer.related.title)\" instead", systemImage: "arrow.triangle.merge") {
                try? CaptureApplier.merge(capture, in: context)
            }
            .buttonStyle(.link)
            .font(.caption)
            .lineLimit(1)
        }
    }
}
