import WidgetKit
import SwiftUI
import ActivityKit

struct Entry: TimelineEntry {
    var date = Date()
    var next: Date?
    var shared = false
}
struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(next:Date().addingTimeInterval(3600),shared:true) }
    func current() -> Entry {
        let defaults = SharedStatus.defaults
        let next = (defaults?.array(forKey:"alarms") as? [Date])?.filter{$0 > Date()}.min()
        return Entry(next:next,shared:defaults != nil)
    }
    func getSnapshot(in context:Context,completion:@escaping (Entry)->Void){completion(current())}
    func getTimeline(in context:Context,completion:@escaping (Timeline<Entry>)->Void){
        let e = current()
        completion(Timeline(entries:[e],policy:.after(e.next ?? Date().addingTimeInterval(900))))
    }
}
struct NextWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind:"Next",provider:Provider()) { entry in
            VStack(alignment:.leading) {
                Label("Daybreak",systemImage:"sunrise.fill").foregroundStyle(.orange).font(.headline)
                if let next = entry.next {Text(next,style:.time).font(.title2.bold())}
                else {Text(entry.shared ? "No upcoming alarm" : "Open alarms").font(.caption)}
                Spacer()
                Link("Quick alarm",destination:URL(string:"daybreak://quick")!)
            }.containerBackground(.black,for:.widget)
        }.configurationDisplayName("Next alarm").supportedFamilies([.systemSmall,.systemMedium])
    }
}
struct SleepActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for:SleepStatus.self){ context in
            HStack {Label("Time in bed",systemImage:"moon.fill");Spacer();Text(context.state.start,style:.timer)}.padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.center) {Text(context.state.start,style:.timer)}
            } compactLeading: { Image(systemName:"moon.fill") }
              compactTrailing: { Text(context.state.start,style:.timer).frame(width:68) }
              minimal: { Image(systemName:"moon.fill") }
        }
    }
}
@main struct Widgets: WidgetBundle {
    var body: some Widget { NextWidget(); SleepActivity() }
}
