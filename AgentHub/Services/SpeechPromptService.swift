import AVFoundation
import Foundation
import Observation
import Speech

@MainActor
@Observable
final class SpeechPromptService {
    var isRecording = false
    var errorMessage: String?

    @ObservationIgnored private var audioEngine: AVAudioEngine?
    @ObservationIgnored private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var recognitionTask: SFSpeechRecognitionTask?
    @ObservationIgnored private let speechRecognizer = SFSpeechRecognizer(locale: Locale.current)

    func toggleRecording(onTranscript: @escaping (String) -> Void) async {
        if isRecording {
            stopRecording()
            return
        }
        await startRecording(onTranscript: onTranscript)
    }

    func stopRecording() {
        let hadActiveAudio = isRecording || audioEngine != nil || recognitionRequest != nil || recognitionTask != nil
        audioEngine?.stop()
        audioEngine?.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        audioEngine = nil
        recognitionRequest = nil
        recognitionTask = nil
        isRecording = false

        guard hadActiveAudio else { return }
        // Deactivate AVAudioSession off the main thread to prevent UI unresponsiveness (AVAudioSession_iOS.mm:978)
        Task.detached(priority: .utility) {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private func startRecording(onTranscript: @escaping (String) -> Void) async {
        errorMessage = nil

        let speechStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
        guard speechStatus == .authorized else {
            errorMessage = "Speech recognition permission is required for voice prompts."
            return
        }

        let micGranted = await AVAudioApplication.requestRecordPermission()
        guard micGranted else {
            errorMessage = "Microphone permission is required for voice prompts."
            return
        }

        guard let speechRecognizer, speechRecognizer.isAvailable else {
            errorMessage = "Speech recognizer is currently unavailable on this device."
            return
        }

        do {
            // Configure & activate AVAudioSession off the main thread to keep UI fluid
            try await Task.detached(priority: .userInitiated) {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.record, mode: .measurement, options: .duckOthers)
                try session.setActive(true, options: .notifyOthersOnDeactivation)
            }.value

            let engine = AVAudioEngine()
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true

            let inputNode = engine.inputNode
            let recordingFormat = inputNode.outputFormat(forBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { buffer, _ in
                request.append(buffer)
            }

            engine.prepare()
            try engine.start()

            self.audioEngine = engine
            self.recognitionRequest = request
            self.isRecording = true

            self.recognitionTask = speechRecognizer.recognitionTask(with: request) { [weak self] result, error in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if let result {
                        onTranscript(result.bestTranscription.formattedString)
                        if result.isFinal {
                            self.stopRecording()
                        }
                    } else if let error {
                        self.errorMessage = error.localizedDescription
                        self.stopRecording()
                    }
                }
            }
        } catch {
            errorMessage = "Could not start audio capture: \(error.localizedDescription)"
            stopRecording()
        }
    }
}
