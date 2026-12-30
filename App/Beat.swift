import AVFoundation
import Speech
import SwiftUI
import WakeCore

/// Plays the groove and listens, both on the audio queue. Nothing leaves the phone.
@MainActor final class Listener: ObservableObject {
    static let tempo = 0.75 // Seconds for each word. The groove has eight beats.
    @Published private(set) var problem: String?
    @Published private(set) var heard: [String] = []
    private let machine = Machine()
    private var job: SFSpeechRecognitionTask?

    /// Returns when the first beat sounds. Nil when this phone cannot listen.
    func start(music: Double) async -> Date? {
        heard = []
        guard let recognizer = SFSpeechRecognizer(locale:Locale(identifier:"en-US")), recognizer.supportsOnDeviceRecognition else {
            problem = "This iPhone cannot recognize English speech offline. Use Emergency Escape."; return nil
        }
        guard await AVAudioApplication.requestRecordPermission(), await Self.mayRecognize(), !Task.isCancelled else {
            if !Task.isCancelled { problem = "Allow the microphone and speech recognition in Settings, or use Emergency Escape." }
            return nil
        }
        let request = SFSpeechAudioBufferRecognitionRequest(), machine = machine
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        do {
            // Waits for the ringer to let go of the session.
            let began = try await Offstage.sound { try machine.start(feeding:request,music:music) }
            guard !Task.isCancelled else { stop(); return nil }
            job = recognizer.recognitionTask(with:request) { [weak self] result,_ in
                guard let words = result?.bestTranscription.segments.map({ $0.substring.lowercased() }) else { return }
                Task { @MainActor in
                    guard let self, self.job != nil, words != self.heard else { return }
                    self.heard = words; Watcher.shared.touch()
                }
            }
            return began
        } catch { problem = error.localizedDescription; stop(); return nil }
    }
    func stop() {
        job?.cancel(); job = nil
        Offstage.audio.async { [machine] in machine.stop() }
    }
    private static func mayRecognize() async -> Bool {
        await withCheckedContinuation { next in SFSpeechRecognizer.requestAuthorization { next.resume(returning:$0 == .authorized) } }
    }

    /// Lives on the audio queue.
    private final class Machine: @unchecked Sendable {
        private var engine: AVAudioEngine?
        private var player: AVAudioPlayer?
        struct Silent: LocalizedError { var errorDescription: String? { "The microphone is not available." } }
        func start(feeding request: SFSpeechAudioBufferRecognitionRequest, music: Double) throws -> Date {
            stop()
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord,options:[.defaultToSpeaker])
            try session.setActive(true)
            let engine = AVAudioEngine(), input = engine.inputNode, format = input.outputFormat(forBus:0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw Silent() }
            input.installTap(onBus:0,bufferSize:1024,format:format) { buffer,_ in request.append(buffer) }
            self.engine = engine
            try engine.start()
            if let url = Bundle.main.url(forResource:"Groove",withExtension:"wav") {
                player = try AVAudioPlayer(contentsOf:url)
                player?.numberOfLoops = -1; player?.volume = Float(music)
                player?.play()
            }
            return Date()
        }
        func stop() {
            guard let engine else { return }
            player?.stop(); player = nil
            engine.inputNode.removeTap(onBus:0); engine.stop()
            self.engine = nil
            try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)
        }
    }
}

struct Beat: View {
    let step: Step
    let pass: ()->Void
    private enum Stage: Equatable {
        case waiting, playing, passed, failed(Int)
        var kind: Int { switch self { case .waiting: 0; case .playing: 1; case .passed: 2; case .failed: 3 } }
    }
    /// Kept while the alarm rings in between, so it does get easier.
    @MainActor private static var failures = 0
    private static let words = ["apple","morning","yellow","window","river","coffee","garden","pillow","orange","mountain","pocket","summer"]
    @StateObject private var listener = Listener()
    @State private var score = BeatScore(cues:[])
    @State private var stage = Stage.waiting
    /// The word to say now. Negative during the lead-in.
    @State private var beat = -4
    @State private var hits = Set<Int>()
    @State private var runner: Task<Void,Never>?
    private var round: Int { max(0,min(beat,score.cues.count-1))/BeatScore.cells }
    var body: some View {
        VStack(spacing:22) {
            Spacer(minLength:0)
            Text(title).font(.title2.bold()).multilineTextAlignment(.center).contentTransition(.numericText())
            if !score.cues.isEmpty {
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:2),spacing:8) {
                    ForEach(0..<BeatScore.cells,id:\.self) { cell in
                        let i = round*BeatScore.cells + cell, now = stage == .playing && i == beat
                        Text(score.cues[i]).font(.title3.weight(.semibold)).frame(maxWidth:.infinity,minHeight:58)
                            .foregroundStyle(now ? Color.black : hits.contains(i) ? .mint : .white.opacity(i < beat ? 0.35 : 0.85))
                            .background(now ? Color.orange : hits.contains(i) ? .mint.opacity(0.16) : .panel,in:RoundedRectangle(cornerRadius:14,style:.continuous))
                            .scaleEffect(now ? 1.05 : 1)
                    }
                }.animation(.snappy(duration:0.14),value:beat)
            }
            if step.count > 1, stage == .playing { Text("Round \(round+1) of \(step.count)").font(.subheadline.weight(.medium)).foregroundStyle(.secondary) }
            if case .failed = stage { Button("Try again now") { Watcher.shared.touch(); stage = .waiting }.buttonStyle(Primary()) }
            Spacer(minLength:0)
        }
        .sensoryFeedback(.impact(weight:.light),trigger:beat).sensoryFeedback(.success,trigger:stage) { _,now in now == .passed }
        .onChange(of:listener.heard) { _,_ in hits = score.hits(heard:listener.heard,reached:beat+1) }
        .task(id:stage.kind) { if stage == .waiting { await play() } else if case .failed = stage { await wait() } }
        .onDisappear { runner?.cancel(); listener.stop() }
    }
    private var title: String {
        if let problem = listener.problem { return problem }
        switch stage {
        case .waiting: return "Say each word on the beat"
        case .playing: return beat < 0 ? "\(-beat)" : "Say it"
        case .passed: return "Well said"
        case .failed(let left): return "Heard \(hits.count) of \(score.cues.count) words. Next try in \(left) s."
        }
    }
    private func play() async {
        var g = SystemRandomNumberGenerator()
        score = BeatScore(words:Self.words,rounds:step.count,using:&g)
        hits = []; beat = -4
        guard let began = await listener.start(music:step.music) else { return }
        Watcher.shared.touch()
        stage = .playing
        // `stage` restarts the task that called this, so the beat runs on its own.
        runner = Task { await run(from:began) }
    }
    private func run(from began: Date) async {
        for n in -4..<score.cues.count {
            beat = n
            let wait = began.addingTimeInterval(Double(n+5)*Listener.tempo).timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(for:.seconds(wait)) }
            guard stage == .playing, !Task.isCancelled else { return }
        }
        try? await Task.sleep(for:.seconds(1)) // Recognition runs a little behind.
        guard stage == .playing, !Task.isCancelled else { return }
        hits = score.hits(heard:listener.heard,reached:score.cues.count)
        listener.stop()
        if score.passes(hits:hits.count,failures:Self.failures) {
            Self.failures = 0; stage = .passed
            try? await Task.sleep(for:.seconds(1))
            if !Task.isCancelled { pass() }
        } else { Self.failures += 1; stage = .failed(10) }
    }
    private func wait() async {
        for left in stride(from:9,through:0,by:-1) {
            try? await Task.sleep(for:.seconds(1))
            guard !Task.isCancelled, case .failed = stage else { return }
            stage = left == 0 ? .waiting : .failed(left)
        }
    }
}
