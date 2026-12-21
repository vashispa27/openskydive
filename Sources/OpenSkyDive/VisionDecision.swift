import Foundation

/// A model may propose one desktop action, finish, or report that it is blocked.
enum VisionDecision: Equatable, Sendable {
    case action(DesktopAction, reason: String, requiresConfirmation: Bool)
    case finished(String)
    case blocked(String)

    static func decode(_ text: String) throws -> VisionDecision {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Some compatible servers wrap JSON in a Markdown code fence.
        let json: String
        if trimmed.hasPrefix("```"), trimmed.hasSuffix("```"),
           let firstNewline = trimmed.firstIndex(of: "\n") {
            json = String(trimmed[trimmed.index(after: firstNewline)..<trimmed.index(trimmed.endIndex, offsetBy: -3)])
        } else {
            json = trimmed
        }
        do {
            return try JSONDecoder().decode(DecisionPayload.self, from: Data(json.utf8)).decision
        } catch {
            // Model responses may contain private screen or typed text. Do not echo them.
            throw VisionClientError.invalidDecision
        }
    }
}

private struct DecisionPayload: Decodable {
    enum Kind: String, Decodable {
        case click, typeText, scroll, drag, pressKey, openApp, openFolder, openURL, finished, blocked
    }

    let decision: VisionDecision

    private enum CodingKeys: String, CodingKey {
        case type, reason, requiresConfirmation, point, button, count, text, direction, lines
        case from, to, key, modifiers, name, path, url, message
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(Kind.self, forKey: .type)

        switch kind {
        case .finished, .blocked:
            let message = try container.decode(String.self, forKey: .message)
            decision = kind == .finished ? .finished(message) : .blocked(message)
        default:
            let reason = try container.decode(String.self, forKey: .reason)
            // Missing confirmation metadata is treated conservatively.
            let confirmation = try container.decodeIfPresent(Bool.self, forKey: .requiresConfirmation) ?? true
            let action: DesktopAction
            switch kind {
            case .click:
                action = .click(at: try container.decode(ScreenPoint.self, forKey: .point),
                                button: try container.decode(MouseButton.self, forKey: .button),
                                count: try container.decode(Int.self, forKey: .count))
            case .typeText:
                action = .typeText(try container.decode(String.self, forKey: .text))
            case .scroll:
                action = .scroll(at: try container.decode(ScreenPoint.self, forKey: .point),
                                 direction: try container.decode(ScrollDirection.self, forKey: .direction),
                                 lines: try container.decode(Int.self, forKey: .lines))
            case .drag:
                action = .drag(from: try container.decode(ScreenPoint.self, forKey: .from),
                               to: try container.decode(ScreenPoint.self, forKey: .to))
            case .pressKey:
                action = .pressKey(try container.decode(DesktopKey.self, forKey: .key),
                                   modifiers: try container.decode([DesktopModifier].self, forKey: .modifiers))
            case .openApp:
                action = .openApp(try container.decode(String.self, forKey: .name))
            case .openFolder:
                action = .openFolder(try container.decode(String.self, forKey: .path))
            case .openURL:
                action = .openURL(try container.decode(String.self, forKey: .url))
            case .finished, .blocked:
                throw VisionClientError.invalidDecision
            }
            decision = .action(action, reason: reason, requiresConfirmation: confirmation)
        }
    }
}
