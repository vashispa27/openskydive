import SwiftUI
import Combine

@main
struct OpenSkyDiveApp: App {
    var body: some Scene {
        WindowGroup("OpenSkyDive") {
            GoalView()
                .frame(minWidth: 480, minHeight: 440)
        }
    }
}

@MainActor
final class GoalDraft: ObservableObject {
    @Published var text = ""
    @Published private(set) var screenAuthorized = false
    @Published private(set) var accessibilityAuthorized = false
    @Published private(set) var snapshot: ScreenSnapshot?
    @Published private(set) var captureError: String?
    @Published private(set) var isCapturing = false
    private let observer = ScreenObserver()
    private let desktop = DesktopController()

    func refreshPermission() {
        screenAuthorized = observer.isAuthorized
        accessibilityAuthorized = desktop.isAuthorized
        if !screenAuthorized { snapshot = nil }
    }

    func requestPermission() {
        _ = observer.requestPermission()
        refreshPermission()
    }

    func requestAccessibilityPermission() {
        _ = desktop.requestPermission()
        refreshPermission()
    }

    func captureScreen() async {
        guard !isCapturing else { return }
        isCapturing = true
        captureError = nil
        snapshot = nil
        defer { isCapturing = false }
        do {
            snapshot = try await observer.capture()
        } catch {
            captureError = error.localizedDescription
            refreshPermission()
        }
    }

    func clearPreview() {
        snapshot = nil
        captureError = nil
    }
}

struct GoalView: View {
    @StateObject private var draft = GoalDraft()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("OpenSkyDive").font(.largeTitle.bold())
                Text("Describe a task on your Mac.").foregroundStyle(.secondary)
                TextEditor(text: $draft.text)
                    .font(.body)
                    .frame(minHeight: 100)
                    .padding(8)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityLabel("Desktop task")
                Divider()
                screenSection
                Divider()
                desktopSection
            }
            .padding(24)
        }
        .onAppear { draft.refreshPermission() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { draft.refreshPermission() }
        }
    }

    private var desktopSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Desktop control").font(.headline)
            Label(
                draft.accessibilityAuthorized ? "Accessibility allowed" : "Accessibility required",
                systemImage: draft.accessibilityAuthorized ? "checkmark.circle" : "lock"
            )
            .foregroundStyle(.secondary)
            if !draft.accessibilityAuthorized {
                HStack {
                    Button("Allow accessibility") { draft.requestAccessibilityPermission() }
                    Button("Refresh permission") { draft.refreshPermission() }
                }
            }
        }
    }

    private var screenSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Desktop observation").font(.headline)
            Label(
                draft.screenAuthorized ? "Screen recording allowed" : "Screen recording required",
                systemImage: draft.screenAuthorized ? "checkmark.circle" : "lock"
            )
            .foregroundStyle(.secondary)
            HStack {
                if draft.screenAuthorized {
                    Button("Capture screen") {
                        Task { await draft.captureScreen() }
                    }
                    .disabled(draft.isCapturing)
                } else {
                    Button("Allow screen recording") { draft.requestPermission() }
                    Button("Refresh permission") { draft.refreshPermission() }
                }
                if draft.isCapturing {
                    ProgressView().controlSize(.small)
                }
                Spacer()
                if draft.snapshot != nil {
                    Button("Clear preview") { draft.clearPreview() }
                }
            }
            if let error = draft.captureError {
                Text(error).foregroundStyle(.red).font(.callout)
            }
            if let snapshot = draft.snapshot {
                Image(decorative: snapshot.image, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .accessibilityLabel("Captured main display")
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                Text("\(snapshot.image.width) × \(snapshot.image.height) pixels · Main display")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("The preview stays in memory until it is cleared or the app closes.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
