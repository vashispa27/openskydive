import Carbon.HIToolbox
import CoreGraphics
import Foundation

struct ScreenPoint: Codable, Equatable, Sendable {
    let x: CGFloat
    let y: CGFloat
}

enum MouseButton: String, Codable, Sendable {
    case left, right
}

enum ScrollDirection: String, Codable, Sendable {
    case up, down, left, right
}

enum DesktopModifier: String, Codable, Sendable {
    case command, option, shift, control

    var flag: CGEventFlags {
        switch self {
        case .command: .maskCommand
        case .option: .maskAlternate
        case .shift: .maskShift
        case .control: .maskControl
        }
    }
}

enum DesktopKey: String, Codable, Sendable {
    case a, b, c, d, e, f, g, h, i, j, k, l, m
    case n, o, p, q, r, s, t, u, v, w, x, y, z
    case zero, one, two, three, four, five, six, seven, eight, nine
    case escape, enter, tab, space, backspace, delete, home, end, pageUp, pageDown
    case up, down, left, right

    var keyCode: CGKeyCode {
        let code: Int
        switch self {
        case .a: code = kVK_ANSI_A
        case .b: code = kVK_ANSI_B
        case .c: code = kVK_ANSI_C
        case .d: code = kVK_ANSI_D
        case .e: code = kVK_ANSI_E
        case .f: code = kVK_ANSI_F
        case .g: code = kVK_ANSI_G
        case .h: code = kVK_ANSI_H
        case .i: code = kVK_ANSI_I
        case .j: code = kVK_ANSI_J
        case .k: code = kVK_ANSI_K
        case .l: code = kVK_ANSI_L
        case .m: code = kVK_ANSI_M
        case .n: code = kVK_ANSI_N
        case .o: code = kVK_ANSI_O
        case .p: code = kVK_ANSI_P
        case .q: code = kVK_ANSI_Q
        case .r: code = kVK_ANSI_R
        case .s: code = kVK_ANSI_S
        case .t: code = kVK_ANSI_T
        case .u: code = kVK_ANSI_U
        case .v: code = kVK_ANSI_V
        case .w: code = kVK_ANSI_W
        case .x: code = kVK_ANSI_X
        case .y: code = kVK_ANSI_Y
        case .z: code = kVK_ANSI_Z
        case .zero: code = kVK_ANSI_0
        case .one: code = kVK_ANSI_1
        case .two: code = kVK_ANSI_2
        case .three: code = kVK_ANSI_3
        case .four: code = kVK_ANSI_4
        case .five: code = kVK_ANSI_5
        case .six: code = kVK_ANSI_6
        case .seven: code = kVK_ANSI_7
        case .eight: code = kVK_ANSI_8
        case .nine: code = kVK_ANSI_9
        case .escape: code = kVK_Escape
        case .enter: code = kVK_Return
        case .tab: code = kVK_Tab
        case .space: code = kVK_Space
        case .backspace: code = kVK_Delete
        case .delete: code = kVK_ForwardDelete
        case .home: code = kVK_Home
        case .end: code = kVK_End
        case .pageUp: code = kVK_PageUp
        case .pageDown: code = kVK_PageDown
        case .up: code = kVK_UpArrow
        case .down: code = kVK_DownArrow
        case .left: code = kVK_LeftArrow
        case .right: code = kVK_RightArrow
        }
        return CGKeyCode(code)
    }
}

/// Coordinates in these actions are always relative to the captured image.
enum DesktopAction: Equatable, Sendable {
    case click(at: ScreenPoint, button: MouseButton, count: Int)
    case typeText(String)
    case scroll(at: ScreenPoint, direction: ScrollDirection, lines: Int)
    case drag(from: ScreenPoint, to: ScreenPoint)
    case pressKey(DesktopKey, modifiers: [DesktopModifier])
    case openApp(String)
    case openFolder(String)
    case openURL(String)
}

/// Validated actions hold global macOS points and bounded event parameters.
enum PreparedDesktopAction: Equatable {
    case click(CGPoint, MouseButton, Int)
    case typeText(String)
    case scroll(CGPoint, ScrollDirection, Int32)
    case drag(CGPoint, CGPoint)
    case pressKey(DesktopKey, [DesktopModifier])
    case openApp(String)
    case openFolder(URL)
    case openURL(URL)
}

enum DesktopActionError: LocalizedError {
    case coordinateOutsideSnapshot
    case invalidClickCount
    case invalidScrollLines
    case invalidText
    case invalidFolder
    case invalidAppName
    case invalidURL
    case permissionRequired
    case eventCreationFailed
    case applicationNotFound(String)
    case openFailed

    var errorDescription: String? {
        switch self {
        case .coordinateOutsideSnapshot: "The action points outside the captured display."
        case .invalidClickCount: "A click must be single or double."
        case .invalidScrollLines: "A scroll must contain 1–100 lines."
        case .invalidText: "Text must contain 1–10,000 characters."
        case .invalidFolder: "Provide an absolute folder path or a path beginning with ~/."
        case .invalidAppName: "Provide an application name or bundle identifier."
        case .invalidURL: "Provide an absolute HTTP or HTTPS URL."
        case .permissionRequired: "Allow Accessibility access before controlling the desktop."
        case .eventCreationFailed: "macOS could not create the input event."
        case .applicationNotFound(let name): "Could not find the application \(name)."
        case .openFailed: "macOS could not open the destination."
        }
    }
}

enum DesktopActionValidator {
    static func prepare(_ action: DesktopAction, in snapshot: ScreenSnapshot) throws -> PreparedDesktopAction {
        func resolve(_ point: ScreenPoint) throws -> CGPoint {
            guard let global = snapshot.desktopPoint(x: point.x, y: point.y) else {
                throw DesktopActionError.coordinateOutsideSnapshot
            }
            return global
        }

        switch action {
        case .click(let point, let button, let count):
            guard (1...2).contains(count) else { throw DesktopActionError.invalidClickCount }
            return .click(try resolve(point), button, count)
        case .typeText(let text):
            guard (1...10_000).contains(text.utf16.count) else { throw DesktopActionError.invalidText }
            return .typeText(text)
        case .scroll(let point, let direction, let lines):
            guard (1...100).contains(lines) else { throw DesktopActionError.invalidScrollLines }
            return .scroll(try resolve(point), direction, Int32(lines))
        case .drag(let from, let to):
            return .drag(try resolve(from), try resolve(to))
        case .pressKey(let key, let modifiers):
            return .pressKey(key, modifiers)
        case .openApp(let name):
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.contains("/"), !trimmed.contains("\0") else {
                throw DesktopActionError.invalidAppName
            }
            return .openApp(trimmed)
        case .openFolder(let path):
            guard !path.contains("\0"), path.hasPrefix("/") || path.hasPrefix("~/") else {
                throw DesktopActionError.invalidFolder
            }
            let expanded = (path as NSString).expandingTildeInPath
            return .openFolder(URL(fileURLWithPath: expanded, isDirectory: true).standardizedFileURL)
        case .openURL(let address):
            guard let url = URL(string: address),
                  ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
                  let host = url.host, !host.isEmpty,
                  url.user == nil, url.password == nil else {
                throw DesktopActionError.invalidURL
            }
            return .openURL(url)
        }
    }
}
