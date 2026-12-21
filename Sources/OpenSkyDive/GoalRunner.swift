import Foundation

extension DesktopAction {
    // A model cannot reliably classify a click or keyboard action from pixels alone.
    var needsConfirmation: Bool {
        switch self {
        case .scroll, .openApp: false
        case .click, .typeText, .drag, .pressKey, .openFolder, .openURL: true
        }
    }

    var confirmationDetail: String {
        switch self {
        case .typeText(let text): "Type this text:\n\(text)"
        case .openApp(let name): "Open application \(name)"
        case .openFolder(let path): "Open folder \(path)"
        case .openURL(let url): "Open website \(url)"
        default: summary
        }
    }

    /// Step descriptions omit typed text and destination URLs.
    var summary: String {
        switch self {
        case .click(let point, let button, let count): "\(count == 2 ? "Double-click" : "Click") \(button.rawValue) at (\(Int(point.x)), \(Int(point.y)))"
        case .typeText: "Type text"
        case .scroll(let point, let direction, let lines): "Scroll \(direction.rawValue) \(lines) lines at (\(Int(point.x)), \(Int(point.y)))"
        case .drag(let from, let to): "Drag from (\(Int(from.x)), \(Int(from.y))) to (\(Int(to.x)), \(Int(to.y)))"
        case .pressKey(let key, let modifiers): "Press \((modifiers.map(\.rawValue) + [key.rawValue]).joined(separator: "+"))"
        case .openApp: "Open application"
        case .openFolder: "Open folder"
        case .openURL: "Open website"
        }
    }
}

enum GoalProgress {
    case observing(Int)
    case deciding(Int, ScreenSnapshot)
    case proposed(String)
    case executed(String)
    case paused(String)
}

enum GoalOutcome: Equatable {
    case finished(String)
    case blocked(String)
    case preview(String)
    case stepLimit
}

@MainActor
struct GoalRunner {
    typealias Capture = @MainActor () async throws -> ScreenSnapshot
    typealias Execute = @MainActor (DesktopAction, ScreenSnapshot) async throws -> Void
    private let model: any VisionModel
    private let capture: Capture
    private let execute: Execute
    typealias Confirm = @MainActor (DesktopAction, String) async throws -> Bool
    typealias BeforeAction = @MainActor () async throws -> Bool
    private let confirm: Confirm
    private let beforeAction: BeforeAction
    private let maximumSteps: Int
    private let settlingDelay: Duration

    init(model: any VisionModel, capture: @escaping Capture, execute: @escaping Execute,
         maximumSteps: Int = 20, settlingDelay: Duration = .milliseconds(450),
         confirm: @escaping Confirm = { _, _ in false },
         beforeAction: @escaping BeforeAction = { true }) {
        self.model = model
        self.capture = capture
        self.execute = execute
        self.confirm = confirm
        self.beforeAction = beforeAction
        self.maximumSteps = max(1, min(100, maximumSteps))
        self.settlingDelay = settlingDelay
    }

    func run(goal: String, dryRun: Bool, progress: (GoalProgress) -> Void) async throws -> GoalOutcome {
        var history: [String] = []
        for step in 1...maximumSteps {
            try Task.checkCancellation()
            progress(.observing(step))
            let snapshot = try await capture()
            try Task.checkCancellation()
            progress(.deciding(step, snapshot))
            let decision = try await model.nextDecision(goal: goal, history: history, snapshot: snapshot)
            try Task.checkCancellation()
            switch decision {
            case .finished(let message): return .finished(message)
            case .blocked(let message): return .blocked(message)
            case .action(let action, let reason, let requiresConfirmation):
                _ = try DesktopActionValidator.prepare(action, in: snapshot)
                let summary = action.summary
                progress(.proposed(summary))
                if dryRun { return .preview(summary) }
                if try await !beforeAction() {
                    progress(.paused("Desktop changed; observing again"))
                    continue
                }
                if requiresConfirmation || action.needsConfirmation {
                    guard try await confirm(action, reason) else {
                        return .blocked("Confirmation declined: \(summary)")
                    }
                }
                try Task.checkCancellation()
                try await execute(action, snapshot)
                try Task.checkCancellation()
                history.append(summary)
                progress(.executed(summary))
                try await Task.sleep(for: settlingDelay)
            }
        }
        return .stepLimit
    }
}
