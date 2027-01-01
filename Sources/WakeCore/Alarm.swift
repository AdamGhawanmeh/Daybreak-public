import Foundation

public struct Rule: Identifiable, Codable, Equatable, Sendable {
    public var id = UUID()
    public var title = ""
    public var emoji: String?
    public var hour = 7, minute = 0
    public var weekdays: Set<Int> = []
    public var steps: [Step] = [Step(.math)]
    public var retrySeconds = 60, retryCount = 3
    public var checkMinutes = 0
    public var snoozeMinutes = 5
    /// 0 is off, `unlimited` has no end.
    public var snoozeLimit = 3
    public var tone: String?
    public var volume = 1.0
    public var vibrate = true
    /// Seconds from silence to full volume. 0 starts at full volume.
    public var gentleSeconds = 30
    /// Switches to the loudest tone after ringing this long. 0 is off.
    public var backupAfter = 0
    public var speakTime = false, speakLabel = false
    /// Set for a number of minutes from now. Disappears once it is done.
    public var quick = false
    /// The habit this alarm belongs to, and what to do when it rings.
    public var habit: UUID?
    public var goal = ""
    /// The built-in picture shown while it rings. Nil is the standard one. A photo of the user's own comes first.
    public var scene: String?
    /// Rings on this day only. Used when no weekday is chosen.
    public var day: CalendarDay?
    /// Days off, for alarms that repeat.
    public var pause: Pause?
    /// Minutes before the alarm in which a light moment may start a soft wake-up. Nil or 0 is off.
    public var earlyMinutes: Int?
    /// What to do after getting up.
    public var routine: [RoutineStep]?
    public var enabled = true
    public init() {}
    public static let unlimited = -1
    public static let snoozeIntervals = [1, 3, 5, 10, 15, 20, 25, 30, 45, 60], snoozeLimits = [unlimited, 1, 2, 3, 5, 10]
    public static let checkIntervals = [1, 3, 5, 7, 10], gentleDurations = [15, 30, 60, 300, 600], backupDelay = 40
    public static let maxSteps = 5

    /// What to call the alarm where a name is needed.
    public var name: String { title.isEmpty ? (quick ? "Quick alarm" : "Alarm") : title }
    public var label: String { emoji.map { $0 + " " + name } ?? name }
    /// The kinds of mission in order. Setting it gives each its default settings.
    public var missions: [Mission] {
        get { steps.map(\.mission) }
        set { steps = newValue.filter { $0 != .none }.map { Step($0) } }
    }
    public func step(at i: Int) -> Step? { steps.indices.contains(i) ? steps[i] : nil }

    public func next(after date: Date, calendar: Calendar = .current) -> Date? {
        if weekdays.isEmpty, let day {
            guard let start = day.start(calendar: calendar), let ring = Self.time(hour, minute, nil, after: start.addingTimeInterval(-1), calendar), ring > date else { return nil }
            return ring
        }
        let days: [Int?] = weekdays.isEmpty ? [nil] : weekdays.map { Optional($0) }
        func nearest(_ date: Date) -> Date? { days.compactMap { Self.time(hour, minute, $0, after: date, calendar) }.min() }
        guard let next = nearest(date) else { return nil }
        guard !weekdays.isEmpty, let pause, pause.contains(next, calendar: calendar), let end = pause.end(calendar: calendar) else { return next }
        return nearest(end.addingTimeInterval(-1))
    }
    private static func time(_ hour: Int, _ minute: Int, _ weekday: Int?, after date: Date, _ calendar: Calendar) -> Date? {
        calendar.nextDate(after: date, matching: DateComponents(hour: hour, minute: minute, second: 0, weekday: weekday), matchingPolicy: .nextTime, repeatedTimePolicy: .first)
    }
    /// Switched on again. A single day that has passed becomes the next possible one.
    public func revived(after date: Date, calendar: Calendar = .current) -> Rule {
        var rule = self; rule.enabled = true
        if rule.next(after: date, calendar: calendar) == nil { rule.day = nil }
        return rule
    }
}

// Every field may be missing, so alarms saved by any earlier version still load.
extension Rule {
    private enum CodingKeys: String, CodingKey {
        case id, title, emoji, hour, minute, weekdays, steps, retrySeconds, retryCount, checkMinutes, snoozeMinutes, snoozeLimit
        case tone, volume, vibrate, gentleSeconds, backupAfter, speakTime, speakLabel, quick, habit, goal, scene, day, pause, earlyMinutes, routine, enabled
    }
    /// Sound switches until 0.6.
    private enum SoundKeys: String, CodingKey { case crescendo, spoken, backupTone }
    /// Until 0.5 all missions shared one list of rounds and levels, one phrase, one code and one object.
    private enum LegacyKeys: String, CodingKey { case missions, rounds, difficulty, stageRounds, stageLevels, code, objectLabel, phrase }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ fallback: T) throws -> T { try c.decodeIfPresent(T.self, forKey: key) ?? fallback }
        self.init()
        id = try read(.id, id); title = try read(.title, title)
        hour = try read(.hour, hour); minute = try read(.minute, minute)
        weekdays = try read(.weekdays, weekdays)
        retrySeconds = try read(.retrySeconds, retrySeconds); retryCount = try read(.retryCount, retryCount)
        checkMinutes = try read(.checkMinutes, checkMinutes)
        snoozeMinutes = try read(.snoozeMinutes, snoozeMinutes); snoozeLimit = try read(.snoozeLimit, 0)
        emoji = try read(.emoji, emoji); tone = try read(.tone, tone)
        volume = try read(.volume, volume); vibrate = try read(.vibrate, vibrate); quick = try read(.quick, quick)
        habit = try read(.habit, habit); goal = try read(.goal, goal); scene = try read(.scene, scene)
        day = try read(.day, day); pause = try read(.pause, pause)
        earlyMinutes = try read(.earlyMinutes, earlyMinutes); routine = try read(.routine, routine)
        let old = try decoder.container(keyedBy: SoundKeys.self), earlier = !c.contains(.gentleSeconds)
        func had(_ key: SoundKeys) throws -> Bool { try old.decodeIfPresent(Bool.self, forKey: key) ?? false }
        gentleSeconds = try read(.gentleSeconds, earlier && !had(.crescendo) ? 0 : 30)
        backupAfter = try read(.backupAfter, had(.backupTone) ? Self.backupDelay : 0)
        speakTime = try read(.speakTime, had(.spoken)); speakLabel = try read(.speakLabel, had(.spoken))
        enabled = try read(.enabled, enabled)
        steps = try c.decodeIfPresent([Step].self, forKey: .steps) ?? Self.legacySteps(decoder, rule: id)
    }
    private static func legacySteps(_ decoder: Decoder, rule: UUID) throws -> [Step] {
        let c = try decoder.container(keyedBy: LegacyKeys.self)
        guard let missions = try c.decodeIfPresent([Mission].self, forKey: .missions) else { return [Step(.math)] }
        let rounds = try c.decodeIfPresent(Int.self, forKey: .rounds), level = try c.decodeIfPresent(Int.self, forKey: .difficulty) ?? 2
        let stageRounds = try c.decodeIfPresent([Int].self, forKey: .stageRounds) ?? [], stageLevels = try c.decodeIfPresent([Int].self, forKey: .stageLevels) ?? []
        return try missions.enumerated().filter { $0.element != .none }.map { i, mission in
            var step = Step(mission)
            // Movement goals used to be fixed, and their rounds repeated them.
            if mission.unit == .rounds { step.count = stageRounds.indices.contains(i) ? stageRounds[i] : rounds ?? step.count }
            if mission == .math || mission == .memory { step.level = (stageLevels.indices.contains(i) ? stageLevels[i] : level) - 1 }
            step.clamp()
            if mission == .typing { step.phrases = [try c.decodeIfPresent(String.self, forKey: .phrase) ?? ""].filter { !$0.isEmpty } }
            if mission == .barcode { step.codes = [try c.decodeIfPresent(String.self, forKey: .code) ?? ""].filter { !$0.isEmpty } }
            if mission == .photo { step.id = rule } // Reference photos were stored under the alarm.
            if mission == .hunt { step.targets = [try c.decodeIfPresent(String.self, forKey: .objectLabel) ?? "cup"] }
            return step
        }
    }
}

public struct Signal: Identifiable, Codable, Sendable {
    public var id = UUID()
    public let date: Date
    /// Pulled in after the app was left mid-mission. Withdrawn as soon as it returns.
    public var relay: Bool?
    /// Widely spaced and after the quick retries, for when the app cannot run to refill them.
    public var reserve: Bool?
    public init(_ date: Date, id: UUID = UUID(), relay: Bool? = nil, reserve: Bool? = nil) { self.id = id; self.date = date; self.relay = relay; self.reserve = reserve }
}

public struct Occurrence: Identifiable, Codable, Sendable {
    public var id = UUID()
    public var rule: Rule
    public var signals: [Signal]
    public var stage = 0, progress = 0, snoozes = 0
    public var checking = false
    public var checkAt: Date?
    public var skipped: Date?
    /// Set once the wake-up mission is opened from the ringing screen.
    public var engaged: Date?
    /// When a light moment before the alarm started the soft wake-up. The alarm still rings at `due` if it is not finished before.
    public var early: Date?
    /// Times the app was left while the mission was unfinished.
    public var departures: Int?
    /// The next scheduled days, registered ahead so they ring even if this one is never finished. See Schedule.swift.
    public var upcoming: [Day]?
    /// One alert that iOS repeats on every scheduled weekday, in whatever time zone the phone is. Outlives the single days.
    public var weekly: UUID?
    /// A silent alert in place of the first one. Registered moments before, when the app is awake and rings by itself.
    public var hush: Signal?
    /// The time zone the dates were worked out in.
    public var zone: String?
    public var due: Date { signals[0].date }
    public var step: Step? { rule.step(at: stage) }
    public var mission: Mission { step?.mission ?? .none }
    public init(_ rule: Rule, at date: Date, calendar: Calendar = .current) {
        self.rule = rule
        signals = Self.alerts(rule, at: date)
        signals += Self.reserves(rule, after: signals.last!.date, count: Self.reserveCount)
        upcoming = Self.days(rule, after: date, count: Self.runway, calendar: calendar)
        weekly = rule.weekdays.isEmpty ? nil : UUID()
        zone = calendar.timeZone.identifier
    }
    public mutating func advance() -> Bool {
        progress += 1
        if progress >= step?.rounds ?? 1 { stage += 1; progress = 0 }
        return stage >= rule.steps.count
    }
    /// Seconds to confirm a Wake Up Check before the alarm rings again.
    public static let checkWindow = 100
    /// Asked again after every time the alarm had to be dismissed, until it is confirmed.
    public func followup(now: Date, calendar: Calendar = .current) -> Occurrence? {
        guard rule.checkMinutes > 0, phase(at: now).isLocked || isEarly(now) else { return nil }
        let prompt = now.addingTimeInterval(Double(rule.checkMinutes * 60))
        var result = Occurrence(rule, at: prompt.addingTimeInterval(Double(Self.checkWindow)), calendar: calendar)
        result.checkAt = prompt
        result.checking = true
        if isEarly(now) { result.leaveOut(due, calendar: calendar) }
        result.weekly = weekly ?? result.weekly
        return result
    }
    /// Nil when there is no end.
    public var snoozesLeft: Int? { rule.snoozeLimit < 0 ? nil : max(0, rule.snoozeLimit - snoozes) }
    public func snoozed(now: Date, calendar: Calendar = .current) -> Occurrence? {
        guard !checking, snoozesLeft != 0 else { return nil }
        var result = Occurrence(rule, at: now.addingTimeInterval(Double(rule.snoozeMinutes * 60)), calendar: calendar)
        result.snoozes = snoozes + 1
        result.weekly = weekly ?? result.weekly
        return result
    }
}

extension Occurrence {
    public func togglingSkip(now: Date, calendar: Calendar = .current) -> Occurrence? {
        guard rule.enabled, !rule.weekdays.isEmpty, !checking, snoozes == 0, due > now else {return nil}
        func moved(_ date: Date) -> Occurrence { var next = Occurrence(rule,at:date,calendar:calendar); next.weekly = weekly ?? next.weekly; return next }
        if let skipped, skipped > now {return moved(skipped)}
        guard let date = rule.next(after:due,calendar:calendar) else {return nil}
        var later = moved(date)
        later.skipped = due
        return later
    }
}
