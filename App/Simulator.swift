import Foundation
#if targetEnvironment(simulator) || PHONE_TEST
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
            if scene == "tapping" { rule.steps = [Step(.tapping,level:1)] }
            if scene == "pairs" { rule.steps = [Step(.pairs,level:2)] }
            if scene == "puzzle" { rule.steps = [Step(.puzzle)]; rule.steps[0].scene = "lake" }
            if scene == "colours" { rule.steps = [Step(.colours,level:1)] }
            return Occurrence(rule,at:rule.next(after:Date())!)
        }
        if scene == "ring" || scene == "mission" {
            var rule = rows[0].rule
            rule.steps = [Step(.math,count:3,level:3),Step(.memory)]; rule.snoozeLimit = 2
            rows[0] = Occurrence(rule,at:Date().addingTimeInterval(-1))
            if scene == "mission" { rows[0].engaged = Date(); rows[0].progress = 1; rows[0].departures = 1 }
        }
        if scene == "gentle" {
            var rule = rows[0].rule; rule.earlyMinutes = 30
            rows[0] = Occurrence(rule,at:Date().addingTimeInterval(900)); rows[0].early = Date().addingTimeInterval(-420)
        }
        if ["list","away","sleep"].contains(scene) { rows[0].rule.earlyMinutes = 30 }
        if ["away","vacation"].contains(scene) {
            let start = Calendar.current.startOfDay(for:Date()), end = Calendar.current.date(byAdding:.day,value:8,to:start)!
            let trip = Vacation(days:Pause(first:CalendarDay(start),last:CalendarDay(end)),habits:true)
            data.vacation = trip
            rows = rows.map { $0.resting(trip.pause(for:$0.rule),at:Date()) ?? $0 }
            var rule = Rule(); rule.title = "Airport"; rule.hour = 5; rule.minute = 40; rule.steps = []; rule.day = CalendarDay(end); rule.scene = "ocean"
            rows.append(Occurrence(rule,at:rule.next(after:Date())!))
        }
        if scene == "routine" {
            var rule = rows[0].rule; rule.routine = Array(RoutineStep.ideas[1...5])
            data.routine = RoutineRun(rule,at:Date().addingTimeInterval(-300)); data.routine?.advance(at:Date().addingTimeInterval(-140))
        }
        if scene == "editor" { rows[0].rule.routine = Array(RoutineStep.ideas[0...5]); rows[0].rule.earlyMinutes = 30 }
        data.alarms = rows
        data.sleep = (0..<9).filter { $0 != 3 }.map { back in
            let midnight = Calendar.current.date(byAdding:.day,value:-back,to:Calendar.current.startOfDay(for:Date()))!
            let start = midnight.addingTimeInterval(Double(-50 + back*13 % 40)*60), minutes = 400 + back*37 % 90
            var levels = (0..<minutes).map { 18 + ($0*7 + back*3) % 9 }
            for i in 0..<(12 + back) { levels[i] = 45 + i % 20 }
            for wake in stride(from:90 + back*11,to:minutes-10,by:105) { for i in 0..<(5 + back % 4) { levels[wake+i] = 44 + (i*11) % 35 } }
            var movement = levels.enumerated().map { i,level in level > 43 ? 4 + i*7 % 22 : i % 41 == 0 ? 1 : 0 }
            var snoring = Array(repeating:0,count:minutes), loudness = Array(repeating:-1,count:minutes), floors = Array(repeating:48,count:minutes)
            if back % 3 != 2 { for i in 150..<(172 + back*4) { levels[i] = 48 + i % 9; snoring[i] = 24; loudness[i] = 66 + (i*5) % 18 } }
            if back == 1 { for i in 230..<275 { levels[i] = -1; movement[i] = -1; snoring[i] = -1; floors[i] = -1 } }
            var s = Session(start:start,end:start.addingTimeInterval(Double(minutes*60)))
            guard back != 5 else { return s }
            s.levels = levels; s.movement = movement; s.floors = floors; s.snoring = snoring; s.loudness = loudness
            if back == 0 { s.clips = [(158,-22.0),(166,-34.0)].map { SnoreClip(file:"demo.wav",date:start.addingTimeInterval($0.0*60),decibels:$0.1,confidence:0.9) } }
            return s
        }
        if let sound = Bundle.main.url(forResource:"Noise",withExtension:"wav") { try? FileManager.default.copyItem(at:sound,to:SnoreFiles.url("demo.wav")) }
        data.wakes = (0..<9).compactMap { back in
            let day = Calendar.current.date(byAdding:.day,value:-back,to:Calendar.current.startOfDay(for:Date()))!, due = day.addingTimeInterval(7*3600)
            let snoozes = back % 3 == 1 ? 1 : 0, up = due.addingTimeInterval(Double(180 + back*140 % 900 + snoozes*300))
            guard up < Date() else { return nil }
            return WakeRecord(alarm:rows[0].rule.id,title:rows[0].rule.title,scheduled:due,finished:back == 4 ? nil : up,outcome:back == 4 ? .unfinished : .completed,snoozes:snoozes)
        }
        let water = Habit(title:"Drink water",emoji:"💧",goal:"One glass",times:[8*60,14*60,20*60],created:Date().addingTimeInterval(-9*86400))
        let stretch = Habit(title:"Stretch",emoji:"🧘",goal:"Five minutes",times:[7*60+30],weekdays:Set(2...6),created:Date().addingTimeInterval(-9*86400))
        data.habits = [water,stretch]
        data.habitEntries = (0..<9).flatMap { back -> [HabitEntry] in
            let day = Calendar.current.date(byAdding:.day,value:-back,to:Calendar.current.startOfDay(for:Date()))!
            return [water,stretch].flatMap { habit in
                habit.times.dropLast(back % 4 == 2 ? 1 : 0).map { HabitEntry(habit:habit.id,scheduled:day.addingTimeInterval(Double($0*60)),state:.done) }
            }.filter { $0.scheduled < Date() }
        }
        data.routinesDone = (0..<4).map { Date().addingTimeInterval(Double(-$0)*86400) }
        registered = rows.reduce(into:[]) { $0.formUnion($1.alertIDs) }
        return rows[0]
    }
    /// UI tests only: a real, persisted and registered alarm a given number of seconds away.
    func seedFromEnvironment() async {
        guard let text = Hooks.environment["DAYBREAK_SEED"], let delay = Double(text), data.alarms.isEmpty else { return }
        let environment = Hooks.environment
        if let ceiling = environment["DAYBREAK_CEILING"].flatMap(Int.init) { limitForTesting(ceiling) }
        var rule = Rule()
        rule.title = "Seeded alarm"; rule.snoozeLimit = 0; rule.gentleSeconds = 0; rule.steps = [Step(.math,count:2,level:1)]
        rule.retrySeconds = environment["DAYBREAK_RETRY"].flatMap(Int.init) ?? 60
        if environment["DAYBREAK_ROUTINE"] != nil { rule.steps = []; rule.routine = [RoutineStep(picture:"bed",name:"Make the bed",minutes:2),RoutineStep(picture:"shower",name:"Shower",minutes:10)] }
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

/// Screens that otherwise take several taps to reach.
struct DemoScreen: View {
    @EnvironmentObject private var store: AlarmStore
    @State private var rule = Rule()
    var body: some View {
        switch AlarmStore.scene {
        case "tones": NavigationStack { SoundSettings(rule:$rule) }
        case "step": NavigationStack { StepEditor(step:MissionPicker.fresh(.memory),action:"Add mission") { _ in } }
        case "walls": ScrollView { WallPicker(chosen:"ocean") { _ in }.padding(.vertical,20); LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:2)) { ForEach(Mission.allCases.filter { $0 != .none },id:\.self) { MissionDemo(mission:$0) } }.padding() }.background(Color.night)
        case "habit": HabitEditor(old:nil)
        case "badges": BadgePage()
        case "backup": NavigationStack { BackupPage() }
        case "puzzle-step": NavigationStack { StepEditor(step:MissionPicker.fresh(.puzzle),action:"Add mission") { _ in } }
        case "steps": NavigationStack { RoutineSettings(steps:$rule.routine) }.onAppear { rule.routine = Array(RoutineStep.ideas[0...2]) }
        case "score": ScorePage(morning:MorningSummary(store,on:Date()))
        default: Scenery("awake")
        }
    }
}
#endif
extension AlarmStore {
    /// The preview asked for by `scripts/smoke.sh`. Always nil on a phone.
    static var scene: String? {
        #if targetEnvironment(simulator) || PHONE_TEST
        Hooks.environment["DAYBREAK_DEMO"]
        #else
        nil
        #endif
    }
}
/// What the tests ask for. `PHONE_TEST` is set only for the separate test app, which can also read it from a shared file:
/// a phone does not hand variables to every signed app.
enum Hooks {
    static let environment: [String:String] = {
        var values = ProcessInfo.processInfo.environment
        #if PHONE_TEST
        if let data = try? Data(contentsOf:URL.documentsDirectory.appending(path:"hooks.json")), let more = try? JSONDecoder().decode([String:String].self,from:data) {
            values.merge(more) { own,_ in own }
        }
        #endif
        return values
    }()
}
