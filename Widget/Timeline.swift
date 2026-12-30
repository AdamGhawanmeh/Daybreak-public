import Foundation

enum Schedule {
    /// Now, each quarter hour before the alarm, and the alarm itself. Half a day at most, then the system asks again.
    static func moments(from now: Date, until alarm: Date, limit: Int = 48) -> [Date] {
        var list = [now]
        var next = Date(timeIntervalSinceReferenceDate:((now.timeIntervalSinceReferenceDate/900).rounded(.down)+1)*900)
        while next < alarm && list.count < limit { list.append(next); next += 900 }
        if list.count < limit { list.append(alarm) }
        return list
    }
    static func greeting(_ hour: Int) -> String {
        switch hour {
        case 3...10: return "Good morning"
        case 11...16: return "Good afternoon"
        case 17...20: return "Good evening"
        default: return "Good night"
        }
    }
    static func nextGreeting(after now: Date, calendar: Calendar = .current) -> Date? {
        [3,11,17,21].compactMap { calendar.nextDate(after:now,matching:DateComponents(hour:$0,minute:0,second:0),matchingPolicy:.nextTime) }.min()
    }
    static func day(_ alarm: Date, from now: Date, calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day],from:calendar.startOfDay(for:now),to:calendar.startOfDay(for:alarm)).day ?? 0
        return days <= 0 ? "Today" : days == 1 ? "Tomorrow" : "In \(days) days"
    }
}
