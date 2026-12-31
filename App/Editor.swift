import SwiftUI
import PhotosUI
import WakeCore

/// The settings a new alarm starts from: whatever was used last, kept apart for normal and quick alarms.
enum LastUsed {
    private struct Kept: Codable { var tone: String?; var volume: Double; var vibrate: Bool; var gentleSeconds: Int; var snoozeMinutes: Int; var snoozeLimit: Int }
    static func apply(to rule: inout Rule) {
        guard let data = UserDefaults.standard.data(forKey:rule.quick ? "lastQuick" : "lastAlarm"), let k = try? JSONDecoder().decode(Kept.self,from:data) else { rule.tone = Tones.standard; return }
        rule.tone = k.tone; rule.volume = k.volume; rule.vibrate = k.vibrate; rule.gentleSeconds = k.gentleSeconds
        if !rule.quick { rule.snoozeMinutes = k.snoozeMinutes; rule.snoozeLimit = k.snoozeLimit }
    }
    static func keep(_ r: Rule) {
        let kept = Kept(tone:r.tone,volume:r.volume,vibrate:r.vibrate,gentleSeconds:r.gentleSeconds,snoozeMinutes:r.snoozeMinutes,snoozeLimit:r.snoozeLimit)
        UserDefaults.standard.set(try? JSONEncoder().encode(kept),forKey:r.quick ? "lastQuick" : "lastAlarm")
    }
}

/// "7 h 32 min", or whole days beyond the first.
func until(_ date: Date, from now: Date) -> String {
    let minutes = Int((date.timeIntervalSince(now)/60).rounded(.up))
    if minutes < 1 { return "less than a minute" }
    if minutes > 1440 { let days = minutes/1440; return days == 1 ? "1 day" : "\(days) days" }
    let parts = [minutes/60 > 0 ? "\(minutes/60) h" : nil,minutes%60 > 0 ? "\(minutes%60) min" : nil]
    return parts.compactMap { $0 }.joined(separator:" ")
}

struct Editor: View {
    let old: Occurrence?
    @EnvironmentObject var store: AlarmStore
    @Environment(\.dismiss) private var dismiss
    @State private var r: Rule
    @State private var time: Date
    @State private var picker = false
    @State private var editing: Step?
    @State private var issue: String?
    @State private var leaving = false
    @State private var deleting = false
    @State private var wallpaper: PhotosPickerItem?
    @State private var hasWallpaper = false
    /// A new photo, written when the alarm is saved.
    @State private var photo: Data?
    private let hadWallpaper: Bool
    private let original: Rule
    private let first: Date

    init(old: Occurrence?) {
        self.old = old
        var rule = old?.rule ?? Rule()
        if old == nil {
            rule.steps = []
            rule.weekdays = Set(1...7)
            LastUsed.apply(to:&rule)
            let retry = UserDefaults.standard.integer(forKey:"retryDefault")
            if retry > 0 { rule.retrySeconds = retry }
        }
        let calendar = Calendar.current
        first = old.map { calendar.date(bySettingHour:$0.rule.hour,minute:$0.rule.minute,second:0,of:Date()) ?? $0.due } ?? Date().addingTimeInterval(60)
        original = rule
        _r = State(initialValue:rule)
        _time = State(initialValue:first)
        hadWallpaper = FileManager.default.fileExists(atPath:backgroundURL(rule.id).path)
        _hasWallpaper = State(initialValue:hadWallpaper)
    }
    /// The rule with the chosen clock time.
    private var draft: Rule {
        var rule = r
        rule.hour = Calendar.current.component(.hour,from:time)
        rule.minute = Calendar.current.component(.minute,from:time)
        rule.title = rule.title.trimmingCharacters(in:.whitespaces)
        rule.enabled = true
        return rule
    }
    private var changed: Bool { r != original || time != first || photo != nil || hasWallpaper != hadWallpaper }
    var body: some View {
        NavigationStack {
            Form {
                VStack(spacing:6) {
                    Ticking { now in
                        if let date = draft.next(after:now) { Text("Rings in \(until(date,from:now))").font(.footnote.weight(.semibold)).foregroundStyle(Color.dawn).contentTransition(.numericText()).accessibilityIdentifier("ringsIn").alignmentGuide(.listRowSeparatorLeading) { _ in 0 }.frame(maxWidth:.infinity) }
                        else { Text("This time has passed").font(.footnote.weight(.semibold)).foregroundStyle(Color.gold).frame(maxWidth:.infinity) }
                    }
                    DatePicker("Time",selection:$time,displayedComponents:.hourAndMinute).datePickerStyle(.wheel).labelsHidden().frame(maxWidth:.infinity,maxHeight:168).clipped()
                }
                HStack(spacing:12) {
                    EmojiField(emoji:$r.emoji)
                    TextField("Alarm label",text:$r.title).onChange(of:r.title) { _,text in if text.count > 30 { r.title = String(text.prefix(30)) } }
                }
                repeatDays
                missions
                Section {
                    NavigationLink { SoundSettings(rule:$r) } label: { LabeledContent("Sound",value:Tones.name(r.tone)) }
                    NavigationLink { SnoozeSettings(rule:$r) } label: {
                        LabeledContent("Snooze",value:r.snoozeLimit == 0 ? "Off" : "\(r.snoozeMinutes) min, \(r.snoozeLimit < 0 ? "no limit" : "\(r.snoozeLimit)×")")
                    }
                    Picker(selection:$r.checkMinutes) {
                        Text("Off").tag(0)
                        ForEach(Set(Rule.checkIntervals + [r.checkMinutes]).filter { $0 > 0 }.sorted(),id:\.self) { Text("After \($0) min").tag($0) }
                    } label: {
                        HStack(spacing:2) { Text("Wake Up Check"); Info("Wake Up Check","Daybreak asks whether you are awake. Without an answer in \(Occurrence.checkWindow) seconds the alarm rings again, until you confirm.") }
                    }
                    Picker(selection:Binding(get:{ r.earlyMinutes ?? 0 },set:{ r.earlyMinutes = $0 == 0 ? nil : $0 })) {
                        Text("Off").tag(0)
                        ForEach(EarlyWake.choices,id:\.self) { Text("Up to \($0) min").tag($0) }
                    } label: {
                        HStack(spacing:2) { Text("Smart wake-up"); Info("Smart wake-up","When you move in light sleep, a soft sound and a sunrise start a little before the alarm. The alarm still rings at its time. It needs a sleep session with movement, and the phone on your mattress.") }
                    }
                    NavigationLink { RoutineSettings(steps:$r.routine) } label: {
                        HStack(spacing:4) {
                            Text("Morning routine"); Spacer()
                            if let steps = r.routine, !steps.isEmpty { ForEach(steps.prefix(4)) { Drawing($0.drawing,26) }; if steps.count > 4 { Text("+\(steps.count-4)").font(.footnote).foregroundStyle(.secondary) } }
                            else { Text("Off").foregroundStyle(.secondary) }
                        }.accessibilityElement(children:.ignore).accessibilityLabel("Morning routine").accessibilityValue(r.routine.map { "\($0.count) steps" } ?? "Off")
                    }
                }
                Section {
                    WallPicker(chosen:hasWallpaper ? nil : r.scene ?? Wall.standard) { scene in
                        r.scene = scene == Wall.standard ? nil : scene
                        hasWallpaper = false; photo = nil; wallpaper = nil
                    }.padding(.vertical,12).listRowInsets(EdgeInsets())
                    PhotosPicker(selection:$wallpaper,matching:.images) {
                        HStack { Label(hasWallpaper ? "Your photo" : "Use your own photo",systemImage:"photo.fill"); Spacer(); if hasWallpaper { Image(systemName:"checkmark.circle.fill").foregroundStyle(Color.dawn) } }
                    }
                } header: { Text("Background").textCase(nil) }
                if old != nil { Section { Button("Delete alarm",role:.destructive) { deleting = true }.frame(maxWidth:.infinity) } }
            }.listSectionSpacing(10).contentMargins(.top,8,for:.scrollContent).scrollContentBackground(.hidden).background(Color.night)
            .navigationTitle(old == nil ? "Add alarm" : "Edit alarm").navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented:$picker) { MissionPicker { r.steps.append($0) } }
            .navigationDestination(item:$editing) { step in
                StepEditor(step:step,action:"Done") { changed in
                    if let i = r.steps.firstIndex(where:{$0.id == changed.id}) { r.steps[i] = changed }
                    editing = nil
                }
            }
            #if targetEnvironment(simulator) || PHONE_TEST
            .onReceive(NotificationCenter.default.publisher(for:.init("demo"))) { _ in picker = true }
            #endif
            .onChange(of:wallpaper) { _,pick in Task { await keep(pick) } }
            .alert("Check your alarm",isPresented:Binding(get:{ issue != nil },set:{ if !$0 { issue = nil } })) { Button("OK"){} } message:{ Text(issue ?? "") }
            .confirmationDialog("Discard your changes?",isPresented:$leaving,titleVisibility:.visible) { Button("Discard",role:.destructive) { dismiss() } }
            .confirmationDialog("Delete this alarm?",isPresented:$deleting,titleVisibility:.visible) {
                Button("Delete",role:.destructive) { dismiss(); Task { await store.replace(old,with:nil,event:"Deleted") } }
            }
            .interactiveDismissDisabled(changed)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Cancel") { if changed { leaving = true } else { dismiss() } } } }
            .safeAreaInset(edge:.bottom) {
                Button("Save") { save() }.buttonStyle(Primary()).padding(.horizontal,18).padding(.vertical,8).background(Color.night)
            }
        }
    }
    private func save() {
        if let problem = r.steps.compactMap(\.issue).first { issue = problem; return }
        let rule = draft
        guard let date = rule.next(after:Date()) else { issue = "This time has passed. Choose a later day or time."; return }
        do {
            // The lock screen can appear before the first unlock of the day.
            if let photo { try photo.write(to:backgroundURL(r.id),options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication]) }
            else if !hasWallpaper && hadWallpaper { try FileManager.default.removeItem(at:backgroundURL(r.id)) }
        } catch { issue = "This picture cannot be used. " + error.localizedDescription; return }
        LastUsed.keep(rule)
        if let routine = rule.routine { LastRoutine.steps = routine }
        dismiss()
        Task { await store.replace(old,with:Occurrence(rule,at:date),event:"Saved") }
    }
    private func keep(_ pick: PhotosPickerItem?) async {
        guard let pick else { return }
        do {
            guard let data = try await pick.loadTransferable(type:Data.self), let image = UIImage(data:data)?.preparingThumbnail(of:CGSize(width:1440,height:2560)),
                  let bytes = image.jpegData(compressionQuality:0.8) else { throw CocoaError(.fileReadCorruptFile) }
            photo = bytes; hasWallpaper = true
        } catch { issue = "This picture cannot be used. " + error.localizedDescription }
    }
    private enum When: String, CaseIterable { case days = "Repeat", once = "Once", day = "On a day" }
    private var when: Binding<When> {
        Binding { !r.weekdays.isEmpty ? .days : r.day == nil ? .once : .day } set: { choice in
            withAnimation(.snappy) {
                r.weekdays = choice == .days ? Set(1...7) : []
                r.day = choice == .day ? CalendarDay(draft.next(after:Date()) ?? Date()) : nil
            }
        }
    }
    private var repeatDays: some View {
        Section {
            Picker("When",selection:when) { ForEach(When.allCases,id:\.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
            switch when.wrappedValue {
            case .days: weekdays
            case .day:
                DatePicker("Day",selection:Binding(get:{ r.day?.start() ?? Date() },set:{ r.day = CalendarDay($0) }),in:Calendar.current.startOfDay(for:Date())...,displayedComponents:.date).datePickerStyle(.graphical).tint(.dawn)
            case .once: EmptyView()
            }
        }
    }
    @ViewBuilder private var weekdays: some View {
            HStack {
                ForEach(0..<7,id:\.self) { offset in
                    let d = (Calendar.current.firstWeekday - 1 + offset) % 7 + 1
                    Button { if !r.weekdays.insert(d).inserted { r.weekdays.remove(d) } } label: {
                        Text(Calendar.current.veryShortWeekdaySymbols[d-1]).font(.subheadline.bold()).frame(maxWidth:.infinity,minHeight:36)
                            .foregroundStyle(r.weekdays.contains(d) ? Color.white : .primary).background(r.weekdays.contains(d) ? Color.dawn : .clear,in:Circle())
                    }.buttonStyle(.plain).accessibilityLabel(Calendar.current.weekdaySymbols[d-1]).accessibilityAddTraits(r.weekdays.contains(d) ? .isSelected : [])
                }
            }
            Toggle("Every day",isOn:Binding(get:{ r.weekdays.count == 7 },set:{ r.weekdays = $0 ? Set(1...7) : Set(2...6) }))
    }
    /// A row of slots: the missions in their order, then a plus, then what is still free.
    private var missions: some View {
        Section {
            ScrollView(.horizontal) {
                HStack(alignment:.top,spacing:10) {
                    ForEach(Array(r.steps.enumerated()),id:\.element.id) { i,step in slot(step,at:i) }
                    if r.steps.count < Rule.maxSteps {
                        Button { picker = true } label: {
                            Image(systemName:"plus").font(.title2.weight(.semibold)).foregroundStyle(Color.dawn).frame(width:78,height:78).background(Color.dawn.opacity(0.12),in:RoundedRectangle(cornerRadius:16,style:.continuous))
                        }.buttonStyle(.plain).accessibilityLabel("Add mission").padding(.top,8)
                        ForEach(0..<(Rule.maxSteps-r.steps.count-1),id:\.self) { _ in
                            RoundedRectangle(cornerRadius:16,style:.continuous).strokeBorder(Color.primary.opacity(0.12),lineWidth:1.5).frame(width:78,height:78).padding(.top,8).accessibilityHidden(true)
                        }
                    }
                }.padding(.horizontal,16).padding(.top,6).padding(.bottom,12).animation(.snappy,value:r.steps)
            }.scrollIndicators(.hidden).listRowInsets(EdgeInsets())
        } header: {
            HStack { Text("Missions").textCase(nil); Spacer(); Text("\(r.steps.count) / \(Rule.maxSteps)").monospacedDigit().foregroundStyle(.secondary) }
        } footer: { if r.steps.isEmpty { Text("Without a mission the alarm stops with one tap.") } }
    }
    private func slot(_ step: Step,at i: Int) -> some View {
        Button { editing = step } label: {
            VStack(spacing:4) {
                MissionThumb(mission:step.mission,size:78)
                Text(step.mission.name).font(.caption.weight(.medium)).foregroundStyle(Color.primary).lineLimit(1).minimumScaleFactor(0.7)
            }.frame(width:78).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(step.mission.name).accessibilityValue(step.detail).accessibilityHint("Mission \(i+1) of \(r.steps.count)")
        .padding(.top,8)
        .overlay(alignment:.topTrailing) {
            Button { remove(step) } label: {
                Image(systemName:"xmark.circle.fill").symbolRenderingMode(.palette).foregroundStyle(.white,Color.gray).font(.title3).frame(width:36,height:36).contentShape(Rectangle())
            }.buttonStyle(.plain).offset(x:12,y:-4).accessibilityLabel("Remove \(step.mission.name)")
        }
        .contextMenu {
            if i > 0 { Button("Earlier",systemImage:"arrow.left") { r.steps.swapAt(i,i-1) } }
            if i < r.steps.count-1 { Button("Later",systemImage:"arrow.right") { r.steps.swapAt(i,i+1) } }
            Button("Remove",systemImage:"trash",role:.destructive) { remove(step) }
        }
    }
    private func remove(_ step: Step) { r.steps.removeAll { $0.id == step.id } }
}

/// One emoji in front of the label. The emoji keyboard cannot be requested, so anything else is ignored.
struct EmojiField: View {
    @Binding var emoji: String?
    @State private var text = ""
    var body: some View {
        TextField("🙂",text:$text).multilineTextAlignment(.center).frame(width:44,height:36).background(Color.primary.opacity(0.07),in:RoundedRectangle(cornerRadius:10,style:.continuous))
            .accessibilityLabel("Emoji")
            .onAppear { text = emoji ?? "" }
            .onChange(of:text) { _,value in
                let last = value.last.flatMap { c in c.unicodeScalars.contains { $0.properties.isEmojiPresentation || ($0.properties.isEmoji && c.unicodeScalars.count > 1) } ? String(c) : nil }
                emoji = last
                if text != last ?? "" { text = last ?? "" }
            }
    }
}

struct SnoozeSettings: View {
    @Binding var rule: Rule
    var body: some View {
        Form {
            Section { Toggle("Snooze",isOn:Binding(get:{ rule.snoozeLimit != 0 },set:{ rule.snoozeLimit = $0 ? 3 : 0 })) }
            if rule.snoozeLimit != 0 {
                Section("Interval") {
                    Picker("Interval",selection:$rule.snoozeMinutes) {
                        ForEach(Set(Rule.snoozeIntervals + [rule.snoozeMinutes]).sorted(),id:\.self) { Text($0 == 1 ? "1 minute" : "\($0) minutes").tag($0) }
                    }.pickerStyle(.inline).labelsHidden()
                }
                Section("How often") {
                    Picker("How often",selection:$rule.snoozeLimit) {
                        ForEach(Rule.snoozeLimits + (Rule.snoozeLimits.contains(rule.snoozeLimit) ? [] : [rule.snoozeLimit]),id:\.self) { Text($0 < 0 ? "No limit" : $0 == 1 ? "Once" : "\($0) times").tag($0) }
                    }.pickerStyle(.inline).labelsHidden()
                }
            }
        }.scrollContentBackground(.hidden).background(Color.night).navigationTitle("Snooze")
    }
}
