import Foundation

public struct Rule: Identifiable, Codable, Equatable, Sendable {
    public var id = UUID()
    public var title = "Wake up"
    public var hour = 7, minute = 0
    public var weekdays: Set<Int> = []
    public var steps: [Step] = [Step(.math)]
    public var retrySeconds = 60, retryCount = 3
    public var checkMinutes = 0
    public var snoozeMinutes = 5, snoozeLimit = 0
    public var crescendo: Bool?
    public var spoken: Bool?
    public var backupTone: Bool?
    public var tone: String?
    public var enabled = true
    public init() {}
    public static let maxSteps = 5

    /// The kinds of mission in order. Setting it gives each its default settings.
    public var missions: [Mission] {
        get { steps.map(\.mission) }
        set { steps = newValue.filter { $0 != .none }.map { Step($0) } }
    }
    public func step(at i: Int) -> Step? { steps.indices.contains(i) ? steps[i] : nil }

    public func next(after date: Date, calendar: Calendar = .current) -> Date? {
        let days: [Int?] = weekdays.isEmpty ? [nil] : weekdays.map { Optional($0) }
        return days.compactMap { day in
            calendar.nextDate(after: date, matching: DateComponents(hour:hour, minute:minute, second:0, weekday:day), matchingPolicy:.nextTime, repeatedTimePolicy:.first)
        }.min()
    }
}

// Every field may be missing, so alarms saved by any earlier version still load.
extension Rule {
    private enum CodingKeys: String, CodingKey {
        case id, title, hour, minute, weekdays, steps, retrySeconds, retryCount, checkMinutes, snoozeMinutes, snoozeLimit, crescendo, spoken, backupTone, tone, enabled
    }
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
        snoozeMinutes = try read(.snoozeMinutes, snoozeMinutes); snoozeLimit = try read(.snoozeLimit, snoozeLimit)
        crescendo = try read(.crescendo, crescendo); spoken = try read(.spoken, spoken); backupTone = try read(.backupTone, backupTone)
        tone = try read(.tone, tone)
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
    public init(_ date: Date, relay: Bool? = nil, reserve: Bool? = nil) { self.date = date; self.relay = relay; self.reserve = reserve }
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
    /// Times the app was left while the mission was unfinished.
    public var departures: Int?
    /// The next scheduled days, registered ahead so they ring even if this one is never finished. See Schedule.swift.
    public var upcoming: [Day]?
    public var due: Date { signals[0].date }
    public var step: Step? { rule.step(at: stage) }
    public var mission: Mission { step?.mission ?? .none }
    public init(_ rule: Rule, at date: Date, calendar: Calendar = .current) {
        self.rule = rule
        signals = Self.alerts(rule, at: date)
        signals += Self.reserves(rule, after: signals.last!.date, count: Self.reserveCount)
        upcoming = Self.days(rule, after: date, count: Self.runway, calendar: calendar)
    }
    public mutating func advance() -> Bool {
        progress += 1
        if progress >= step?.rounds ?? 1 { stage += 1; progress = 0 }
        return stage >= rule.steps.count
    }
    public func followup(now: Date, calendar: Calendar = .current) -> Occurrence? {
        guard rule.checkMinutes > 0 && !checking else { return nil }
        let prompt = now.addingTimeInterval(Double(rule.checkMinutes * 60))
        var result = Occurrence(rule, at: prompt.addingTimeInterval(60), calendar: calendar)
        result.checkAt = prompt
        result.checking = true
        return result
    }
    public func snoozed(now: Date, calendar: Calendar = .current) -> Occurrence? {
        guard !checking, snoozes < rule.snoozeLimit else { return nil }
        var result = Occurrence(rule, at: now.addingTimeInterval(Double(rule.snoozeMinutes * 60)), calendar: calendar)
        result.snoozes = snoozes + 1
        return result
    }
}

extension Occurrence {
    public func togglingSkip(now: Date, calendar: Calendar = .current) -> Occurrence? {
        guard rule.enabled, !rule.weekdays.isEmpty, !checking, snoozes == 0, due > now else {return nil}
        if let skipped, skipped > now {return Occurrence(rule,at:skipped,calendar:calendar)}
        guard let date = rule.next(after:due,calendar:calendar) else {return nil}
        var later = Occurrence(rule,at:date,calendar:calendar)
        later.skipped = due
        return later
    }
}
