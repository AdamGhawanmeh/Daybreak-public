import SwiftUI
import UserNotifications
import WakeCore

// MARK: Smart wake-up and vacation
extension AlarmStore {
    static func earlyNotice(_ id: UUID) -> String { "\(id)-early" }
    func pause(for rule: Rule) -> Pause? { data.vacation?.pause(for:rule) }
    /// Called while movement is measured. The registered alarm stays as it is and rings at its time if nobody gets up before.
    func wakeEarly(movement: [Int],at now: Date = Date()) {
        guard active == nil, let i = data.alarms.firstIndex(where:{ EarlyWake.begins($0,movement:movement,at:now) }) else { return }
        do { try update { $0.alarms[i].early = now } } catch { message = error.localizedDescription; return }
        let a = data.alarms[i]
        if !isolated, UIApplication.shared.applicationState != .active {
            let content = UNMutableNotificationContent()
            content.title = "Good time to wake up"
            content.body = "Your alarm is set for \(a.due.formatted(date:.omitted,time:.shortened)). Open Daybreak to get up now."
            content.interruptionLevel = .timeSensitive
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:Self.earlyNotice(a.id),content:content,trigger:nil))
        }
        Conductor.shared.beat()
    }
    func sleepOn(_ a: Occurrence) {
        guard let i = data.alarms.firstIndex(where:{ $0.id == a.id }), let next = data.alarms[i].dozing(at:Date()) else { return }
        do { try update { $0.alarms[i] = next } } catch { message = error.localizedDescription; return }
        active = nil
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers:[Self.earlyNotice(a.id)])
        Conductor.shared.beat()
    }
    /// Sets, changes or ends the vacation. Alarms follow at once, and habits remember the days they rested.
    func take(_ next: Vacation?) {
        let now = Date(), old = data.vacation
        do {
            try update { ledger in
                ledger.vacation = next
                for i in (ledger.habits ?? []).indices {
                    var rests = ledger.habits![i].pauses ?? []
                    if let old, old.habits { rests.removeAll { $0 == old.days } }
                    if let next { if next.habits { rests.append(next.days) } } else if let old, old.habits, let spent = old.days.cut(at:now) { rests.append(spent) }
                    ledger.habits![i].pauses = rests.isEmpty ? nil : rests
                }
                ledger.history.insert("\(now.formatted()) · \(next == nil ? "Vacation ended" : "Vacation")",at:0)
            }
        } catch { message = error.localizedDescription; return }
        tick(now)
        Task.immediate { await sync() }
    }
}

struct VacationPage: View {
    @EnvironmentObject private var store: AlarmStore
    @Environment(\.dismiss) private var dismiss
    @State private var first: Date
    @State private var last: Date
    @State private var habits: Bool
    private let old: Vacation?
    init(old: Vacation?) {
        self.old = old
        let today = Calendar.current.startOfDay(for:Date())
        _first = State(initialValue:old?.days.first.start() ?? Calendar.current.date(byAdding:.day,value:1,to:today) ?? today)
        _last = State(initialValue:old?.days.last.start() ?? Calendar.current.date(byAdding:.day,value:7,to:today) ?? today)
        _habits = State(initialValue:old?.habits ?? true)
    }
    private var days: Pause { Pause(first:CalendarDay(first),last:CalendarDay(last)) }
    /// Alarms set for one day inside the vacation. They ring.
    private var kept: [Occurrence] { store.data.alarms.filter { $0.rule.enabled && $0.rule.weekdays.isEmpty && days.contains($0.due) }.sorted { $0.due < $1.due } }
    var body: some View {
        NavigationStack {
            Form {
                Section { Scenery("vacation",height:190).padding(.vertical,6) }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                Section {
                    // A vacation that has begun keeps its first day.
                    DatePicker("From",selection:$first,in:min(first,Calendar.current.startOfDay(for:Date()))...,displayedComponents:.date)
                    DatePicker("Until",selection:$last,in:first...,displayedComponents:.date)
                } header: { InfoHeader("Days","Repeating alarms stay quiet on these days and start again by themselves. Alarms set for a single day still ring.") }
                if store.data.habits?.contains(where:{ $0.ended == nil }) == true { Section { Toggle(isOn:$habits) { RowLabel("Pause habits too","checkmark.seal.fill",.mint) } } }
                if !kept.isEmpty {
                    Section {
                        ForEach(kept) { a in
                            HStack(spacing:12) {
                                AlarmThumb(rule:a.rule,stamp:a.id,width:34,height:44)
                                Text(a.rule.label).lineLimit(1)
                                Spacer()
                                Text(a.due.formatted(.dateTime.weekday().day().hour().minute())).foregroundStyle(.secondary)
                            }
                        }
                    } header: { Text("Still ringing").textCase(nil) }
                }
                if old != nil { Section { Button("End vacation",role:.destructive) { dismiss(); store.take(nil) }.frame(maxWidth:.infinity) } }
            }.listSectionSpacing(14).scrollContentBackground(.hidden).background(Color.night)
            .navigationTitle("Vacation").navigationBarTitleDisplayMode(.inline)
            .onChange(of:first) { _,day in if last < day { last = day } }
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Cancel") { dismiss() } } }
            .safeAreaInset(edge:.bottom) {
                Button(old == nil ? "Start vacation" : "Save") { dismiss(); store.take(Vacation(days:days,habits:habits)) }.buttonStyle(Primary()).padding(.horizontal,18).padding(.vertical,8).background(Color.night)
            }
        }
    }
}
/// Above the alarm list while a vacation is planned or under way.
struct VacationBanner: View {
    let vacation: Vacation
    let now: Date
    var body: some View {
        let away = vacation.days.contains(now), day = Date.FormatStyle.dateTime.weekday().day().month()
        HStack(spacing:12) {
            Drawing("scene-vacation",64)
            VStack(alignment:.leading,spacing:2) {
                Text("Vacation").font(.headline)
                Text((away ? "Until " : "From ")+((away ? vacation.days.last : vacation.days.first).start() ?? now).formatted(day)).font(.footnote.weight(.medium)).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName:"chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
        }.foregroundStyle(Color.primary).card(12).contentShape(Rectangle())
    }
}

// MARK: Morning routine
extension RoutineStep {
    static let ideas = [
        RoutineStep(picture:"window",name:"Open the window",minutes:1), RoutineStep(picture:"bed",name:"Make the bed",minutes:2), RoutineStep(picture:"shower",name:"Shower",minutes:10),
        RoutineStep(picture:"brush",name:"Brush teeth",minutes:3), RoutineStep(picture:"clothes",name:"Get dressed",minutes:5), RoutineStep(picture:"coffee",name:"Coffee or tea",minutes:5),
        RoutineStep(picture:"breakfast",name:"Breakfast",minutes:15), RoutineStep(picture:"walk",name:"Walk",minutes:20), RoutineStep(picture:"journal",name:"Write",minutes:5),
        RoutineStep(picture:"music",name:"Music",minutes:5), RoutineStep(picture:"tidy",name:"Tidy up",minutes:10), RoutineStep(picture:"other",name:"My own step",minutes:5)]
    /// A step from another version may name a drawing this one does not have.
    var drawing: String { "step-"+(Self.ideas.contains { $0.picture == picture } ? picture : "other") }
}
enum LastRoutine {
    static var steps: [RoutineStep] {
        get { UserDefaults.standard.data(forKey:"lastRoutine").flatMap { try? JSONDecoder().decode([RoutineStep].self,from:$0) } ?? [] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue),forKey:"lastRoutine") }
    }
}

struct RoutineSettings: View {
    @Binding var steps: [RoutineStep]?
    @State private var editing: RoutineStep?
    private var list: [RoutineStep] { steps ?? [] }
    var body: some View {
        Form {
            if !list.isEmpty {
                Section {
                    ForEach(list) { step in
                        Button { editing = step } label: {
                            HStack(spacing:12) {
                                Drawing(step.drawing,44)
                                Text(step.name).foregroundStyle(Color.primary)
                                Spacer()
                                Text("\(step.minutes) min").foregroundStyle(.secondary).monospacedDigit()
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }.onMove { from,to in var next = list; next.move(fromOffsets:from,toOffset:to); steps = next }
                    .onDelete { gone in var next = list; next.remove(atOffsets:gone); steps = next.isEmpty ? nil : next }
                } header: { HStack { Text("\(list.reduce(0) { $0 + $1.minutes }) min").textCase(nil); Spacer(); if list.count > 1 { EditButton().font(.footnote).textCase(nil) } } }
            }
            Section {
                if list.isEmpty, !LastRoutine.steps.isEmpty { Button("Same as last time",systemImage:"arrow.counterclockwise") { withAnimation(.snappy) { steps = LastRoutine.steps } } }
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:3),spacing:14) {
                    ForEach(RoutineStep.ideas) { idea in
                        Button { add(idea) } label: {
                            VStack(spacing:4) {
                                Drawing(idea.drawing,70)
                                Text(idea.name).font(.caption.weight(.medium)).lineLimit(2,reservesSpace:true).multilineTextAlignment(.center)
                            }.foregroundStyle(Color.primary).frame(maxWidth:.infinity).contentShape(Rectangle())
                        }.buttonStyle(.borderless).disabled(list.count >= RoutineStep.limit).accessibilityLabel("Add "+idea.name)
                    }
                }.padding(.vertical,8)
            } header: { InfoHeader("Add steps","The routine opens when you finish this alarm. If you leave it, a reminder comes every five minutes for an hour, until you finish it or give up. The alarm does not ring again.") }
        }.scrollContentBackground(.hidden).background(Color.night).navigationTitle("Morning routine").navigationBarTitleDisplayMode(.inline)
        .sheet(item:$editing) { step in
            RoutineStepEditor(step:step) { changed in if let i = list.firstIndex(where:{ $0.id == changed.id }) { steps?[i] = changed } }.presentationDetents([.medium])
        }
    }
    private func add(_ idea: RoutineStep) {
        var step = idea; step.id = UUID()
        withAnimation(.snappy) { steps = list + [step] }
        if idea.picture == "other" { editing = step }
    }
}
private struct RoutineStepEditor: View {
    @State var step: RoutineStep
    let done: (RoutineStep)->Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                HStack { Spacer(); Drawing(step.drawing,96); Spacer() }.listRowBackground(Color.clear)
                TextField("Name",text:$step.name).onChange(of:step.name) { _,t in if t.count > 30 { step.name = String(t.prefix(30)) } }
                Stepper("\(step.minutes) min",value:$step.minutes,in:1...RoutineStep.longest).monospacedDigit()
            }.scrollContentBackground(.hidden).background(Color.night).navigationTitle("Step").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("Done") {
                step.name = step.name.trimmingCharacters(in:.whitespaces); if step.name.isEmpty { step.name = "My own step" }
                done(step); dismiss()
            } } }
        }
    }
}

extension AlarmStore {
    func startRoutine(_ rule: Rule) {
        guard let run = RoutineRun(rule,at:Date()) else { return }
        do { try update { $0.routine = run } } catch { message = error.localizedDescription; return }
        if UIApplication.shared.applicationState != .active { RoutineReminder.plan(run,soon:true) }
    }
    func change(_ run: RoutineRun,_ work: (inout RoutineRun)->Void) {
        guard var next = data.routine, next.id == run.id else { return }
        work(&next)
        do {
            try update { ledger in
                ledger.routine = next.ended == nil ? next : nil
                if next.isDone { ledger.routinesDone = Array(([Date()] + (ledger.routinesDone ?? [])).prefix(1500)) }
                if next.ended != nil { ledger.history.insert("\(Date().formatted()) · \(next.isDone ? "Routine finished" : "Routine given up") · \(next.title)",at:0) }
            }
        } catch { message = error.localizedDescription; return }
        guard next.ended != nil else { return }
        RoutineReminder.cancel()
        if next.isDone { completed = true }
    }
}
/// Comes back every five minutes for an hour after Daybreak was left with a routine unfinished.
@MainActor enum RoutineReminder {
    private static let names = RoutineRun.reminders.indices.map { "routine-\($0)" } + ["routine-now"]
    static func plan(_ run: RoutineRun,soon: Bool = false) {
        guard !AlarmStore.shared.isolated, let step = run.current else { return }
        cancel()
        for (name,offset) in zip(names,RoutineRun.reminders) + (soon ? [("routine-now",3)] : []) {
            let content = UNMutableNotificationContent()
            content.title = "Morning routine"
            content.body = "Next: \(step.name). Finish it in Daybreak or give up there."
            content.sound = .default
            content.threadIdentifier = "routine"
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:name,content:content,trigger:UNTimeIntervalNotificationTrigger(timeInterval:offset,repeats:false)))
        }
    }
    static func cancel() {
        guard !AlarmStore.shared.isolated else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers:names)
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers:names)
    }
}

/// One step at a time, with the time it should take.
struct RoutineView: View {
    let run: RoutineRun
    let now: Date
    @EnvironmentObject private var store: AlarmStore
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var leaving = false
    var body: some View {
        let step = run.current ?? RoutineStep(picture:"other",name:"",minutes:1), length = Double(step.minutes*60)
        let left = max(0,length - now.timeIntervalSince(run.since)), over = left == 0
        VStack(spacing:0) {
            HStack(spacing:6) {
                ForEach(run.steps.indices,id:\.self) { i in
                    Capsule().fill(i < run.step ? Color.leaf : i == run.step ? Color.dawn : Color.primary.opacity(0.14)).frame(height:6)
                }
            }.accessibilityElement().accessibilityLabel("Step \(run.step+1) of \(run.steps.count)").padding(.top,12)
            HStack {
                Button { store.change(run) { $0.back(at:Date()) } } label: { Image(systemName:"chevron.left").font(.headline).frame(width:44,height:44) }.accessibilityLabel("Previous step").opacity(run.step == 0 ? 0 : 1).disabled(run.step == 0)
                Spacer()
                Text("Morning routine").font(.headline).foregroundStyle(.secondary)
                Spacer()
                Color.clear.frame(width:44,height:44)
            }.foregroundStyle(Color.primary)
            Spacer(minLength:8)
            VStack(spacing:18) {
                ZStack {
                    Circle().fill(Color.panel)
                    Circle().stroke(Color.primary.opacity(0.1),lineWidth:12)
                    Circle().trim(from:0,to:left/length).stroke(over ? Color.leaf : .dawn,style:StrokeStyle(lineWidth:12,lineCap:.round)).rotationEffect(.degrees(-90)).animation(still ? nil : .linear(duration:1),value:left)
                    Drawing(step.drawing,176)
                }.frame(width:270,height:270)
                Text(step.name).font(.largeTitle.bold()).multilineTextAlignment(.center).minimumScaleFactor(0.7).lineLimit(2)
                Text(over ? "Time is up" : String(format:"%d:%02d",Int(left.rounded(.up))/60,Int(left.rounded(.up))%60)).font(.system(.title,design:.rounded).weight(.semibold)).monospacedDigit().foregroundStyle(over ? Color.leaf : .secondary)
            }.id(run.step).transition(still ? .opacity : .asymmetric(insertion:.move(edge:.trailing).combined(with:.opacity),removal:.move(edge:.leading).combined(with:.opacity)))
            Spacer(minLength:8)
            if run.step+1 < run.steps.count {
                HStack(spacing:8) { Text("Next"); Drawing(run.steps[run.step+1].drawing,28); Text(run.steps[run.step+1].name).lineLimit(1) }.font(.subheadline.weight(.medium)).foregroundStyle(.secondary).padding(.bottom,14)
            }
            Button(run.step+1 == run.steps.count ? "Finish" : "Done") { store.change(run) { $0.advance(at:Date()) } }.buttonStyle(Primary())
            Button("Give up") { leaving = true }.buttonStyle(Secondary()).padding(.top,10)
        }.padding(.horizontal,24).padding(.bottom,16).frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.night)
        .animation(.snappy(duration:0.35),value:run.step).sensoryFeedback(.success,trigger:run.step).sensoryFeedback(.warning,trigger:over) { _,ended in ended }
        .confirmationDialog("Give up today’s routine?",isPresented:$leaving,titleVisibility:.visible) {
            Button("Give up",role:.destructive) { store.change(run) { $0.giveUp(at:Date()) } }
        }
    }
}
