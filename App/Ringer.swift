import AVFoundation
import AlarmKit
import MediaPlayer
import UIKit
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
    /// Readings in a row with the built-in speaker as the output. Just after a change iOS can still report the volume of the headphones.
    private var onSpeaker = 0
    nonisolated static var wantsSpeaker: Bool { UserDefaults.standard.object(forKey:"useSpeaker") as? Bool ?? true }
    private let speaker = Speaker()
    private let volume = VolumeHold()
    private var waiting: Speaker.Order?
    private var busy = false

    var isPlaying: Bool { sounding != nil }
    /// The app itself holds the user's attention, so system alerts can wait. Muted media volume means it does not,
    /// and neither does an alarm that went to headphones against the setting.
    var isCovering: Bool { sounding == .hushed || ((sounding == .ring || sounding == .mission) && loudness >= 0.2 && (onSpeaker > 0 || !Self.wantsSpeaker)) }

    /// `shares` leaves the audio session to the microphone of a sleep recording.
    func apply(_ next: AudioRole, for a: Occurrence?, shares: Bool = false) {
        role = next
        waiting = Speaker.Order(role:next,occurrence:a?.id,rule:a?.rule,shares:shares)
        guard volume.isHeld, ![.ring,.mission,.hushed].contains(next) else { return pump() }
        // Each output has its own volume. The old one goes back while the speaker is still the output, and in silence.
        Offstage.audio.async { [speaker] in speaker.stop() }
        volume.release(onSpeaker:onSpeaker > 0)
        Task { try? await Task.sleep(for:.milliseconds(300)); pump() }
    }
    /// Only ever for the built-in speaker. Full volume in headphones could hurt someone.
    private func raise(for order: Speaker.Order) {
        guard role == .ring || role == .mission, isPlaying, onSpeaker >= 2, let rule = order.rule,
              UserDefaults.standard.object(forKey:"keepVolume") as? Bool ?? true else { return }
        volume.hold(Float(rule.volume),current:loudness)
    }
    func reset() { Offstage.audio.async { [speaker] in speaker.reset() } }
    func warmUp() { Offstage.audio.async { [speaker] in speaker.warmUp() } }
    /// One order at a time. While the audio system is slow only the newest one is kept.
    private func pump() {
        guard !busy, let order = waiting else { return }
        waiting = nil; busy = true
        Offstage.audio.async { [speaker] in
            let (playing,volume,isSpeaker) = speaker.run(order)
            Task { @MainActor in
                let before = (self.isPlaying,self.isCovering)
                self.sounding = playing ? order.role : nil
                self.loudness = volume
                self.onSpeaker = playing && isSpeaker ? self.onSpeaker + 1 : 0
                self.busy = false
                self.raise(for:order)
                self.pump()
                if before != (self.isPlaying,self.isCovering) || self.onSpeaker == 1 && order.role != .silent { Conductor.shared.beatSoon() }
            }
        }
    }
}

/// Lives on the audio queue.
private final class Speaker: @unchecked Sendable {
    struct Order { let role: AudioRole; let occurrence: UUID?; let rule: Rule?; let shares: Bool }
    private lazy var voice = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    private var role = AudioRole.off
    private var source = ""
    private var occurrence: UUID?
    private var spokenAt = Date.distantPast
    /// When this occurrence was first heard. The gentle rise and the louder tone count from here.
    private var began = Date.distantPast
    private var isPlaying: Bool { player?.isPlaying == true }

    func run(_ order: Order) -> (playing: Bool, volume: Float, speaker: Bool) {
        let previous = role
        role = order.role
        switch order.role {
        case .off:
            guard previous != .off || player != nil else { break }
            if occurrence != nil { voice.stopSpeaking(at:.immediate) }
            player?.stop()
            reset(); occurrence = nil
            guard !order.shares else { break }
            try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)
        case .silent:
            if occurrence != nil { voice.stopSpeaking(at:.immediate) }
            occurrence = nil
            if source != "Silence" || !isPlaying { load(Bundle.main.url(forResource:"Silence",withExtension:"wav"),name:"Silence",options:.mixWithOthers,volume:1) }
        case .gentle:
            // The alarm counts as new when it rings.
            occurrence = nil
            let tone = Tones.soft(order.rule?.tone)
            guard source != tone || !isPlaying else { break }
            load(Tones.url(tone),name:tone,options:.duckOthers,volume:0.04,shares:order.shares)
            player?.setVolume(0.5,fadeDuration:Occurrence.gentleRise)
        case .ring,.mission,.hushed:
            guard let id = order.occurrence, let rule = order.rule else { break }
            let now = Date()
            if occurrence != id { began = now; spokenAt = now.addingTimeInterval(-27); occurrence = id } // The first words come after three seconds.
            let loud = rule.backupAfter > 0 && now.timeIntervalSince(began) >= Double(rule.backupAfter)
            let tone = loud ? Tones.loudest : rule.tone ?? Tones.standard
            let full: Float = role == .ring ? 1 : role == .hushed ? 0 : 0.45
            // The rise goes on where it was, also after a mission was left alone.
            let rise = max(0,Double(loud ? 0 : rule.gentleSeconds) - now.timeIntervalSince(began))
            if source == tone, !isPlaying { resume(); player?.setVolume(full,fadeDuration:role == .ring && rise > 1 ? rise : 0.6) }
            if isPlaying { stayOnSpeaker() }
            if source != tone || !isPlaying {
                load(Tones.url(tone),name:tone,options:.duckOthers,volume:role == .hushed ? 0 : 0.05)
                player?.setVolume(full,fadeDuration:rise > 1 ? rise : 1)
            } else if previous != role { player?.setVolume(full,fadeDuration:role == .ring && rise > 1 ? rise : 0.6) }
            let words = rule.speakTime || rule.speakLabel
            guard role != .hushed else { if words { voice.stopSpeaking(at:.immediate) }; break }
            if rule.vibrate { AudioServicesPlaySystemSound(kSystemSoundID_Vibrate) }
            if words { speak(rule,at:now) }
        }
        return (isPlaying,isPlaying ? AVAudioSession.sharedInstance().outputVolume : 0,Self.isOnSpeaker)
    }
    func reset() { player = nil; source = "" }
    func stop() { player?.stop(); reset() }
    private static var isOnSpeaker: Bool {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        return !outputs.isEmpty && outputs.allSatisfy { $0.portType == .builtInSpeaker }
    }
    /// The alarm screen of iOS interrupts the sound once. The same player goes on, so the output stays what it was.
    private func resume() {
        do { try activate(.duckOthers,alarm:true); player?.play() } catch { reset() }
    }
    /// Headphones can connect, or iOS can choose them, while the alarm rings.
    private func stayOnSpeaker() {
        guard Ringer.wantsSpeaker, !Self.isOnSpeaker else { return }
        try? activate(.duckOthers,alarm:true)
    }
    /// An alarm keeps one category from its first to its last sound. It names no Bluetooth option, so headphones are not
    /// even a choice for iOS. Passing through `.playback` would send the sound to them each time.
    private func activate(_ options: AVAudioSession.CategoryOptions, alarm: Bool) throws {
        let session = AVAudioSession.sharedInstance(), speaker = alarm && Ringer.wantsSpeaker
        let category: AVAudioSession.Category = speaker ? .playAndRecord : .playback
        let options = speaker ? options.union([.mixWithOthers,.defaultToSpeaker]) : options
        if session.category != category || session.categoryOptions != options { try session.setCategory(category,options:options) }
        try session.setActive(true)
        if speaker, !Self.isOnSpeaker { try session.overrideOutputAudioPort(.speaker) }
    }
    /// The first sound makes iOS load its audio parts, which can hold up every thread of the app. Silent, and other apps keep playing.
    func warmUp() {
        guard player == nil, let url = Bundle.main.url(forResource:"Silence",withExtension:"wav") else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback,options:.mixWithOthers)
        _ = try? AVAudioPlayer(contentsOf:url).prepareToPlay()
        try? session.setActive(false)
    }
    /// Again half a minute after the last words ended.
    private func speak(_ rule: Rule, at now: Date) {
        if voice.isSpeaking { spokenAt = now; return }
        guard now.timeIntervalSince(spokenAt) >= 30 else { return }
        spokenAt = now
        let parts = [rule.speakTime ? "It is \(now.formatted(date:.omitted,time:.shortened))." : nil,rule.speakLabel ? rule.name : nil]
        voice.speak(AVSpeechUtterance(string:parts.compactMap { $0 }.joined(separator:" ")))
    }
    private func load(_ url: URL?, name: String, options: AVAudioSession.CategoryOptions, volume: Float, shares: Bool = false) {
        guard let url else { return }
        do {
            // Mixable in all cases. iOS refuses to start a session that interrupts others from the background.
            if shares { try AVAudioSession.sharedInstance().setActive(true) } else { try activate(options,alarm:name != "Silence") }
            let next = try AVAudioPlayer(contentsOf:url)
            next.numberOfLoops = name == "Silence" ? 0 : -1 // Repeated by the next beat, which keeps the app awake in between.
            next.volume = volume
            guard next.play() else { return }
            player?.stop()
            player = next; source = name
        } catch { reset() } // The next beat retries. AlarmKit backups are unaffected.
    }
}

/// Raises the brightness of the screen with the sunrise and gives the old level back afterwards.
@MainActor final class ScreenLight {
    private var before: CGFloat?, set: CGFloat = 0
    /// The user turned it down, so it stays there.
    private var refused = false
    private var screen: UIScreen? { UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen }.first }
    func hold(_ light: Double) {
        guard UserDefaults.standard.object(forKey:"brighten") as? Bool ?? true, let screen else { return }
        let now = screen.brightness
        guard let before else { before = now; set = now; return }
        if now < set - 0.03 { refused = true }
        let next = max(before,before + (1-before)*light)
        guard !refused, next > now + 0.004 else { return }
        screen.brightness = next; set = next
    }
    func release() {
        guard let old = before else { return }
        // Changed by hand in the meantime: that level stays.
        if !refused, let screen, abs(screen.brightness - set) < 0.03 { screen.brightness = old }
        before = nil; refused = false
    }
}

/// Holds the media volume at the level chosen for the alarm and gives the old level back afterwards.
/// The slider of the system volume view is the only public way to set it.
@MainActor final class VolumeHold {
    private lazy var view = MPVolumeView(frame:CGRect(x:-200,y:-200,width:1,height:1))
    private var before: Float?
    var isHeld: Bool { before != nil }
    private var slider: UISlider? { view.subviews.compactMap { $0 as? UISlider }.first }
    func hold(_ level: Float, current: Float) {
        guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
        if view.superview !== window { window.addSubview(view) }
        if before == nil { before = current }
        // Louder is fine. Only turning it down is undone.
        if current < level - 0.02 { set(level) }
    }
    func release(onSpeaker: Bool) {
        guard let old = before else { return }
        before = nil
        if onSpeaker { set(old) }
        view.removeFromSuperview()
    }
    private func set(_ level: Float) { slider?.setValue(level,animated:false); slider?.sendActions(for:.touchUpInside) }
}
