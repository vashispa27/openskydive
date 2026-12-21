import SwiftUI
import Combine
import AppKit
import CoreGraphics

@main
struct OpenSkyDiveApp: App {
    @StateObject private var draft = GoalDraft()

    var body: some Scene {
        Window("OpenSkyDive", id: "goal") {
            GoalView(draft: draft)
                .frame(minWidth: 480, minHeight: 440)
        }
        .commands {
            CommandMenu("Goal") {
                Button("Stop goal") { draft.stopGoal() }
                    .keyboardShortcut(".", modifiers: [.command, .shift])
                    .disabled(!draft.isRunning)
            }
        }
        MenuBarExtra("OpenSkyDive", systemImage: "cursorarrow.rays") {
            GoalMenu(draft: draft)
        }
    }
}

private struct GoalMenu: View {
    @ObservedObject var draft: GoalDraft
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open OpenSkyDive") {
            draft.stopGoal()
            NSApp.unhide(nil)
            NSApp.activate()
            openWindow(id: "goal")
        }
        Button("Stop goal") { draft.stopGoal() }
            .disabled(!draft.isRunning)
        Divider()
        Button("Quit OpenSkyDive") {
            draft.stopGoal()
            NSApp.terminate(nil)
        }
    }
}

@MainActor
final class GoalDraft: ObservableObject {
    @Published var text = ""
    @Published var endpoint = ModelSettings.defaultEndpoint {
        didSet { if endpoint != oldValue { apiKey = "" } }
    }
    @Published var modelName = ModelSettings.defaultModel
    @Published var apiKey = ""
    @Published private(set) var settingsStatus = ""
    @Published var dryRun = true
    @Published private(set) var isRunning = false
    @Published private(set) var runStatus = "Ready"
    @Published private(set) var steps: [String] = []
    private var runTask: Task<Void, Never>?
    private var escapeMonitor: Any?
    @Published private(set) var screenAuthorized = false
    @Published private(set) var accessibilityAuthorized = false
    @Published private(set) var snapshot: ScreenSnapshot?
    @Published private(set) var captureError: String?
    @Published private(set) var isCapturing = false
    private let observer = ScreenObserver()
    private let desktop = DesktopController()

    init() {
        let settings = ModelSettings.load()
        endpoint = settings.endpoint
        modelName = settings.model
        do { apiKey = try settings.readKey() }
        catch { settingsStatus = error.localizedDescription }
    }

    func loadSavedKey() {
        do {
            apiKey = try ModelSettings(endpoint: endpoint, model: modelName).readKey()
            settingsStatus = apiKey.isEmpty ? "No saved key for this endpoint." : "Saved key loaded."
        } catch { settingsStatus = error.localizedDescription }
    }

    func saveSettings() {
        do {
            let settings = ModelSettings(endpoint: endpoint, model: modelName)
            let configuration = try VisionModelConfiguration(baseURL: endpoint, model: modelName)
            _ = try VisionModelClient(configuration: configuration, apiKey: apiKey)
            try settings.saveKey(apiKey)
            try settings.save()
            settingsStatus = "Model settings saved."
        } catch { settingsStatus = error.localizedDescription }
    }

    func refreshPermission() {
        screenAuthorized = observer.isAuthorized
        accessibilityAuthorized = desktop.isAuthorized
        if !screenAuthorized { snapshot = nil }
    }

    func openPermissionSettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?" + pane) {
            NSWorkspace.shared.open(url)
        }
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

    func startGoal() {
        guard !isRunning, screenAuthorized, dryRun || accessibilityAuthorized else { return }
        let goal = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !goal.isEmpty else { return }
        let client: VisionModelClient
        do {
            let configuration = try VisionModelConfiguration(baseURL: endpoint, model: modelName)
            client = try VisionModelClient(configuration: configuration, apiKey: apiKey)
        } catch {
            runStatus = error.localizedDescription
            return
        }
        let previewOnly = dryRun
        steps = []
        snapshot = nil
        isRunning = true
        runStatus = "Starting…"
        if !previewOnly { NSApp.hide(nil) }
        if !previewOnly {
            escapeMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                if event.keyCode == 53 {
                    Task { @MainActor [weak self] in self?.stopGoal() }
                }
            }
        }
        var observedMouse = NSEvent.mouseLocation
        var observedApplication: pid_t?
        let runner = GoalRunner(model: client, capture: { [observer] in
            if !previewOnly { try await Self.waitForMouseIdle() }
            observedMouse = NSEvent.mouseLocation
            observedApplication = NSWorkspace.shared.frontmostApplication?.processIdentifier
            return try await observer.capture()
        }, execute: { [desktop] action, image in
            // The app's own windows are excluded from screenshots, so never click through them.
            guard !NSApp.isActive,
                  observedApplication == NSWorkspace.shared.frontmostApplication?.processIdentifier else {
                throw CancellationError()
            }
            try await desktop.execute(action, in: image)
        }, confirm: { [weak self] action, reason in
            guard let self else { return false }
            return try await self.confirmAction(action, reason: reason)
        }, beforeAction: {
            guard !NSApp.isActive else { throw CancellationError() }
            let moved = hypot(NSEvent.mouseLocation.x - observedMouse.x, NSEvent.mouseLocation.y - observedMouse.y) > 3
            let appChanged = observedApplication != NSWorkspace.shared.frontmostApplication?.processIdentifier
            if moved || appChanged {
                try await Self.waitForMouseIdle()
                return false
            }
            return true
        })
        runTask = Task {
            defer {
                isRunning = false
                runTask = nil
                if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor); self.escapeMonitor = nil }
                if !previewOnly { NSApp.unhide(nil); NSApp.activate() }
                refreshPermission()
            }
            do {
                if !previewOnly { try await Task.sleep(for: .milliseconds(300)) }
                let outcome = try await runner.run(goal: goal, dryRun: previewOnly) { [weak self] update in
                    self?.apply(update)
                }
                switch outcome {
                case .finished(let message): runStatus = "Finished: " + message
                case .blocked(let message): runStatus = "Paused: " + message
                case .preview(let action): runStatus = "Dry run: " + action
                case .stepLimit: runStatus = "Stopped at the step limit."
                }
            } catch is CancellationError {
                runStatus = "Stopped"
            } catch {
                runStatus = error.localizedDescription
            }
        }
    }

    private static func waitForMouseIdle() async throws {
        while CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .mouseMoved) < 0.7 ||
              CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .leftMouseDragged) < 0.7 {
            try await Task.sleep(for: .milliseconds(200))
        }
    }

    private func confirmAction(_ action: DesktopAction, reason: String) async throws -> Bool {
        try Task.checkCancellation()
        NSApp.unhide(nil)
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Allow this desktop action?"
        alert.informativeText = action.confirmationDetail + "\n\nModel's reason: " + reason
        alert.addButton(withTitle: "Allow once")
        alert.addButton(withTitle: "Stop")
        alert.buttons[0].keyEquivalent = ""
        alert.buttons[1].keyEquivalent = "\u{1b}"
        let approved = alert.runModal() == .alertFirstButtonReturn
        if approved {
            NSApp.hide(nil)
            try await Task.sleep(for: .milliseconds(350))
        }
        try Task.checkCancellation()
        return approved
    }

    func stopGoal() {
        runTask?.cancel()
        if isRunning { runStatus = "Stopping…" }
    }

    private func apply(_ progress: GoalProgress) {
        switch progress {
        case .observing(let step): runStatus = "Step \(step): observing desktop"
        case .deciding(let step, let image):
            snapshot = image
            runStatus = "Step \(step): asking model"
        case .proposed(let action): runStatus = "Proposed: " + action
        case .executed(let action): steps.append(action)
        case .paused(let message): runStatus = message
        }
    }

    func clearPreview() {
        snapshot = nil
        captureError = nil
    }
}

struct GoalView: View {
    @ObservedObject var draft: GoalDraft
    @StateObject private var voice = VoiceDictation()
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
                    .disabled(draft.isRunning || voice.isRecording)
                HStack {
                    Button(voice.isRecording ? "Stop dictation" : "Dictate goal") {
                        if voice.isRecording { voice.stop() }
                        else {
                            Task { await voice.start { transcript in draft.text = transcript } }
                        }
                    }
                    .disabled(draft.isRunning || voice.isStarting)
                    if !voice.status.isEmpty { Text(voice.status).font(.caption).foregroundStyle(.secondary) }
                }
                goalSection
                Divider()
                screenSection
                Divider()
                desktopSection
            }
            .padding(24)
        }
        .onExitCommand { voice.stop(); draft.stopGoal() }
        .onDisappear { voice.stop() }
        .onAppear { draft.refreshPermission() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { draft.refreshPermission() }
        }
    }

    private var goalSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Model connection").font(.headline)
            Group {
                TextField("API endpoint", text: $draft.endpoint)
                TextField("Model name", text: $draft.modelName)
                SecureField("API key (optional)", text: $draft.apiKey)
                HStack {
                    Button("Save model settings") { draft.saveSettings() }
                    Button("Load saved key") { draft.loadSavedKey() }
                }
                Text("Saving an empty key removes the saved key for this endpoint.").font(.caption).foregroundStyle(.secondary)
                if !draft.settingsStatus.isEmpty { Text(draft.settingsStatus).font(.caption) }
                Toggle("Dry run — preview next action", isOn: $draft.dryRun)
            }
            .disabled(draft.isRunning)
            Text("A model request includes the goal and screenshot. Use a local endpoint to keep them on your Mac.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Start goal") { draft.startGoal() }
                    .buttonStyle(.borderedProminent)
                    .disabled(draft.isRunning || draft.isCapturing || voice.isRecording || voice.isStarting || !draft.screenAuthorized || (!draft.dryRun && !draft.accessibilityAuthorized) || draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Stop") { draft.stopGoal() }.disabled(!draft.isRunning)
                if draft.isRunning { ProgressView().controlSize(.small) }
            }
            Text(draft.runStatus).font(.callout)
            ForEach(Array(draft.steps.enumerated()), id: \.offset) { index, step in
                Text("\(index + 1). \(step)").font(.caption).foregroundStyle(.secondary)
            }
        }
        .textFieldStyle(.roundedBorder)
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
                    Button("Open Settings") { draft.openPermissionSettings("Privacy_Accessibility") }
                    Button("Refresh permission") { draft.refreshPermission() }
                }
                Text("Enable OpenSkyDive in Privacy & Security → Accessibility to control the desktop.")
                    .font(.caption).foregroundStyle(.secondary)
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
                    .disabled(draft.isCapturing || draft.isRunning)
                } else {
                    Button("Allow screen recording") { draft.requestPermission() }
                    Button("Open Settings") { draft.openPermissionSettings("Privacy_ScreenCapture") }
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
            if !draft.screenAuthorized {
                Text("Enable OpenSkyDive in Privacy & Security → Screen & System Audio Recording. Reopen the app if macOS asks you to.")
                    .font(.caption).foregroundStyle(.secondary)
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
