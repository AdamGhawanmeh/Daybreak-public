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
    @AppStorage("eveningReminder") private var evening = false
    @AppStorage("eveningMinutes") private var eveningMinutes = EveningReminder.standard
    @AppStorage("weatherNote") private var weatherNote = false
    @ObservedObject private var weather = WeatherModel.shared
    @Environment(\.scenePhase) private var phase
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
                    Toggle("Always use the iPhone speaker",isOn:$speaker)
                    Toggle("Hold the volume while ringing",isOn:$keepVolume)
                } header: { Text("Sound") } footer: { Text("Alarms ring from the speaker even with headphones connected. If the volume is turned down while an alarm rings in Daybreak, it goes back up.") }.listRowBackground(Color.panel)
                Section {
                    Toggle("Silence during missions",isOn:$hush)
                    Picker("Ring again when idle for",selection:$limit) { ForEach(Attention.limits,id:\.self) { Text("\($0) seconds").tag($0) } }
                } header: { Text("Missions") } footer: { Text("The alarm goes quiet while you work on a mission. If you stop, it rings again.") }.listRowBackground(Color.panel)
                Section("Alarm list") {
                    Picker("Order",selection:$byEnabled) { Text("By time").tag(false); Text("Active first").tag(true) }
                }.listRowBackground(Color.panel)
                Section {
                    Toggle("Remind me to set an alarm",isOn:$evening).onChange(of:evening) { _,on in Task { await askThenPlan(on) } }
                    if evening { DatePicker("At",selection:eveningTime,displayedComponents:.hourAndMinute) }
                    if !notifications { Link("Allow notifications in Settings",destination:URL(string:UIApplication.openSettingsURLString)!) }
                } header: { Text("Evening") } footer: { Text("Only on evenings when no alarm is on for the next 24 hours.") }.listRowBackground(Color.panel)
                Section {
                    Toggle("Weather after getting up",isOn:$weatherNote).disabled(weather.cache == nil).onChange(of:weatherNote) { _,on in
                        Task { if on { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound]) }; weather.writeNote() }
                    }
                } header: { Text("Morning") } footer: { Text(weather.cache == nil ? "Add weather on the Today page first. It is off until you choose a place." : "One notification 15 minutes after your first alarm of the day.") }.listRowBackground(Color.panel)
                Section {
                    NavigationLink("Get the most reliable alarm") { ReliabilityTips() }
                    Toggle("Stay ready in the background",isOn:$keepAlive)
                    Stepper("Repeat system alerts every \(retry) s",value:$retry,in:30...300,step:30)
                    LabeledContent("Registered signals",value:String(store.registered.count)).accessibilityElement(children:.combine).accessibilityIdentifier("registered")
                    LabeledContent("Unmatched signals",value:String(store.strays)).accessibilityElement(children:.combine).accessibilityIdentifier("strays")
                    Button("Verify and retry schedules",systemImage:"arrow.clockwise"){Task{await store.repair()}}.disabled(store.busy)
                } header: { Text("Alarm delivery") } footer: { Text("Staying ready plays silence when an alarm is due within 12 hours, so Daybreak can keep ringing after a system alert is stopped. It uses some battery and pauses below 15% unless charging. A new repeat interval applies to new alarms.") }.listRowBackground(Color.panel)
                Section("Privacy") {
                    Text("History, photos and recordings stay in this app’s local storage. No sign-in is required.")
                    LabeledContent("Daybreak",value:Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "–")
                }.listRowBackground(Color.panel)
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

private struct ReliabilityTips: View {
    private let tips: [(String,String,String)] = [
        ("hand.raised.fill","Do not swipe Daybreak away","A closed app cannot keep ringing or notice that a mission was abandoned. System alerts still arrive."),
        ("moon.fill","Focus and Silent Mode","System alerts break through both. Allow Daybreak’s notifications in your sleep Focus so reminders arrive too."),
        ("hourglass","Screen Time","Add Daybreak to Always Allowed, otherwise Downtime blocks it in the morning."),
        ("battery.75percent","Battery","Charge at night. Staying ready pauses below 15% unless the iPhone is charging."),
        ("trash.slash.fill","Keep yourself from deleting it","In Screen Time, open Content & Privacy Restrictions and set deleting apps to Don’t Allow. An app cannot do this for you.")
    ]
    var body: some View {
        List {
            Section { ForEach(tips,id:\.1) { icon,title,text in
                HStack(alignment:.top,spacing:14) {
                    Image(systemName:icon).foregroundStyle(Color.dawn).frame(width:26)
                    VStack(alignment:.leading,spacing:3) { Text(title).font(.headline); Text(text).font(.subheadline).foregroundStyle(.secondary) }
                }.padding(.vertical,4)
            } }.listRowBackground(Color.panel)
            Section { Link("Open Daybreak in Settings",destination:URL(string:UIApplication.openSettingsURLString)!) }.listRowBackground(Color.panel)
        }.navigationTitle("Reliable alarms").navigationBarTitleDisplayMode(.inline).scrollContentBackground(.hidden).background(Color.night)
    }
}
