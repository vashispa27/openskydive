import SwiftUI
import Combine

@main
struct OpenSkyDiveApp: App {
    var body: some Scene {
        WindowGroup("OpenSkyDive") {
            GoalView()
                .frame(minWidth: 420, minHeight: 300)
        }
    }
}

final class GoalDraft: ObservableObject {
    @Published var text = ""
}

struct GoalView: View {
    @ObservedObject private var draft = GoalDraft()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("OpenSkyDive").font(.largeTitle.bold())
            Text("Describe a task on your Mac.").foregroundStyle(.secondary)
            TextEditor(text: $draft.text)
                .font(.body)
                .padding(8)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityLabel("Desktop task")
        }
        .padding(24)
    }
}
