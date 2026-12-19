import CoreGraphics
import Foundation
import ScreenCaptureKit

struct ScreenSnapshot {
    let image: CGImage
    let displayBounds: CGRect

    /// Converts a point in the screenshot's pixel space into global desktop coordinates.
    func desktopPoint(x: CGFloat, y: CGFloat) -> CGPoint? {
        guard x.isFinite, y.isFinite,
              x >= 0, y >= 0,
              x < CGFloat(image.width), y < CGFloat(image.height) else {
            return nil
        }
        return CGPoint(
            x: displayBounds.minX + x / CGFloat(image.width) * displayBounds.width,
            y: displayBounds.minY + y / CGFloat(image.height) * displayBounds.height
        )
    }
}

enum ScreenObservationError: LocalizedError {
    case permissionRequired
    case displayUnavailable

    var errorDescription: String? {
        switch self {
        case .permissionRequired:
            "Allow Screen Recording in System Settings to capture your desktop. You may need to reopen the app."
        case .displayUnavailable:
            "The main display is unavailable."
        }
    }
}

@MainActor
struct ScreenObserver {
    var isAuthorized: Bool {
        CGPreflightScreenCaptureAccess()
    }

    func requestPermission() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    func capture() async throws -> ScreenSnapshot {
        guard isAuthorized else { throw ScreenObservationError.permissionRequired }

        let content = try await SCShareableContent.excludingDesktopWindows(
            false, onScreenWindowsOnly: true
        )
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else {
            throw ScreenObservationError.displayUnavailable
        }

        let ownApplications = content.applications.filter {
            $0.processID == ProcessInfo.processInfo.processIdentifier
        }
        let filter = SCContentFilter(
            display: display, excludingApplications: ownApplications, exceptingWindows: []
        )
        let bounds = CGDisplayBounds(display.displayID)
        let configuration = SCStreamConfiguration()
        // Limit the image size while preserving its aspect ratio for vision models.
        let scale = min(1, 1600 / max(CGFloat(display.width), CGFloat(display.height)))
        configuration.width = max(1, Int((CGFloat(display.width) * scale).rounded()))
        configuration.height = max(1, Int((CGFloat(display.height) * scale).rounded()))
        configuration.showsCursor = false

        let image = try await SCScreenshotManager.captureImage(
            contentFilter: filter, configuration: configuration
        )
        return ScreenSnapshot(image: image, displayBounds: bounds)
    }
}
