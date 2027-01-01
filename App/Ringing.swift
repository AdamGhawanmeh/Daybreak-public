import AVFoundation
import SwiftUI
import UIKit
import Metal
import WakeCore

/// Remembers when a mission was last worked on.
@MainActor final class Watcher {
    static let shared = Watcher()
    private var last = Date()
    var limit: Int { let value = UserDefaults.standard.integer(forKey:"missionLimit"); return value > 0 ? value : Attention.standard }
    func touch() { last = Date() }
    func left(at now: Date) -> Int { Attention.left(since:last,limit:limit,at:now) }
}

/// Kept so the driver stays loaded.
nonisolated(unsafe) private var graphics: MTLDevice?

/// Owns the clock. Each beat reads stored state, derives the phase and audio role, and schedules the next look.
@MainActor final class Conductor: ObservableObject {
    static let shared = Conductor()
    @Published private(set) var now = Date()
    let ringer = Ringer()
    private let screen = ScreenLight()
    private var foreground = false
    private var timer: Timer?
    private var renewing = false, takingOver = false
    private var started = false
    private var soon = false
    /// Time iOS grants in the background. Renewed on every beat, so the app is never suspended between two silent sounds.
    private var grant = UIBackgroundTaskIdentifier.invalid
    /// When the system alert that is sounding was first seen.
    private var alertSince: Date?
    private var store: AlarmStore { .shared }
    private var sleep: SleepTracker { .shared }
    private var attention: Watcher { .shared }
    private init() {}

    func start() {
        guard !started else { return }
        started = true
        Pulse.start()
        // The first ringing screen needs the graphics driver and the audio system. Loading both now keeps it from waiting for them.
        DispatchQueue.global(qos:.userInitiated).async { graphics = MTLCreateSystemDefaultDevice() }
        if !sleep.usesAudio { ringer.warmUp() }
        UIDevice.current.isBatteryMonitoringEnabled = true
        let center = NotificationCenter.default
        center.addObserver(forName:AVAudioSession.interruptionNotification,object:nil,queue:.main) { _ in
            Task { @MainActor in Conductor.shared.beat() }
        }
        center.addObserver(forName:AVAudioSession.routeChangeNotification,object:nil,queue:.main) { note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
            // Changes of our own category are left out: answering them would never end.
            guard [.newDeviceAvailable,.oldDeviceUnavailable,.noSuitableRouteForCategory].contains(reason) else { return }
            Task { @MainActor in if Conductor.shared.ringer.isPlaying { Conductor.shared.beatSoon() } }
        }
        center.addObserver(forName:AVAudioSession.mediaServicesWereResetNotification,object:nil,queue:.main) { _ in
            Task { @MainActor in Conductor.shared.ringer.reset(); Conductor.shared.beat() }
        }
        center.addObserver(forName:UIApplication.willTerminateNotification,object:nil,queue:.main) { _ in
            MainActor.assumeIsolated { if let a = AlarmStore.shared.locked { AlarmStore.shared.postNotices(a) } else { AlarmStore.shared.postClosedNotice() } }
        }
        store.refresh()
        beat()
    }
    /// `.inactive` covers permission prompts and Control Center. It changes nothing.
    func move(to phase: ScenePhase) {
        switch phase {
        case .active:
            foreground = true
            store.clearClosedNotice()
            attention.touch()
            if store.data.routine != nil { RoutineReminder.cancel() }
            store.refresh()
            if let a = store.locked { Task { await store.comeBack(a.id) } } else { Task { await store.sync() } }
        case .background:
            guard foreground else { break }
            foreground = false
            renewGrant() // Before anything else: iOS may suspend the app as soon as this returns.
            if let run = store.data.routine { RoutineReminder.plan(run) }
            if let a = store.locked { finishInBackground { await AlarmStore.shared.depart(a.id) } }
        default: return
        }
        beat()
        if !foreground, store.current == nil, !keepAlive().shouldPlay { endGrant(grant) }
    }
    private func renewGrant() {
        let old = grant
        var id = UIBackgroundTaskIdentifier.invalid
        id = UIApplication.shared.beginBackgroundTask(withName:"Stay ready") {
            MainActor.assumeIsolated { Conductor.shared.endGrant(id) }
        }
        grant = id
        if old != .invalid { UIApplication.shared.endBackgroundTask(old) }
    }
    private func endGrant(_ id: UIBackgroundTaskIdentifier) {
        guard id != .invalid else { return }
        if grant == id { grant = .invalid }
        UIApplication.shared.endBackgroundTask(id)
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
    /// The app itself is ringing, at a volume that can be heard.
    var isHeard: Bool { ringer.role == .ring && ringer.isCovering }
    /// For answers from the audio system, which can come in quick succession.
    func beatSoon() {
        guard !soon else { return }
        soon = true
        Task { try? await Task.sleep(for:.milliseconds(100)); soon = false; beat() }
    }
    func beat() {
        Pulse.count("beat")
        now = Date()
        store.tick(now)
        // A mission that is left alone rings again. Time away from the app counts from the return.
        if foreground, let a = store.current, [.mission,.early].contains(a.phase(at:now)), attention.left(at:now) == 0 { store.disengage(a) }
        let a = store.current, phase = a?.phase(at:now) ?? .scheduled
        if phase.isLocked {
            store.refresh()
            sleep.finishForAlarm()
        } else if phase == .gentle { sleep.quieten() }
        if foreground, let a, a.isEarly(now) || phase.isLocked { screen.hold(a.daylight(at:now)) } else { screen.release() }
        let locked = foreground && phase != .scheduled
        if UIApplication.shared.isIdleTimerDisabled != locked { UIApplication.shared.isIdleTimerDisabled = locked }

        let keep = keepAlive()
        if !foreground, keep.shouldPlay || phase.isLocked { renewGrant() }
        let alert = a.map(systemAlert) ?? false
        alertSince = alert ? alertSince ?? now : nil
        var handoff = Handoff()
        handoff.phase = phase
        handoff.mission = a?.mission ?? .none
        handoff.foreground = foreground
        handoff.hushMissions = UserDefaults.standard.object(forKey:"hushMissions") as? Bool ?? true
        handoff.keepAlive = keep.shouldPlay
        // Without a takeover iOS rings first, at the ring volume of the phone, which can be very low. After fifteen seconds the app
        // takes its place at the volume of the alarm. A late loud alert never silences an app that is already ringing.
        handoff.systemAlert = alert && !(ringer.role == .ring && ringer.isPlaying) && now.timeIntervalSince(alertSince ?? now) < 15
        // Sleep sounds and recordings own the session and already keep the app awake.
        let soft = phase == .gentle || (phase == .early && ringer.role != .off)
        if phase.isLocked || soft || ringer.role == .gentle || !sleep.usesAudio {
            let shares = !phase.isLocked && sleep.listens
            var role = shares && handoff.role == .silent ? .off : handoff.role // The microphone already keeps the app awake.
            #if PHONE_TEST
            if store.isolated { role = .off } // Demo screens on a real phone never make a sound.
            #endif
            ringer.apply(role,for:a,shares:shares)
        }

        if let a, phase.isLocked {
            if foreground ? ringer.isCovering : isHeard, !a.alertIDs.isDisjoint(with:store.alerting) { store.silenceSystemAlert(a) }
            renew(a)
            let shown = a.hush.map { store.alerting.contains($0.id) || now.timeIntervalSince(a.due) < 4 } ?? false
            if !foreground, !alert, !shown, now > store.noticesUntil { store.postNotices(a,silently:isHeard) }
        }
        if !foreground, keep.shouldPlay, !takingOver, let next = store.data.alarms.first(where:{ $0.takenOver(at:now) != nil }) {
            takingOver = true
            Task { await store.takeOver(next.id); takingOver = false }
        }
        plan(phase.isLocked ? 1 : phase == .gentle ? min(5,keep.nextCheck ?? 5) : keep.nextCheck)
    }
    private func systemAlert(_ a: Occurrence) -> Bool {
        // A silent alert leaves the sound to the app.
        guard a.alertIDs.subtracting([a.hush?.id].compactMap { $0 }).isDisjoint(with:store.alerting) else { return true }
        return a.signals.enumerated().contains { i,s in
            guard i > 0 || a.hush == nil else { return false }
            let age = now.timeIntervalSince(s.date)
            return age >= 0 && age < 4 && s.date > store.silenced && store.registered.contains(i == 0 ? a.mainAlert(at:now) : s.id)
        }
    }
    private func keepAlive() -> KeepAlivePolicy.Decision {
        guard !foreground, UserDefaults.standard.object(forKey:"keepAlive") as? Bool ?? true else { return .init(shouldPlay:false,nextCheck:nil) }
        let device = UIDevice.current
        let unfinished = store.locked != nil
        var due = unfinished ? 0 : store.data.alarms.compactMap { $0.nextMoment(after:now) }.min()?.timeIntervalSince(now)
        // Movement is only measured while the app runs, and a microphone that went silent can only come back in it.
        if sleep.feelsMovement || sleep.listens { due = min(due ?? .infinity,3600) }
        return KeepAlivePolicy().decide(untilDue:due,battery:device.batteryLevel < 0 ? nil : Double(device.batteryLevel),charging:device.batteryState == .charging || device.batteryState == .full)
    }
    /// Backups only move back while the app can be heard. Otherwise they fire on time and are refilled.
    private func renew(_ a: Occurrence) {
        let covering = foreground ? ringer.isCovering : isHeard
        let net = covering && !foreground ? Occurrence.net : nil
        guard !renewing, now >= store.renewAfter, a.renewed(at:now,margin:covering ? a.leaseMargin : 0,net:net) != nil else { return }
        renewing = true
        Task {
            await store.renew(a.id,net:net) { covering ? $0.leaseMargin : 0 }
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
