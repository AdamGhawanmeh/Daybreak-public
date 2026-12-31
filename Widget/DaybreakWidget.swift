import WidgetKit
import SwiftUI
import ActivityKit
import AppIntents

private extension Color {
    static let dawn = Color(red:252.0/255,green:49.0/255,blue:76.0/255)
    static let night = Color(red:24.0/255,green:24.0/255,blue:27.0/255)
}
/// One of the app's scenes, darkened so that white text stays readable.
private struct Scene: View {
    let name: String
    var shade = 0.35
    var body: some View { Image("widget-"+name).resizable().scaledToFill().overlay(LinearGradient(colors:[.black.opacity(shade),.black.opacity(shade*0.7),.black.opacity(shade*1.5)],startPoint:.top,endPoint:.bottom)) }
}
struct Entry: TimelineEntry {
    var date = Date()
    var next: Date?
    var shared = false
}
struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(next:Date().addingTimeInterval(3600),shared:true) }
    func entry(at date: Date) -> Entry {
        let defaults = SharedStatus.defaults
        let next = (defaults?.array(forKey:SharedStatus.alarms) as? [Date])?.filter{$0 > date}.min()
        return Entry(date:date,next:next,shared:defaults != nil)
    }
    func getSnapshot(in context:Context,completion:@escaping (Entry)->Void){completion(entry(at:Date()))}
    func getTimeline(in context:Context,completion:@escaping (Timeline<Entry>)->Void){
        let first = entry(at:Date())
        guard let next = first.next else {
            return completion(Timeline(entries:[first],policy:.after(Schedule.nextGreeting(after:first.date) ?? first.date.addingTimeInterval(3600))))
        }
        completion(Timeline(entries:Schedule.moments(from:first.date,until:next).map(entry),policy:.atEnd))
    }
}
struct NextWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind:"Next",provider:Provider()) { entry in
            VStack(alignment:.leading) {
                Label("Next alarm",systemImage:"alarm.fill").font(.caption.weight(.semibold))
                if let next = entry.next {
                    Text(next,style:.time).font(.system(.title,design:.rounded).bold()).lineLimit(1).minimumScaleFactor(0.6)
                    Text(Schedule.day(next,from:entry.date)).font(.caption)
                } else { Text(entry.shared ? "No alarm" : "Open alarms").font(.title3.bold()) }
                Spacer()
                Link(destination:URL(string:"daybreak://quick")!) { Text("Quick alarm").font(.caption.weight(.semibold)).frame(maxWidth:.infinity).padding(.vertical,6).background(.black.opacity(0.35),in:Capsule()) }
            }.frame(maxWidth:.infinity,alignment:.leading).foregroundStyle(.white).shadow(color:.black.opacity(0.3),radius:3)
            .widgetURL(URL(string:"daybreak://quick")).containerBackground(for:.widget) { Scene(name:"hills") }
        }.configurationDisplayName("Next alarm").supportedFamilies([.systemSmall,.systemMedium])
    }
}

struct Now: TimelineEntry { var date = Date() }
struct Still: TimelineProvider {
    func placeholder(in context: Context) -> Now { Now() }
    func getSnapshot(in context:Context,completion:@escaping (Now)->Void){completion(Now())}
    func getTimeline(in context:Context,completion:@escaping (Timeline<Now>)->Void){completion(Timeline(entries:[Now()],policy:.never))}
}
struct QuickWidget: Widget {
    private let steps = [[5,10,30],[60,360,480]]
    var body: some WidgetConfiguration {
        StaticConfiguration(kind:"Quick",provider:Still()) { _ in
            VStack(alignment:.leading,spacing:8) {
                Label("Quick alarm",systemImage:"timer").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                ForEach(steps,id:\.self) { row in
                    HStack(spacing:8) {
                        ForEach(row,id:\.self) { minutes in
                            Link(destination:URL(string:"daybreak://quick?minutes=\(minutes)")!) {
                                Text(minutes < 60 ? "+\(minutes)m" : "+\(minutes/60)h").font(.headline.monospacedDigit()).foregroundStyle(.white)
                                    .frame(maxWidth:.infinity,maxHeight:.infinity).background(.black.opacity(0.34),in:Capsule())
                            }.accessibilityLabel(minutes < 60 ? "Alarm in \(minutes) minutes" : minutes == 60 ? "Alarm in 1 hour" : "Alarm in \(minutes/60) hours")
                        }
                    }
                }
            }.widgetURL(URL(string:"daybreak://quick")).containerBackground(for:.widget) { Scene(name:"ocean") }
        }.configurationDisplayName("Quick alarm").description("Set an alarm a few minutes or hours from now.").supportedFamilies([.systemMedium])
    }
}

struct SleepWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind:"Sleep",provider:Provider()) { entry in
            VStack(alignment:.leading,spacing:2) {
                Label(Schedule.greeting(Calendar.current.component(.hour,from:entry.date)),systemImage:"moon.stars.fill")
                    .font(.caption.weight(.semibold)).foregroundStyle(.yellow).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength:4)
                if let next = entry.next {
                    Text(next,style:.time).font(.system(.title,design:.rounded).bold()).lineLimit(1).minimumScaleFactor(0.6)
                    Label(Schedule.day(next,from:entry.date),systemImage:"alarm.fill").font(.caption).foregroundStyle(.white.opacity(0.7))
                } else {
                    Text(entry.shared ? "No alarm" : "Next alarm").font(.title3.bold())
                    Text(entry.shared ? "Nothing is set" : "Open Daybreak to see it").font(.caption).foregroundStyle(.white.opacity(0.7))
                }
                Spacer(minLength:4)
                Text("Track sleep").font(.caption.weight(.semibold)).frame(maxWidth:.infinity).padding(.vertical,6).background(.white.opacity(0.14),in:Capsule())
            }.frame(maxWidth:.infinity,alignment:.leading).foregroundStyle(.white)
            .widgetURL(URL(string:"daybreak://sleep"))
            .containerBackground(for:.widget) { Scene(name:"night") }
        }.configurationDisplayName("Sleep").description("Your next alarm and a way into sleep tracking.").supportedFamilies([.systemSmall])
    }
}

struct OpenControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind:"com.adamghawanmeh.daybreak.control.open") {
            ControlWidgetButton(action:OpenDaybreak()) { Label("Open Daybreak",systemImage:"sunrise.fill") }
        }.displayName("Open Daybreak").description("Opens your alarms.")
    }
}
struct SleepControl: ControlWidget {
    struct Tracking: ControlValueProvider {
        var previewValue: Bool { false }
        func currentValue() async throws -> Bool { SharedStatus.defaults?.bool(forKey:SharedStatus.sleeping) ?? false }
    }
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind:SharedStatus.sleepControl,provider:Tracking()) { tracking in
            ControlWidgetToggle("Sleep tracking",isOn:tracking,action:SetSleepTracking()) { on in
                Label(on ? "On" : "Off",systemImage:on ? "moon.zzz.fill" : "moon.zzz")
            }.tint(.indigo)
        }.displayName("Sleep tracking").description("Starts or ends a sleep session.")
    }
}

struct SoundButton: View {
    let playing: Bool
    var body: some View {
        if playing { Button(intent:PauseSleepSound()) { icon("pause.fill") }.buttonStyle(.plain).accessibilityLabel("Pause sleep sound") }
        else { Button(intent:PlaySleepSound()) { icon("play.fill") }.buttonStyle(.plain).accessibilityLabel("Play sleep sound") }
    }
    private func icon(_ name: String) -> some View {
        Image(systemName:name).font(.headline).foregroundStyle(.white).frame(width:40,height:40).background(.white.opacity(0.16),in:Circle())
    }
}
struct SleepDetails: View {
    let state: SleepStatus.ContentState
    var body: some View {
        HStack(spacing:12) {
            VStack(alignment:.leading,spacing:3) {
                if let alarm = state.alarm { Label { Text("Alarm at \(alarm,style:.time)") } icon: { Image(systemName:"alarm.fill") } }
                if let paused = state.paused { Label { Text("Audio interrupted at \(paused,style:.time)") } icon: { Image(systemName:"phone.fill") }.foregroundStyle(.yellow) }
                else if let sound = state.sound { Label(sound,systemImage:"waveform") }
            }.font(.footnote).foregroundStyle(.white.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength:0)
            // The audio belongs to the call, so there is nothing to play until it ends.
            if state.sound != nil && state.paused == nil { SoundButton(playing:state.playing) }
        }
    }
}
struct SleepActivity: Widget {
    private func symbol(_ state: SleepStatus.ContentState) -> String { state.paused == nil ? "moon.fill" : "pause.circle.fill" }
    var body: some WidgetConfiguration {
        ActivityConfiguration(for:SleepStatus.self){ context in
            VStack(spacing:10) {
                HStack {
                    Label(context.state.paused == nil ? "Time in bed" : "Tracking paused",systemImage:symbol(context.state)).font(.headline)
                    Spacer()
                    Text(context.state.start,style:.timer).font(.title2.bold().monospacedDigit()).multilineTextAlignment(.trailing)
                }
                SleepDetails(state:context.state)
            }.padding().foregroundStyle(.white).activityBackgroundTint(.night).activitySystemActionForegroundColor(.white)
            .widgetURL(URL(string:"daybreak://sleep"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {Label(context.state.paused == nil ? "In bed" : "Paused",systemImage:symbol(context.state)).font(.headline)}
                DynamicIslandExpandedRegion(.trailing) {Text(context.state.start,style:.timer).font(.headline.monospacedDigit()).multilineTextAlignment(.trailing)}
                DynamicIslandExpandedRegion(.bottom) {SleepDetails(state:context.state)}
            } compactLeading: { Image(systemName:symbol(context.state)) }
              compactTrailing: { Text(context.state.start,style:.timer).monospacedDigit().frame(width:68) }
              minimal: { Image(systemName:symbol(context.state)) }
              .widgetURL(URL(string:"daybreak://sleep"))
        }
    }
}
@main struct Widgets: WidgetBundle {
    var body: some Widget { NextWidget(); QuickWidget(); SleepWidget(); SleepActivity(); OpenControl(); SleepControl() }
}
