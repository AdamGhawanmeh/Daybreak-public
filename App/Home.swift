import SwiftUI
import WakeCore

extension Color {
    static let dawn = Color(red:252.0/255,green:49.0/255,blue:76.0/255)
    static let night = Color(red:24.0/255,green:24.0/255,blue:27.0/255)
    static let panel = Color(red:39.0/255,green:39.0/255,blue:42.0/255)
    static let sky = Color(red:0.37,green:0.78,blue:1)
}
struct Primary: ButtonStyle {
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.font(.headline).frame(maxWidth:.infinity).frame(height:56)
            .background(Color.dawn,in:RoundedRectangle(cornerRadius:15))
            .foregroundStyle(.white).opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct Secondary: ButtonStyle {
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.font(.subheadline.weight(.semibold)).frame(maxWidth:.infinity).frame(height:46)
            .background(.white.opacity(configuration.isPressed ? 0.16 : 0.09),in:RoundedRectangle(cornerRadius:13))
            .foregroundStyle(configuration.role == .destructive ? Color.dawn : .white)
    }
}
extension View {
    func card(_ inset: CGFloat = 16) -> some View {
        padding(inset).background(Color.panel,in:RoundedRectangle(cornerRadius:18,style:.continuous))
    }
}
/// Large digits with a smaller day period, following the device's 12 or 24 hour setting.
struct ClockText: View {
    let date: Date
    let size: CGFloat
    private static let twelve = DateFormatter.dateFormat(fromTemplate:"j",options:0,locale:.current)?.contains("a") == true
    var body: some View {
        HStack(alignment:.firstTextBaseline,spacing:size*0.09) {
            Text(digits).font(.system(size:size,weight:.bold,design:.rounded)).monospacedDigit().contentTransition(.numericText())
            if Self.twelve { Text(period).font(.system(size:max(13,size*0.42),weight:.semibold,design:.rounded)) }
        }.lineLimit(1).minimumScaleFactor(0.6).accessibilityElement(children:.ignore)
        .accessibilityLabel(date.formatted(date:.omitted,time:.shortened))
    }
    private var digits: String {
        let c = Calendar.current.dateComponents([.hour,.minute],from:date), hour = c.hour ?? 0
        return String(format:Self.twelve ? "%d:%02d" : "%02d:%02d",Self.twelve ? (hour + 11) % 12 + 1 : hour,c.minute ?? 0)
    }
    private var period: String {
        Calendar.current.component(.hour,from:date) < 12 ? Calendar.current.amSymbol : Calendar.current.pmSymbol
    }
}

enum Route: Identifiable {
    case add, edit(Occurrence), quick, timed(Int), preview(Occurrence), newHabit, habit(Habit)
    var id: String {
        switch self {
        case .add: return "add"
        case .edit(let a): return a.id.uuidString
        case .quick: return "quick"
        case .timed(let minutes): return "quick\(minutes)"
        case .preview(let a): return "preview"+a.id.uuidString
        case .newHabit: return "habit"
        case .habit(let h): return h.id.uuidString
        }
    }
}

struct Home: View {
    @EnvironmentObject var store: AlarmStore
    @Binding var route: Route?
    @AppStorage("byEnabled") var byEnabled = false
    @State private var confirm = false
    @State private var deleting: Occurrence?
    @State private var expanded = false
    let now: Date
    var alarms: [Occurrence] {
        store.data.alarms.filter { $0.rule.habit == nil }.sorted {
            if byEnabled && $0.rule.enabled != $1.rule.enabled { return $0.rule.enabled }
            return $0.due < $1.due
        }
    }
    private var habits: [Habit] { (store.data.habits ?? []).filter { $0.ended == nil } }
    var body: some View {
        VStack(spacing:0) {
            HStack {
                Text("Alarm").font(.largeTitle.bold())
                Spacer()
                Button { route = .quick } label: { Image(systemName:"timer").frame(width:44,height:44) }.accessibilityLabel("Quick alarm")
                Menu {
                    Picker("Sort",selection:$byEnabled) {
                        Text("By time").tag(false)
                        Text("Enabled first").tag(true)
                    }
                    Button("Delete disabled alarms",systemImage:"trash",role:.destructive){ confirm = true }
                        .disabled(!alarms.contains{ !$0.rule.enabled })
                } label: { Image(systemName:"ellipsis").frame(width:40,height:44) }
                .accessibilityLabel("Alarm options")
            }.font(.title2).foregroundStyle(.white)
            .padding(.horizontal,20).padding(.top,8)
            if let a = store.data.alarms.filter({$0.rule.enabled}).min(by:{$0.due < $1.due}) {
                HStack(spacing:6) {
                    Image(systemName:"alarm.fill").foregroundStyle(Color.dawn)
                    Text(alarms.contains { $0.checking } ? "Wake Up Check is waiting" : "Rings in \(until(a.due,from:Date()))").font(.subheadline.weight(.medium)).accessibilityIdentifier("next")
                    Spacer()
                }.padding(.horizontal,20).padding(.top,2)
            } else if !alarms.isEmpty {
                Text("No alarm is on").font(.subheadline.weight(.medium)).foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,20).padding(.top,2)
            }
            if alarms.isEmpty && habits.isEmpty {
                Spacer()
                Image(systemName:"alarm.fill").font(.system(size:82))
                    .foregroundStyle(.white,Color.dawn).rotationEffect(.degrees(-12))
                    .padding(28).background(Color.panel,in:Circle())
                Text("Set your first alarm").font(.title2.bold()).padding(.top,20)
                Text("Choose a time and a wake-up mission.").font(.subheadline).foregroundStyle(.secondary).padding(.top,6)
                Button("Add alarm"){route = .add}.buttonStyle(Primary()).frame(maxWidth:225).padding(.top,24)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing:8) {
                        ForEach(alarms) { a in
                            AlarmCard(a:a,now:now,route:$route,deleting:$deleting)
                        }
                        if !habits.isEmpty {
                            SectionTitle("Habits").frame(maxWidth:.infinity,alignment:.leading).padding(.top,alarms.isEmpty ? 0 : 10)
                            ForEach(habits) { h in Button { route = .habit(h) } label: { HabitCard(habit:h,now:now) }.buttonStyle(.plain) }
                        }
                    }.padding(.horizontal,16).padding(.top,14).padding(.bottom,110)
                }
            }
        }.frame(maxWidth:.infinity).background(Color.night)
        .overlay(alignment:.bottomTrailing) {
            ZStack(alignment:.bottomTrailing) {
                if expanded {
                    Color.black.opacity(0.6).onTapGesture { expanded = false }
                    VStack(alignment:.trailing,spacing:14) {
                        pill("Habit","checkmark.seal.fill",.newHabit)
                        pill("Quick alarm","timer",.quick)
                        pill("Alarm","alarm.fill",.add)
                    }.padding(.bottom,100).padding(.trailing,22)
                }
                Button { withAnimation(.snappy) { expanded.toggle() } } label: {
                    Image(systemName:"plus").font(.system(size:27,weight:.medium)).rotationEffect(.degrees(expanded ? 45 : 0))
                        .foregroundStyle(.white).frame(width:64,height:64).background(Color.dawn,in:Circle())
                        .shadow(color:.black.opacity(0.25),radius:10,y:5)
                }.padding(20).accessibilityLabel(expanded ? "Close" : "Add")
            }
        }.disabled(store.busy)
        .overlay(alignment:.bottom) {
            if !store.removed.isEmpty {
                HStack {
                    Text(store.removed.count == 1 ? "Alarm deleted" : "\(store.removed.count) alarms deleted").font(.subheadline.weight(.medium))
                    Spacer()
                    Button("Undo") { Task { await store.restore() } }.font(.subheadline.bold()).foregroundStyle(Color.dawn)
                }.padding(.horizontal,18).frame(height:50).background(Color(white:0.24),in:Capsule()).padding(.leading,16).padding(.trailing,96).padding(.bottom,26)
                .transition(.move(edge:.bottom).combined(with:.opacity))
            }
        }.animation(.snappy,value:store.removed.count)
        .confirmationDialog("Delete disabled alarms?",isPresented:$confirm,titleVisibility:.visible){
            Button("Delete disabled alarms",role:.destructive) {
                Task { await store.remove(alarms.filter { !$0.rule.enabled }) }
            }
        }
        .alert("Delete alarm?",isPresented:Binding(get:{deleting != nil},set:{if !$0 {deleting = nil}}),presenting:deleting){ a in
            Button("Cancel",role:.cancel){}
            Button("Delete",role:.destructive){Task{await store.remove([a])}}
        } message:{Text($0.rule.name)}
    }
    func pill(_ name:String,_ icon:String,_ target:Route) -> some View {
        Button { expanded = false; route = target } label:{
            Label(name,systemImage:icon).font(.headline).foregroundStyle(.white).padding(16).background(Color.panel,in:Capsule())
        }
    }
}

struct AlarmCard: View {
    @EnvironmentObject var store: AlarmStore
    let a: Occurrence
    let now: Date
    @Binding var route: Route?
    @Binding var deleting: Occurrence?
    var r: Rule { a.rule }
    var schedule: String {
        if a.checking { return "Wake Up Check" }
        if a.snoozes > 0 { return "Snoozed" + (a.snoozesLeft.map { " · \($0) left" } ?? "") }
        if r.quick { return "Quick alarm" }
        if a.skipped.map({$0 > now}) == true {return "Skipped · " + a.due.formatted(.dateTime.weekday().month().day())}
        if r.weekdays.count == 7 {return "Every day"}
        if r.weekdays == Set(2...6) {return "Weekdays"}
        if r.weekdays == [1,7] {return "Weekends"}
        if r.weekdays.isEmpty {return Calendar.current.isDateInToday(a.due) ? "Today" : a.due.formatted(.dateTime.weekday().month().day())}
        return r.weekdays.sorted().map{Calendar.current.shortWeekdaySymbols[$0-1]}.joined(separator:" ")
    }
    var body: some View {
        HStack {
            Button { if r.quick { store.message = "A quick alarm cannot be edited. Delete it and set a new one." } else { route = .edit(a) } } label: {
                VStack(alignment:.leading,spacing:3) {
                    Text(r.label).font(.subheadline.weight(.semibold)).lineLimit(1)
                    ClockText(date:a.due,size:42)
                    HStack(spacing:7){
                        ForEach(Array(r.missions.prefix(3).enumerated()),id:\.offset){ _,m in
                            Image(systemName:m.symbol).foregroundStyle(m.color)
                        }
                        Text(schedule).foregroundStyle(.secondary).lineLimit(2)
                    }.font(.footnote.weight(.medium))
                    if store.isIncomplete(a,now:Date()) {
                        Label("Incomplete · Retry in Settings",systemImage:"exclamationmark.triangle.fill").font(.caption).foregroundStyle(.yellow)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(.plain).opacity(r.enabled ? 1 : 0.43)
            VStack(alignment:.trailing,spacing:8) {
                Toggle("Enabled",isOn:Binding(get:{r.enabled},set:{enabled in
                    var rule = r; rule.enabled = enabled
                    if let date = rule.next(after:Date()) {
                        Task {await store.replace(a,with:Occurrence(rule,at:date),event:enabled ? "Enabled":"Disabled")}
                    }
                })).labelsHidden().fixedSize()
                Menu {
                    if a.snoozes > 0 && a.due > now { Button("End snooze now",systemImage:"sun.max.fill") { Task { await store.endSnooze(a) } } }
                    Button("Preview",systemImage:"play.fill"){route = .preview(a)}
                    Button("Duplicate",systemImage:"plus.square.on.square"){store.duplicate(a)}
                    if let next = a.togglingSkip(now:now) {
                        Button((a.skipped ?? .distantPast) <= now ? "Skip next alarm" : "Undo skip",systemImage:"forward.end") {
                            Task {await store.replace(a,with:next,event:(a.skipped ?? .distantPast) <= now ? "Skipped":"Restored")}
                        }
                    }
                    Button("Delete",systemImage:"trash",role:.destructive){deleting = a}
                } label: { Image(systemName:"ellipsis").frame(width:44,height:36,alignment:.trailing).foregroundStyle(Color.secondary) }
                .tint(.secondary)
                .accessibilityLabel("Options for "+r.name)
            }
        }.padding(.horizontal,18).padding(.vertical,14).background(Color.panel,in:RoundedRectangle(cornerRadius:18,style:.continuous))
    }
}

struct Quick: View {
    @EnvironmentObject var store: AlarmStore
    @Environment(\.dismiss) var dismiss
    @State private var minutes: Int
    @State private var rule: Rule
    init(minutes: Int = 0) {
        var rule = Rule()
        rule.quick = true; rule.steps = []; rule.snoozeLimit = 0
        LastUsed.apply(to:&rule)
        _rule = State(initialValue:rule); _minutes = State(initialValue:minutes)
    }
    var body: some View {
        NavigationStack {
            VStack(spacing:20) {
                Spacer(minLength:0)
                VStack(spacing:4) {
                    Text(String(format:"%02d:%02d",minutes/60,minutes%60)).font(.system(size:69,weight:.bold,design:.rounded)).monospacedDigit().contentTransition(.numericText())
                    Text(minutes == 0 ? "Add some time" : "Rings at \(Date().addingTimeInterval(Double(minutes*60)).formatted(date:.omitted,time:.shortened))").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                }
                Button("Reset"){minutes = 0}.disabled(minutes == 0)
                LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:3),spacing:10) {
                    ForEach([1,5,10,15,30,60],id:\.self) { m in
                        Button(m == 60 ? "+1 hour" : "+\(m) min"){minutes = min(1440,minutes+m)}
                            .font(.headline).frame(maxWidth:.infinity).frame(height:56).background(Color.panel,in:Capsule()).foregroundStyle(.white)
                    }
                }
                VStack(spacing:0) {
                    NavigationLink { SoundSettings(rule:$rule) } label: {
                        HStack { Text("Sound"); Spacer(); Text(Tones.name(rule.tone)).foregroundStyle(.secondary); Image(systemName:"chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary) }.foregroundStyle(.white).padding(.vertical,12)
                    }
                    Divider()
                    Toggle("Math mission",isOn:Binding(get:{!rule.steps.isEmpty},set:{rule.steps = $0 ? [Step(.math,count:1)] : []})).padding(.vertical,8)
                }.padding(.horizontal,16).background(Color.panel,in:RoundedRectangle(cornerRadius:18,style:.continuous))
                Spacer(minLength:0)
                Button("Start quick alarm") {
                    let date = Date().addingTimeInterval(Double(minutes*60))
                    rule.hour = Calendar.current.component(.hour,from:date)
                    rule.minute = Calendar.current.component(.minute,from:date)
                    LastUsed.keep(rule)
                    let new = Occurrence(rule,at:date)
                    dismiss()
                    Task {await store.replace(nil,with:new,event:"Quick alarm")}
                }.buttonStyle(Primary()).disabled(minutes == 0).opacity(minutes == 0 ? 0.4 : 1)
            }.padding(22).background(Color.night).animation(.snappy(duration:0.2),value:minutes)
            .navigationTitle("Quick alarm").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close"){dismiss()} }
        }
    }
}
