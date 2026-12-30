import SwiftUI
import CoreMotion
import AVFoundation
import WakeCore
import AlarmKit
import UserNotifications

@main struct Daybreak: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @StateObject private var store = AlarmStore.shared
    @Environment(\.scenePhase) var phase
    var body: some Scene {
        WindowGroup {
            Dashboard().environmentObject(store)
                .tint(.dawn)
                .preferredColorScheme(.dark)
                .task {
                    Conductor.shared.start()
                    #if targetEnvironment(simulator)
                    await store.seedFromEnvironment()
                    #endif
                    for await _ in AlarmManager.shared.alarmUpdates { store.refresh(); Conductor.shared.beat() }
                }
                .onChange(of:phase,initial:true) { _, p in Conductor.shared.move(to:p) }
        }
    }
}

/// Redraws its content on each clock tick. Keep it around the views that show time: a redraw every second above
/// a menu or picker rebuilds it while it is open, and taps are lost.
struct Ticking<Content: View>: View {
    @ObservedObject private var conductor = Conductor.shared
    @ViewBuilder let content: (Date)->Content
    var body: some View { content(conductor.now) }
}
extension Date {
    /// Unchanged for a whole minute, so views given this value are not redrawn every second.
    var minute: Date { Date(timeIntervalSinceReferenceDate:(timeIntervalSinceReferenceDate/60).rounded(.down)*60) }
}

struct Dashboard: View {
    @EnvironmentObject var store: AlarmStore
    @ObservedObject private var router = Router.shared
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var route: Route?
    @State private var tab = 0
    @State private var finished = false
    var body: some View {
        ZStack {
            TabView(selection:$tab) {
                Ticking { Home(route:$route,now:$0.minute) }.tag(0).tabItem{Label("Alarm",systemImage:"alarm.fill")}
                SleepView().tag(1).tabItem{Label("Sleep",systemImage:"moon.stars.fill")}
                Ticking { TodayView(tab:$tab,now:$0.minute) }.tag(2).tabItem{Label("Today",systemImage:"sun.max.fill")}
                ReportPage().tag(3).tabItem{Label("Report",systemImage:"chart.bar.fill")}
                SettingsPage().tag(4).tabItem{Label("Settings",systemImage:"gearshape.fill")}
            }.disabled(store.active != nil).accessibilityHidden(store.active != nil || finished)
            .sheet(item:$route){ item in
                switch item {
                case .quick: Quick()
                case .timed(let minutes): Quick(minutes:minutes)
                case .add: Editor(old:nil)
                case .edit(let a): Editor(old:a)
                case .preview(let a): Ticking { Challenge(a:a,now:$0,preview:true) }
                }
            }
            if let a = store.current {
                Ticking { Challenge(a:a,now:$0) }.id(a.id).zIndex(1)
                    .transition(still ? .opacity : .opacity.combined(with:.scale(scale:1.04)))
            }
            // Shown after the alarm is already finished, so it cannot hold up the cancellation of its alerts.
            if finished && store.active == nil {
                VStack(spacing:16) {
                    Image(systemName:"checkmark.circle.fill").font(.system(size:84)).foregroundStyle(.mint)
                    Text("Alarm complete").font(.title2.bold())
                }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.night).zIndex(2)
                .contentShape(Rectangle()).onTapGesture { finished = false }
                .transition(.opacity).accessibilityElement(children:.combine)
            }
        }
        .animation(.smooth(duration:0.4),value:store.active).animation(.smooth(duration:0.35),value:finished)
        .sensoryFeedback(.success,trigger:finished) { _,now in now }
        .task(id:finished) {
            guard finished else { return }
            try? await Task.sleep(for:.milliseconds(1100))
            finished = false
        }
        #if targetEnvironment(simulator)
        .task {
            if let demo = ProcessInfo.processInfo.environment["DAYBREAK_DEMO"] {
                try? await Task.sleep(for:.milliseconds(450))
                let first = store.demonstrate(demo)
                if demo == "math" {route = .preview(first)}
                if demo == "editor" {route = .edit(first)}
                if demo == "quick" {route = .quick}
                if demo == "sleep" {tab = 1}
                if demo == "report" {tab = 3}
                Conductor.shared.beat()
            }
        }
        #endif
        .onChange(of:store.completed) { _, completed in
            if completed { tab = 2; finished = true; store.completed = false }
        }
        .onOpenURL { router.link = DeepLink($0) }
        .onChange(of:router.link,initial:true) { _, link in if let link { router.link = nil; follow(link) } }
        .onChange(of:store.active) { _, value in if value != nil { route = nil } }
        .alert("Daybreak",isPresented:Binding(get:{store.message != nil},set:{if !$0 {store.message = nil}})) { Button("OK"){} } message:{Text(store.message ?? "")}
    }
    private func follow(_ link: DeepLink) {
        guard store.active == nil else { return }
        switch link {
        case .alarms: tab = 0 // An open editor stays.
        case .add: tab = 0; route = Route.add
        case .sleep: route = nil; tab = 1
        case .quick(let minutes):
            tab = 0
            if let minutes { route = Route.timed(minutes) } else { route = Route.quick }
        }
    }
}

struct Editor: View {
    let old: Occurrence?
    @EnvironmentObject var store: AlarmStore
    @Environment(\.dismiss) var dismiss
    @State private var r: Rule
    @State private var time: Date
    @State private var preview: Occurrence?
    @State private var picker = false
    @State private var samplePlayer: AVAudioPlayer?
    @State private var issue: String?
    private func validate() -> String? {
        if r.missions.contains(.photo) && !FileManager.default.fileExists(atPath:reference(r.id).path) {
            return "Take a reference photo first."
        }
        if r.missions.contains(.steps) && (!CMPedometer.isStepCountingAvailable() || [.denied,.restricted].contains(CMPedometer.authorizationStatus())) {
            return "Step tracking unavailable. Enable Motion & Fitness or select another challenge."
        }
        if r.missions.contains(.shake) && !CMMotionManager().isDeviceMotionAvailable {
            return "Motion data unavailable. Select another challenge."
        }
        return nil
    }
    init(old: Occurrence?) {
        self.old = old
        var rule = old?.rule ?? Rule()
        if old == nil {
            rule.rounds = UserDefaults.standard.object(forKey:"roundDefault") as? Int ?? 3
            rule.retrySeconds = UserDefaults.standard.object(forKey:"retryDefault") as? Int ?? 60
        }
        rule.normalizeStages()
        _r = State(initialValue:rule)
        _time = State(initialValue:old?.due ?? Rule().next(after:Date())!)
    }
    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Time",selection:$time,displayedComponents:.hourAndMinute).datePickerStyle(.wheel).labelsHidden().frame(maxWidth:.infinity,maxHeight:168).clipped()
                repeatDays
                TextField("Alarm label",text:$r.title)
                missions
                Section {
                    NavigationLink {
                        Form {
                            Picker("Sound",selection:$r.tone) {
                                Text("System").tag(String?.none)
                                ForEach(["Pulse","Beacon"],id:\.self){Text($0).tag(Optional($0))}
                            }.pickerStyle(.inline)
                            if let tone = r.tone {
                                Button("Play / stop preview",systemImage:"play.circle.fill") {
                                    if samplePlayer?.isPlaying == true {samplePlayer?.stop();return}
                                    guard let url = Bundle.main.url(forResource:tone,withExtension:"wav") else {return}
                                    do {
                                        samplePlayer = try AVAudioPlayer(contentsOf:url)
                                        samplePlayer?.volume = 0.5
                                        samplePlayer?.play()
                                    } catch {issue = error.localizedDescription}
                                }
                            }
                            Section("Sound Power Pack") {
                                Toggle("30-second crescendo",isOn:Binding(get:{r.crescendo ?? false},set:{r.crescendo = $0}))
                                Toggle("Speak time and label",isOn:Binding(get:{r.spoken ?? false},set:{r.spoken = $0}))
                                Toggle("Beacon for backups",isOn:Binding(get:{r.backupTone ?? false},set:{r.backupTone = $0}))
                                Text("Speech and crescendo run during the in-app challenge.").font(.caption)
                            }
                        }.navigationTitle("Sound")
                        .onChange(of:r.tone){_,_ in samplePlayer?.stop()}
                        .onDisappear {samplePlayer?.stop()}
                    } label: {LabeledContent("Sound",value:r.tone ?? "System")}
                    BackgroundPicker(id:r.id)
                    NavigationLink { Form { actions }.navigationTitle("Snooze & checks") } label:{
                        LabeledContent("Snooze & Wake Up Check",value:r.snoozeLimit + r.checkMinutes == 0 ? "Off":"On")
                    }
                }
            }.listSectionSpacing(10).contentMargins(.top,8,for:.scrollContent).scrollContentBackground(.hidden).background(Color.night)
            .navigationTitle(old == nil ? "Add alarm":"Edit alarm").navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented:$picker){MissionPicker(rule:$r)}
            .alert("Check your mission",isPresented:Binding(get:{issue != nil},set:{if !$0 {issue = nil}})) { Button("OK"){} } message:{ Text(issue ?? "") }
            .sheet(item:$preview){ sample in Challenge(a:sample,now:Date(),preview:true) }
            .toolbar {
                ToolbarItem(placement:.cancellationAction){Button("Cancel"){dismiss()}}
            }
            .safeAreaInset(edge:.bottom) {
                Button("Save"){
                        if let error = validate() { issue = error; return }
                        r.hour = Calendar.current.component(.hour,from:time)
                        r.minute = Calendar.current.component(.minute,from:time)
                        r.enabled = true
                        if let date = r.next(after:Date()) {
                            let new = Occurrence(r,at:date)
                            dismiss()
                            Task { await store.replace(old,with:new,event:"Saved") }
                        }
                    }
                .buttonStyle(Primary()).disabled(!valid).opacity(valid ? 1 : 0.45)
                .padding(.horizontal,18).padding(.vertical,8).background(Color.night)
            }
        }
    }
    private var valid: Bool {
        !r.title.isEmpty && !(r.missions.contains(.barcode) && r.code.isEmpty) && !(r.missions.contains(.typing) && r.phrase.isEmpty)
    }
    private var repeatDays: some View {
                Section("Repeat") {
                    HStack {
                        ForEach(1...7,id:\.self) { d in
                            Button {
                                if !r.weekdays.insert(d).inserted { r.weekdays.remove(d) }
                            } label: {
                                    Text(Calendar.current.veryShortWeekdaySymbols[d-1]).font(.subheadline.bold())
                                        .frame(maxWidth:.infinity,minHeight:36)
                                        .background(r.weekdays.contains(d) ? Color.dawn : .clear,in:Circle())
                                }.buttonStyle(.plain).accessibilityLabel(Calendar.current.weekdaySymbols[d-1])
                        }
                    }
                }
    }
    private var missions: some View {
                Section("Mission sequence") {
                    if r.missions.count > 1 { EditButton() }
                    ForEach(Array(r.missions.enumerated()),id:\.offset) { i,m in
                        HStack {
                            Image(systemName:m.symbol).foregroundStyle(m.color)
                            Text(m.name)
                            Spacer()
                            Button("Preview") {
                                var sample = Occurrence(r,at:Date()); sample.stage = i; preview = sample
                            }.buttonStyle(.borderless)
                            Button("Remove",systemImage:"minus.circle"){ r.stageRounds?.remove(at:i);r.stageLevels?.remove(at:i);r.missions.remove(at:i) }
                                .labelStyle(.iconOnly).buttonStyle(.borderless)
                        }
                        DisclosureGroup("\(r.rounds(at:i)) rounds") {
                            Stepper("Rounds: \(r.rounds(at:i))",value:Binding(get:{r.rounds(at:i)},set:{ value in
                                if r.stageRounds?.indices.contains(i) == true {r.stageRounds?[i] = value}
                            }),in:1...50)
                            if m == .math || m == .memory {
                                Stepper("Difficulty: \(r.level(at:i))",value:Binding(get:{r.level(at:i)},set:{ value in
                                    if r.stageLevels?.indices.contains(i) == true {r.stageLevels?[i] = value}
                                }),in:1...7)
                            }
                        }.font(.subheadline)
                    }.onMove { source, destination in
                        r.stageLevels?.move(fromOffsets:source,toOffset:destination)
                        r.stageRounds?.move(fromOffsets:source,toOffset:destination)
                        r.missions.move(fromOffsets:source,toOffset:destination)
                    }
                    Button("Add mission",systemImage:"plus.circle.fill"){picker = true}
                    if !r.missions.isEmpty {
                        if r.missions.contains(.typing) { TextField("Phrase",text:$r.phrase) }
                        if r.missions.contains(.barcode) { TextField("QR or barcode value",text:$r.code) }
                        if r.missions.contains(.hunt) {
                            Picker("Find",selection:Binding(get:{r.objectLabel ?? "cup"},set:{r.objectLabel = $0})) {
                                ForEach(["cup","bottle","chair","shoe","book"],id:\.self){Text($0).tag($0)}
                            }
                        }
                        if r.missions.contains(.photo) { ReferencePhoto(id:r.id) }
                        Stepper("Backups: \(r.retryCount)",value:$r.retryCount,in:1...8)
                        Stepper("Retry every \(r.retrySeconds)s",value:$r.retrySeconds,in:30...300,step:30)
                    }
                }
    }
    private var actions: some View {
                Section("After ringing") {
                    Stepper("Snoozes: \(r.snoozeLimit)",value:$r.snoozeLimit,in:0...10)
                    if r.snoozeLimit > 0 { Stepper("Snooze: \(r.snoozeMinutes) min",value:$r.snoozeMinutes,in:1...30) }
                    Picker("Wake Up Check",selection:$r.checkMinutes) {
                        Text("Off").tag(0)
                        ForEach(Set([1,3,5,7,10,r.checkMinutes]).filter{$0 > 0}.sorted(),id:\.self) { minute in
                            Text("After \(minute) min").tag(minute)
                        }
                    }
                    if r.checkMinutes > 0 {
                        Text("Answer the silent prompt within a minute or the alarm rings again. Allow notifications to see the prompt.").font(.footnote).foregroundStyle(.secondary)
                    }
                }
    }
}
