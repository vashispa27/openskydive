import CoreGraphics
import Foundation

@MainActor
final class MockVision: VisionModel {
    var decisions: [VisionDecision]
    var histories: [[String]] = []
    init(_ decisions: [VisionDecision]) { self.decisions = decisions }
    func nextDecision(goal: String, history: [String], snapshot: ScreenSnapshot) async throws -> VisionDecision {
        histories.append(history)
        return decisions.removeFirst()
    }
}

private actor ScriptedTransport {
    private var responses: [String] = [
        #"{"type":"openFolder","path":"~/Documents","reason":"Show the documents folder","requiresConfirmation":true}"#,
        #"{"type":"typeText","text":"private sample","reason":"Enter sample text","requiresConfirmation":false}"#,
        #"{"type":"finished","message":"Done"}"#
    ]
    private(set) var histories: [[String]] = []

    func send(_ request: URLRequest) throws -> (Data, URLResponse) {
        let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
        let messages = body["messages"] as! [[String: Any]]
        let parts = messages[1]["content"] as! [[String: Any]]
        let context = try JSONSerialization.jsonObject(with: Data((parts[0]["text"] as! String).utf8)) as! [String: Any]
        histories.append(context["recentSteps"] as! [String])
        let data = try JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": responses.removeFirst()]]]])
        return (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

@main
struct GoalRunnerTests {
    @MainActor static func main() async throws {
        let context = CGContext(data: nil, width: 80, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let snapshot = ScreenSnapshot(image: context.makeImage()!, displayBounds: CGRect(x: 0, y: 0, width: 160, height: 80))
        let action = DesktopAction.click(at: ScreenPoint(x: 10, y: 20), button: .left, count: 1)
        let suggestion = VisionDecision.action(action, reason: "Click", requiresConfirmation: false)
        var executed: [DesktopAction] = []
        let model = MockVision([suggestion, .finished("Done")])
        let runner = GoalRunner(model: model, capture: { snapshot }, execute: { action, _ in executed.append(action) }, settlingDelay: .zero, confirm: { _, _ in true })
        var progressCount = 0
        let result = try await runner.run(goal: "Click", dryRun: false) { _ in progressCount += 1 }
        precondition(result == .finished("Done") && executed == [action] && progressCount == 6)
        precondition(model.histories == [[], [action.summary]])

        let dry = GoalRunner(model: MockVision([suggestion]), capture: { snapshot }, execute: { _, _ in preconditionFailure("Dry run executed input") })
        let preview = try await dry.run(goal: "Click", dryRun: true) { _ in }
        precondition(preview == .preview(action.summary))

        let limit = GoalRunner(model: MockVision([suggestion]), capture: { snapshot }, execute: { _, _ in }, maximumSteps: 1, settlingDelay: .zero, confirm: { _, _ in true })
        let limited = try await limit.run(goal: "Click", dryRun: false) { _ in }
        precondition(limited == .stepLimit)

        let sensitive = GoalRunner(model: MockVision([.action(action, reason: "Sensitive", requiresConfirmation: true)]), capture: { snapshot }, execute: { _, _ in preconditionFailure("Executed unconfirmed action") })
        let blocked = try await sensitive.run(goal: "Click", dryRun: false) { _ in }
        precondition(blocked == .blocked("Confirmation declined: \(action.summary)"))

        let conservative = GoalRunner(model: MockVision([suggestion]), capture: { snapshot }, execute: { _, _ in preconditionFailure("Clicked without approval") })
        let declined = try await conservative.run(goal: "Click", dryRun: false) { _ in }
        precondition(declined == .blocked("Confirmation declined: \(action.summary)"))
        let changed = MockVision([suggestion, .finished("Desktop changed")])
        let reobserve = GoalRunner(model: changed, capture: { snapshot }, execute: { _, _ in preconditionFailure("Executed stale action") }, beforeAction: { false })
        let reobserved = try await reobserve.run(goal: "Click", dryRun: false) { _ in }
        precondition(reobserved == .finished("Desktop changed") && changed.histories == [[], []])

        precondition(DesktopAction.typeText("private text").summary == "Type text")
        precondition(DesktopAction.openURL("https://example.com/private").summary == "Open website")
        let invalid = GoalRunner(model: MockVision([.action(.click(at: ScreenPoint(x: 90, y: 20), button: .left, count: 1), reason: "Invalid", requiresConfirmation: false)]), capture: { snapshot }, execute: { _, _ in preconditionFailure("Executed invalid action") })
        do {
            _ = try await invalid.run(goal: "Click", dryRun: false) { _ in }
            preconditionFailure("Accepted invalid action")
        } catch DesktopActionError.coordinateOutsideSnapshot { }

        let cancellable = Task { @MainActor in
            try await dry.run(goal: "Click", dryRun: true) { _ in }
        }
        cancellable.cancel()
        do {
            _ = try await cancellable.value
            preconditionFailure("Run ignored cancellation")
        } catch is CancellationError { }
        let cancelledDuringConfirmation = GoalRunner(model: MockVision([suggestion]), capture: { snapshot },
            execute: { _, _ in preconditionFailure("Executed after cancellation") }, confirm: { _, _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return true
            })
        let confirmationTask = Task { @MainActor in
            try await cancelledDuringConfirmation.run(goal: "Click", dryRun: false) { _ in }
        }
        do {
            _ = try await confirmationTask.value
            preconditionFailure("Confirmation ignored cancellation")
        } catch is CancellationError { }

        let transport = ScriptedTransport()
        let config = try VisionModelConfiguration(baseURL: "http://localhost:11434/v1", model: "mock")
        let client = try VisionModelClient(configuration: config) { request in try await transport.send(request) }
        var confirmations = 0
        var observations = 0
        var actions: [DesktopAction] = []
        let integrated = GoalRunner(model: client, capture: { observations += 1; return snapshot },
            execute: { action, _ in actions.append(action) }, settlingDelay: .zero,
            confirm: { _, _ in confirmations += 1; return true })
        let outcome = try await integrated.run(goal: "Open Documents and enter a sample", dryRun: false) { _ in }
        let histories = await transport.histories
        precondition(outcome == .finished("Done") && observations == 3 && confirmations == 2)
        precondition(actions == [.openFolder("~/Documents"), .typeText("private sample")])
        precondition(histories == [[], ["Open folder"], ["Open folder", "Type text"]])
        print("Goal runner and end-to-end mocked model checks passed.")
    }
}
