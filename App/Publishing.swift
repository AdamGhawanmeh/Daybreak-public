#if WIDGET_BUILD
import WidgetKit
import ActivityKit
import Combine
private var published: [Date]?
@MainActor func publishWidget(_ ledger:Ledger) {
    let dates = ledger.alarms.filter{$0.rule.enabled}.flatMap { [$0.due] + ($0.upcoming ?? []).map(\.due) }.sorted()
    // State is saved every minute while sleeping. Only spend a widget reload when the schedule changes.
    guard dates != published else {return}
    published = dates
    SharedStatus.defaults?.set(dates,forKey:SharedStatus.alarms)
    WidgetCenter.shared.reloadAllTimelines()
}
@MainActor func publishSleep(_ session:Session?) {
    if let session, ActivityAuthorizationInfo().areActivitiesEnabled {
        _ = try? Activity.request(attributes:SleepStatus(name:"Sleep"),content:ActivityContent(state:Broadcast.shared.state(session),staleDate:nil),pushType:nil)
    } else {
        Task {
            for activity in Activity<SleepStatus>.activities {await activity.end(nil,dismissalPolicy:.immediate)}
        }
    }
}

/// Keeps the Live Activity and the Control Center toggle in step with the session, the sound and the next alarm.
@MainActor final class Broadcast {
    static let shared = Broadcast()
    private var changes: AnyCancellable?
    private var sleeping: Bool?
    private var shown: SleepStatus.ContentState?
    private var job: Task<Void,Never>?
    private init() {}

    func start() {
        guard changes == nil else { return }
        publishWidget(AlarmStore.shared.data)
        let data = AlarmStore.shared.$data.map { _ in () }
        let playing = SleepTracker.shared.$playing.map { _ in () }, interrupted = SleepTracker.shared.$interrupted.map { _ in () }
        // Published values are announced before they are stored. The next turn of the main queue sees them all.
        changes = data.merge(with:playing,interrupted).receive(on:DispatchQueue.main).sink { _ in
            MainActor.assumeIsolated { Broadcast.shared.refresh() }
        }
    }
    func state(_ session: Session) -> SleepStatus.ContentState {
        let tracker = SleepTracker.shared, now = Date()
        return .init(start:session.start,alarm:AlarmStore.shared.data.alarms.filter { $0.rule.enabled && $0.due > now }.map(\.due).min(),
            sound:SleepRemote.soundName,playing:tracker.playing != nil && tracker.interrupted == nil,paused:tracker.interrupted)
    }
    func settle() async {
        refresh()
        await job?.value
    }
    private func refresh() {
        let session = SleepTracker.shared.current
        if sleeping != (session != nil) {
            sleeping = session != nil
            SharedStatus.defaults?.set(session != nil,forKey:SharedStatus.sleeping)
            ControlCenter.shared.reloadControls(ofKind:SharedStatus.sleepControl)
        }
        let next = session.map { state($0) }
        // The first look also ends an activity left behind by a session that is over.
        guard next != shown || job == nil else { return }
        shown = next
        let previous = job
        job = Task {
            await previous?.value
            for activity in Activity<SleepStatus>.activities {
                if let next { await activity.update(ActivityContent(state:next,staleDate:nil)) }
                else { await activity.end(nil,dismissalPolicy:.immediate) }
            }
        }
    }
}
#endif
