import SwiftUI
import UserNotifications

/// One reminder a day at the same time. `start` has to run before the app finishes launching, or the answer to a reminder that launched it is lost.
@MainActor final class Bedtime: NSObject, ObservableObject {
    static let shared = Bedtime()
    static let standard = 22*60, pause = 15
    private static let daily = "bedtime", again = "bedtime-again"
    private static let track = "bedtime-track", later = "bedtime-later"
    private var center: UNUserNotificationCenter { .current() }
    @Published private(set) var isOn = UserDefaults.standard.bool(forKey:"bedtimeOn")
    /// Minutes after midnight.
    @Published private(set) var minute = UserDefaults.standard.object(forKey:"bedtimeMinute") as? Int ?? Bedtime.standard

    func start() {
        guard center.delegate !== self else { return }
        center.delegate = self
        center.setNotificationCategories([UNNotificationCategory(identifier:Self.daily,actions:[
            // The microphone can only be opened by an app on screen.
            UNNotificationAction(identifier:Self.track,title:"Start tracking",options:.foreground,icon:UNNotificationActionIcon(systemImageName:"moon.zzz.fill")),
            UNNotificationAction(identifier:Self.later,title:"Remind me in \(Self.pause) min",options:[],icon:UNNotificationActionIcon(systemImageName:"clock"))
        ],intentIdentifiers:[])])
        Task { await adopt(); refresh() }
    }
    /// Earlier versions kept the reminder only as a notification request.
    private func adopt() async {
        guard UserDefaults.standard.object(forKey:"bedtimeOn") == nil,
              let old = await center.pendingNotificationRequests().first(where:{ $0.identifier == Self.daily })?.trigger as? UNCalendarNotificationTrigger else { return }
        store(true,(old.dateComponents.hour ?? 22)*60 + (old.dateComponents.minute ?? 0))
    }
    private func store(_ on: Bool,_ time: Int) {
        isOn = on; minute = time
        UserDefaults.standard.set(on,forKey:"bedtimeOn")
        UserDefaults.standard.set(time,forKey:"bedtimeMinute")
    }
    func set(_ on: Bool,at time: Int) async {
        var on = on
        if on, (try? await center.requestAuthorization(options:[.alert,.sound])) != true {
            on = false
            AlarmStore.shared.message = "Allow notifications for Daybreak in Settings to use the bedtime reminder."
        }
        store(on,time)
        if !on { center.removePendingNotificationRequests(withIdentifiers:[Self.again]) }
        refresh()
    }
    /// The reminder pauses during a session, so it cannot wake someone who went to bed early.
    func refresh() {
        guard isOn, SleepTracker.shared.current == nil else { return center.removePendingNotificationRequests(withIdentifiers:[Self.daily,Self.again]) }
        center.add(UNNotificationRequest(identifier:Self.daily,content:content("Time to wind down"),
            trigger:UNCalendarNotificationTrigger(dateMatching:DateComponents(hour:minute/60,minute:minute%60),repeats:true)))
    }
    private func content(_ title: String) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = "Put the phone by your side and start tracking your sleep."
        content.sound = .default
        content.categoryIdentifier = Self.daily
        return content
    }
    private func answer(_ action: String) async {
        switch action {
        case Self.later:
            try? await center.add(UNNotificationRequest(identifier:Self.again,content:content("Ready for bed now?"),
                trigger:UNTimeIntervalNotificationTrigger(timeInterval:Double(Self.pause*60),repeats:false)))
        case Self.track,UNNotificationDefaultActionIdentifier:
            for _ in 0..<20 where UIApplication.shared.applicationState != .active { try? await Task.sleep(for:.milliseconds(250)) }
            guard AlarmStore.shared.locked == nil else { return }
            if let url = URL(string:"daybreak://sleep") { await UIApplication.shared.open(url) }
            if action == Self.track { await SleepTracker.shared.begin() }
        default: break
        }
    }
}
extension Bedtime: UNUserNotificationCenterDelegate {
    /// The system wants its completion on the main thread, which the async variants do not promise.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,didReceive response: UNNotificationResponse,withCompletionHandler done: @escaping ()->Void) {
        let category = response.notification.request.content.categoryIdentifier, action = response.actionIdentifier
        Task { @MainActor in
            if category == "bedtime" { await answer(action) }
            done()
        }
    }
    /// Everything else stays silent while the app is open, as it was without a delegate.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,willPresent notification: UNNotification,withCompletionHandler done: @escaping (UNNotificationPresentationOptions)->Void) {
        done(notification.request.content.categoryIdentifier == "bedtime" ? [.banner,.sound] : [])
    }
}

struct BedtimeCard: View {
    @ObservedObject private var bedtime = Bedtime.shared
    var body: some View {
        VStack(spacing:12) {
            Toggle(isOn:Binding(get:{ bedtime.isOn },set:{ on in Task { await bedtime.set(on,at:bedtime.minute) } })) {
                Text("Remind me every day").font(.subheadline.weight(.medium))
                Text("Start tracking from the notification").font(.footnote).foregroundStyle(.secondary)
            }
            if bedtime.isOn {
                DatePicker("Time",selection:Binding(get:{ Calendar.current.date(bySettingHour:bedtime.minute/60,minute:bedtime.minute%60,second:0,of:Date()) ?? Date() },set:{ date in
                    let parts = Calendar.current.dateComponents([.hour,.minute],from:date)
                    Task { await bedtime.set(true,at:(parts.hour ?? 22)*60 + (parts.minute ?? 0)) }
                }),displayedComponents:.hourAndMinute).font(.subheadline)
            }
        }.animation(.smooth(duration:0.25),value:bedtime.isOn)
    }
}
