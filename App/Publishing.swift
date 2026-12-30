#if WIDGET_BUILD
import WidgetKit
import ActivityKit
private var published: [Date]?
@MainActor func publishWidget(_ ledger:Ledger) {
    let dates = ledger.alarms.filter{$0.rule.enabled}.flatMap { [$0.due] + ($0.upcoming ?? []).map(\.due) }.sorted()
    // State is saved every minute while sleeping. Only spend a widget reload when the schedule changes.
    guard dates != published else {return}
    published = dates
    SharedStatus.defaults?.set(dates,forKey:"alarms")
    WidgetCenter.shared.reloadAllTimelines()
}
func publishSleep(_ session:Session?) {
    if let session, ActivityAuthorizationInfo().areActivitiesEnabled {
        _ = try? Activity.request(attributes:SleepStatus(name:"Sleep"),content:ActivityContent(state:.init(start:session.start),staleDate:nil),pushType:nil)
    } else {
        Task {
            for activity in Activity<SleepStatus>.activities {await activity.end(nil,dismissalPolicy:.immediate)}
        }
    }
}
#endif
