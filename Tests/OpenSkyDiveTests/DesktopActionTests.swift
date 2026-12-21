import CoreGraphics
import Foundation

@main
struct DesktopActionTests {
    static func main() throws {
        let context = CGContext(data: nil, width: 800, height: 400,
                                bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let screen = ScreenSnapshot(image: context.makeImage()!,
                                    displayBounds: CGRect(x: -100, y: 50, width: 1600, height: 800))
        let point = ScreenPoint(x: 400, y: 200)
        let click = try DesktopActionValidator.prepare(.click(at: point, button: .left, count: 2), in: screen)
        precondition(click == .click(CGPoint(x: 700, y: 450), .left, 2), "Scaled desktop coordinate mapping")

        for invalidPoint in [ScreenPoint(x: -1, y: 0), ScreenPoint(x: 800, y: 0),
                             ScreenPoint(x: 0, y: 400), ScreenPoint(x: .nan, y: 0),
                             ScreenPoint(x: 0, y: .infinity)] {
            try expectRejected(.click(at: invalidPoint, button: .left, count: 1), in: screen)
        }

        try expectRejected(.drag(from: point, to: ScreenPoint(x: 20, y: 400)), in: screen)
        for action in [DesktopAction.click(at: point, button: .left, count: 3),
                       .scroll(at: point, direction: .down, lines: 0),
                       .scroll(at: point, direction: .up, lines: 101),
                       .typeText(""), .typeText(String(repeating: "a", count: 10_001))] {
            try expectRejected(action, in: screen)
        }
        for address in ["file:///Applications", "javascript:alert(1)", "https://", "https://user:pass@example.com"] {
            try expectRejected(.openURL(address), in: screen)
        }
        try expectRejected(.openApp("/Applications/Calculator.app"), in: screen)

        let app = try DesktopActionValidator.prepare(.openApp(" Calculator "), in: screen)
        precondition(app == .openApp("Calculator"), "Application name normalization")
        let url = try DesktopActionValidator.prepare(.openURL("https://example.com"), in: screen)
        precondition(url == .openURL(URL(string: "https://example.com")!), "HTTPS URL validation")
        let folder = try DesktopActionValidator.prepare(.openFolder("~/Documents"), in: screen)
        let expectedFolder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents", isDirectory: true).standardizedFileURL
        precondition(folder == .openFolder(expectedFolder))
        try expectRejected(.openFolder("relative/path"), in: screen)
        try expectRejected(.openFolder("file:///tmp"), in: screen)
        print("Desktop action validation checks passed.")
    }

    private static func expectRejected(_ action: DesktopAction, in screen: ScreenSnapshot) throws {
        do {
            _ = try DesktopActionValidator.prepare(action, in: screen)
            preconditionFailure("Accepted an invalid desktop action")
        } catch is DesktopActionError {
            // Only the validation error is expected here.
        }
    }
}
