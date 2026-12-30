import SwiftUI
import WakeCore

struct SettingsPage: View {
    @EnvironmentObject var store: AlarmStore
    @AppStorage("byEnabled") var byEnabled = false
    @AppStorage("retryDefault") var retry = 60
    @AppStorage("missionLimit") var limit = Attention.standard
    @AppStorage("hushMissions") var hush = true
    @AppStorage("keepAlive") var keepAlive = true
    var body: some View {
        NavigationStack {
            List {
                Section("Alarm defaults") {
                    Toggle("Enabled alarms first",isOn:$byEnabled)
                    Stepper("Retry interval · \(retry)s",value:$retry,in:30...300,step:30)
                }.listRowBackground(Color.panel)
                Section {
                    Toggle("Silence during missions",isOn:$hush)
                    Picker("Ring again when idle for",selection:$limit) { ForEach(Attention.limits,id:\.self) { Text("\($0) seconds").tag($0) } }
                } header: { Text("Missions") } footer: { Text("The alarm goes quiet while you work on a mission. If you stop, it rings again.") }.listRowBackground(Color.panel)
                Section("Alarm delivery") {
                    Toggle("Stay ready in the background",isOn:$keepAlive)
                    Text("Plays silence when an alarm is due within 12 hours, so Daybreak can keep ringing after a system alert is stopped. Uses some battery. Pauses below 15% unless charging.").font(.footnote).foregroundStyle(.secondary)
                    LabeledContent("Registered signals",value:String(store.registered.count)).accessibilityElement(children:.combine).accessibilityIdentifier("registered")
                    LabeledContent("Unmatched signals",value:String(store.strays)).accessibilityElement(children:.combine).accessibilityIdentifier("strays")
                    Button("Verify and retry schedules",systemImage:"arrow.clockwise"){Task{await store.repair()}}.disabled(store.busy)
                    Link("Open iOS settings",destination:URL(string:UIApplication.openSettingsURLString)!)
                    Text("Stopping the system alert does not finish a mission. Each alarm has quick retries and then one alert every 5 minutes. Repeating alarms are set for the next 7 scheduled days, finished or not. When many alarms are on, iOS may accept fewer, and the nearest alarms come first. Keep a separate backup while testing.").font(.footnote).foregroundStyle(.secondary)
                }.listRowBackground(Color.panel)
                Section("Privacy") {
                    Text("History, photos and recordings stay in this app’s local storage. No sign-in is required.")
                    LabeledContent("Daybreak",value:Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "–")
                }.listRowBackground(Color.panel)
            }.navigationTitle("Settings").scrollContentBackground(.hidden).background(Color.night)
        }
    }
}
