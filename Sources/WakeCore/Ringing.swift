import Foundation

/// Where an occurrence stands at a given instant. Derived from stored state and the clock only,
/// so a relaunch, a resume and a live tick all land on the same screen.
public enum WakePhase: String, Sendable {
    case scheduled, checking, ringing, mission
    /// Before the alarm: a soft sound in a light moment, and the mission if it was begun then.
    case gentle, early
    /// The user still owes a response. The app stays locked to this occurrence.
    public var isLocked: Bool { self == .ringing || self == .mission }
}

extension Occurrence {
    public func phase(at now: Date) -> WakePhase {
        guard rule.enabled else { return .scheduled }
        if now >= due { return mission != .none && engaged != nil ? .mission : .ringing }
        if checking, let checkAt, now >= checkAt { return .checking }
        if let early, now >= early { return mission != .none && engaged != nil ? .early : .gentle }
        return .scheduled
    }
    /// The next instant at which `phase(at:)` can change without user input.
    public func nextMoment(after now: Date) -> Date? {
        guard rule.enabled else { return nil }
        return ([checkAt, due].compactMap { $0 } + (upcoming ?? []).map(\.due)).filter { $0 > now }.min()
    }
}

// MARK: Daylight

extension Occurrence {
    /// The soft sound and the first light take this long, or until the alarm if that is sooner.
    public static let gentleRise: TimeInterval = 600
    /// How bright the sunrise is, from 0 to 1. It grows with the sound.
    public func daylight(at now: Date) -> Double {
        let dawn = 0.55
        if isEarly(now) {
            let length = max(1, min(Self.gentleRise, due.timeIntervalSince(early!)))
            return dawn * min(1, max(0, now.timeIntervalSince(early!) / length))
        }
        guard now >= due else { return 0 }
        let start = early.map { $0 <= due } == true ? dawn : 0
        return min(1, start + (1 - start) * now.timeIntervalSince(due) / Double(max(5, rule.gentleSeconds)))
    }
    /// "Let me sleep": quiet again until the alarm.
    public func dozing(at now: Date) -> Occurrence? {
        guard isEarly(now) else { return nil }
        var next = self
        next.early = .distantFuture; next.engaged = nil
        return next
    }
}

// MARK: Backups

/// A new signal list and the registered alerts it makes obsolete.
/// Register the additions first, then cancel the withdrawn ones, so a kill in between leaves too many alerts rather than none.
public struct Backups: Sendable {
    public var occurrence: Occurrence
    public var withdrawn: [Signal]
}

extension Occurrence {
    /// Backups closer than this are pushed back while the app itself is audibly ringing.
    public var leaseMargin: TimeInterval { min(15, Double(rule.retrySeconds) / 3) }

    /// How soon iOS rings when an app that was ringing in the background is gone.
    public static let net: TimeInterval = 25

    /// Keeps `retryCount` quick alerts and a sparse reserve ahead of an unfinished alarm. With a margin this acts as a
    /// dead-man's switch: the nearest alert keeps moving while the app runs, and fires on its own if the app is closed.
    /// `net` keeps one more alert within that time, for an app that rings in the background and could be closed by iOS.
    public func renewed(at now: Date, margin: TimeInterval = 0, net: TimeInterval? = nil) -> Backups? {
        guard phase(at: now).isLocked, rule.retrySeconds > 0 else { return nil }
        let retry = Double(rule.retrySeconds)
        let pending = signals.dropFirst().filter { $0.date > now }.sorted { $0.date < $1.date }
        let quick = pending.filter { $0.reserve != true }, far = pending.filter { $0.reserve == true }
        let close = quick.filter { $0.date.timeIntervalSince(now) <= margin }
        var kept = Array(quick.dropFirst(close.count))
        while kept.count < rule.retryCount { kept.append(Signal((kept.last?.date ?? now).addingTimeInterval(retry))) }
        // The quick alerts advance into the reserve, so its nearest entries move to the far end.
        let edge = (kept.last?.date ?? now).addingTimeInterval(retry)
        let crowded = far.filter { $0.date < edge }
        var reserve = Array(far.dropFirst(crowded.count))
        reserve += Self.reserves(rule, after: reserve.last?.date ?? kept.last?.date ?? now, count: Self.reserveCount - reserve.count)
        if let net, !kept.contains(where: { $0.date.timeIntervalSince(now) <= net }) { kept.insert(Signal(now.addingTimeInterval(net), relay: true), at: 0) }
        let withdrawn = close + crowded
        guard !withdrawn.isEmpty || kept.count + reserve.count > pending.count else { return nil }
        var next = self
        let recent = signals.dropFirst().filter { $0.date <= now && $0.date > now.addingTimeInterval(-1800) }
        next.signals = [signals[0]] + recent + kept + reserve
        return Backups(occurrence: next, withdrawn: withdrawn)
    }

    /// How long before the alarm the app takes over the sound. Longer than the pause between two silent sounds.
    public static let takeover: TimeInterval = 12
    /// The app is awake and will ring by itself, so iOS shows its alert without a sound: two sounds at once are hard to bear.
    /// A loud alert follows fifteen seconds later. It is only heard when the app, against expectation, does not ring.
    public func takenOver(at now: Date) -> Occurrence? {
        let left = due.timeIntervalSince(now)
        guard rule.enabled, hush == nil, rule.retrySeconds > 0, left >= 2, left <= Self.takeover else { return nil }
        var next = self
        next.hush = Signal(due)
        let net = due.addingTimeInterval(15)
        if !signals.contains(where: { $0.date > due && $0.date <= net }) {
            next.signals = [signals[0]] + (signals.dropFirst() + [Signal(net, relay: true)]).sorted { $0.date < $1.date }
        }
        return next
    }

    /// Leaving the app, or stopping the system alert, before the alarm is finished: count it and pull one alert in close.
    public func departed(at now: Date, delay: TimeInterval = 10) -> Occurrence? {
        guard phase(at: now).isLocked else { return nil }
        var next = self
        next.departures = (departures ?? 0) + 1
        let relay = now.addingTimeInterval(delay)
        if !signals.contains(where: { $0.date > now && $0.date <= relay }) {
            next.signals.append(Signal(relay, relay: true))
            next.signals = [signals[0]] + next.signals.dropFirst().sorted { $0.date < $1.date }
        }
        return next
    }

    /// Back in the app: the close alert is no longer needed.
    public func returned(at now: Date) -> Backups? {
        let obsolete = signals.filter { $0.relay == true && $0.date > now }
        guard !obsolete.isEmpty else { return nil }
        var next = self
        next.signals.removeAll { $0.relay == true && $0.date > now }
        return Backups(occurrence: next, withdrawn: obsolete)
    }

    /// Banner times posted when the app is left mid-mission.
    public static let noticeOffsets: [TimeInterval] = [3, 20, 40, 60, 90, 120, 180, 240, 300, 420, 600, 900, 1200, 1500, 1800]
}

// MARK: Attention

/// A mission that is left alone gives way to the ringing screen again.
public enum Attention {
    public static let limits = [50, 40, 30, 20, 15, 10], standard = 20
    /// Seconds left before the alarm rings again.
    public static func left(since touch: Date, limit: Int, at now: Date) -> Int { max(0, limit - Int(now.timeIntervalSince(touch))) }
}
extension Occurrence {
    /// Back to the ringing screen. Solved rounds are kept.
    public func disengaged(at now: Date) -> Occurrence? {
        guard [.mission, .early].contains(phase(at: now)) else { return nil }
        var next = self
        next.engaged = nil
        return next
    }
}

// MARK: Audio

/// `hushed` plays at zero volume: the mission is being worked on and the sound returns at once when that stops.
/// `gentle` is the soft sound before the alarm, also with the screen off.
public enum AudioRole: String, Sendable { case off, silent, ring, mission, hushed, gentle }

public struct Handoff: Sendable {
    public var phase = WakePhase.scheduled
    public var mission = Mission.none
    public var foreground = true
    /// The user chose silence while working on a mission.
    public var hushMissions = false
    /// AlarmKit is sounding for this occurrence, or is due to within seconds.
    public var systemAlert = false
    /// Silent playback may hold the app awake in the background.
    public var keepAlive = false
    public init() {}

    /// Exactly one source is meant to be audible. In the foreground the app takes over from AlarmKit.
    /// In the background AlarmKit leads and the app fills the gap once that alert is stopped.
    public var role: AudioRole {
        if phase == .gentle { return .gentle }
        guard phase.isLocked else { return !foreground && keepAlive ? .silent : .off }
        if foreground {
            if phase == .ringing { return .ring }
            if mission == .beat { return .off } // The microphone needs quiet.
            return hushMissions ? .hushed : .mission
        }
        if systemAlert { return keepAlive ? .silent : .off }
        return .ring
    }
}

/// Whether the app stays awake in the background, and when to look again.
/// iOS suspends an app within seconds of leaving the screen unless it plays sound. A short silent sound every ten seconds is enough.
public struct KeepAlivePolicy: Sendable {
    public struct Decision: Equatable, Sendable {
        public var shouldPlay: Bool
        /// Nil lets iOS suspend the app. AlarmKit still delivers.
        public var nextCheck: TimeInterval?
        public init(shouldPlay: Bool, nextCheck: TimeInterval?) { self.shouldPlay = shouldPlay; self.nextCheck = nextCheck }
    }
    public var pulse: TimeInterval = 10
    public var lowBattery = 0.05
    public init() {}

    /// A suspended app cannot wake itself later, so the distance to the alarm makes no difference.
    public func decide(untilDue: TimeInterval?, battery: Double?, charging: Bool) -> Decision {
        guard let untilDue else { return Decision(shouldPlay: false, nextCheck: nil) }
        if let battery, battery < lowBattery, !charging, untilDue > 600 { return Decision(shouldPlay: false, nextCheck: nil) }
        // One look falls exactly ten seconds before the alarm, for the takeover.
        return Decision(shouldPlay: true, nextCheck: max(0.05, min(pulse, untilDue > pulse + 0.5 ? untilDue - pulse : untilDue)))
    }
}
