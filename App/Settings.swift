import SwiftUI
import UserNotifications
import WakeCore

/// "Set an alarm for tomorrow", in the evening, on days when none is set.
@MainActor enum EveningReminder {
    static let standard = 23*60 + 30
    private static let names = (0..<7).map { "evening-\($0)" }
    /// Works out the coming week again. Runs after every change to the alarms.
    static func plan() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers:names)
        let settings = UserDefaults.standard
        guard settings.bool(forKey:"eveningReminder"), !AlarmStore.shared.isolated else { return }
        let minutes = settings.object(forKey:"eveningMinutes") as? Int ?? standard, alarms = AlarmStore.shared.data.alarms.filter { $0.rule.habit == nil }
        for evening in Evenings.without(alarms,minutes:minutes,from:Date(),count:names.count) {
            let content = UNMutableNotificationContent()
            content.title = "No alarm for tomorrow"
            content.body = "Set one now and sleep without thinking about it."
            content.sound = .default
            let parts = Calendar.current.dateComponents([.year,.month,.day,.hour,.minute],from:evening.date)
            center.add(UNNotificationRequest(identifier:names[evening.index],content:content,trigger:UNCalendarNotificationTrigger(dateMatching:parts,repeats:false)))
        }
    }
}

struct SettingsPage: View {
    @EnvironmentObject var store: AlarmStore
    @AppStorage("byEnabled") private var byEnabled = false
    @AppStorage("retryDefault") private var retry = 60
    @AppStorage("missionLimit") private var limit = Attention.standard
    @AppStorage("hushMissions") private var hush = true
    @AppStorage("keepAlive") private var keepAlive = true
    @AppStorage("useSpeaker") private var speaker = true
    @AppStorage("keepVolume") private var keepVolume = true
    @AppStorage("brighten") private var brighten = true
    @AppStorage("eveningReminder") private var evening = false
    @AppStorage("eveningMinutes") private var eveningMinutes = EveningReminder.standard
    @AppStorage("weatherNote") private var weatherNote = false
    @ObservedObject private var weather = WeatherModel.shared
    @Environment(\.scenePhase) private var phase
    @AppStorage(Look.key) private var look = Look.system
    @State private var notifications = true
    private var eveningTime: Binding<Date> {
        Binding { Calendar.current.date(bySettingHour:eveningMinutes/60,minute:eveningMinutes%60,second:0,of:Date()) ?? Date() } set: {
            eveningMinutes = Calendar.current.component(.hour,from:$0)*60 + Calendar.current.component(.minute,from:$0); EveningReminder.plan()
        }
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker(selection:$look) { ForEach(Look.allCases,id:\.self) { Text($0.name).tag($0) } } label: { RowLabel("Look","circle.lefthalf.filled",.indigo) }
                } header: { InfoHeader("Appearance","Sleep and ringing alarms stay dark, so they do not dazzle you.") }.listRowBackground(Color.panel)
                Section {
                    Toggle(isOn:$speaker) { RowLabel("Always use the speaker","speaker.wave.3.fill",.pink) }
                    Toggle(isOn:$keepVolume) { RowLabel("Hold the volume","lock.fill",.pink) }
                } header: { InfoHeader("Sound","Alarms ring from the iPhone speaker even with headphones connected. If the volume is turned down while an alarm rings in Daybreak, it goes back up.") }.listRowBackground(Color.panel)
                Section {
                    Toggle(isOn:$brighten) { RowLabel("Brighten the screen","sun.max.fill",.yellow) }
                } header: { InfoHeader("Sunrise","While an alarm rings in Daybreak, the screen gets brighter over the gentle wake-up time. Afterwards your brightness comes back.") }.listRowBackground(Color.panel)
                Section {
                    Toggle(isOn:$hush) { RowLabel("Silence during missions","speaker.slash.fill",.orange) }
                    Picker(selection:$limit) { ForEach(Attention.limits,id:\.self) { Text("\($0) seconds").tag($0) } } label: { RowLabel("Ring again after","hourglass",.orange) }
                } header: { InfoHeader("Missions","The alarm goes quiet while you work on a mission. If you do nothing for this long, it rings again.") }.listRowBackground(Color.panel)
                Section {
                    Picker(selection:$byEnabled) { Text("By time").tag(false); Text("Active first").tag(true) } label: { RowLabel("Order","list.number",.blue) }
                } header: { Text("Alarm list").textCase(nil) }.listRowBackground(Color.panel)
                Section {
                    Toggle(isOn:$evening) { RowLabel("Remind me to set an alarm","moon.fill",.purple) }.onChange(of:evening) { _,on in Task { await askThenPlan(on) } }
                    if evening { DatePicker("At",selection:eveningTime,displayedComponents:.hourAndMinute) }
                    if !notifications { Link("Allow notifications in Settings",destination:URL(string:UIApplication.openSettingsURLString)!) }
                    Toggle(isOn:$weatherNote) { RowLabel("Weather after getting up","cloud.sun.fill",.cyan) }.disabled(weather.cache == nil).onChange(of:weatherNote) { _,on in
                        Task { if on { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound]) }; weather.writeNote() }
                    }
                } header: { InfoHeader("Notifications","The reminder comes only on evenings when no alarm is on for the next 24 hours. The weather comes 15 minutes after your first alarm of the day. " + (weather.cache == nil ? "Add weather on the Today page first." : "")) }.listRowBackground(Color.panel)
                Section {
                    NavigationLink { ReliabilityTips() } label: { RowLabel("Get the most reliable alarm","checkmark.shield.fill",.green) }
                    Toggle(isOn:$keepAlive) { RowLabel("Stay ready in the background","bolt.fill",.green) }
                    Stepper("Repeat system alerts every \(retry) s",value:$retry,in:30...300,step:30)
                    LabeledContent("Registered signals",value:String(store.registered.count)).accessibilityElement(children:.combine).accessibilityIdentifier("registered")
                    LabeledContent("Unmatched signals",value:String(store.strays)).accessibilityElement(children:.combine).accessibilityIdentifier("strays")
                    Button("Verify and retry schedules",systemImage:"arrow.clockwise"){Task{await store.repair()}}.disabled(store.busy)
                } header: { InfoHeader("Alarm delivery","Staying ready plays a silent sound every ten seconds while an alarm is on. Only then can Daybreak ring by itself, at the volume of the alarm, until you finish it in the app. It uses some battery and pauses below 5% unless charging. Leave Daybreak open in the app switcher. A new repeat interval applies to new alarms.") }.listRowBackground(Color.panel)
                Section {
                    RowLabel("Everything stays on this iPhone","hand.raised.fill",.blue)
                    NavigationLink { BackupPage() } label: { RowLabel("Backup","externaldrive.fill",.orange) }
                    NavigationLink { SoundCredits() } label: { RowLabel("Where the sounds come from","music.note",.pink) }
                    LabeledContent("Daybreak",value:Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "–")
                } header: { Text("About").textCase(nil) }.listRowBackground(Color.panel)
            }.navigationTitle("Settings").scrollContentBackground(.hidden).background(Color.night)
            .task(id:phase) { await check() }
        }
    }
    private func askThenPlan(_ on: Bool) async {
        if on { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound]) }
        await check()
        EveningReminder.plan()
    }
    private func check() async { notifications = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus != .denied || !evening }
}

/// A setting with a coloured picture in front, in the way of the iPhone's own settings.
struct RowLabel: View {
    let text: String, symbol: String, color: Color
    init(_ text: String,_ symbol: String,_ color: Color) { self.text = text; self.symbol = symbol; self.color = color }
    var body: some View {
        HStack(spacing:12) {
            Image(systemName:symbol).font(.system(size:15,weight:.semibold)).foregroundStyle(.white).frame(width:30,height:30).background(color.gradient,in:RoundedRectangle(cornerRadius:8,style:.continuous)).accessibilityHidden(true)
            Text(text)
        }
    }
}

/// The same list as in SOUNDS.md. No credit is required, but the people behind the recordings deserve one.
private struct SoundCredits: View {
    private let list: [(String,String,String)] = [
        ("Surf","Waves","SamsterBirdies"),("Rain","Rain","brianbaltar"),("Roof","Rain on a roof","TRP"),("Thunder","Thunder","Vrymaa"),("Stream","Stream","TRP"),("Breeze","Breeze","Danjocross"),
        ("Crickets","Crickets","ES335-001, TRP"),("Fire","Campfire","FunWithSound, HECKFRICKER"),("Purr","Purring cat","Minscer"),("Fan","Fan","FansAreCoolAndRelaxing16"),("Cabin","Plane cabin","Kinoton"),
        ("Bowl","Singing bowl","s-light"),("Piano","Piano and prelude (J. S. Bach)","Kimiko Ishizaka, Open Goldberg Variations and Open Well-Tempered Clavier"),
        ("Classic","Bell and old clock","craigsmith, gecop"),("Gentle","Birds and wind chimes","billox30, jmr_online, Cigaro30"),("Loud","Rooster","ToJohnPaul, pooky1"),
        ("Upbeat","Harp, chimes, glow, marimba, march, stroll","Composed for Daybreak, with instruments of the VSCO 2 Community Edition")
    ]
    var body: some View {
        List {
            Section {
                ForEach(list,id:\.0) { picture,name,author in
                    HStack(spacing:14) {
                        Drawing("sound-"+picture,46)
                        VStack(alignment:.leading,spacing:2) { Text(name).font(.headline); Text(author).font(.subheadline).foregroundStyle(.secondary) }
                    }.accessibilityElement(children:.combine)
                }
            } footer: { Text("These recordings are in the public domain (CC0), most of them shared on freesound.org. All other sounds and all pictures were made for Daybreak.") }.listRowBackground(Color.panel)
        }.navigationTitle("Sounds").navigationBarTitleDisplayMode(.inline).scrollContentBackground(.hidden).background(Color.night)
    }
}

private struct ReliabilityTips: View {
    private let tips: [(String,String,String)] = [
        ("hand.raised.fill","Do not swipe Daybreak away","A closed app cannot keep ringing or notice that a mission was abandoned. System alerts still arrive."),
        ("moon.fill","Focus and Silent Mode","System alerts break through both. Allow Daybreak’s notifications in your sleep Focus so reminders arrive too."),
        ("hourglass","Screen Time","Add Daybreak to Always Allowed, otherwise Downtime blocks it in the morning."),
        ("battery.75percent","Battery","Charge at night. Staying ready pauses below 5% unless the iPhone is charging."),
        ("trash.slash.fill","Keep yourself from deleting it","In Screen Time, open Content & Privacy Restrictions and set deleting apps to Don’t Allow. An app cannot do this for you.")
    ]
    var body: some View {
        List {
            Section { ForEach(tips,id:\.1) { icon,title,text in
                HStack(alignment:.top,spacing:14) {
                    Image(systemName:icon).font(.title2).foregroundStyle(Color.dawn).frame(width:44,height:44).background(Color.dawn.opacity(0.12),in:RoundedRectangle(cornerRadius:12,style:.continuous))
                    VStack(alignment:.leading,spacing:3) { Text(title).font(.headline); Text(text).font(.subheadline).foregroundStyle(.secondary) }
                }.padding(.vertical,4)
            } }.listRowBackground(Color.panel)
            Section { Link("Open Daybreak in Settings",destination:URL(string:UIApplication.openSettingsURLString)!) }.listRowBackground(Color.panel)
        }.navigationTitle("Reliable alarms").navigationBarTitleDisplayMode(.inline).scrollContentBackground(.hidden).background(Color.night)
    }
}
