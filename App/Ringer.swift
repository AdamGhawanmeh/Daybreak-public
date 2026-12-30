import AVFoundation
import AlarmKit
import WakeCore

/// Every call into the audio system and AlarmKit goes through here. Both wait for other processes, sometimes for a long
/// time, and the ringing screen has to appear regardless.
enum Offstage {
    /// Serial, so a session that is being closed is closed before the next one starts.
    static let audio = DispatchQueue(label:"daybreak.audio",qos:.userInitiated)
    private static let alarms = DispatchQueue(label:"daybreak.alarms",qos:.userInitiated)

    static func sound<T>(_ work: @escaping () throws -> T) async throws -> T { try await run(audio,work) }
    static func states() async throws -> [UUID:Alarm.State] {
        try await run(alarms) { Dictionary(try AlarmManager.shared.alarms.map { ($0.id,$0.state) },uniquingKeysWith:{ first,_ in first }) }
    }
    static func isAuthorized() async -> Bool { (try? await run(alarms) { AlarmManager.shared.authorizationState == .authorized }) ?? false }
    /// Ends an alert that is sounding, or withdraws one that is still to come. False when iOS refuses.
    @discardableResult static func end(_ id: UUID, sounding: Bool) async -> Bool {
        (try? await run(alarms) { try sounding ? AlarmManager.shared.stop(id:id) : AlarmManager.shared.cancel(id:id) }) != nil
    }
    private static func run<T>(_ queue: DispatchQueue,_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { next in queue.async { next.resume(with:Result { try work() }) } }
    }
}

/// Plays whatever `Handoff` asks for. Orders are idempotent, so every beat can repeat the current one and heal an interruption.
@MainActor final class Ringer {
    private(set) var role = AudioRole.off
    /// What the audio system reported after the last order.
    private var sounding = AudioRole?.none
    private var loudness: Float = 0
    private let speaker = Speaker()
    private var waiting: Speaker.Order?
    private var busy = false

    var isPlaying: Bool { sounding != nil }
    /// The app itself holds the user's attention, so system alerts can wait. Muted media volume means it does not.
    var isCovering: Bool { sounding == .hushed || ((sounding == .ring || sounding == .mission) && loudness >= 0.2) }

    func apply(_ next: AudioRole, for a: Occurrence?) {
        role = next
        waiting = Speaker.Order(role:next,occurrence:a?.id,rule:a?.rule)
        pump()
    }
    func reset() { Offstage.audio.async { [speaker] in speaker.reset() } }
    /// One order at a time. While the audio system is slow only the newest one is kept.
    private func pump() {
        guard !busy, let order = waiting else { return }
        waiting = nil; busy = true
        Offstage.audio.async { [speaker] in
            let (playing,volume) = speaker.run(order)
            Task { @MainActor in
                let before = (self.isPlaying,self.isCovering)
                self.sounding = playing ? order.role : nil
                self.loudness = volume
                self.busy = false
                self.pump()
                if before != (self.isPlaying,self.isCovering) { Conductor.shared.beat() }
            }
        }
    }
}

/// Lives on the audio queue.
private final class Speaker: @unchecked Sendable {
    struct Order { let role: AudioRole; let occurrence: UUID?; let rule: Rule? }
    private lazy var voice = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    private var role = AudioRole.off
    private var source = ""
    private var occurrence: UUID?
    private var spokenAt = Date.distantPast
    private var isPlaying: Bool { player?.isPlaying == true }

    func run(_ order: Order) -> (Bool,Float) {
        let previous = role
        role = order.role
        switch order.role {
        case .off:
            guard previous != .off || player != nil else { break }
            if occurrence != nil { voice.stopSpeaking(at:.immediate) }
            player?.stop()
            reset(); occurrence = nil
            try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)
        case .silent:
            if occurrence != nil { voice.stopSpeaking(at:.immediate) }
            occurrence = nil
            if source != "Silence" || !isPlaying { load("Silence",options:.mixWithOthers,volume:1) }
        case .ring,.mission,.hushed:
            guard let id = order.occurrence, let rule = order.rule else { break }
            let tone = rule.tone ?? "Pulse", fresh = occurrence != id
            if fresh { spokenAt = Date() }
            occurrence = id
            let full: Float = role == .ring ? 1 : role == .hushed ? 0 : 0.45
            if source != tone || !isPlaying {
                load(tone,options:.duckOthers,volume:0.05)
                player?.setVolume(full,fadeDuration:fresh && rule.crescendo == true ? 30 : 1.2)
            } else if previous != role { player?.setVolume(full,fadeDuration:0.6) }
            guard rule.spoken == true else { break }
            if role == .hushed { voice.stopSpeaking(at:.immediate) }
            else if fresh || Date().timeIntervalSince(spokenAt) >= 30 {
                spokenAt = Date()
                voice.speak(AVSpeechUtterance(string:"\(rule.title). \(Date().formatted(date:.omitted,time:.shortened))"))
            }
        }
        return (isPlaying,isPlaying ? AVAudioSession.sharedInstance().outputVolume : 0)
    }
    func reset() { player = nil; source = "" }
    private func load(_ name: String, options: AVAudioSession.CategoryOptions, volume: Float) {
        guard let url = Bundle.main.url(forResource:name,withExtension:"wav") else { return }
        do {
            // Mixable in both cases. iOS refuses to start a session that interrupts others from the background.
            try AVAudioSession.sharedInstance().setCategory(.playback,options:options)
            try AVAudioSession.sharedInstance().setActive(true)
            let next = try AVAudioPlayer(contentsOf:url)
            next.numberOfLoops = -1
            next.volume = volume
            guard next.play() else { return }
            player?.stop()
            player = next; source = name
        } catch { reset() } // The next beat retries. AlarmKit backups are unaffected.
    }
}
