import AppKit
import ApplicationServices
import CoreGraphics

@MainActor
struct DesktopController {
    var isAuthorized: Bool { AXIsProcessTrusted() }

    func requestPermission() -> Bool {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// The caller runs its confirmation and dry-run checks before invoking this method.
    func execute(_ action: DesktopAction, in snapshot: ScreenSnapshot) async throws {
        let prepared = try DesktopActionValidator.prepare(action, in: snapshot)
        try Task.checkCancellation()

        switch prepared {
        case .openApp(let name):
            guard let url = applicationURL(named: name) else {
                throw DesktopActionError.applicationNotFound(name)
            }
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: .init())
        case .openFolder(let url):
            let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            guard values.isDirectory == true, values.isPackage != true else { throw DesktopActionError.invalidFolder }
            guard NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: url.path) else {
                throw DesktopActionError.openFailed
            }
        case .openURL(let url):
            guard NSWorkspace.shared.open(url) else { throw DesktopActionError.openFailed }
        default:
            guard isAuthorized else { throw DesktopActionError.permissionRequired }
            try await postInput(prepared)
        }
    }

    private func postInput(_ action: PreparedDesktopAction) async throws {
        switch action {
        case .click(let point, let button, let count):
            try click(point, button: button, count: count)
        case .typeText(let text):
            try await typeText(text)
        case .scroll(let point, let direction, let lines):
            try scroll(point, direction: direction, lines: lines)
        case .drag(let from, let to):
            try await drag(from: from, to: to)
        case .pressKey(let key, let modifiers):
            try pressKey(key, modifiers: modifiers)
        case .openApp, .openFolder, .openURL:
            break
        }
    }

    private func mouseEvent(_ type: CGEventType, at point: CGPoint, button: CGMouseButton = .left) throws -> CGEvent {
        guard let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: button) else {
            throw DesktopActionError.eventCreationFailed
        }
        return event
    }

    private func click(_ point: CGPoint, button: MouseButton, count: Int) throws {
        let mouseButton: CGMouseButton = button == .left ? .left : .right
        let downType: CGEventType = button == .left ? .leftMouseDown : .rightMouseDown
        let upType: CGEventType = button == .left ? .leftMouseUp : .rightMouseUp
        for index in 1...count {
            let down = try mouseEvent(downType, at: point, button: mouseButton)
            let up = try mouseEvent(upType, at: point, button: mouseButton)
            down.setIntegerValueField(.mouseEventClickState, value: Int64(index))
            up.setIntegerValueField(.mouseEventClickState, value: Int64(index))
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        }
    }

    private func scroll(_ point: CGPoint, direction: ScrollDirection, lines: Int32) throws {
        let vertical: Int32 = direction == .up ? lines : direction == .down ? -lines : 0
        let horizontal: Int32 = direction == .left ? lines : direction == .right ? -lines : 0
        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2,
                                  wheel1: vertical, wheel2: horizontal, wheel3: 0) else {
            throw DesktopActionError.eventCreationFailed
        }
        try mouseEvent(.mouseMoved, at: point).post(tap: .cghidEventTap)
        event.location = point
        event.post(tap: .cghidEventTap)
    }

    private func drag(from start: CGPoint, to end: CGPoint) async throws {
        let down = try mouseEvent(.leftMouseDown, at: start)
        let up = try mouseEvent(.leftMouseUp, at: start)
        down.post(tap: .cghidEventTap)
        defer { up.post(tap: .cghidEventTap) }

        // Give macOS a sequence of intermediate points so dragging works across windows.
        for step in 1...12 {
            try await Task.sleep(for: .milliseconds(15))
            let progress = CGFloat(step) / 12
            let point = CGPoint(x: start.x + (end.x - start.x) * progress,
                                y: start.y + (end.y - start.y) * progress)
            let event = try mouseEvent(.leftMouseDragged, at: point)
            event.post(tap: .cghidEventTap)
            up.location = point
        }
    }

    private func keyEvents(code: CGKeyCode) throws -> (down: CGEvent, up: CGEvent) {
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false) else {
            throw DesktopActionError.eventCreationFailed
        }
        return (down, up)
    }

    private func pressKey(_ key: DesktopKey, modifiers: [DesktopModifier]) throws {
        let events = try keyEvents(code: key.keyCode)
        let flags = modifiers.reduce(CGEventFlags()) { $0.union($1.flag) }
        events.down.flags = flags
        events.up.flags = flags
        events.down.post(tap: .cghidEventTap)
        events.up.post(tap: .cghidEventTap)
    }

    private func typeText(_ text: String) async throws {
        // Send Unicode directly without modifying the clipboard or assuming a keyboard layout.
        for scalar in text.unicodeScalars {
            try Task.checkCancellation()
            let units = Array(String(scalar).utf16)
            let events = try keyEvents(code: 0)
            events.down.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            events.up.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            events.down.post(tap: .cghidEventTap)
            events.up.post(tap: .cghidEventTap)
            // Yield so a long text action can be cancelled from the interface.
            await Task.yield()
        }
    }

    private func applicationURL(named name: String) -> URL? {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: name) {
            return url
        }
        let appName = name.hasSuffix(".app") ? name : name + ".app"
        let directories = [
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: "/Applications/Utilities"),
            URL(fileURLWithPath: "/System/Applications"),
            URL(fileURLWithPath: "/System/Applications/Utilities"),
            URL(fileURLWithPath: "/System/Library/CoreServices")
        ]
        return directories.map { $0.appendingPathComponent(appName) }.first {
            FileManager.default.fileExists(atPath: $0.path)
        }
    }
}
