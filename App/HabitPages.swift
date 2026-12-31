import SwiftUI
import WakeCore

extension Habit {
    static let ideas = [
        Habit(title:"Early start",emoji:"🌅",goal:"Out of bed right away",times:[390]),
        Habit(title:"Medicine",emoji:"💊",goal:"Take it with water",times:[480]),
        Habit(title:"Stretch",emoji:"🤸",goal:"Five minutes",times:[420]),
        Habit(title:"Drink water",emoji:"💧",goal:"One full glass",times:[540,780,1020]),
        Habit(title:"Read",emoji:"📖",goal:"Ten pages",times:[1290]),
        Habit(title:"Quiet minute",emoji:"🧘",goal:"One minute of breathing",times:[1320])
    ]
    static func clock(_ minutes: Int) -> Date { Calendar.current.date(bySettingHour:minutes/60,minute:minutes%60,second:0,of:Date()) ?? Date() }
    var timesText: String { times.sorted().map { Self.clock($0).formatted(date:.omitted,time:.shortened) }.joined(separator:", ") }
}

extension AlarmStore {
    /// Stores the habit and gives it one alarm for each time.
    func keep(_ changed: Habit) async {
        var habit = changed
        if let trip = data.vacation, trip.habits, habit.pauses?.contains(trip.days) != true { habit.pauses = (habit.pauses ?? []) + [trip.days] }
        do {
            try update { ledger in
                var list = ledger.habits ?? []
                if let i = list.firstIndex(where:{ $0.id == habit.id }) { list[i] = habit } else { list.append(habit) }
                ledger.habits = list
            }
        } catch { message = error.localizedDescription; return }
        await withdraw(habit.id)
        guard habit.ended == nil else { return }
        for rule in habit.rules { if let date = rule.next(after:Date()) { await replace(nil,with:Occurrence(rule,at:date),event:"Habit") } }
    }
    func end(_ habit: Habit) async { var h = habit; h.ended = Date(); await keep(h) }
    private func withdraw(_ id: UUID) async { for a in data.alarms where a.rule.habit == id { await replace(a,with:nil,event:"Habit changed") } }
    func settle(_ entry: HabitEntry,_ state: HabitEntry.State) {
        do {
            try update { ledger in
                guard let i = ledger.habitEntries?.firstIndex(where:{ $0.id == entry.id }) else { return }
                ledger.habitEntries?[i].state = state
            }
        } catch { message = error.localizedDescription }
        if doing?.id == entry.id { doing = nil }
    }
}

/// The current week as seven dots.
private struct WeekDots: View {
    let habit: Habit
    let entries: [HabitEntry]
    let now: Date
    var body: some View {
        let calendar = Calendar.current, start = calendar.dateInterval(of:.weekOfYear,for:now)?.start ?? now
        HStack(spacing:0) {
            ForEach(0..<7,id:\.self) { n in
                let day = calendar.date(byAdding:.day,value:n,to:start) ?? start
                VStack(spacing:5) {
                    Text(day.formatted(.dateTime.weekday(.narrow))).font(.caption2.weight(.semibold)).foregroundStyle(calendar.isDate(day,inSameDayAs:now) ? Color.primary : .secondary)
                    DayMark(state:.state(of:habit,on:day,entries:entries,now:now)).frame(width:24,height:24)
                }.frame(maxWidth:.infinity)
            }
        }
    }
}
struct DayMark: View {
    let state: HabitDay
    var body: some View {
        switch state {
        case .done: Image(systemName:"checkmark.circle.fill").resizable().foregroundStyle(.mint).accessibilityLabel("Done")
        case .missed: Image(systemName:"xmark.circle").resizable().foregroundStyle(.secondary).accessibilityLabel("Missed")
        case .pending: Circle().strokeBorder(Color.primary.opacity(0.35),lineWidth:1.5).accessibilityLabel("Planned")
        case .off: Circle().fill(Color.primary.opacity(0.14)).frame(width:6,height:6).accessibilityLabel("Day off")
        }
    }
}

struct HabitCard: View {
    @EnvironmentObject private var store: AlarmStore
    let habit: Habit
    let now: Date
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:12) {
                HabitPicture(emoji:habit.emoji,size:46)
                VStack(alignment:.leading,spacing:2) {
                    Text(habit.title).font(.headline)
                    Text(habit.timesText).font(.footnote.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Image(systemName:"chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
            }
            WeekDots(habit:habit,entries:store.data.habitEntries ?? [],now:now)
        }.foregroundStyle(Color.primary).card().contentShape(Rectangle())
    }
}

struct HabitEditor: View {
    let old: Habit?
    @EnvironmentObject private var store: AlarmStore
    @Environment(\.dismiss) private var dismiss
    @State private var habit: Habit
    @State private var chosen: Bool
    init(old: Habit?) {
        self.old = old
        let now = Calendar.current.dateComponents([.hour,.minute],from:Date().addingTimeInterval(60))
        _habit = State(initialValue:old ?? Habit(title:"",emoji:"✨",goal:"",times:[(now.hour ?? 0)*60 + (now.minute ?? 0)]))
        _chosen = State(initialValue:old != nil)
    }
    var body: some View {
        NavigationStack {
            Group { if chosen { form } else { ideas } }
                .background(Color.night).navigationTitle(old == nil ? "New habit" : "Edit habit").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
    private var ideas: some View {
        ScrollView {
            LazyVGrid(columns:[GridItem(.flexible(),spacing:10),GridItem(.flexible())],spacing:10) {
                ForEach(Habit.ideas) { idea in
                    tile(idea.emoji,idea.title) { habit = idea; habit.id = UUID(); habit.created = Date() }
                }
            }
            tile("✨","Your own habit") {}.padding(.top,10)
        }.contentMargins(16)
    }
    private func tile(_ emoji: String,_ title: String, use: @escaping ()->Void) -> some View {
        Button { use(); withAnimation(.snappy) { chosen = true } } label: {
            VStack(spacing:6) {
                HabitPicture(emoji:emoji,size:92)
                Text(title).font(.headline).multilineTextAlignment(.center)
            }.frame(maxWidth:.infinity).foregroundStyle(Color.primary).card(12)
        }.buttonStyle(.plain)
    }
    private var form: some View {
        Form {
            Section {
                HStack(spacing:12) {
                    EmojiField(emoji:Binding(get:{ habit.emoji },set:{ habit.emoji = $0 ?? "✨" }))
                    TextField("Habit",text:$habit.title).onChange(of:habit.title) { _,t in if t.count > 30 { habit.title = String(t.prefix(30)) } }
                }
                TextField("Goal, such as one glass",text:$habit.goal).onChange(of:habit.goal) { _,t in if t.count > Habit.maxGoal { habit.goal = String(t.prefix(Habit.maxGoal)) } }
            }
            Section("Days") {
                HStack {
                    ForEach(0..<7,id:\.self) { offset in
                        let d = (Calendar.current.firstWeekday - 1 + offset) % 7 + 1, on = habit.weekdays.contains(d)
                        Button { if on { if habit.weekdays.count > 1 { habit.weekdays.remove(d) } } else { habit.weekdays.insert(d) } } label: {
                            Text(Calendar.current.veryShortWeekdaySymbols[d-1]).font(.subheadline.bold()).frame(maxWidth:.infinity,minHeight:36).foregroundStyle(on ? Color.white : .primary).background(on ? Color.dawn : .clear,in:Circle())
                        }.buttonStyle(.plain).accessibilityLabel(Calendar.current.weekdaySymbols[d-1]).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            Section("Times") {
                ForEach(habit.times.indices,id:\.self) { i in
                    DatePicker("Time \(i+1)",selection:Binding(get:{ Habit.clock(habit.times.indices.contains(i) ? habit.times[i] : 0) },set:{
                        guard habit.times.indices.contains(i) else { return }
                        habit.times[i] = Calendar.current.component(.hour,from:$0)*60 + Calendar.current.component(.minute,from:$0)
                    }),displayedComponents:.hourAndMinute)
                }.onDelete { if habit.times.count > $0.count { habit.times.remove(atOffsets:$0) } }
                if habit.times.count < Habit.maxTimes { Button("Add a time",systemImage:"plus.circle.fill") { habit.times.append(min(1439,(habit.times.max() ?? 480) + 120)) } }
            }
            Section {
                Picker("Mission",selection:Binding(get:{ habit.steps.first?.mission ?? .none },set:{ habit.steps = $0 == .none ? [] : [MissionPicker.fresh($0)] })) {
                    Text("None").tag(Mission.none)
                    ForEach(Habit.missions,id:\.self) { Text($0.name).tag($0) }
                }
            } header: { InfoHeader("Wake-up","With a mission the alarm rings until it is solved. The habit starts afterwards.") }
        }.scrollContentBackground(.hidden)
        .safeAreaInset(edge:.bottom) {
            Button("Save") {
                var result = habit; result.title = result.title.trimmingCharacters(in:.whitespaces); result.times = Array(Set(result.times)).sorted()
                dismiss()
                Task { await store.keep(result) }
            }.buttonStyle(Primary()).disabled(empty).opacity(empty ? 0.45 : 1).padding(.horizontal,18).padding(.vertical,8).background(Color.night)
        }
    }
    private var empty: Bool { habit.title.trimmingCharacters(in:.whitespaces).isEmpty }
}

struct HabitDetail: View {
    let id: UUID
    @EnvironmentObject private var store: AlarmStore
    @Environment(\.dismiss) private var dismiss
    @State private var month = Date()
    @State private var editing = false
    @State private var deleting = false
    var body: some View {
        NavigationStack {
            if let habit = store.data.habits?.first(where:{ $0.id == id }) { page(habit) }
        }
    }
    private func page(_ habit: Habit) -> some View {
        let entries = store.data.habitEntries ?? [], now = Date(), totals = HabitDay.totals(habit,entries:entries,now:now)
        return ScrollView {
            VStack(spacing:14) {
                HabitPicture(emoji:habit.emoji,size:124)
                Text(habit.goal.isEmpty ? habit.timesText : "\(habit.goal) · \(habit.timesText)").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                HStack(spacing:10) { fact(String(totals.done),"times done"); fact(String(totals.days),totals.days == 1 ? "day since the start" : "days since the start") }
                if let open = entries.first(where:{ $0.habit == id && $0.state == .started && Calendar.current.isDateInToday($0.scheduled) }) {
                    Button("Mark today’s \(open.scheduled.formatted(date:.omitted,time:.shortened)) as done") { store.settle(open,.done) }.buttonStyle(Secondary())
                }
                calendar(habit,entries,now)
                Button("Edit") { editing = true }.buttonStyle(Secondary())
                Button("Delete habit",role:.destructive) { deleting = true }.buttonStyle(Secondary())
            }.padding(16)
        }.background(Color.night).navigationTitle(habit.title).navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Close") { dismiss() } }
        .sheet(isPresented:$editing) { HabitEditor(old:habit) }
        .confirmationDialog("Delete this habit? Its alarms are removed.",isPresented:$deleting,titleVisibility:.visible) {
            Button("Delete",role:.destructive) { dismiss(); Task { await store.end(habit) } }
        }
    }
    private func fact(_ value: String,_ label: String) -> some View {
        VStack(spacing:2) { Text(value).font(.system(.title,design:.rounded).bold()).monospacedDigit(); Text(label).font(.footnote).foregroundStyle(.secondary) }.frame(maxWidth:.infinity).card()
    }
    private func calendar(_ habit: Habit,_ entries: [HabitEntry],_ now: Date) -> some View {
        let c = Calendar.current, start = c.dateInterval(of:.month,for:month)?.start ?? month
        let count = c.range(of:.day,in:.month,for:start)?.count ?? 30, lead = (c.component(.weekday,from:start) - c.firstWeekday + 7) % 7
        return VStack(spacing:12) {
            HStack {
                Button { move(-1) } label: { Image(systemName:"chevron.left").frame(width:44,height:36) }.accessibilityLabel("Previous month")
                Spacer(); Text(start.formatted(.dateTime.month(.wide).year())).font(.headline); Spacer()
                Button { move(1) } label: { Image(systemName:"chevron.right").frame(width:44,height:36) }.accessibilityLabel("Next month").disabled(c.isDate(start,equalTo:now,toGranularity:.month))
            }
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:0),count:7),spacing:10) {
                ForEach(0..<(lead+count),id:\.self) { i in
                    if i < lead { Color.clear.frame(height:42) } else {
                        let day = c.date(byAdding:.day,value:i-lead,to:start) ?? start
                        VStack(spacing:4) {
                            Text(String(i-lead+1)).font(.caption.weight(c.isDate(day,inSameDayAs:now) ? .bold : .regular)).foregroundStyle(c.isDate(day,inSameDayAs:now) ? Color.dawn : .secondary)
                            DayMark(state:.state(of:habit,on:day,entries:entries,now:now)).frame(width:22,height:22)
                        }.frame(height:42)
                    }
                }
            }
        }.card()
    }
    private func move(_ n: Int) { month = Calendar.current.date(byAdding:.month,value:n,to:month) ?? month }
}

/// After the alarm: a short countdown, then the habit until it is done or given up.
struct HabitProgress: View {
    let entry: HabitEntry
    @EnvironmentObject private var store: AlarmStore
    @State private var count = 3
    @State private var done = false
    @State private var leaving = false
    var body: some View {
        let habit = store.data.habits?.first { $0.id == entry.habit }
        VStack(spacing:18) {
            Spacer()
            if done {
                Scenery("awake",height:240)
                Text(everything ? "All habits done today" : "Done").font(.title.bold())
            } else if count > 0 {
                Text(String(count)).font(.system(size:140,weight:.bold,design:.rounded)).contentTransition(.numericText(countsDown:true)).foregroundStyle(Color.dawn)
                Text("Get ready").font(.title3.weight(.semibold)).foregroundStyle(.secondary)
            } else {
                HabitPicture(emoji:habit?.emoji ?? "✨",size:190)
                Text(habit?.title ?? "Habit").font(.title.bold())
                if let goal = habit?.goal, !goal.isEmpty { Text(goal).font(.title3).foregroundStyle(.secondary) }
            }
            Spacer()
            if count == 0 && !done {
                Button("I did it") { finish() }.buttonStyle(Primary())
                Button("Give up for now") { leaving = true }.buttonStyle(Secondary())
            }
        }.padding(24).frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.night)
        .animation(.snappy,value:count).animation(.snappy,value:done).sensoryFeedback(.impact,trigger:count).sensoryFeedback(.success,trigger:done)
        .confirmationDialog("Give up this time?",isPresented:$leaving,titleVisibility:.visible) {
            Button("Give up",role:.destructive) { store.settle(entry,.gaveUp) }
            Button("I’ll do it later") { store.doing = nil }
        }
        .task {
            while count > 0 {
                try? await Task.sleep(for:.seconds(1))
                if Task.isCancelled { return }
                count -= 1
            }
        }
    }
    private var everything: Bool {
        let entries = store.data.habitEntries ?? []
        return (store.data.habits ?? []).filter { $0.ended == nil }.allSatisfy { [.done,.off].contains(HabitDay.state(of:$0,on:Date(),entries:entries,now:Date())) }
    }
    private func finish() {
        guard !done else { return }
        do {
            try store.update { ledger in
                if let i = ledger.habitEntries?.firstIndex(where:{ $0.id == entry.id }) { ledger.habitEntries?[i].state = .done }
            }
        } catch { store.message = error.localizedDescription; return }
        done = true
        Task { try? await Task.sleep(for:.seconds(1.6)); if store.doing?.id == entry.id { store.doing = nil } }
    }
}
