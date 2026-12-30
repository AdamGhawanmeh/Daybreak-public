import SwiftUI
import AlarmKit
import AVFoundation
import PhotosUI
import Speech
import UserNotifications
import WakeCore

/// The guided first alarm. What was chosen so far is saved after every change, so a relaunch continues where it stopped.
@MainActor enum Onboarding {
    enum Page: Int, Codable, CaseIterable { case hello, missions, privacy, time, sound, mission, background, access, finish }
    struct Draft: Codable, Equatable {
        var page = Page.hello
        var rule: Rule = {
            var rule = Rule()
            rule.title = "Morning alarm"; rule.weekdays = Set(1...7); rule.tone = Tones.standard
            return rule
        }()
    }
    private static let done = "onboardingDone", key = "onboardingDraft"
    /// Decided once per launch, before anything can ring.
    static let isDue: Bool = {
        let defaults = UserDefaults.standard, environment = ProcessInfo.processInfo.environment, store = AlarmStore.shared
        // Without readable storage there may well be alarms.
        guard store.message == nil else { return false }
        guard store.data.alarms.isEmpty else { close(); return false }
        if defaults.bool(forKey:"skipOnboarding") { return false }
        if defaults.bool(forKey:"onboarding") { return true }
        if environment["DAYBREAK_SEED"] != nil || environment["DAYBREAK_DEMO"] != nil || defaults.bool(forKey:done) { return false }
        // Someone who used an earlier version and has no alarm right now.
        guard store.data.history.isEmpty, store.data.sleep.isEmpty else { close(); return false }
        return true
    }()
    static var draft: Draft {
        get { UserDefaults.standard.data(forKey:key).flatMap { try? JSONDecoder().decode(Draft.self,from:$0) } ?? Draft() }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue),forKey:key) }
    }
    static func close() {
        let id = draft.rule.id
        if !AlarmStore.shared.data.alarms.contains(where:{ $0.rule.id == id }) { try? FileManager.default.removeItem(at:backgroundURL(id)) }
        UserDefaults.standard.set(true,forKey:done)
        UserDefaults.standard.removeObject(forKey:key)
    }
}

/// Something iOS asks for once. Asked here so that no question appears over a ringing alarm.
private enum Access: CaseIterable {
    case alarms, notifications, camera, microphone, speech
    enum State { case open, allowed, denied }
    static func needed(for rule: Rule) -> [Access] {
        let missions = rule.missions
        return allCases.filter { access in
            switch access {
            case .alarms,.notifications: return true
            case .camera: return missions.contains(.hunt)
            case .microphone,.speech: return missions.contains(.beat)
            }
        }
    }
    var name: String {
        switch self {
        case .alarms: return "Alarms"
        case .notifications: return "Notifications"
        case .camera: return "Camera"
        case .microphone: return "Microphone"
        case .speech: return "Speech recognition"
        }
    }
    var symbol: String {
        switch self {
        case .alarms: return "alarm.fill"
        case .notifications: return "bell.badge.fill"
        case .camera: return "camera.fill"
        case .microphone: return "mic.fill"
        case .speech: return "waveform"
        }
    }
    var reason: String {
        switch self {
        case .alarms: return "Needed to ring at all. Lets your alarm sound on the Lock Screen and when Daybreak is closed."
        case .notifications: return "Reminds you when you leave a mission unfinished and asks whether you are awake."
        case .camera: return "Recognizes the items of your hunt. Pictures stay on this iPhone."
        case .microphone: return "Hears the words you say on the beat."
        case .speech: return "Checks which word you said."
        }
    }
    // Both run off the main thread, because answers from the system can take a while.
    func state() async -> State {
        switch self {
        case .alarms:
            let now = AlarmManager.shared.authorizationState
            return now == .authorized ? .allowed : now == .denied ? .denied : .open
        case .notifications:
            let now = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            return now == .notDetermined ? .open : now == .denied ? .denied : .allowed
        case .camera:
            let now = AVCaptureDevice.authorizationStatus(for:.video)
            return now == .notDetermined ? .open : now == .authorized ? .allowed : .denied
        case .microphone:
            let now = AVAudioApplication.shared.recordPermission
            return now == .undetermined ? .open : now == .granted ? .allowed : .denied
        case .speech:
            let now = SFSpeechRecognizer.authorizationStatus()
            return now == .notDetermined ? .open : now == .authorized ? .allowed : .denied
        }
    }
    func ask() async {
        switch self {
        case .alarms: _ = try? await AlarmManager.shared.requestAuthorization()
        case .notifications: _ = try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound])
        case .camera: _ = await AVCaptureDevice.requestAccess(for:.video)
        case .microphone: _ = await AVAudioApplication.requestRecordPermission()
        case .speech: await Self.askForSpeech()
        }
    }
    /// The answer arrives on a background queue, so the callback must not belong to the main actor.
    private nonisolated static func askForSpeech() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void,Never>) in SFSpeechRecognizer.requestAuthorization { _ in done.resume() } }
    }
}

struct OnboardingView: View {
    let close: ()->Void
    @EnvironmentObject private var store: AlarmStore
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.scenePhase) private var phase
    @StateObject private var sampler = Sampler()
    @State private var draft = Onboarding.draft
    @State private var access: [Access:Access.State] = [:]
    @State private var asking = false
    @State private var saving = false
    @State private var issue: String?
    @State private var photo: PhotosPickerItem?
    /// Counts changes of the picture, which the preview reads from its file.
    @State private var pictures = 0
    @State private var hasPicture = false
    /// Rows of the summary that have appeared.
    @State private var shown = 0
    private typealias Page = Onboarding.Page
    private static let choices: [Mission] = [.math,.typing,.memory,.hunt,.beat,.shake,.none]
    private var needed: [Access] { Access.needed(for:draft.rule) }
    var body: some View {
        VStack(spacing:0) {
            header
            ScrollView {
                VStack(spacing:18) { content }.padding(.horizontal,20).padding(.vertical,16).frame(maxWidth:.infinity)
            }.scrollBounceBehavior(.basedOnSize).id(draft.page).transition(still ? .opacity : .asymmetric(insertion:.move(edge:.trailing).combined(with:.opacity),removal:.opacity))
            buttons.padding(.horizontal,18).padding(.vertical,8)
        }
        .background(LinearGradient(colors:[Color.indigo.opacity(0.38),.night],startPoint:.top,endPoint:.center).background(Color.night).ignoresSafeArea())
        .animation(.smooth(duration:0.3),value:draft.page)
        .onChange(of:draft) { _,next in if store.data.alarms.isEmpty { Onboarding.draft = next } }
        .onChange(of:draft.page) { sampler.stop() }
        .onDisappear { sampler.stop() }
        .onChange(of:photo) { _,pick in Task { await keep(pick) } }
        .task(id:phase) { if phase == .active { await check() } } // Settings may have changed the answers.
        .task(id:draft.page) {
            await check()
            hasPicture = FileManager.default.fileExists(atPath:backgroundURL(draft.rule.id).path)
            guard draft.page == .finish else { shown = 0; return }
            for row in 1...3 {
                if !still { try? await Task.sleep(for:.milliseconds(280)) }
                guard !Task.isCancelled else { return }
                withAnimation(still ? nil : .snappy) { shown = row }
            }
        }
        .alert("One more thing",isPresented:Binding(get:{ issue != nil },set:{ if !$0 { issue = nil } })) { Button("OK"){} } message:{ Text(issue ?? "") }
    }

    private var header: some View {
        HStack {
            Button { move(-1) } label: { Image(systemName:"chevron.left").font(.headline).frame(width:44,height:44) }
                .opacity(draft.page == .hello ? 0 : 1).disabled(draft.page == .hello || saving).accessibilityLabel("Back")
            ProgressView(value:Double(draft.page.rawValue+1),total:Double(Page.allCases.count)).tint(.dawn).padding(.horizontal,8)
                .accessibilityLabel("Step \(draft.page.rawValue+1) of \(Page.allCases.count)")
            Button("Skip setup",action:close).font(.subheadline.weight(.semibold)).tint(.secondary).frame(minHeight:44).disabled(saving)
        }.padding(.leading,8).padding(.trailing,20).padding(.top,4)
    }
    private func title(_ text: String,_ detail: String) -> some View {
        VStack(spacing:8) {
            Text(text).font(.title.bold()).accessibilityAddTraits(.isHeader)
            Text(detail).font(.body).foregroundStyle(.secondary)
        }.multilineTextAlignment(.center).frame(maxWidth:.infinity)
    }
    private func intro(_ symbol: String,_ color: Color,_ text: String,_ detail: String) -> some View {
        VStack(spacing:34) {
            Image(systemName:symbol).font(.system(size:76)).foregroundStyle(color).frame(width:180,height:180).background(color.opacity(0.14),in:Circle()).accessibilityHidden(true)
            title(text,detail)
        }.padding(.top,56)
    }
    @ViewBuilder private var content: some View {
        switch draft.page {
        case .hello: intro("sun.horizon.fill",.orange,"Welcome to Daybreak","An alarm that stays with you until you are really up.")
        case .missions: intro("brain.head.profile",.sky,"Get up by doing","Give an alarm a small mission. It is over when the mission is done, and it comes back if you drift off.")
        case .privacy: intro("lock.shield.fill",.mint,"Yours alone","No account and no ads. Your alarms, pictures and nights stay on this iPhone.")
        case .time: time
        case .sound: sound
        case .mission: mission
        case .background: picture
        case .access: permissions
        case .finish: summary
        }
    }
    @ViewBuilder private var time: some View {
        title("When do you get up?","This alarm rings every day. You can change the days later.")
        DatePicker("Time",selection:Binding(get:{ clock },set:{ date in
            draft.rule.hour = Calendar.current.component(.hour,from:date); draft.rule.minute = Calendar.current.component(.minute,from:date)
        }),displayedComponents:.hourAndMinute).datePickerStyle(.wheel).labelsHidden().card()
        Ticking { now in
            if let date = draft.rule.next(after:now) { Text("Rings in \(until(date,from:now))").font(.subheadline.weight(.semibold)).foregroundStyle(Color.dawn).monospacedDigit() }
        }
    }
    private var clock: Date { Calendar.current.date(bySettingHour:draft.rule.hour,minute:draft.rule.minute,second:0,of:Date()) ?? Date() }
    @ViewBuilder private var sound: some View {
        title("Pick a sound","Tap one to hear it.")
        VStack(spacing:14) {
            HStack(spacing:12) {
                Image(systemName:"speaker.fill").foregroundStyle(.secondary)
                Slider(value:$draft.rule.volume,in:0.1...1) { Text("Volume") }.onChange(of:draft.rule.volume) { _,value in sampler.adjust(value) }
                Image(systemName:"speaker.wave.3.fill").foregroundStyle(.secondary)
            }
            Toggle(isOn:Binding(get:{ draft.rule.gentleSeconds > 0 },set:{ draft.rule.gentleSeconds = $0 ? 30 : 0 })) {
                Text("Gentle wake-up").font(.subheadline.weight(.medium))
                Text("Grows from quiet to full in 30 seconds").font(.footnote).foregroundStyle(.secondary)
            }
        }.card()
        ForEach(Tones.groups) { group in
            VStack(alignment:.leading,spacing:8) {
                SectionTitle(group.id)
                LazyVGrid(columns:[GridItem(.flexible(),spacing:8),GridItem(.flexible())],spacing:8) { ForEach(group.tones) { tone($0.id,$0.name) } }
            }.frame(maxWidth:.infinity,alignment:.leading)
        }
        Text("Volume and gentle wake-up apply while Daybreak is open. Otherwise iOS plays the alert at its own volume.").font(.footnote).foregroundStyle(.secondary)
    }
    private func tone(_ id: String,_ name: String) -> some View {
        let on = draft.rule.tone == id
        return Button { draft.rule.tone = id; sampler.toggle(id,volume:draft.rule.volume) } label: {
            HStack {
                Text(name).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength:4)
                Image(systemName:sampler.playing == id ? "stop.fill" : on ? "checkmark" : "play.fill").font(.footnote.bold()).foregroundStyle(on ? Color.white : Color.secondary)
            }.padding(.horizontal,14).frame(minHeight:50).background(on ? Color.dawn : Color.panel,in:RoundedRectangle(cornerRadius:14,style:.continuous)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
    @ViewBuilder private var mission: some View {
        title("What gets you moving?","You do this to end the alarm. More missions and their settings are in the alarm editor.")
        VStack(spacing:8) { ForEach(Self.choices,id:\.self) { choice($0) } }
    }
    private func choice(_ m: Mission) -> some View {
        let on = (draft.rule.steps.first?.mission ?? Mission.none) == m
        return Button { draft.rule.steps = m == .none ? [] : [MissionPicker.fresh(m)] } label: {
            HStack(spacing:14) {
                Image(systemName:m == .none ? "hand.tap.fill" : m.symbol).font(.title3).foregroundStyle(m.color).frame(width:44,height:44).background(m.color.opacity(0.15),in:RoundedRectangle(cornerRadius:12,style:.continuous))
                VStack(alignment:.leading,spacing:2) {
                    Text(m == .none ? "No mission" : m.name).font(.headline)
                    Text(m == .none ? "One tap ends the alarm." : m.summary).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                }
                Spacer(minLength:0)
                Image(systemName:on ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(on ? Color.dawn : Color.secondary)
            }.contentShape(Rectangle()).card(12)
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
    @ViewBuilder private var picture: some View {
        title("Wake up to a picture","Optional. It appears behind the ringing alarm.")
        ZStack {
            RoundedRectangle(cornerRadius:26,style:.continuous).fill(Color.panel)
            if hasPicture { AlarmBackground(id:draft.rule.id).id(pictures) }
            VStack(spacing:6) {
                ClockText(date:clock,size:40)
                Text(draft.rule.title).font(.footnote.weight(.semibold))
            }
        }.frame(width:190,height:320).clipShape(RoundedRectangle(cornerRadius:26,style:.continuous)).accessibilityElement(children:.ignore).accessibilityLabel(hasPicture ? "Preview with your picture" : "Preview without a picture")
        PhotosPicker(hasPicture ? "Choose another picture" : "Choose a picture",selection:$photo,matching:.images).font(.headline)
        if hasPicture { Button("Remove picture",role:.destructive) { try? FileManager.default.removeItem(at:backgroundURL(draft.rule.id)); hasPicture = false; photo = nil } }
    }
    @ViewBuilder private var permissions: some View {
        title("Let the alarm through","iOS asks for each of these once.")
        VStack(spacing:8) {
            ForEach(needed,id:\.self) { item in
                HStack(alignment:.top,spacing:14) {
                    Image(systemName:item.symbol).font(.title3).foregroundStyle(Color.dawn).frame(width:30)
                    VStack(alignment:.leading,spacing:2) {
                        Text(item.name).font(.headline)
                        Text(item.reason).font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer(minLength:0)
                    switch access[item] {
                    case .allowed: Image(systemName:"checkmark.circle.fill").foregroundStyle(.mint).accessibilityLabel("Allowed")
                    case .denied: Text("Off").font(.footnote.bold()).foregroundStyle(.orange)
                    default: EmptyView()
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).card().accessibilityElement(children:.combine)
            }
        }
        if access[.alarms] == .denied { Text("Without alarm access nothing rings once Daybreak is closed. You can turn it on in Settings.").font(.footnote).foregroundStyle(.orange) }
        if needed.contains(where:{ access[$0] == .denied }) { Link("Open iOS settings",destination:URL(string:UIApplication.openSettingsURLString)!).font(.subheadline.weight(.semibold)) }
    }
    @ViewBuilder private var summary: some View {
        title("Here is your alarm","It rings every day until you change it.")
        VStack(spacing:8) {
            line(1,"alarm.fill",.dawn,"Time",clock.formatted(date:.omitted,time:.shortened))
            line(2,"speaker.wave.2.fill",.sky,"Sound",Tones.name(draft.rule.tone))
            line(3,draft.rule.steps.first?.mission.symbol ?? "hand.tap.fill",.mint,"Mission",draft.rule.steps.first?.mission.name ?? "No mission")
        }.padding(.top,12)
        if access[.alarms] == .open { Text("iOS will ask for alarm access when you create it.").font(.footnote).foregroundStyle(.secondary) }
    }
    private func line(_ row: Int,_ symbol: String,_ color: Color,_ name: String,_ value: String) -> some View {
        let there = shown >= row
        return HStack(spacing:14) {
            Image(systemName:symbol).font(.title3).foregroundStyle(color).frame(width:34)
            VStack(alignment:.leading,spacing:2) {
                Text(name).font(.footnote).foregroundStyle(.secondary)
                Text(value).font(.headline)
            }
            Spacer()
            Image(systemName:"checkmark.circle.fill").font(.title2).foregroundStyle(.mint).scaleEffect(there ? 1 : 0.3).opacity(there ? 1 : 0).accessibilityHidden(true)
        }.card().opacity(there ? 1 : 0.4).accessibilityElement(children:.combine)
    }

    private var buttons: some View {
        VStack(spacing:8) {
            Button(action:proceed) {
                if saving || asking { ProgressView() } else { Text(action) }
            }.buttonStyle(Primary()).disabled(saving || asking).accessibilityIdentifier("onboarding.next")
            if draft.page == .access, asksHere { Button("Not now") { move(1) }.buttonStyle(Secondary()).disabled(asking) }
        }
    }
    private var asksHere: Bool { needed.contains { access[$0] == .open } }
    private var action: String {
        switch draft.page {
        case .background: return hasPicture ? "Continue" : "Continue without a picture"
        case .access: return asksHere ? "Allow access" : "Continue"
        case .finish: return "Create alarm"
        default: return "Continue"
        }
    }
    private func move(_ by: Int) { if let page = Page(rawValue:draft.page.rawValue+by) { draft.page = page } }
    private func proceed() {
        switch draft.page {
        case .mission:
            if let problem = draft.rule.steps.compactMap(\.issue).first { issue = problem } else { move(1) }
        case .access where asksHere:
            asking = true
            Task {
                for item in needed { if await item.state() == .open { await item.ask() } }
                await check()
                asking = false
                // Stay when something was refused, so its consequence can be read.
                if !needed.contains(where:{ access[$0] == .denied }) { move(1) }
            }
        case .finish: create()
        default: move(1)
        }
    }
    private func check() async { for item in Access.allCases { access[item] = await item.state() } }
    /// Saving ends the onboarding, because the first alarm exists from then on. If saving fails this page stays and the store explains why.
    private func create() {
        guard !saving, let date = draft.rule.next(after:Date()) else { return }
        saving = true
        LastUsed.keep(draft.rule)
        Task {
            await store.replace(nil,with:Occurrence(draft.rule,at:date),event:"Created")
            saving = false
        }
    }
    private func keep(_ pick: PhotosPickerItem?) async {
        guard let pick else { return }
        do {
            guard let data = try await pick.loadTransferable(type:Data.self), let image = UIImage(data:data)?.preparingThumbnail(of:CGSize(width:1440,height:2560)),
                  let bytes = image.jpegData(compressionQuality:0.8) else { throw CocoaError(.fileReadCorruptFile) }
            // The alarm can ring before the first unlock of the day.
            try bytes.write(to:backgroundURL(draft.rule.id),options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
            hasPicture = true; pictures += 1
        } catch { issue = "This picture cannot be used. " + error.localizedDescription }
    }
}
