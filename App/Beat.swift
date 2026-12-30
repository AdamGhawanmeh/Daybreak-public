import Speech
import AVFoundation
import SwiftUI

@MainActor final class Listener: ObservableObject {
    let engine = AVAudioEngine()
    private var job: SFSpeechRecognitionTask?
    @Published var message = "Say the word on the pulse"
    @Published var matched = false
    private var tapped = false
    func listen(_ word: String) async {
        guard let recognizer = SFSpeechRecognizer(locale:Locale(identifier:"en-US")), recognizer.supportsOnDeviceRecognition else {
            message = "Offline English recognition unavailable. Use Emergency Escape.";return
        }
        let allowed = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning:$0 == .authorized) }
        }
        guard allowed, await AVAudioApplication.requestRecordPermission(), !Task.isCancelled else {
            message = "Speech and microphone permissions needed.";return
        }
        do {
            // Waits for the ringer to let go of the session.
            try await Offstage.sound {
                try AVAudioSession.sharedInstance().setCategory(.playAndRecord,options:[.defaultToSpeaker])
                try AVAudioSession.sharedInstance().setActive(true)
            }
            guard !Task.isCancelled else { stop(); return }
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.requiresOnDeviceRecognition = true
            request.shouldReportPartialResults = true
            let input = engine.inputNode
            let format = input.outputFormat(forBus:0)
            guard format.sampleRate > 0, format.channelCount > 0 else { message = "No microphone input";return }
            input.installTap(onBus:0,bufferSize:1024,format:format) { buffer,_ in request.append(buffer) }
            tapped = true
            try engine.start()
            let start = Date().timeIntervalSinceReferenceDate
            job = recognizer.recognitionTask(with:request) { [weak self] result,error in
                let hit = result?.bestTranscription.segments.contains {
                    let t = start + $0.timestamp
                    return $0.substring.lowercased() == word && abs(t-t.rounded()) < 0.32
                } ?? false
                Task { @MainActor in
                    if result != nil { Watcher.shared.touch() }
                    if hit { self?.matched = true }
                    else if error != nil { self?.message = "Recognition stopped. Use Emergency Escape." }
                }
            }
        } catch { message = error.localizedDescription; stop() }
    }
    func stop() {
        engine.stop()
        if tapped {engine.inputNode.removeTap(onBus:0); tapped = false}
        job?.cancel(); job = nil
        Offstage.audio.async { try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation) }
    }
}
struct Beat: View {
    let pass: ()->Void
    @StateObject private var listener = Listener()
    @State private var word = ["apple","morning","yellow","window"].randomElement()!
    var body: some View {
        VStack {
            Text(listener.message)
            TimelineView(.animation){ context in
                let t = context.date.timeIntervalSinceReferenceDate
                Text(word).font(.largeTitle.bold()).scaleEffect(1.3 - abs(t-t.rounded())*0.6)
                    .foregroundStyle(.orange).padding()
            }
        }.task {await listener.listen(word)}
        .onChange(of:listener.matched){_,ok in if ok {pass()}}
        .onDisappear {listener.stop()}
    }
}
