import SwiftUI
import AVFoundation
import Charts
import UniformTypeIdentifiers
import WakeCore

extension Color {
    // Validated together on the card surface for contrast and color vision deficiency.
    static let quiet = Color(red:57.0/255,green:135.0/255,blue:229.0/255)
    static let drowsy = Color(red:27.0/255,green:175.0/255,blue:154.0/255)
    static let restless = Color(red:217.0/255,green:89.0/255,blue:38.0/255)
    static let unknown = Color(white:0.46)
}
extension Session {
    var summary: SleepSummary? {
        end.map { SleepAnalysis.summarize(start:start,end:$0,levels:levels ?? [],movement:movement ?? [],snoring:snoring ?? [],loudness:loudness ?? [],floors:floors ?? []) }
    }
}
extension SleepStage {
    var name: String {
        switch self {
        case .awake: return "Awake"
        case .light: return "Light"
        case .deep: return "Deep quiet"
        case .unmeasured: return "Not measured"
        }
    }
    var color: Color {
        switch self {
        case .awake: return .restless
        case .light: return .drowsy
        case .deep: return .quiet
        case .unmeasured: return .unknown
        }
    }
}
extension Snoring.Severity {
    var name: String {
        switch self {
        case .none: return "None"
        case .slight: return "Slight"
        case .mild: return "Mild"
        case .marked: return "Marked"
        case .heavy: return "Heavy"
        }
    }
}
func span(minutes: Int) -> String { minutes < 60 ? "\(minutes)m" : "\(minutes/60)h \(minutes%60)m" }
func span(_ seconds: TimeInterval) -> String { span(minutes:Int(seconds/60)) }
func clock(_ minute: Int) -> String {
    (Calendar.current.date(bySettingHour:minute/60%24,minute:minute%60,second:0,of:Date()) ?? Date()).formatted(date:.omitted,time:.shortened)
}

struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.headline).padding(.top,10).padding(.leading,4).accessibilityAddTraits(.isHeader)
    }
}
struct StatTile: View {
    let title: String, value: String, note: String
    var body: some View {
        VStack(alignment:.leading,spacing:3) {
            Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            Text(value).font(.title3.bold()).lineLimit(1).minimumScaleFactor(0.7)
            Text(note).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }.frame(maxWidth:.infinity,alignment:.leading).card(12).accessibilityElement(children:.combine)
    }
}
struct NoteCard: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.subheadline).foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading).card() }
}
struct Legend: View {
    let items: [(String,Color)]
    static var stages: Legend { Legend(items:[SleepStage.deep,.light,.awake,.unmeasured].map { ($0.name,$0.color) }) }
    var body: some View {
        HStack(spacing:12) {
            ForEach(items,id:\.0) { name,color in
                HStack(spacing:5) { RoundedRectangle(cornerRadius:2).fill(color).frame(width:9,height:9); Text(name) }
            }
        }.font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
    }
}
/// Marks time without data, so a gap does not look like a quiet stretch.
struct Stripes: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            for x in stride(from:rect.minX - rect.height,to:rect.maxX,by:7) {
                path.move(to:CGPoint(x:x,y:rect.maxY)); path.addLine(to:CGPoint(x:x + rect.height,y:rect.minY))
            }
        }
    }
}

/// Plays one recording at a time.
@MainActor final class ClipPlayer: ObservableObject {
    @Published private(set) var playing: String?
    private let player = SoundPlayer()
    private var ending: Task<Void,Never>?
    func toggle(_ file: String) {
        let stops = playing == file
        stop()
        guard !stops, AlarmStore.shared.locked == nil else { return }
        playing = file
        let player = player, alone = !SleepTracker.shared.usesAudio
        ending = Task {
            do {
                let length = try await Offstage.sound { try player.play(SnoreFiles.url(file),loops:false,volume:1,alone:alone) }
                try await Task.sleep(for:.seconds(length))
                if playing == file { stop() }
            } catch is CancellationError {
            } catch {
                guard playing == file else { return }
                playing = nil
                AlarmStore.shared.message = "This recording cannot be played. " + error.localizedDescription
            }
        }
    }
    func stop() {
        ending?.cancel(); ending = nil
        guard playing != nil else { return }
        playing = nil
        let player = player
        Offstage.audio.async { player.stop() }
    }
}
struct ClipRow: View {
    let clip: SnoreClip
    var note: String?
    @ObservedObject var player: ClipPlayer
    var delete: (()->Void)?
    var body: some View {
        let plays = player.playing == clip.file
        HStack(spacing:12) {
            Button { player.toggle(clip.file) } label: {
                Image(systemName:plays ? "stop.fill" : "play.fill").frame(width:38,height:38).background(.white.opacity(0.1),in:Circle())
                    .contentTransition(.symbolEffect(.replace))
            }.buttonStyle(.plain).accessibilityLabel(plays ? "Stop clip" : "Play clip from \(clip.date.formatted(date:.omitted,time:.shortened))")
            VStack(alignment:.leading,spacing:2) {
                Text(clip.date.formatted(date:.omitted,time:.shortened)).font(.subheadline.weight(.semibold))
                Text([note,"\(Int(clip.length.rounded())) s"].compactMap { $0 }.joined(separator:" · ")).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            if let delete {
                Button(role:.destructive,action:delete) { Image(systemName:"trash").frame(width:38,height:38) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Delete clip")
            }
        }
    }
}

// MARK: Week
struct ReportPage: View {
    enum Part: String, CaseIterable { case wake = "Wake-up", sleep = "Sleep" }
    @EnvironmentObject var store: AlarmStore
    @State private var part = AlarmStore.scene == "wakes" || AlarmStore.scene == "month" ? Part.wake : .sleep
    @State private var day = Date()
    @State private var month = false
    var body: some View {
        let week = ReportWeek.interval(containing:day)
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    Picker("Section",selection:$part) { ForEach(Part.allCases,id:\.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                    navigation(week)
                    if month { MonthGrid(marked:marked,selected:week) { day = $0 }.card(12) }
                    switch part {
                    case .sleep: SleepWeek(week:week,sessions:store.data.sleep).id(week.start)
                    case .wake:
                        WakeWeek(week:week,records:store.data.wakes ?? []).id(week.start)
                        MonthCard(date:day,records:store.data.wakes ?? [])
                        log
                    }
                }.padding(.horizontal,16).padding(.bottom,24)
            }.defaultScrollAnchor(AlarmStore.scene == "month" ? .center : .top).background(Color.night).navigationTitle("Report")
            .navigationDestination(for:UUID.self) { NightDetail(id:$0) }
            .task { SleepTracker.shared.check() }
        }
    }
    private func navigation(_ week: DateInterval) -> some View {
        HStack(spacing:4) {
            step("Previous week","chevron.left",-1)
            Text("\(week.start.formatted(.dateTime.day().month())) – \(week.end.addingTimeInterval(-1).formatted(.dateTime.day().month()))").font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            step("Next week","chevron.right",1)
            Spacer()
            Button("Month",systemImage:"calendar") { withAnimation(.smooth(duration:0.25)) { month.toggle() } }
                .font(.subheadline.weight(.semibold)).buttonStyle(.bordered).tint(month ? Color.dawn : Color.gray)
        }
    }
    private func step(_ name: String,_ icon: String,_ weeks: Int) -> some View {
        let target = ReportWeek.shifted(day,by:weeks,now:Date())
        return Button(name,systemImage:icon) { if let target { day = target } }.labelStyle(.iconOnly)
            .frame(width:36,height:36).contentShape(Rectangle()).disabled(target == nil)
    }
    private var marked: Set<Date> {
        let calendar = Calendar.current
        return Set(part == .sleep ? store.data.sleep.compactMap(\.end).map(calendar.startOfDay(for:)) : (store.data.wakes ?? []).map { calendar.startOfDay(for:$0.scheduled) })
    }
    private var log: some View {
        VStack(alignment:.leading,spacing:10) {
            SectionTitle("Alarm log")
            VStack(alignment:.leading,spacing:10) {
                if store.data.history.isEmpty { Text("Your alarm activity will appear here.").foregroundStyle(.secondary) }
                ForEach(Array(store.data.history.prefix(30).enumerated()),id:\.offset) { Text($0.element) }
            }.font(.footnote).frame(maxWidth:.infinity,alignment:.leading).card()
        }
    }
}

/// A month with a dot on each day that has data. Choosing a day opens its week.
struct MonthGrid: View {
    let marked: Set<Date>
    let selected: DateInterval
    let choose: (Date)->Void
    @State private var shown = Date()
    var body: some View {
        let calendar = Calendar.current, today = calendar.startOfDay(for:Date())
        let month = calendar.dateInterval(of:.month,for:shown) ?? selected
        let count = calendar.range(of:.day,in:.month,for:month.start)?.count ?? 30
        let offset = (calendar.component(.weekday,from:month.start) - calendar.firstWeekday + 7) % 7
        let names = calendar.veryShortStandaloneWeekdaySymbols
        VStack(spacing:8) {
            HStack {
                Text(month.start,format:.dateTime.month(.wide).year()).font(.subheadline.weight(.semibold))
                Spacer()
                turn("Previous month","chevron.left",-1,month.start)
                turn("Next month","chevron.right",1,month.start).disabled(month.end > today)
            }
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:0),count:7),spacing:4) {
                ForEach(-7..<0,id:\.self) { Text(names[(calendar.firstWeekday + 6 + $0) % 7]).font(.caption2).foregroundStyle(.secondary).accessibilityHidden(true) }
                ForEach(100..<100+offset,id:\.self) { _ in Color.clear.accessibilityHidden(true) }
                ForEach(1...count,id:\.self) { number in
                    let date = calendar.date(byAdding:.day,value:number-1,to:month.start) ?? month.start, has = marked.contains(date)
                    Button { choose(date) } label: {
                        VStack(spacing:3) {
                            Text("\(number)").font(.footnote.weight(date == today ? .bold : .regular)).monospacedDigit()
                            Circle().fill(has ? Color.quiet : .clear).frame(width:6,height:6)
                        }.frame(maxWidth:.infinity,minHeight:36)
                        .background(date >= selected.start && date < selected.end ? Color.white.opacity(0.08) : .clear)
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(date > today).opacity(date > today ? 0.35 : 1)
                    .accessibilityLabel(date.formatted(.dateTime.month().day()) + (has ? ", has data" : ""))
                }
            }
        }.onAppear { shown = selected.start }
    }
    private func turn(_ name: String,_ icon: String,_ months: Int,_ from: Date) -> some View {
        Button(name,systemImage:icon) { shown = Calendar.current.date(byAdding:.month,value:months,to:from) ?? shown }
            .labelStyle(.iconOnly).frame(width:36,height:32).contentShape(Rectangle())
    }
}

struct WeekAxis: ViewModifier {
    let week: DateInterval
    @Binding var picked: Date?
    func body(content: Content) -> some View {
        content.chartXScale(domain:week.start...week.end)
            .chartXAxis { // Centered labels need a following mark, so a week ends with the next one's first day.
                AxisMarks(values:(0...7).compactMap { Calendar.current.date(byAdding:.day,value:$0,to:week.start) }) { _ in
                    AxisValueLabel(format:.dateTime.weekday(.narrow),centered:true)
                }
            }
            .chartXSelection(value:$picked)
            .frame(height:160)
    }
}

struct SleepWeek: View {
    struct Bar: Identifiable { let day: Date, stage: SleepStage, from: Double, to: Double; var id: String { "\(day)\(stage)" } }
    let week: DateInterval
    let sessions: [Session]
    @State private var picked: Date?
    @StateObject private var player = ClipPlayer()
    var body: some View {
        let calendar = Calendar.current
        let nights = sessions.filter { $0.end.map { $0 >= week.start && $0 < week.end } ?? false }
        let days = Dictionary(grouping:nights) { calendar.startOfDay(for:$0.end ?? $0.start) }.mapValues { list in SleepDay(list.sorted { $0.start < $1.start }.compactMap(\.summary)) }
        let asleep = days.values.compactMap(\.asleep), latency = days.values.compactMap(\.latency), snoring = days.values.compactMap(\.snoring)
        let clip = SnoreClip.kept(nights.flatMap { $0.clips ?? [] }).first
        VStack(alignment:.leading,spacing:10) {
            VStack(alignment:.leading,spacing:10) {
                Text(headline(days)).font(.subheadline.weight(.semibold)).contentTransition(.opacity)
                Chart(bars(days)) { bar in
                    BarMark(x:.value("Day",bar.day,unit:.day),yStart:.value("From",bar.from),yEnd:.value("To",bar.to),width:.ratio(0.5))
                        .foregroundStyle(bar.stage.color)
                        .opacity(picked.map { calendar.isDate($0,inSameDayAs:bar.day) ? 1 : 0.45 } ?? 1)
                        .clipShape(RoundedRectangle(cornerRadius:2))
                }
                .chartYScale(domain:0...max(8,(days.values.map { Double($0.inBed)/60 }.max() ?? 0)*1.1))
                .chartYAxis {
                    AxisMarks(values:.automatic(desiredCount:4)) { value in
                        AxisGridLine().foregroundStyle(.white.opacity(0.08))
                        AxisValueLabel { if let hours = value.as(Double.self) { Text("\(Int(hours))h") } }
                    }
                }
                .modifier(WeekAxis(week:week,picked:$picked))
                .overlay { if days.isEmpty { Text("No nights tracked this week").font(.subheadline).foregroundStyle(.secondary) } }
                Legend.stages
            }.card()
            HStack(spacing:8) {
                StatTile(title:"Asleep",value:asleep.isEmpty ? "–" : span(minutes:asleep.reduce(0,+)/asleep.count),note:"Daily average")
                StatTile(title:"To fall asleep",value:latency.isEmpty ? "–" : span(minutes:latency.reduce(0,+)/latency.count),note:"Average")
                StatTile(title:"Snoring",value:snoring.isEmpty ? "–" : span(minutes:snoring.reduce(0,+)),note:snoring.isEmpty ? "Not measured" : "This week")
            }
            if let clip {
                SectionTitle("Loudest snoring")
                ClipRow(clip:clip,note:clip.date.formatted(.dateTime.weekday(.wide)),player:player).card(12)
            }
            if !nights.isEmpty {
                SectionTitle("Nights")
                VStack(spacing:8) { ForEach(nights) { night in NavigationLink(value:night.id) { NightRow(session:night) }.buttonStyle(.plain) } }
            }
        }.onDisappear { player.stop() }
    }
    private func headline(_ days: [Date:SleepDay]) -> String {
        guard let picked else { return "Hours by wake-up day" }
        let date = Calendar.current.startOfDay(for:picked), name = date.formatted(.dateTime.weekday().month().day())
        guard let day = days[date] else { return "\(name) · No session" }
        guard let asleep = day.asleep else { return "\(name) · \(span(minutes:day.inBed)) in bed" }
        return "\(name) · \(span(minutes:asleep)) asleep, \(span(minutes:day.deep)) deep quiet"
    }
    /// Stacked by hand to leave a hairline of card between segments.
    private func bars(_ days: [Date:SleepDay]) -> [Bar] {
        days.flatMap { date,day -> [Bar] in
            var base = 0.0
            let parts: [(SleepStage,Int)] = [(.deep,day.deep),(.light,day.light),(.awake,day.awake),(.unmeasured,day.unmeasured)]
            return parts.filter { $0.1 > 1 }.map { stage,minutes in
                let hours = Double(minutes)/60
                defer { base += hours }
                return Bar(day:date,stage:stage,from:base == 0 ? 0 : base + min(0.06,hours/3),to:base+hours)
            }
        }
    }
}

struct WakeWeek: View {
    let week: DateInterval
    let records: [WakeRecord]
    @State private var picked: Date?
    var body: some View {
        let days = WakeDay.days(records,in:week), average = WakeDay.averages(days)
        VStack(alignment:.leading,spacing:10) {
            VStack(alignment:.leading,spacing:10) {
                Text(headline(days)).font(.subheadline.weight(.semibold)).contentTransition(.opacity)
                Chart(days) { day in
                    if let up = day.up {
                        BarMark(x:.value("Day",day.day,unit:.day),yStart:.value("First alarm",minute(day.first,day)),yEnd:.value("Up",minute(up,day)),width:.fixed(3)).foregroundStyle(Color.unknown)
                    }
                    PointMark(x:.value("Day",day.day,unit:.day),y:.value("First alarm",minute(day.first,day))).symbol(.square).symbolSize(50).foregroundStyle(Color.unknown)
                    if let up = day.up {
                        PointMark(x:.value("Day",day.day,unit:.day),y:.value("Up",minute(up,day))).symbolSize(70).foregroundStyle(Color.quiet)
                    }
                }
                .chartYScale(domain:range(days))
                .chartYAxis {
                    AxisMarks(values:.automatic(desiredCount:4)) { value in
                        AxisGridLine().foregroundStyle(.white.opacity(0.08))
                        AxisValueLabel { if let minutes = value.as(Double.self) { Text(clock(Int(minutes))) } }
                    }
                }
                .modifier(WeekAxis(week:week,picked:$picked))
                .overlay { if days.isEmpty { Text("No alarms rang this week").font(.subheadline).foregroundStyle(.secondary) } }
                Legend(items:[("First alarm",.unknown),("Got up",.quiet)])
            }.card()
            HStack(spacing:8) {
                StatTile(title:"Got up at",value:average.map { clock($0.up) } ?? "–",note:"Average")
                StatTile(title:"Time to get up",value:average.map { span(minutes:$0.minutes) } ?? "–",note:"From the first alarm")
            }
            if !days.isEmpty {
                SectionTitle("Mornings")
                VStack(spacing:12) { ForEach(days.reversed()) { row($0) } }.card(14)
            }
        }
    }
    private func row(_ day: WakeDay) -> some View {
        HStack(spacing:12) {
            VStack(alignment:.leading,spacing:2) {
                Text(day.day.formatted(.dateTime.weekday(.wide).month().day())).font(.subheadline.weight(.semibold))
                Text("First alarm \(day.first.formatted(date:.omitted,time:.shortened)) · \(count(day))").font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment:.trailing,spacing:2) {
                Text(day.up?.formatted(date:.omitted,time:.shortened) ?? "–").font(.subheadline.weight(.semibold)).monospacedDigit()
                Text(day.minutes.map { "after \(span(minutes:$0))" } ?? "Not finished").font(.footnote).foregroundStyle(.secondary)
            }
        }.accessibilityElement(children:.combine)
    }
    private func count(_ day: WakeDay) -> String {
        (day.alarms == 1 ? "1 alarm" : "\(day.alarms) alarms") + (day.snoozes == 0 ? "" : day.snoozes == 1 ? ", 1 snooze" : ", \(day.snoozes) snoozes")
    }
    /// Minutes after midnight of the alarm's day. An alarm before midnight can be finished after it.
    private func minute(_ date: Date,_ day: WakeDay) -> Double { date.timeIntervalSince(day.day)/60 }
    private func range(_ days: [WakeDay]) -> ClosedRange<Double> {
        let all = days.flatMap { day in [day.first,day.up].compactMap { $0 }.map { minute($0,day) } }
        guard let low = all.min(), let high = all.max() else { return 360...540 }
        return max(0,low - 30)...(high + 30)
    }
    private func headline(_ days: [WakeDay]) -> String {
        guard let picked else { return "First alarm and getting up" }
        let date = Calendar.current.startOfDay(for:picked), name = date.formatted(.dateTime.weekday().month().day())
        guard let day = days.first(where:{ $0.day == date }) else { return "\(name) · No alarm" }
        let up = day.up.map { "up \($0.formatted(date:.omitted,time:.shortened))" } ?? "not finished"
        return "\(name) · \(day.first.formatted(date:.omitted,time:.shortened)), \(up)"
    }
}

// MARK: Month
extension WakeMonth.Kind {
    var name: String {
        switch self {
        case .early: return "Up with the sun"
        case .varied: return "Different every day"
        case .steady: return "Like clockwork"
        case .missions: return "Mission regular"
        case .slow: return "Slow riser"
        case .plain: return "Finding a rhythm"
        }
    }
    var note: String {
        switch self {
        case .early: return "You were up by 6:00 on at least four days."
        case .varied: return "You got up on many days, some of them half an hour or more from your average."
        case .steady: return "You got up on many days, always within half an hour of your average."
        case .missions: return "You solved at least ten missions."
        case .slow: return "It took 20 minutes or more on average to get up."
        case .plain: return "More mornings will show a pattern."
        }
    }
    var symbol: String {
        switch self {
        case .early: return "sunrise.fill"
        case .varied: return "shuffle"
        case .steady: return "metronome.fill"
        case .missions: return "checkmark.seal.fill"
        case .slow: return "bed.double.fill"
        case .plain: return "sun.horizon.fill"
        }
    }
}
struct MonthCard: View {
    let date: Date
    let records: [WakeRecord]
    @Environment(\.displayScale) private var scale
    var body: some View {
        let month = WakeMonth(records,containing:date)
        let before = Calendar.current.date(byAdding:.month,value:-1,to:date).map { WakeMonth(records,containing:$0) }
        let start = Calendar.current.dateInterval(of:.month,for:date)?.start ?? date
        SectionTitle(start.formatted(.dateTime.month(.wide).year()))
        if month.finished == 0 { NoteCard("No finished alarms this month.") }
        else {
            let summary = MonthSummary(start:start,month:month,before:before?.average)
            summary.card()
            // Drawn only when it is shared.
            ShareLink(item:MonthPicture(summary:summary,scale:scale),preview:SharePreview("My month of mornings")) {
                Label("Share this month",systemImage:"square.and.arrow.up").frame(maxWidth:.infinity)
            }.buttonStyle(Secondary())
        }
    }
}
struct MonthPicture: Transferable {
    let summary: MonthSummary
    let scale: CGFloat
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType:.png) { picture in
            try await MainActor.run {
                let renderer = ImageRenderer(content:picture.summary.padding(24).frame(width:360).background(Color.night).environment(\.colorScheme,.dark))
                renderer.scale = picture.scale
                guard let data = renderer.uiImage?.pngData() else { throw CocoaError(.fileWriteUnknown) }
                return data
            }
        }
    }
}
struct MonthSummary: View {
    let start: Date
    let month: WakeMonth
    let before: Int?
    var body: some View {
        let calendar = Calendar.current, count = calendar.range(of:.day,in:.month,for:start)?.count ?? 30
        let offset = (calendar.component(.weekday,from:start) - calendar.firstWeekday + 7) % 7
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:12) {
                Image(systemName:month.kind.symbol).font(.title2).foregroundStyle(.yellow).frame(width:44,height:44).background(.white.opacity(0.08),in:Circle())
                VStack(alignment:.leading,spacing:2) {
                    Text(month.kind.name).font(.headline)
                    Text(month.kind.note).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                }
            }.accessibilityElement(children:.combine)
            HStack(alignment:.top,spacing:12) {
                figure("Got up at",month.average.map(clock) ?? "–",comparison)
                figure("Alarms finished","\(month.finished)",month.missions == 1 ? "1 with a mission" : "\(month.missions) with a mission")
            }
            VStack(spacing:4) {
                ForEach(0..<(offset + count + 6)/7,id:\.self) { row in
                    HStack(spacing:4) {
                        ForEach(0..<7,id:\.self) { column in
                            let day = row*7 + column - offset + 1
                            Text(day >= 1 && day <= count ? "\(day)" : "").font(.caption2.weight(.medium)).monospacedDigit()
                                .foregroundStyle(month.up[day] == nil ? Color.secondary : .white)
                                .frame(maxWidth:.infinity,minHeight:26)
                                .background(day >= 1 && day <= count && month.up[day] != nil ? Color.quiet.opacity(0.6) : .clear,in:RoundedRectangle(cornerRadius:7,style:.continuous))
                        }
                    }
                }
            }.accessibilityElement(children:.ignore).accessibilityLabel("Got up with an alarm on \(month.up.count) of \(count) days")
        }.foregroundStyle(.white)
    }
    private var comparison: String {
        guard let now = month.average, let before else { return "Average" }
        let change = now - before
        return change == 0 ? "Same as the month before" : "\(span(minutes:abs(change))) \(change < 0 ? "earlier" : "later") than the month before"
    }
    private func figure(_ title: String,_ value: String,_ note: String) -> some View {
        VStack(alignment:.leading,spacing:2) {
            Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            Text(value).font(.title3.bold()).monospacedDigit()
            Text(note).font(.caption2).foregroundStyle(.secondary)
        }.frame(maxWidth:.infinity,alignment:.leading).accessibilityElement(children:.combine)
    }
}

// MARK: Night
struct NightRow: View {
    let session: Session
    var body: some View {
        if let sum = session.summary, let end = session.end {
            HStack(spacing:12) {
                VStack(alignment:.leading,spacing:3) {
                    Text(end.formatted(.dateTime.weekday(.wide).month().day())).font(.subheadline.weight(.semibold))
                    Text("\(session.start.formatted(date:.omitted,time:.shortened)) – \(end.formatted(date:.omitted,time:.shortened))").font(.footnote).foregroundStyle(.secondary)
                    Text(sum.asleep.map { "\(span(minutes:$0)) asleep, \(span(minutes:sum.minutes(.deep))) deep quiet" } ?? "\(span(sum.inBed)) in bed").font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                if let score = sum.score(recovered:session.recovered == true) {
                    VStack(spacing:0) {
                        Text("\(score.total)").font(.title3.bold()).monospacedDigit()
                        Text("Score").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Image(systemName:"chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
            }.card(14).contentShape(Rectangle()).accessibilityElement(children:.combine)
        }
    }
}

struct NightDetail: View {
    let id: UUID
    @EnvironmentObject var store: AlarmStore
    @ObservedObject private var tracker = SleepTracker.shared
    @Environment(\.dismiss) var dismiss
    @StateObject private var player = ClipPlayer()
    @State private var confirm = false
    @State private var doomed: SnoreClip?
    @State private var picked: Date?
    var body: some View {
        ScrollView {
            if let s = store.data.sleep.first(where:{$0.id == id}), let end = s.end, let sum = s.summary {
                let report = sum.report(recovered:s.recovered == true)
                VStack(alignment:.leading,spacing:10) {
                    if let text = limits(report,s,sum) { NoteCard(text) }
                    if let score = sum.score(recovered:s.recovered == true) { ScoreCard(score:score,partial:report != .complete) }
                    HStack(spacing:8) {
                        StatTile(title:"Bedtime",value:s.start.formatted(date:.omitted,time:.shortened),note:s.start.formatted(.dateTime.weekday(.wide)))
                        StatTile(title:"Woke up",value:end.formatted(date:.omitted,time:.shortened),note:"\(span(sum.inBed)) in bed")
                    }
                    if let asleep = sum.asleep, report != .insufficient {
                        HStack(spacing:8) {
                            StatTile(title:"Asleep",value:span(minutes:asleep),note:length(asleep))
                            StatTile(title:"To fall asleep",value:sum.latency.map { span(minutes:$0) } ?? "–",note:sum.latency == nil ? "No sleep found" : "Until the first calm spell")
                            StatTile(title:"Efficiency",value:sum.efficiency.map { "\($0)%" } ?? "–",note:sum.efficiencyGrade.map(grade) ?? "")
                        }
                    }
                    if sum.asleep != nil { charts(s,sum) }
                    snoring(s,sum)
                    if let file = s.file {
                        // Earlier versions could record a whole night.
                        Button { player.toggle(file) } label: { Label(player.playing == file ? "Stop recording" : "Play full recording",systemImage:player.playing == file ? "stop.fill" : "play.fill") }.buttonStyle(Secondary())
                    }
                    Button("Delete session",role:.destructive) { confirm = true }.buttonStyle(Secondary())
                    Text("Everything here is an estimate from sound and movement near the phone. Deep quiet means a long still stretch, which is not the same as deep sleep. Daybreak cannot tell who made a sound and does not diagnose anything.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal,4)
                }.padding(16)
            }
        }.background(Color.night).navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .task { tracker.check() }
        .onDisappear { player.stop() }
        .onChange(of:store.active) { _,active in if active != nil { player.stop() } }
        .confirmationDialog("Delete this session and its clips?",isPresented:$confirm,titleVisibility:.visible) {
            Button("Delete",role:.destructive) { delete() }
        }
        .confirmationDialog("Delete this clip?",isPresented:Binding(get:{ doomed != nil },set:{ if !$0 { doomed = nil } }),titleVisibility:.visible,presenting:doomed) { clip in
            Button("Delete clip",role:.destructive) { delete(clip) }
        }
    }
    private var title: String { store.data.sleep.first { $0.id == id }?.end?.formatted(.dateTime.weekday(.wide).month().day()) ?? "Session" }
    private func length(_ minutes: Int) -> String {
        switch SleepLength(minutes:minutes) {
        case .short: return "Under 7 hours"
        case .recommended: return "7 to 9 hours"
        case .long: return "Over 9 hours"
        }
    }
    private func grade(_ value: EfficiencyGrade) -> String {
        switch value {
        case .high: return "High"
        case .normal: return "Usual"
        case .low: return "Low"
        }
    }
    private func limits(_ report: SleepSummary.Report,_ s: Session,_ sum: SleepSummary) -> String? {
        let cause = s.recovered == true ? "Daybreak was closed during this night. " : ""
        let part = "\(Int(sum.coverage*100))% of it was measured."
        switch report {
        case .complete: return nil
        case .tooShort: return "A report needs a session of at least \(SleepAnalysis.minimum) minutes."
        case .timeOnly:
            if sum.moved == 0 { return cause + "No movement reached the phone. Place it on the mattress to measure movement." }
            return cause + (s.levels == nil && s.movement == nil ? "Turn on Sound or Movement before a session to see how you slept." : "There was not enough data for an estimate.")
        case .partial(let scored): return cause + part + (scored ? " The score covers that part." : " That is too little for a score.")
        case .insufficient: return cause + part + " That is too little for a report."
        }
    }

    // MARK: Charts
    private func charts(_ s: Session,_ sum: SleepSummary) -> some View {
        let heard = s.levels?.contains(where:{ $0 >= 0 }) == true
        return Group {
            VStack(alignment:.leading,spacing:10) {
                Text(reading(s,sum)).font(.subheadline.weight(.semibold)).contentTransition(.opacity)
                stages(s,sum)
                Legend.stages
            }.card()
            if heard { timeline(s,sum,"Loudest sound each minute",s.levels ?? [],100) { "Level \($0)" }.card() }
            if let moved = sum.moved, moved > 0 { timeline(s,sum,"Movement · \(span(minutes:moved)) with any",s.movement ?? [],max(15,s.movement?.max() ?? 0)) { "Moved \($0) s" }.card() }
            if sum.moved == 0 { NoteCard("No movement reached the phone. Place it on the mattress to measure movement.") }
        }
    }
    private func date(_ minute: Int,_ s: Session) -> Date { s.start.addingTimeInterval(Double(minute*60)) }
    private func index(_ s: Session) -> Int? { picked.map { Int($0.timeIntervalSince(s.start)/60) } }
    private func reading(_ s: Session,_ sum: SleepSummary) -> String {
        guard let i = index(s), let phase = sum.phases.last(where:{ $0.start <= i }), i < sum.stages.count else { return "Estimated phases" }
        return "\(phase.stage.name) · \(date(phase.start,s).formatted(date:.omitted,time:.shortened)) – \(date(phase.start+phase.minutes,s).formatted(date:.omitted,time:.shortened))"
    }
    private func stages(_ s: Session,_ sum: SleepSummary) -> some View {
        let lanes: [SleepStage] = [.deep,.light,.awake], phases = sum.phases
        return Chart {
            ForEach(phases) { phase in
                if let lane = lanes.firstIndex(of:phase.stage) {
                    RectangleMark(xStart:.value("Start",date(phase.start,s)),xEnd:.value("End",date(phase.start+phase.minutes,s)),yStart:.value("Low",Double(lane)+0.15),yEnd:.value("High",Double(lane)+0.85))
                        .foregroundStyle(phase.stage.color).cornerRadius(2)
                        .accessibilityLabel(phase.stage.name).accessibilityValue("\(phase.minutes) minutes")
                }
            }
            if let picked { RuleMark(x:.value("Time",picked)).foregroundStyle(.white.opacity(0.6)).lineStyle(.init(lineWidth:1)) }
        }
        .chartYScale(domain:0...3).chartXScale(domain:s.start...date(max(1,sum.stages.count),s))
        .chartYAxis {
            AxisMarks(position:.leading,values:[0.5,1.5,2.5]) { value in
                AxisValueLabel { if let y = value.as(Double.self) { Text(lanes[min(2,max(0,Int(y)))].name) } }
            }
        }
        .chartXAxis { AxisMarks(values:.automatic(desiredCount:4)) { _ in AxisValueLabel(format:.dateTime.hour()) } }
        .chartXSelection(value:$picked)
        .chartBackground { proxy in
            GeometryReader { area in
                if let plot = proxy.plotFrame.map({ area[$0] }) {
                    ForEach(phases.filter { $0.stage == .unmeasured }) { gap in
                        if let from = proxy.position(forX:date(gap.start,s)), let to = proxy.position(forX:date(gap.start+gap.minutes,s)), to > from {
                            Stripes().stroke(Color.unknown.opacity(0.7),lineWidth:1).frame(width:to-from,height:plot.height).clipped()
                                .position(x:plot.minX + (from+to)/2,y:plot.midY).accessibilityHidden(true)
                        }
                    }
                }
            }
        }
        .frame(height:132)
    }
    private func timeline(_ s: Session,_ sum: SleepSummary,_ title: String,_ values: [Int],_ top: Int,_ describe: @escaping (Int)->String) -> some View {
        let stages = sum.stages
        let text: String = {
            guard let i = index(s), stages.indices.contains(i), values.indices.contains(i) else { return title }
            return "\(date(i,s).formatted(date:.omitted,time:.shortened)) · " + (values[i] >= 0 ? describe(values[i]) : "Not measured")
        }()
        return VStack(alignment:.leading,spacing:10) {
            Text(text).font(.subheadline.weight(.semibold))
            Chart {
                ForEach(Array(values.enumerated()),id:\.offset) { i,value in
                    if value > 0 || (value == 0 && top == 100), stages.indices.contains(i) {
                        RectangleMark(xStart:.value("Start",date(i,s)),xEnd:.value("End",date(i+1,s)),yStart:.value("Base",0),yEnd:.value("Level",max(top/50,value)))
                            .foregroundStyle(stages[i].color)
                    }
                }
                if let picked { RuleMark(x:.value("Time",picked)).foregroundStyle(.white.opacity(0.6)).lineStyle(.init(lineWidth:1)) }
            }
            .chartYScale(domain:0...top).chartYAxis(.hidden)
            .chartXScale(domain:s.start...date(max(1,stages.count),s))
            .chartXAxis { AxisMarks(values:.automatic(desiredCount:4)) { _ in AxisValueLabel(format:.dateTime.hour()) } }
            .chartXSelection(value:$picked)
            .frame(height:top == 100 ? 110 : 64)
        }
    }

    // MARK: Snoring
    @ViewBuilder private func snoring(_ s: Session,_ sum: SleepSummary) -> some View {
        SectionTitle("Snoring")
        if s.soundIssue == .denied { MicrophoneAccess().frame(maxWidth:.infinity,alignment:.leading).card() }
        else if s.levels == nil { NoteCard("Turn on Sound and snoring before a session to find out.") }
        else if s.snoring == nil { NoteCard("This night was tracked before Daybreak could hear snoring.") }
        else {
            if tracker.checking == s.id { NoteCard("Checking loud moments of this night…") }
            if let snore = sum.snoring, snore.minutes > 0 {
                HStack(spacing:8) {
                    StatTile(title:"Total",value:span(minutes:snore.minutes),note:snore.share < 1 ? "Under 1% of sleep" : "\(Int(snore.share))% of sleep")
                    StatTile(title:"Severity",value:snore.severity.name,note:"Loudness and duration")
                }
                NoteCard(Snoring.Grade.allCases.compactMap { grade in snore.grades[grade].map { "\(name(grade)) \(span(minutes:$0))" } }.joined(separator:" · "))
            } else if sum.snoring != nil { NoteCard("No snoring heard.") }
            else if tracker.checking != s.id {
                NoteCard(SleepTracker.isWaiting(s) ? "Some loud moments are not checked yet. This happens while Daybreak is open." : s.soundIssue == .unavailable ? "The microphone delivered no sound." : "Snoring could not be detected this night. iOS may refuse it while the phone is locked.")
            }
            let clips = (s.clips ?? []).sorted { $0.date < $1.date }
            if !clips.isEmpty {
                VStack(spacing:12) {
                    ForEach(clips) { clip in ClipRow(clip:clip,note:loudness(clip,s),player:player) { doomed = clip } }
                }.card(12)
            }
            if s.soundIssue == .storage { NoteCard("Less than 70 MB was free, so some clips were not saved.") }
        }
    }
    private func name(_ grade: Snoring.Grade) -> String {
        switch grade {
        case .low: return "Soft"
        case .moderate: return "Moderate"
        case .loud: return "Loud"
        case .veryLoud: return "Very loud"
        }
    }
    private func loudness(_ clip: SnoreClip,_ s: Session) -> String? {
        SleepAnalysis.background(floors:s.floors ?? []).map { "\(max(0,SleepAnalysis.loudness(decibels:clip.decibels) - $0)) dB above the room" }
    }

    private func delete(_ clip: SnoreClip) {
        if player.playing == clip.file { player.stop() }
        do {
            try store.update { ledger in
                guard let i = ledger.sleep.firstIndex(where:{ $0.id == id }) else { return }
                ledger.sleep[i].clips?.removeAll { $0.id == clip.id }
            }
            SnoreFiles.remove([clip.file])
        } catch { store.message = error.localizedDescription }
    }
    private func delete() {
        player.stop()
        guard let s = store.data.sleep.first(where:{$0.id == id}) else { return }
        do {
            try store.update { $0.sleep.removeAll { $0.id == id } }
            SnoreFiles.remove((s.clips ?? []).map(\.file) + [s.file].compactMap { $0 })
            SnoreCheck.discard(id)
            dismiss()
        } catch { store.message = "The session could not be deleted. " + error.localizedDescription }
    }
}

struct ScoreCard: View {
    let score: SleepScore
    let partial: Bool
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(alignment:.firstTextBaseline,spacing:8) {
                Text("\(score.total)").font(.system(size:54,weight:.bold,design:.rounded)).monospacedDigit()
                Text("of 100").foregroundStyle(.secondary)
                Spacer()
                Text(partial ? "Sleep score, partial" : "Sleep score").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            }.accessibilityElement(children:.combine)
            VStack(spacing:8) {
                part("Time asleep","40%",score.duration)
                part("Falling asleep","20%",score.latency)
                part("Efficiency","20%",score.efficiency)
                part("Snoring","20%",score.snoring)
            }
        }.card()
    }
    private func part(_ name: String,_ weight: String,_ value: Int) -> some View {
        HStack(spacing:10) {
            Text(name).frame(width:104,alignment:.leading)
            ProgressView(value:Double(value),total:100).tint(.quiet)
            Text("\(value)").monospacedDigit().frame(width:30,alignment:.trailing)
            Text(weight).foregroundStyle(.secondary).frame(width:36,alignment:.trailing)
        }.font(.footnote).accessibilityElement(children:.combine)
    }
}

func backgroundURL(_ id: UUID)->URL { URL.documentsDirectory.appending(path:"wall-\(id).jpg") }
struct AlarmBackground: View {
    let id: UUID
    @State private var image: UIImage?
    var body: some View {
        GeometryReader { size in
            if let image {
                Image(uiImage:image).resizable().scaledToFill()
                    .frame(width:size.size.width,height:size.size.height).clipped().overlay(.black.opacity(0.63))
            }
        }.ignoresSafeArea().onAppear { image = UIImage(contentsOfFile:backgroundURL(id).path) }
    }
}
