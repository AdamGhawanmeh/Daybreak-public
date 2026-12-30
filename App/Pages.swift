import SwiftUI
import WakeCore

struct TodayView: View {
    @EnvironmentObject var store: AlarmStore
    @Binding var tab: Int
    @AppStorage("mood") private var mood = ""
    let now: Date
    var body: some View {
        let hour = Calendar.current.component(.hour,from:now)
        ScrollView {
            VStack(alignment:.leading,spacing:12) {
                Text(now.formatted(.dateTime.weekday(.wide).month(.wide).day())).font(.subheadline.bold()).foregroundStyle(.secondary)
                Text(hour < 12 ? "Good morning!" : hour < 18 ? "Good afternoon!" : "Good evening!").font(.largeTitle.bold())
                Image(systemName:hour < 18 ? "sun.max.fill":"moon.stars.fill")
                    .symbolRenderingMode(.multicolor).font(.system(size:64)).frame(maxWidth:.infinity).padding(.vertical,12)
                VStack(alignment:.leading,spacing:14) {
                    Text("How do you feel?").font(.headline)
                    HStack {
                        ForEach(["😴","😔","😐","🙂","🤩"],id:\.self) { emoji in
                            let value = now.formatted(date:.numeric,time:.omitted)+emoji
                            Button(emoji){mood = value}.font(.title).frame(maxWidth:.infinity).padding(.vertical,6)
                                .background(mood == value ? Color.dawn.opacity(0.35) : .clear,in:Circle())
                        }
                    }
                }.card()
                if let check = store.data.alarms.compactMap(\.checkAt).filter({$0 > now}).min() {
                    Label("Wake Up Check in \(check,style:.timer)",systemImage:"bell.fill").padding().foregroundStyle(Color.sky)
                }
                Button {tab = 0} label:{
                    HStack {
                        Label("Next alarm",systemImage:"alarm.fill")
                        Spacer()
                        if let due = store.data.alarms.filter({$0.rule.enabled}).map(\.due).min(){Text(due,style:.time)}
                        else { Text("Set alarm") }
                        Image(systemName:"chevron.right")
                    }.foregroundStyle(.white).card()
                }
            }.padding(.horizontal,16).padding(.vertical,12)
        }.background(LinearGradient(colors:[Color.indigo.opacity(0.38),.night],startPoint:.top,endPoint:.center))
    }
}

struct SettingsPage: View {
    @EnvironmentObject var store: AlarmStore
    @AppStorage("byEnabled") var byEnabled = false
    @AppStorage("retryDefault") var retry = 60
    @AppStorage("roundDefault") var rounds = 3
    @AppStorage("keepAlive") var keepAlive = true
    var body: some View {
        NavigationStack {
            List {
                Section("Alarm defaults") {
                    Toggle("Enabled alarms first",isOn:$byEnabled)
                    Stepper("Math rounds · \(rounds)",value:$rounds,in:1...50)
                    Stepper("Retry interval · \(retry)s",value:$retry,in:30...300,step:30)
                }.listRowBackground(Color.panel)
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

struct MissionPicker: View {
    @Binding var rule: Rule
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:10) {
                    ForEach(Mission.allCases.filter{$0 != .none},id:\.self) { m in
                        Button { rule.missions.append(m);rule.normalizeStages();dismiss() } label: {
                            VStack(alignment:.leading,spacing:14){
                                Image(systemName:m.symbol).font(.title).foregroundStyle(m.color)
                                Text(m.name).font(.headline).multilineTextAlignment(.leading).foregroundStyle(.white)
                            }.frame(maxWidth:.infinity,minHeight:96,alignment:.leading).padding(.horizontal,16).background(Color.panel,in:RoundedRectangle(cornerRadius:18))
                        }
                    }
                }.padding(16)
            }.background(Color.night).navigationTitle("Missions")
            .toolbar {Button("Close"){dismiss()}}
        }
    }
}
