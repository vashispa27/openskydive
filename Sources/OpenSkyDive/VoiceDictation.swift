import AVFoundation
import Combine
import Foundation
import Speech

@MainActor
final class VoiceDictation: ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var isStarting = false
    @Published private(set) var status = ""
    private let engine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognition: SFSpeechRecognitionTask?
    private var sessionID = UUID()

    func start(onTranscript: @escaping @MainActor (String) -> Void) async {
        guard !isRecording, !isStarting else { return }
        guard Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil,
              Bundle.main.object(forInfoDictionaryKey: "NSSpeechRecognitionUsageDescription") != nil else {
            status = "Launch the packaged OpenSkyDive.app to use dictation."
            return
        }
        isStarting = true
        let id = UUID()
        sessionID = id
        defer { isStarting = false }
        status = "Requesting voice permissions…"
        let allowed = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { authorization in
                continuation.resume(returning: authorization == .authorized)
            }
        }
        guard sessionID == id else { return }
        guard allowed, await AVCaptureDevice.requestAccess(for: .audio) else {
            status = "Allow microphone and speech recognition in System Settings to dictate."
            return
        }
        guard sessionID == id else { return }
        guard let recognizer, recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            status = "On-device recognition is unavailable for the current language."
            return
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            status = "No microphone input is available."
            return
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
        do {
            engine.prepare()
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            status = "Could not start microphone input."
            return
        }
        self.request = request
        isRecording = true
        status = "Listening…"
        recognition = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let transcript = result?.bestTranscription.formattedString
            let finished = result?.isFinal == true
            let failed = error != nil
            Task { @MainActor [weak self] in
                guard let self, self.sessionID == id else { return }
                if let transcript { onTranscript(transcript) }
                if finished || failed {
                    self.stop()
                    if failed { self.status = "Dictation ended. You can edit or retry." }
                }
            }
        }
    }

    func stop() {
        sessionID = UUID()
        guard isRecording else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        recognition?.cancel()
        request = nil
        recognition = nil
        isRecording = false
        status = "Dictation stopped. Review your goal before starting."
    }
}
