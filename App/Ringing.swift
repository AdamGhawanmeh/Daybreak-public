import AVFoundation
import SwiftUI
import UIKit
import WakeCore

/// Plays whatever `Handoff` asks for. Calls are idempotent, so every beat can repeat the current role and heal an interruption.
@MainActor final class Ringer {
    private(set) var role = AudioRole.off
    private let voice = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    private var source = ""
    private var occurrence: UUID?
    private var spokenAt = Date.distantPast

    var isPlaying: Bool { player?.isPlaying == true }
    /// The app itself holds the user's attention, so system alerts can wait. Muted media volume means it does not.
    var isCovering: Bool {
        isPlaying && (role == .hushed || ((role == .ring || role == .mission) && AVAudioSession.sharedInstance().outputVolume >= 0.2))
    }

    func apply(_ next: AudioRole, for a: Occurrence?) {
        let previous = role
        role = next
        switch next {
        case .off:
            guard previous != .off || player != nil else { return }
            halt()
            try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)
        case .silent:
            if voice.isSpeaking { voice.stopSpeaking(at:.immediate) }
            occurrence = nil
            if source != "Silence" || !isPlaying { load("Silence",options:.mixWithOthers,volume:1) }
        case .ring,.mission,.hushed:
            guard let a else { return }
            let tone = a.rule.tone ?? "Pulse", fresh = occurrence != a.id
            if fresh { spokenAt = Date() }
            occurrence = a.id
            let full: Float = next == .ring ? 1 : next == .hushed ? 0 : 0.45
            if source != tone || !isPlaying {
                load(tone,options:.duckOthers,volume:0.05)
                player?.setVolume(full,fadeDuration:fresh && a.rule.crescendo == true ? 30 : 1.2)
            } else if previous != next { player?.setVolume(full,fadeDuration:0.6) }
            if next == .hushed { voice.stopSpeaking(at:.immediate) }
            if a.rule.spoken == true, next != .hushed, fresh || Date().timeIntervalSince(spokenAt) >= 30 {
                spokenAt = Date()
                voice.speak(AVSpeechUtterance(string:"\(a.rule.title). \(Date().formatted(date:.omitted,time:.shortened))"))
            }
        }
    }
    func reset() { player = nil; source = "" }
    private func halt() {
        voice.stopSpeaking(at:.immediate)
        player?.stop(); player = nil
        source = ""; occurrence = nil
    }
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

/// Remembers when a mission was last worked on.
@MainActor final class Watcher {
    static let shared = Watcher()
    private var last = Date()
    var limit: Int { let value = UserDefaults.standard.integer(forKey:"missionLimit"); return value > 0 ? value : Attention.standard }
    func touch() { last = Date() }
    func left(at now: Date) -> Int { Attention.left(since:last,limit:limit,at:now) }
}

/// Owns the clock. Each beat reads stored state, derives the phase and audio role, and schedules the next look.
@MainActor final class Conductor: ObservableObject {
    static let shared = Conductor()
    @Published private(set) var now = Date()
    let ringer = Ringer()
    private var foreground = false
    private var timer: Timer?
    private var renewing = false
    private var started = false
    private var store: AlarmStore { .shared }
    private var sleep: SleepTracker { .shared }
    private var attention: Watcher { .shared }
    private init() {}

    func start() {
        guard !started else { return }
        started = true
        UIDevice.current.isBatteryMonitoringEnabled = true
        let center = NotificationCenter.default
        center.addObserver(forName:AVAudioSession.interruptionNotification,object:nil,queue:.main) { _ in
            Task { @MainActor in Conductor.shared.beat() }
        }
        center.addObserver(forName:AVAudioSession.mediaServicesWereResetNotification,object:nil,queue:.main) { _ in
            Task { @MainActor in Conductor.shared.ringer.reset(); Conductor.shared.beat() }
        }
        center.addObserver(forName:UIApplication.willTerminateNotification,object:nil,queue:.main) { _ in
            MainActor.assumeIsolated { if let a = AlarmStore.shared.locked { AlarmStore.shared.postNotices(a) } }
        }
        store.refresh()
        beat()
    }
    /// `.inactive` covers permission prompts and Control Center. It changes nothing.
    func move(to phase: ScenePhase) {
        switch phase {
        case .active:
            foreground = true
            attention.touch()
            store.refresh()
            if let a = store.locked { Task { await store.comeBack(a.id) } } else { Task { await store.sync() } }
        case .background:
            guard foreground else { break }
            foreground = false
            if let a = store.locked { finishInBackground { await AlarmStore.shared.depart(a.id) } }
        default: return
        }
        beat()
    }
    private func finishInBackground(_ work: @escaping @MainActor () async -> Void) {
        let app = UIApplication.shared
        var id = UIBackgroundTaskIdentifier.invalid
        id = app.beginBackgroundTask { app.endBackgroundTask(id); id = .invalid }
        Task {
            await work()
            if id != .invalid { app.endBackgroundTask(id); id = .invalid }
        }
    }
    func beat() {
        now = Date()
        store.tick(now)
        // A mission that is left alone rings again. Time away from the app counts from the return.
        if foreground, let a = store.current, a.phase(at:now) == .mission, attention.left(at:now) == 0 { store.disengage(a) }
        let a = store.current, phase = a?.phase(at:now) ?? .scheduled
        if phase.isLocked {
            store.refresh()
            sleep.finishForAlarm()
        }
        let locked = foreground && phase != .scheduled
        if UIApplication.shared.isIdleTimerDisabled != locked { UIApplication.shared.isIdleTimerDisabled = locked }

        let keep = keepAlive()
        var handoff = Handoff()
        handoff.phase = phase
        handoff.mission = a?.mission ?? .none
        handoff.foreground = foreground
        handoff.hushMissions = UserDefaults.standard.object(forKey:"hushMissions") as? Bool ?? true
        handoff.keepAlive = keep.shouldPlay
        handoff.systemAlert = a.map(systemAlert) ?? false
        // Sleep sounds and recordings own the session and already keep the app awake.
        if phase.isLocked || !sleep.usesAudio { ringer.apply(handoff.role,for:a) }

        if let a, phase.isLocked {
            if foreground, ringer.isCovering, a.signals.contains(where:{store.alerting.contains($0.id)}) { store.silenceSystemAlert(a) }
            renew(a)
            if !foreground, !handoff.systemAlert, now > store.noticesUntil { store.postNotices(a) }
        }
        plan(phase.isLocked ? 1 : keep.nextCheck)
    }
    private func systemAlert(_ a: Occurrence) -> Bool {
        a.signals.contains { s in
            let age = now.timeIntervalSince(s.date)
            return store.alerting.contains(s.id) || (age >= 0 && age < 4 && store.registered.contains(s.id))
        }
    }
    private func keepAlive() -> KeepAlivePolicy.Decision {
        guard !foreground, UserDefaults.standard.object(forKey:"keepAlive") as? Bool ?? true else { return .init(shouldPlay:false,nextCheck:nil) }
        let device = UIDevice.current
        let unfinished = store.locked.map { $0.mission != .none } ?? false
        var due = unfinished ? 0 : store.data.alarms.compactMap { $0.nextMoment(after:now) }.min()?.timeIntervalSince(now)
        // Movement is only measured while the app runs.
        if sleep.feelsMovement { due = min(due ?? .infinity,3600) }
        return KeepAlivePolicy().decide(remaining:UIApplication.shared.backgroundTimeRemaining,playing:ringer.isPlaying || sleep.usesAudio,untilDue:due,
            battery:device.batteryLevel < 0 ? nil : Double(device.batteryLevel),charging:device.batteryState == .charging || device.batteryState == .full)
    }
    /// Backups only move back while the app is open and can be heard. Otherwise they fire on time and are refilled.
    private func renew(_ a: Occurrence) {
        let covering = foreground && ringer.isCovering
        guard !renewing, now >= store.renewAfter, a.renewed(at:now,margin:covering ? a.leaseMargin : 0) != nil else { return }
        renewing = true
        Task {
            await store.renew(a.id) { covering ? $0.leaseMargin : 0 }
            renewing = false
        }
    }
    private func plan(_ background: TimeInterval?) {
        timer?.invalidate(); timer = nil
        // Land just after the whole second so the clock and the alarm change together.
        let second = 1.005 - Date().timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:1)
        guard let delay = foreground ? second : background else { return }
        let next = Timer(timeInterval:max(0.05,delay),repeats:false) { _ in
            MainActor.assumeIsolated { Conductor.shared.beat() }
        }
        RunLoop.main.add(next,forMode:.common)
        timer = next
    }
}
