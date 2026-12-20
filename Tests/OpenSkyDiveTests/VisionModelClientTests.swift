import CoreGraphics
import Foundation

@main
struct VisionModelClientTests {
    @MainActor
    static func main() async throws {
        let local = try VisionModelConfiguration(baseURL: "http://localhost:11434", model: "qwen3-vl:4b")
        precondition(local.endpoint.absoluteString == "http://localhost:11434/v1/chat/completions")
        let remote = try VisionModelConfiguration(baseURL: "https://example.com/api/v1/chat/completions", model: "vision-model")
        precondition(remote.endpoint.absoluteString == "https://example.com/api/v1/chat/completions")
        for endpoint in ["http://example.com/v1", "https://key@example.com", "file:///tmp", "https://example.com?key=secret"] {
            do {
                _ = try VisionModelConfiguration(baseURL: endpoint, model: "vision")
                preconditionFailure("Accepted an invalid endpoint")
            } catch VisionClientError.invalidEndpoint { }
        }

        let clickJSON = #"{"type":"click","point":{"x":40,"y":20},"button":"left","count":1,"reason":"Select item","requiresConfirmation":false}"#
        let click = VisionDecision.action(.click(at: ScreenPoint(x: 40, y: 20), button: .left, count: 1),
                                          reason: "Select item", requiresConfirmation: false)
        let decoded = try VisionDecision.decode(clickJSON)
        precondition(decoded == click)
        let fenced = try VisionDecision.decode("```json\n\(clickJSON)\n```")
        precondition(fenced == click)
        let missingConfirmation = try VisionDecision.decode(#"{"type":"openApp","name":"Calculator","reason":"Launch it"}"#)
        precondition(missingConfirmation == .action(.openApp("Calculator"), reason: "Launch it", requiresConfirmation: true))
        let terminal = try VisionDecision.decode(#"{"type":"finished","message":"Done"}"#)
        precondition(terminal == .finished("Done"))
        for malformed in ["hello", #"{"type":"click","reason":"Click"}"#, #"{"type":"pressKey","key":"unknown","modifiers":[],"reason":"Press"}"#] {
            do {
                _ = try VisionDecision.decode(malformed)
                preconditionFailure("Accepted an invalid decision")
            } catch VisionClientError.invalidDecision { }
        }

        let context = CGContext(data: nil, width: 80, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let snapshot = ScreenSnapshot(image: context.makeImage()!, displayBounds: CGRect(x: 0, y: 0, width: 160, height: 80))
        let fakeKey = "test-key"
        let client = try VisionModelClient(configuration: remote, apiKey: fakeKey) { request in
            precondition(request.httpMethod == "POST")
            precondition(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(fakeKey)")
            precondition(request.url == remote.endpoint)
            let body = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
            precondition(body["model"] as? String == "vision-model")
            let messages = body["messages"] as! [[String: Any]]
            let userContent = messages[1]["content"] as! [[String: Any]]
            let contextJSON = userContent[0]["text"] as! String
            let turn = try JSONSerialization.jsonObject(with: Data(contextJSON.utf8)) as! [String: Any]
            precondition(turn["goal"] as? String == "Select item")
            precondition(turn["recentSteps"] as? [String] == ["Opened app"])
            precondition(turn["imageWidth"] as? Int == 80)
            precondition(turn["imageHeight"] as? Int == 40)
            let image = (userContent[1]["image_url"] as! [String: String])["url"]!
            precondition(image.hasPrefix("data:image/jpeg;base64,"))
            precondition(!String(decoding: request.httpBody!, as: UTF8.self).contains(fakeKey))
            let response = try JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": clickJSON]]]])
            return (response, HTTPURLResponse(url: remote.endpoint, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let decision = try await client.nextDecision(goal: "Select item", history: ["Opened app"], snapshot: snapshot)
        precondition(decision == click)

        let denied = try VisionModelClient(configuration: local) { request in
            precondition(request.value(forHTTPHeaderField: "Authorization") == nil)
            return (Data("private provider body".utf8), HTTPURLResponse(url: local.endpoint, statusCode: 401, httpVersion: nil, headerFields: nil)!)
        }
        do {
            _ = try await denied.nextDecision(goal: "Test", history: [], snapshot: snapshot)
            preconditionFailure("Accepted an HTTP error")
        } catch VisionClientError.httpError(let status) {
            precondition(status == 401)
        }
        print("Vision model request and decision checks passed.")
    }
}
