import SwiftData
import SwiftUI
import UntakCore

struct MenuBarCapture: View {
    @Environment(\.modelContext) private var context
    @State private var input = ""
    @State private var reply = ""
    @State private var busy = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Capture a thought…", text: $input)
                .focused($focused)
                .onSubmit(send)
            if busy { ProgressView().controlSize(.small) }
            if !reply.isEmpty { Text(reply).font(.callout).foregroundStyle(.secondary) }
        }
        .padding()
        .frame(width: 320)
        .onAppear { focused = true }
        .onReceive(NotificationCenter.default.publisher(for: .showQuickCapture)) { _ in focused = true }
    }

    private func send() {
        let text = input
        input = ""
        busy = true
        Task {
            reply = await CaptureService.capture(text, in: context)
            busy = false
        }
    }
}
