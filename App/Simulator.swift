#if targetEnvironment(simulator)
import SwiftUI
import WakeCore

extension AlarmStore {
    /// Isolated preview data. No SQLite writes or AlarmKit registrations.
    func demonstrate(_ scene: String) -> Occurrence {
        isolated = true
        var rows = ["Morning routine","Workout","Weekend"].enumerated().map { i,title -> Occurrence in
            var rule = Rule()
            rule.title = title
            rule.hour = [7,8,9][i]
            rule.minute = [0,30,15][i]
            rule.weekdays = i == 2 ? [1,7] : Set(2...6)
            rule.enabled = i != 1
            rule.missions = i == 0 ? [.math,.photo] : (i == 1 ? [.squat] : [.shake])
            if scene == "memory" { rule.steps = [Step(.memory,level:2)] } else if scene == "symbol" { rule.steps = [Step(.symbol,level:2)] } else if scene == "typing" { rule.steps = [MissionPicker.fresh(.typing)] } else if scene == "math" { rule.steps = [Step(.math,level:4)] }
            return Occurrence(rule,at:rule.next(after:Date())!)
        }
        if scene == "ring" || scene == "mission" {
            var rule = rows[0].rule
            rule.steps = [Step(.math,count:3,level:3),Step(.memory)]; rule.snoozeLimit = 2
            rows[0] = Occurrence(rule,at:Date().addingTimeInterval(-1))
            if scene == "mission" { rows[0].engaged = Date(); rows[0].progress = 1; rows[0].departures = 1 }
        }
        data.alarms = rows
        data.sleep = (0..<9).filter { $0 != 3 }.map { back in
            let midnight = Calendar.current.date(byAdding:.day,value:-back,to:Calendar.current.startOfDay(for:Date()))!
            let start = midnight.addingTimeInterval(Double(-50 + back*13 % 40)*60), minutes = 400 + back*37 % 90
            var levels = (0..<minutes).map { 18 + ($0*7 + back*3) % 9 }
            for i in 0..<(12 + back) { levels[i] = 45 + i % 20 }
            for wake in stride(from:90 + back*11,to:minutes-10,by:105) { for i in 0..<(5 + back % 4) { levels[wake+i] = 44 + (i*11) % 35 } }
            let movement = levels.enumerated().map { i,level in level > 43 ? 4 + i*7 % 22 : i % 41 == 0 ? 1 : 0 }
            return Session(start:start,end:start.addingTimeInterval(Double(minutes*60)),levels:back == 5 ? nil : levels,movement:back == 5 ? nil : movement)
        }
        registered = rows.reduce(into:[]) { $0.formUnion($1.alertIDs) }
        return rows[0]
    }
    /// UI tests only: a real, persisted and registered alarm a given number of seconds away.
    func seedFromEnvironment() async {
        guard let text = ProcessInfo.processInfo.environment["DAYBREAK_SEED"], let delay = Double(text), data.alarms.isEmpty else { return }
        let environment = ProcessInfo.processInfo.environment
        if let ceiling = environment["DAYBREAK_CEILING"].flatMap(Int.init) { limitForTesting(ceiling) }
        var rule = Rule()
        rule.title = "Seeded alarm"; rule.snoozeLimit = 0; rule.gentleSeconds = 0; rule.steps = [Step(.math,count:2,level:1)]
        rule.retrySeconds = environment["DAYBREAK_RETRY"].flatMap(Int.init) ?? 60
        guard environment["DAYBREAK_DAILY"] != nil else {
            await replace(nil,with:Occurrence(rule,at:Date().addingTimeInterval(delay)),event:"Seeded")
            return
        }
        // Repeating alarms start on a whole minute.
        let calendar = Calendar.current, minute = calendar.dateInterval(of:.minute,for:Date().addingTimeInterval(delay))!.end
        rule.weekdays = Set(1...7)
        rule.hour = calendar.component(.hour,from:minute); rule.minute = calendar.component(.minute,from:minute)
        var a = Occurrence(rule,at:minute)
        if environment["DAYBREAK_UNFINISHED"] != nil {
            a = Occurrence(rule,at:calendar.date(byAdding:.day,value:-1,to:minute)!)
            a.engaged = a.due; a.progress = 1
        }
        await replace(nil,with:a,event:"Seeded")
    }
}
#endif
