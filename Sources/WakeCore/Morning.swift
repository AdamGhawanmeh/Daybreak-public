import Foundation

/// How a morning feels, from the thickest fog to full light.
public enum Feeling: Int, Codable, CaseIterable, Sendable { case foggy = 1, drowsy, fair, clear, bright }

/// One feeling per calendar day.
public struct FeelingLog: Codable, Equatable, Sendable {
    public struct Entry: Equatable, Identifiable, Sendable {
        public let day: Date, feeling: Feeling?
        public var id: Date { day }
    }
    private var days: [String: Int] = [:]
    public init() {}
    public init(data: Data) { self = (try? JSONDecoder().decode(FeelingLog.self, from: data)) ?? FeelingLog() }
    public var data: Data { (try? JSONEncoder().encode(self)) ?? Data() }

    /// Always Gregorian, so switching the phone to another calendar keeps the entries.
    static func key(_ date: Date, _ calendar: Calendar) -> String {
        var gregorian = Calendar(identifier: .gregorian); gregorian.timeZone = calendar.timeZone
        let c = gregorian.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    public func feeling(on date: Date, calendar: Calendar = .current) -> Feeling? { days[Self.key(date, calendar)].flatMap(Feeling.init) }
    public mutating func set(_ feeling: Feeling?, on date: Date, calendar: Calendar = .current) { days[Self.key(date, calendar)] = feeling?.rawValue }

    /// `count` days, the last of which is `date`.
    public func days(_ count: Int, endingOn date: Date, calendar: Calendar = .current) -> [Entry] {
        let last = calendar.startOfDay(for: date)
        return (0..<count).reversed().compactMap { back in
            calendar.date(byAdding: .day, value: -back, to: last).map { Entry(day: $0, feeling: feeling(on: $0, calendar: calendar)) }
        }
    }
    /// The month in rows of seven. Nil fills the days before the first.
    public func month(of date: Date, calendar: Calendar = .current) -> [Entry?] {
        guard let span = calendar.dateInterval(of: .month, for: date), let count = calendar.range(of: .day, in: .month, for: date)?.count else { return [] }
        let blanks = (calendar.component(.weekday, from: span.start) - calendar.firstWeekday + 7) % 7
        return Array(repeating: nil, count: blanks) + (0..<count).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: span.start).map { Entry(day: $0, feeling: feeling(on: $0, calendar: calendar)) }
        }
    }
    /// Change of the weekly average against the week before, in steps of the scale. Nil with fewer than three entries in either week.
    public func trend(endingOn date: Date, calendar: Calendar = .current) -> Double? {
        let values = days(14, endingOn: date, calendar: calendar).map { $0.feeling?.rawValue }
        func mean(_ week: ArraySlice<Int?>) -> Double? {
            let known = week.compactMap { $0 }
            return known.count < 3 ? nil : Double(known.reduce(0, +)) / Double(known.count)
        }
        guard let before = mean(values.prefix(7)), let now = mean(values.suffix(7)) else { return nil }
        return now - before
    }
}

public enum DailyPick {
    /// Walks through a list one step per calendar day and starts over at the end.
    public static func index(on date: Date, count: Int, calendar: Calendar = .current) -> Int {
        guard count > 0 else { return 0 }
        let start = calendar.startOfDay(for: Date(timeIntervalSinceReferenceDate: 0))
        let days = calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: date)).day ?? 0
        return (days % count + count) % count
    }
}
