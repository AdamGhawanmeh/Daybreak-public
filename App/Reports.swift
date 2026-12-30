import SwiftUI
import AVFoundation
import Charts
import PhotosUI
import WakeCore

extension Color {
    // Validated as a pair on the card surface for contrast and color vision deficiency.
    static let quiet = Color(red:57.0/255,green:135.0/255,blue:229.0/255)
    static let restless = Color(red:217.0/255,green:89.0/255,blue:38.0/255)
    static let unknown = Color(white:0.46)
}
extension Session {
    var summary: SleepSummary? { end.map { SleepAnalysis.summarize(start:start,end:$0,levels:levels ?? [],movement:movement ?? []) } }
}
extension SleepSummary.Kind {
    var name: String {
        switch self {
        case .settling: return "Settling"
        case .quiet: return "Quiet"
        case .restless: return "Restless"
        case .unmeasured: return "No data"
        }
    }
    var color: Color {
        switch self {
        case .quiet: return .quiet
        case .restless: return .restless
        case .settling,.unmeasured: return .unknown
        }
    }
}
func span(minutes: Int) -> String { minutes < 60 ? "\(minutes)m" : "\(minutes/60)h \(minutes%60)m" }
func span(_ seconds: TimeInterval) -> String { span(minutes:Int(seconds/60)) }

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
        }.frame(maxWidth:.infinity,alignment:.leading).card(12)
    }
}
struct SleepLegend: View {
    var body: some View {
        HStack(spacing:14) {
            key("Quiet",.quiet); key("Restless",.restless); key("In bed, not estimated",.unknown)
        }.font(.caption).foregroundStyle(.secondary)
    }
    private func key(_ name: String,_ color: Color) -> some View {
        HStack(spacing:5) { RoundedRectangle(cornerRadius:2).fill(color).frame(width:9,height:9); Text(name) }
    }
}

struct SleepReport: View {
    struct Day { var quiet = 0.0, restless = 0.0, total = 0.0 }
    struct Bar: Identifiable { let day: Date, kind: SleepSummary.Kind, from: Double, to: Double; var id: String { "\(day)\(kind)" } }
    let sessions: [Session]
    @State private var length = 7
    @State private var picked: Date?
    var body: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for:Date())
        let first = calendar.date(byAdding:.day,value:1-length,to:today)!
        let last = calendar.date(byAdding:.day,value:1,to:today)!
        let logs = sessions.filter { ($0.end ?? .distantPast) >= first }
        let days = logs.reduce(into:[Date:Day]()) { result,s in
            guard let end = s.end, let sum = s.summary else { return }
            var day = result[calendar.startOfDay(for:end)] ?? Day()
            day.total += sum.inBed/3600
            day.quiet += Double(sum.quiet ?? 0)/60
            day.restless += Double(sum.restless ?? 0)/60
            result[calendar.startOfDay(for:end)] = day
        }
        let calm = logs.compactMap { $0.summary?.calm }
        let rhythm = SleepAnalysis.rhythm(logs.map(\.start))
        Picker("Period",selection:$length) { Text("Week").tag(7); Text("Month").tag(30) }.pickerStyle(.segmented)
            .onChange(of:length) { _,_ in picked = nil }
        HStack(spacing:8) {
            StatTile(title:"In bed",value:days.isEmpty ? "–" : span(days.values.map(\.total).reduce(0,+)/Double(days.count)*3600),note:days.isEmpty ? "No sessions" : "Daily average")
            StatTile(title:"Quiet",value:calm.isEmpty ? "–" : "\(Int(calm.reduce(0,+)/Double(calm.count)*100))%",note:calm.isEmpty ? "No sensor data" : "After settling")
            StatTile(title:"Bedtime",value:rhythm.map { clock($0.minute) } ?? "–",note:rhythm.map { "± \($0.spread) min" } ?? "No sessions")
        }
        VStack(alignment:.leading,spacing:10) {
            Text(headline(days)).font(.subheadline.weight(.semibold)).contentTransition(.opacity)
            Chart {
                ForEach(bars(days)) { bar in
                    BarMark(x:.value("Day",bar.day,unit:.day),yStart:.value("From",bar.from),yEnd:.value("To",bar.to),width:.ratio(length == 7 ? 0.5 : 0.7))
                        .foregroundStyle(bar.kind.color)
                        .opacity(picked.map { calendar.isDate($0,inSameDayAs:bar.day) ? 1 : 0.45 } ?? 1)
                        .clipShape(RoundedRectangle(cornerRadius:2))
                }
            }
            .chartXScale(domain:first...last)
            .chartYScale(domain:0...max(8,(days.values.map(\.total).max() ?? 0)*1.1))
            .chartXAxis { // Centered labels need a following mark, so a week ends with tomorrow's.
                AxisMarks(values:stride(from:0,to:length == 7 ? 8 : 28,by:length == 7 ? 1 : 7).map { calendar.date(byAdding:.day,value:$0,to:first)! }) { _ in
                    AxisValueLabel(format:length == 7 ? .dateTime.weekday(.narrow) : .dateTime.month(.abbreviated).day(),centered:length == 7)
                }
            }
            .chartYAxis {
                AxisMarks(values:.automatic(desiredCount:4)) { value in
                    AxisGridLine().foregroundStyle(.white.opacity(0.08))
                    AxisValueLabel { if let hours = value.as(Double.self) { Text("\(Int(hours))h") } }
                }
            }
            .chartXSelection(value:$picked)
            .frame(height:160)
            .overlay { if days.isEmpty { Text("Track a night to start your report.").font(.subheadline).foregroundStyle(.secondary) } }
            SleepLegend()
        }.card()
    }
    private func clock(_ minute: Int) -> String {
        (Calendar.current.date(bySettingHour:minute/60,minute:minute%60,second:0,of:Date()) ?? Date()).formatted(date:.omitted,time:.shortened)
    }
    private func headline(_ days: [Date:Day]) -> String {
        guard let picked else { return "Hours by wake-up day" }
        let date = Calendar.current.startOfDay(for:picked), name = date.formatted(.dateTime.weekday().month().day())
        guard let day = days[date] else { return "\(name) · No session" }
        let detail = day.quiet + day.restless > 0 ? " · \(span(day.restless*3600)) restless" : ""
        return "\(name) · \(span(day.total*3600)) in bed\(detail)"
    }
    /// Stacked by hand to leave a hairline of card between segments.
    private func bars(_ days: [Date:Day]) -> [Bar] {
        days.flatMap { date,day -> [Bar] in
            var base = 0.0
            let parts: [(SleepSummary.Kind,Double)] = [(.quiet,day.quiet),(.restless,day.restless),(.unmeasured,max(0,day.total-day.quiet-day.restless))]
            return parts.filter { $0.1 > 0.02 }.map { kind,hours in
                defer { base += hours }
                return Bar(day:date,kind:kind,from:base == 0 ? 0 : base + min(0.06,hours/3),to:base+hours)
            }
        }
    }
}

struct NightRow: View {
    let session: Session
    var body: some View {
        if let sum = session.summary, let end = session.end {
            HStack(spacing:12) {
                VStack(alignment:.leading,spacing:3) {
                    Text(end.formatted(.dateTime.weekday(.wide).month().day())).font(.subheadline.weight(.semibold))
                    Text("\(session.start.formatted(date:.omitted,time:.shortened)) – \(end.formatted(date:.omitted,time:.shortened))").font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment:.trailing,spacing:3) {
                    Text(span(sum.inBed)).font(.subheadline.weight(.semibold)).monospacedDigit()
                    Text(sum.calm.map { "\(Int($0*100))% quiet" } ?? "Time only").font(.footnote).foregroundStyle(.secondary)
                }
                Image(systemName:"chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
            }.card(14).contentShape(Rectangle()).accessibilityElement(children:.combine)
        }
    }
}

struct NightDetail: View {
    let id: UUID
    @EnvironmentObject var store: AlarmStore
    @Environment(\.dismiss) var dismiss
    @State private var player: AVAudioPlayer?
    @State private var playing = false
    @State private var confirm = false
    @State private var picked: Date?
    var body: some View {
        ScrollView {
            if let s = store.data.sleep.first(where:{$0.id == id}), let end = s.end, let sum = s.summary {
                VStack(alignment:.leading,spacing:10) {
                    HStack(spacing:8) {
                        StatTile(title:"In bed",value:span(sum.inBed),note:"\(s.start.formatted(date:.omitted,time:.shortened)) – \(end.formatted(date:.omitted,time:.shortened))")
                        StatTile(title:"Settling",value:sum.settling.map { span(minutes:$0) } ?? "–",note:"Before quiet")
                    }
                    HStack(spacing:8) {
                        StatTile(title:"Quiet",value:sum.quiet.map { span(minutes:$0) } ?? "–",note:sum.calm.map { "\(Int($0*100))% after settling" } ?? "No sensor data")
                        StatTile(title:"Restless",value:sum.restless.map { span(minutes:$0) } ?? "–",note:"Disturbed spells")
                    }
                    if !sum.segments.isEmpty {
                        let heard = s.levels?.contains(where:{ $0 >= 0 }) == true
                        if heard { timeline(s,sum,"Loudest sound each minute",s.levels ?? [],100,legend:true) { "Level \($0)" }.card() }
                        if let moved = sum.moved, moved > 0 { timeline(s,sum,"Movement · \(span(minutes:moved)) with any",s.movement ?? [],max(15,s.movement?.max() ?? 0),legend:!heard) { "Moved \($0) s" }.card() }
                    }
                    if sum.moved == 0 { Text("No movement reached the phone. Place it on the mattress to measure movement.").font(.subheadline).foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading).card() }
                    else if sum.segments.isEmpty { Text(s.levels == nil && s.movement == nil ? "Turn on Sound or Movement before a session to see its timeline." : "At least 30 minutes of data are needed for an estimate.").font(.subheadline).foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading).card() }
                    if let file = s.file {
                        Button { play(file) } label: { Label(playing ? "Stop recording" : "Play recording",systemImage:playing ? "stop.fill" : "play.fill") }.buttonStyle(Secondary())
                    }
                    Button("Delete session",role:.destructive) { confirm = true }.buttonStyle(Secondary())
                    Text("Estimated from sound and movement near the phone. It cannot tell who caused them, identify sleep stages or diagnose snoring.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal,4)
                }.padding(16)
            }
        }.background(Color.night).navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .onDisappear { player?.stop() }
        .confirmationDialog("Delete this session and its recording?",isPresented:$confirm,titleVisibility:.visible) {
            Button("Delete",role:.destructive) { delete() }
        }
    }
    private var title: String { store.data.sleep.first { $0.id == id }?.end?.formatted(.dateTime.weekday(.wide).month().day()) ?? "Session" }
    private func timeline(_ s: Session,_ sum: SleepSummary,_ title: String,_ values: [Int],_ top: Int,legend: Bool,_ describe: @escaping (Int)->String) -> some View {
        let kinds = sum.segments.flatMap { Array(repeating:$0.kind,count:$0.minutes) }
        func date(_ minute: Int) -> Date { s.start.addingTimeInterval(Double(minute*60)) }
        let index = picked.map { Int($0.timeIntervalSince(s.start)/60) }
        let text: String = {
            guard let index, kinds.indices.contains(index), values.indices.contains(index) else { return title }
            return "\(date(index).formatted(date:.omitted,time:.shortened)) · \(kinds[index].name)" + (values[index] >= 0 ? " · " + describe(values[index]) : "")
        }()
        return VStack(alignment:.leading,spacing:10) {
            Text(text).font(.subheadline.weight(.semibold))
            Chart {
                ForEach(Array(values.enumerated()),id:\.offset) { i,value in
                    if value > 0 || (value == 0 && top == 100), kinds.indices.contains(i) {
                        RectangleMark(xStart:.value("Start",date(i)),xEnd:.value("End",date(i+1)),yStart:.value("Base",0),yEnd:.value("Level",max(top/50,value)))
                            .foregroundStyle(kinds[i].color)
                    }
                }
                if let picked { RuleMark(x:.value("Time",picked)).foregroundStyle(.white.opacity(0.6)).lineStyle(.init(lineWidth:1)) }
            }
            .chartYScale(domain:0...top).chartYAxis(.hidden)
            .chartXScale(domain:s.start...date(max(1,kinds.count)))
            .chartXAxis { AxisMarks(values:.automatic(desiredCount:4)) { _ in AxisValueLabel(format:.dateTime.hour()) } }
            .chartXSelection(value:$picked)
            .frame(height:top == 100 ? 110 : 64)
            if legend { SleepLegend() }
        }
    }
    private func play(_ file: String) {
        if playing { player?.stop(); playing = false; return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback)
            player = try AVAudioPlayer(contentsOf:URL.documentsDirectory.appending(path:file))
            playing = player?.play() == true
        } catch { store.message = "This recording cannot be played. " + error.localizedDescription }
    }
    private func delete() {
        do {
            player?.stop()
            if let file = store.data.sleep.first(where:{$0.id == id})?.file {
                let url = URL.documentsDirectory.appending(path:file)
                if FileManager.default.fileExists(atPath:url.path) { try FileManager.default.removeItem(at:url) }
            }
            try store.update { $0.sleep.removeAll { $0.id == id } }
            dismiss()
        } catch { store.message = error.localizedDescription }
    }
}

struct ReportPage: View {
    @EnvironmentObject var store: AlarmStore
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    SleepReport(sessions:store.data.sleep)
                    let nights = store.data.sleep.filter { $0.end != nil }
                    if !nights.isEmpty {
                        SectionTitle("Nights")
                        LazyVStack(spacing:8) {
                            ForEach(nights) { night in NavigationLink(value:night.id) { NightRow(session:night) }.buttonStyle(.plain) }
                        }
                    }
                    SectionTitle("Alarm history")
                    VStack(alignment:.leading,spacing:10) {
                        if store.data.history.isEmpty { Text("Your alarm activity will appear here.").foregroundStyle(.secondary) }
                        ForEach(Array(store.data.history.prefix(30).enumerated()),id:\.offset) { Text($0.element) }
                    }.font(.footnote).frame(maxWidth:.infinity,alignment:.leading).card()
                }.padding(.horizontal,16).padding(.bottom,24)
            }.background(Color.night).navigationTitle("Report")
            .navigationDestination(for:UUID.self) { NightDetail(id:$0) }
        }
    }
}

struct BackgroundPicker: View {
    @State private var item: PhotosPickerItem?
    @State private var status = ""
    let id: UUID
    var body: some View {
        PhotosPicker("Choose alarm background",selection:$item,matching:.images)
            .onChange(of:item) { _,pick in
                Task {
                    do {
                        guard let data = try await pick?.loadTransferable(type:Data.self),
                              let image = UIImage(data:data)?.preparingThumbnail(of:CGSize(width:1440,height:2560)),
                              let bytes = image.jpegData(compressionQuality:0.8) else {return}
                        try bytes.write(to:backgroundURL(id),options:[.atomic,.completeFileProtection])
                        status = "Background saved"
                    } catch {status = error.localizedDescription}
                }
            }
        if !status.isEmpty {Text(status)}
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
