import SwiftUI
import Charts
import WakeCore

extension AlarmStore {
    /// Finished alarms for the wake-up score.
    var wakeInputs: [WakeInput] {
        (data.wakes ?? []).compactMap { w in w.finished.map { WakeInput(scheduled:w.scheduled,ended:$0,rings:w.snoozes+1,usedMission:w.mission) } }
    }
}
extension Feeling {
    var name: String {
        switch self {
        case .foggy: return "Foggy"
        case .drowsy: return "Drowsy"
        case .fair: return "Fair"
        case .clear: return "Clear"
        case .bright: return "Bright"
        }
    }
    var symbol: String {
        switch self {
        case .foggy: return "cloud.fog.fill"
        case .drowsy: return "moon.zzz.fill"
        case .fair: return "cloud.sun.fill"
        case .clear: return "sun.horizon.fill"
        case .bright: return "sun.max.fill"
        }
    }
}
extension WakeGrade {
    var name: String {
        switch self {
        case .none: return "No record"
        case .rough: return "Rough start"
        case .steady: return "Steady"
        case .bright: return "Bright"
        }
    }
    var color: Color {
        switch self {
        case .none: return .secondary
        case .rough: return .amber
        case .steady: return .sky
        case .bright: return .leaf
        }
    }
}

/// What is known about one morning.
struct MorningSummary {
    var wake: WakeScore?, day: ScoredMorning?
    /// Time in bed after settling, and the settling time where a sensor measured it.
    var asleep: TimeInterval?, inBed: TimeInterval?, settling: Int?
    @MainActor init(_ store: AlarmStore,on now: Date) {
        let calendar = Calendar.current, days = ScoredMorning.mornings(store.wakeInputs)
        day = days.first { calendar.isDate($0.day,inSameDayAs:now) }
        wake = WakeScore.score(on:now,days:days,installed:Self.firstOpened)
        let nights = store.data.sleep.filter { $0.end.map { calendar.isDate($0,inSameDayAs:now) } ?? false }.sorted { $0.start < $1.start }
        let sums = nights.compactMap(\.summary)
        guard !sums.isEmpty else { return }
        inBed = sums.map(\.inBed).reduce(0,+)
        settling = sums[0].settling
        asleep = sums.map { max(0,$0.inBed - Double($0.settling ?? 0)*60) }.reduce(0,+)
    }
    var sleepValue: Double? { asleep.map { MorningEnergy.sleep(hours:$0/3600,settling:settling.map(Double.init)) } }
    var energy: Int { MorningEnergy.points(wake:wake?.value,sleep:sleepValue,usedMission:day?.usedMission ?? false) }
    /// Regularity goes easy on the first week.
    private static let firstOpened: Date = {
        if let date = UserDefaults.standard.object(forKey:"firstOpened") as? Date { return date }
        let date = Date(); UserDefaults.standard.set(date,forKey:"firstOpened"); return date
    }()
}

struct TodayView: View {
    private enum Page: String, Identifiable { case feelings, score, forecast, place, lines, badges; var id: String { rawValue } }
    @EnvironmentObject var store: AlarmStore
    @Environment(\.scenePhase) private var phase
    @Binding var tab: Int
    @State private var page: Page?
    let now: Date
    var body: some View {
        let hour = Calendar.current.component(.hour,from:now), morning = MorningSummary(store,on:now)
        VStack(spacing:0) {
        Banner(light:Landscape.light(at:now),height:128) {
            VStack(alignment:.leading,spacing:2) {
                Text(now.formatted(.dateTime.weekday(.wide).month(.wide).day())).font(.subheadline.bold())
                Text(4..<12 ~= hour ? "Good morning" : 12..<18 ~= hour ? "Good afternoon" : "Good evening").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            }.padding(.horizontal,20).padding(.top,14)
        }
        ScrollView {
            VStack(alignment:.leading,spacing:10) {
                if let check = store.data.alarms.compactMap(\.checkAt).filter({ $0 > Date() }).min() {
                    HStack(spacing:12) {
                        Drawing("part-phone",44)
                        VStack(alignment:.leading,spacing:2) {
                            Text("Wake Up Check in \(check,style:.timer)").font(.subheadline.weight(.semibold)).monospacedDigit()
                            Text("Confirm in time or the alarm rings again.").font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer(minLength:0)
                    }.card().accessibilityElement(children:.combine)
                }
                WeatherHeader(now:now,add:{ page = .place },open:{ page = .forecast })
                FeelingCard(now:now) { page = .feelings }
                Button { page = .badges } label: { StreakCard(now:now) }.buttonStyle(.plain).accessibilityIdentifier("streak")
                Grid(horizontalSpacing:10,verticalSpacing:10) {
                    GridRow {
                        tile("Wake-up score","feeling-"+(["foggy","drowsy","clear","bright"][grade(morning)]),morning.wake.map { "\($0.points)" } ?? "–",WakeGrade(morning.wake?.points ?? 0).name) { page = .score }
                        tile("Last night","step-bed",morning.inBed.map { span($0) } ?? "–",night(morning)) { tab = 3 }
                    }
                    GridRow { nextAlarm.gridCellColumns(2) }
                }
                QuoteCard(now:now) { page = .lines }
            }.padding(.horizontal,16).padding(.vertical,12)
        }
        }.background(Color.night)
        .sheet(item:$page) { page in
            switch page {
            case .feelings: FeelingHistory(now:now)
            case .score: ScorePage(morning:morning)
            case .forecast: WeatherDetail(now:now)
            case .place: WeatherSetup()
            case .lines: SavedLinesPage()
            case .badges: BadgePage()
            }
        }
        // A sheet would cover the ringing screen.
        .onChange(of:store.active) { _,value in if value != nil { page = nil } }
        .onChange(of:tab,initial:true) { refresh() }
        .onChange(of:now) { refresh() }
        .onChange(of:phase) { refresh() }
    }
    private func refresh() { if tab == 2, phase == .active, store.active == nil { WeatherModel.shared.refresh() } }
    private func night(_ morning: MorningSummary) -> String {
        guard morning.inBed != nil else { return "No session" }
        return morning.settling.map { "In bed, settled in \(span(minutes:$0))" } ?? "In bed"
    }
    private func tile(_ title: String,_ picture: String,_ value: String,_ note: String,action: @escaping ()->Void) -> some View {
        Button(action:action) {
            VStack(alignment:.leading,spacing:6) {
                Drawing(picture,54)
                Text(value).font(.system(size:30,weight:.bold,design:.rounded)).lineLimit(1).minimumScaleFactor(0.6)
                Text(title).font(.subheadline.weight(.semibold))
                Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle()).card()
        }.buttonStyle(.plain)
    }
    private func grade(_ morning: MorningSummary) -> Int {
        switch WakeGrade(morning.wake?.points ?? 0) { case .none: return 1; case .rough: return 0; case .steady: return 2; case .bright: return 3 }
    }
    private var nextAlarm: some View {
        Button { tab = 0 } label: {
            HStack(spacing:14) {
                if let next = store.data.alarms.filter({ $0.rule.enabled }).min(by:{ $0.due < $1.due }) {
                    let due = next.due
                    AlarmThumb(rule:next.rule,stamp:next.id,width:48,height:48)
                    VStack(alignment:.leading,spacing:2) {
                        Text("Next alarm").font(.subheadline.weight(.semibold))
                        Text(day(due)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    ClockText(date:due,size:30)
                } else {
                    Drawing("part-sun",48)
                    Text("No alarm set").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("Set alarm").font(.subheadline.weight(.semibold)).foregroundStyle(Color.dawn)
                }
                Image(systemName:"chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
            }.contentShape(Rectangle()).card()
        }.buttonStyle(.plain)
    }
    private func day(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return "Today" }
        return Calendar.current.isDateInTomorrow(date) ? "Tomorrow" : date.formatted(.dateTime.weekday(.wide).month().day())
    }
}

struct FeelingCard: View {
    @AppStorage("feelings") private var stored = Data()
    let now: Date
    let history: ()->Void
    var body: some View {
        let log = FeelingLog(data:stored), today = log.feeling(on:now)
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text("How do you feel?").font(.headline)
                Spacer()
                Button("History",action:history).font(.footnote.weight(.semibold)).tint(.secondary)
            }
            HStack(spacing:4) { ForEach(Feeling.allCases,id:\.self) { choice($0,on:today == $0,today,log) } }.sensoryFeedback(.selection,trigger:today)
        }.card()
    }
    private func choice(_ feeling: Feeling,on: Bool,_ today: Feeling?,_ log: FeelingLog) -> some View {
        Button {
            var next = log; next.set(on ? nil : feeling,on:now); stored = next.data
        } label: {
            VStack(spacing:6) {
                Drawing(feeling.picture).frame(height:46).scaleEffect(on ? 1.12 : 1).opacity(today == nil || on ? 1 : 0.55)
                Text(feeling.name).font(.caption2.weight(on ? .bold : .medium)).foregroundStyle(on ? Color.primary : Color.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }.frame(maxWidth:.infinity,minHeight:76).background(on ? Color.dawn.opacity(0.2) : .clear,in:RoundedRectangle(cornerRadius:13,style:.continuous)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(feeling.name).accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct FeelingHistory: View {
    @AppStorage("feelings") private var stored = Data()
    @Environment(\.dismiss) private var dismiss
    @State private var month = Date()
    @State private var picked: Date?
    let now: Date
    var body: some View {
        let log = FeelingLog(data:stored)
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    week(log).card()
                    HStack {
                        SectionTitle(month.formatted(.dateTime.month(.wide).year()))
                        Spacer()
                        step(-1,"chevron.left","Previous month")
                        step(1,"chevron.right","Next month").disabled(Calendar.current.isDate(month,equalTo:now,toGranularity:.month))
                    }
                    grid(log).card()
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:92),alignment:.leading)],alignment:.leading,spacing:8) {
                        ForEach(Feeling.allCases,id:\.self) { feeling in HStack(spacing:6) { Drawing(feeling.picture,24); Text(feeling.name) } }
                    }.font(.caption).foregroundStyle(.secondary).padding(.horizontal,4)
                }.padding(16)
            }.background(Color.night).navigationTitle("How you felt").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
        }
    }
    private func step(_ by: Int,_ symbol: String,_ label: String) -> some View {
        Button { month = Calendar.current.date(byAdding:.month,value:by,to:month) ?? month } label: { Image(systemName:symbol).frame(width:44,height:44) }.accessibilityLabel(label)
    }
    private func grid(_ log: FeelingLog) -> some View {
        let first = Calendar.current.firstWeekday - 1, names = Calendar.current.veryShortStandaloneWeekdaySymbols
        let columns = Array(repeating:GridItem(.flexible(),spacing:4),count:7), entries = log.month(of:month)
        return VStack(spacing:8) {
            LazyVGrid(columns:columns) {
                ForEach(0..<7,id:\.self) { Text(names[(first+$0)%7]).font(.caption2.bold()).foregroundStyle(.secondary) }
            }.accessibilityHidden(true)
            LazyVGrid(columns:columns,spacing:8) {
                ForEach(entries.indices,id:\.self) { i in
                    if let entry = entries[i] { cell(entry) } else { Color.clear.frame(height:44) }
                }
            }
        }
    }
    private func cell(_ entry: FeelingLog.Entry) -> some View {
        VStack(spacing:4) {
            Group {
                if let feeling = entry.feeling { Drawing(feeling.picture,28) }
                else { Circle().fill(Color.primary.opacity(entry.day > now ? 0.04 : 0.12)).frame(width:7,height:7) }
            }.frame(height:22)
            Text(entry.day.formatted(.dateTime.day())).font(.caption2).monospacedDigit().foregroundStyle(Calendar.current.isDate(entry.day,inSameDayAs:now) ? Color.dawn : Color.secondary)
        }.frame(maxWidth:.infinity,minHeight:44).accessibilityElement(children:.ignore)
        .accessibilityLabel("\(entry.day.formatted(.dateTime.month(.wide).day())), \(entry.feeling?.name ?? "no entry")")
    }
    private func week(_ log: FeelingLog) -> some View {
        let calendar = Calendar.current, entries = log.days(7,endingOn:now), known = entries.filter { $0.feeling != nil }
        let choice = picked.flatMap { date in entries.first { calendar.isDate($0.day,inSameDayAs:date) } }
        let start = calendar.startOfDay(for:entries.first?.day ?? now), end = calendar.date(byAdding:.day,value:7,to:start) ?? now
        return VStack(alignment:.leading,spacing:4) {
            Text(choice.map { "\($0.day.formatted(.dateTime.weekday(.wide))) · \($0.feeling?.name ?? "No entry")" } ?? "Last seven days").font(.subheadline.weight(.semibold))
            Text(trend(log)).font(.footnote).foregroundStyle(.secondary)
            Chart {
                ForEach(known) { entry in
                    LineMark(x:.value("Day",entry.day,unit:.day),y:.value("Feeling",entry.feeling?.rawValue ?? 0)).foregroundStyle(Color.quiet).lineStyle(.init(lineWidth:2))
                    PointMark(x:.value("Day",entry.day,unit:.day),y:.value("Feeling",entry.feeling?.rawValue ?? 0)).foregroundStyle(Color.quiet).symbolSize(70)
                        .opacity(choice == nil || choice?.id == entry.id ? 1 : 0.45)
                }
            }
            .chartYScale(domain:0.6...5.4)
            .chartXScale(domain:start...end)
            .chartXAxis { AxisMarks(values:(0...7).map { calendar.date(byAdding:.day,value:$0,to:start) ?? end }) { _ in AxisValueLabel(format:.dateTime.weekday(.narrow),centered:true) } }
            .chartYAxis {
                AxisMarks(values:Feeling.allCases.map(\.rawValue)) { value in
                    AxisGridLine().foregroundStyle(Color.primary.opacity(0.08))
                    AxisValueLabel { if let raw = value.as(Int.self), let feeling = Feeling(rawValue:raw) { Text(feeling.name) } }
                }
            }
            .chartXSelection(value:$picked)
            .frame(height:150).padding(.top,8)
            .overlay { if known.isEmpty { Text("Choose a feeling on Today to start.").font(.subheadline).foregroundStyle(.secondary) } }
        }
    }
    private func trend(_ log: FeelingLog) -> String {
        guard let change = log.trend(endingOn:now) else { return "Three entries in each of two weeks show a trend." }
        return change >= 0.5 ? "Brighter than the week before" : change <= -0.5 ? "Foggier than the week before" : "Much like the week before"
    }
}

struct ScorePage: View {
    let morning: MorningSummary
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    if let wake = morning.wake, let day = morning.day { result(wake,day) } else {
                        VStack(spacing:8) {
                            Scenery("noReport",height:150)
                            Text("No score today").font(.headline)
                            Text("Finish an alarm set between 5:00 and 11:59 to get one.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        }.frame(maxWidth:.infinity).padding(.vertical,16)
                    }
                    HStack(spacing:0) {
                        SectionTitle("How it is counted")
                        Info("Wake-up score","80 and up is bright, 50 to 79 is steady, below 50 is a rough start. It is a personal guide and says nothing about health. It is worked out on this iPhone.").padding(.top,10)
                    }
                    VStack(alignment:.leading,spacing:14) { ForEach(WakeScore.Part.allCases,id:\.self) { row($0) } }.card()
                    HStack(spacing:0) {
                        SectionTitle("Morning energy")
                        Info("Morning energy","60% comes from this score and 40% from last night, plus 5 points for finishing a mission. Seven to nine hours of sleep and settling within 20 minutes count in full. Sleep is estimated as time in bed after settling. Without a sleep session only this score counts.").padding(.top,10)
                    }
                }.padding(.horizontal,16).padding(.bottom,24)
            }.background(Color.night).navigationTitle("Wake-up score").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
        }
    }
    @ViewBuilder private func result(_ wake: WakeScore,_ day: ScoredMorning) -> some View {
        let grade = WakeGrade(wake.points)
        VStack(spacing:2) {
            Drawing("feeling-"+(grade == .bright ? "bright" : grade == .steady ? "clear" : "foggy"),96)
            Text("\(wake.points)").font(.system(size:72,weight:.bold,design:.rounded)).monospacedDigit()
            Text(grade.name).font(.headline).foregroundStyle(grade.color)
            Text("\(clock(day.first)) – \(clock(day.last))").font(.subheadline).foregroundStyle(.secondary)
        }.frame(maxWidth:.infinity).padding(.vertical,8).accessibilityElement(children:.combine)
        HStack(spacing:8) {
            StatTile(title:"Morning energy",value:"\(morning.energy)",note:morning.sleepValue == nil ? "Without sleep data" : "Getting up and sleep")
            StatTile(title:"Efficiency",value:"\(wake.efficiency)",note:"Time and rings only")
        }
    }
    private func clock(_ date: Date) -> String { date.formatted(date:.omitted,time:.shortened) }
    private func text(_ part: WakeScore.Part) -> (name: String,rule: String) {
        switch part {
        case .time: return ("Time to get up","Every minute between the first ring and the end of the last alarm costs a little.")
        case .rings: return ("Number of rings","Each ring after the first lowers it, snoozes included.")
        case .early: return ("Early hour","Full before 5:00, then a little less with every minute.")
        case .regularity: return ("Regularity","How close the mornings of the last seven days are to each other. After your first week, days without a morning alarm lower it.")
        }
    }
    private func row(_ part: WakeScore.Part) -> some View {
        VStack(alignment:.leading,spacing:6) {
            HStack {
                Text(text(part).name).font(.subheadline.weight(.semibold))
                Info(text(part).name,text(part).rule)
                Spacer()
                Text(morning.wake.map { "\(Int(($0[part]*part.weight).rounded())) of \(Int(part.weight))" } ?? "\(Int(part.weight)) points").font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
            }
            if let wake = morning.wake { ProgressView(value:min(1,max(0,wake[part]))).tint(.quiet).accessibilityHidden(true) }
        }
    }
}
