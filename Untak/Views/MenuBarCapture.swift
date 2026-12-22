import SwiftData
import SwiftUI

struct MenuBarCapture: View {
    @Environment(\.modelContext) private var context
    @State private var input = ""
    @State private var last: Capture?
    @State private var busy = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Capture a thought…", text: $input)
                .focused($focused)
                .onSubmit(send)
            if busy { ProgressView().controlSize(.small) }
            if let last {
                Text(last.reply).font(.callout).foregroundStyle(.secondary)
                MergeButton(capture: last)
            }
        }
        .padding()
        .frame(width: 320)
        // After a yield: focus set during `onAppear` is dropped before the window is key.
        .task {
            await Task.yield()
            focused = true
        }
    }

    private func send() {
        let text = input
        input = ""
        busy = true
        Task {
            last = await CaptureService.capture(text, in: context)
            busy = false
        }
    }
}
