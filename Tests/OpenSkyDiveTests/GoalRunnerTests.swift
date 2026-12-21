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
        print("Goal runner checks passed.")
    }
}
