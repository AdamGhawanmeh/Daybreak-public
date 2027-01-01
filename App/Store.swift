import Foundation
import SwiftUI
import SQLite3
import ActivityKit
import AlarmKit
import AppIntents
import UserNotifications
import WakeCore

struct WakeMetadata: AlarmMetadata { var occurrence: UUID }

struct OpenMission: LiveActivityIntent {
    static var title: LocalizedStringResource = "Open challenge"
    static var openAppWhenRun = true
    @Parameter(title:"Signal") var signal: String
    init() {}
    init(_ id: UUID) { signal = id.uuidString }
    func perform() async throws -> some IntentResult {
        await MainActor.run { AlarmStore.shared.select(signal) }
        return .result()
    }
}

/// Stop on the system alert. The side and volume buttons do the same, so this can happen half asleep or by accident:
/// it ends the alert, and Daybreak goes on ringing until the alarm is finished in the app.
struct StopSignal: LiveActivityIntent {
    static var title: LocalizedStringResource = "Stop alarm"
    /// In the background first. Opening the app is refused on a locked iPhone, and then nothing at all would run.
    static var supportedModes: IntentModes { [.background,.foreground(.dynamic)] }
    @Parameter(title:"Signal") var signal: String
    init() {}
    init(_ id: UUID) { signal = id.uuidString }
    func perform() async throws -> some IntentResult {
        await AlarmStore.shared.stopped(signal)
        try? await continueInForeground(alwaysConfirm:false)
        return .result()
    }
}

struct Session: Identifiable, Codable {
    var id = UUID()
    var start = Date()
    var end: Date?
    var loudSeconds = 0
    var file: String?
    /// Loudest reading of each minute, 0...100. See SleepAnalysis.
    var levels: [Int]?
    /// Seconds of movement in each minute, 0...60.
    var movement: [Int]?
    /// Background, seconds of snoring and loudest snore of each minute. See SoundMeter.
    var floors: [Int]?
    var snoring: [Int]?
    var loudness: [Int]?
    var clips: [SnoreClip]?
    /// The app was closed during the night.
    var recovered: Bool?
    var soundIssue: SoundIssue?
}
enum SoundIssue: String, Codable { case denied, unavailable, storage }
struct Ledger: Codable {
    var alarms: [Occurrence] = []
    /// Unused since 0.5. Still written so that 0.4 can read this database.
    var retired: [Occurrence] = []
    var history: [String] = []
    var sleep: [Session] = []
    var escapeMonth = "", escapes = 0
    /// Nil until the first habit is made.
    var habits: [Habit]?
    var habitEntries: [HabitEntry]?
    /// Newest first. Nil until an alarm is finished or snoozed.
    var wakes: [WakeRecord]?
    var vacation: Vacation?
    /// The morning routine being done.
    var routine: RoutineRun?
    /// When routines were finished, newest first.
    var routinesDone: [Date]?
    /// Call inside the update that ends or moves `a`, with `a` as it was before.
    mutating func record(_ a: Occurrence,_ outcome: WakeRecord.Outcome,at now: Date = Date()) {
        wakes = WakeHistory.recording(a,outcome,at:now,in:wakes ?? [])
    }
}
enum Problem: String, LocalizedError {
    case database = "Cannot access alarm storage. Check free space."
    case denied = "Enable Alarm access in Settings before scheduling."
    case full = "iOS has no room for this alarm. Remove other alarms and retry."
    case partial = "One or more signals are missing. Retry or use another alarm."
    var errorDescription: String? { rawValue }
}

final class Database {
    private var handle: OpaquePointer?
    init() throws {
        let path = URL.documentsDirectory.appending(path:"Daybreak.sqlite").path
        guard sqlite3_open(path,&handle) == SQLITE_OK,
              sqlite3_exec(handle,"CREATE TABLE IF NOT EXISTS state_v1(id INTEGER PRIMARY KEY, payload TEXT NOT NULL)",nil,nil,nil) == SQLITE_OK else { throw Problem.database }
    }
    deinit { sqlite3_close(handle) }
    func read() throws -> Ledger {
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(handle,"SELECT payload FROM state_v1 WHERE id=1",-1,&stmt,nil) == SQLITE_OK else { throw Problem.database }
        let status = sqlite3_step(stmt)
        if status == SQLITE_DONE { return Ledger() }
        guard status == SQLITE_ROW, let text = sqlite3_column_text(stmt,0) else { throw Problem.database }
        return try JSONDecoder().decode(Ledger.self,from:Data(String(cString:text).utf8))
    }
    func save(_ state: Ledger) throws {
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        let data = try JSONEncoder().encode(state)
        guard sqlite3_prepare_v2(handle,"INSERT OR REPLACE INTO state_v1 VALUES(1,?)",-1,&stmt,nil) == SQLITE_OK else { throw Problem.database }
        try data.withUnsafeBytes { (ptr: UnsafeRawBufferPointer) in
            guard sqlite3_bind_text(stmt,1,ptr.baseAddress?.assumingMemoryBound(to:CChar.self),Int32(data.count),unsafeBitCast(-1, to: sqlite3_destructor_type.self)) == SQLITE_OK,
                  sqlite3_step(stmt) == SQLITE_DONE else { throw Problem.database }
        }
    }
}

@MainActor final class AlarmStore: ObservableObject {
    static let shared = AlarmStore()
    @Published var data = Ledger()
    @Published var active: UUID?
    @Published var completed = false
    /// The habit whose alarm was just ended and that is being done now.
    @Published var doing: HabitEntry?
    @Published var message: String?
    @Published var busy = false
    /// True from a change until iOS was asked what it registered. Nothing is called incomplete before that.
    @Published private var settling = false
    private var syncs = 0 // Syncs waiting or under way.
    @Published var registered = Set<UUID>()
    /// Deleted a moment ago. Their alerts are already cancelled, so undoing registers them again.
    @Published private(set) var removed: [Rule] = []
    /// Simulator previews: no SQLite writes, no system alarms.
    var isolated = false
    private(set) var alerting = Set<UUID>()
    /// Alerts in the system that belong to no alarm. Reconciling should leave none.
    @Published private(set) var strays = 0
    #if targetEnvironment(simulator) || PHONE_TEST
    func limitForTesting(_ value: Int) { capacity = value }
    #endif
    /// Alerts chosen for registration by the last reconcile.
    private var wanted = Set<UUID>()
    /// Lowered when iOS refuses an alert. Starts over at each launch.
    private var capacity = Roster.ceiling
    private(set) var noticesUntil = Date.distantPast
    /// Set after a failed registration so a denied permission is not retried every second.
    private(set) var renewAfter = Date.distantPast
    private var db: Database?
    private var tail: Task<Void,Never>?
    private var reading = false, readAgain = false
    private var silencing = false
    /// When the user last stopped a system alert.
    private(set) var silenced = Date.distantPast
    /// False until the system's alerts were read once, so nothing is called missing too early.
    private var hasRead = false
    var current: Occurrence? { data.alarms.first { $0.id == active } }
    /// The occurrence the app is locked to, if any.
    var locked: Occurrence? { current.flatMap { $0.phase(at:Date()).isLocked ? $0 : nil } }
    private init() {
        do {
            let store = try Database()
            #if targetEnvironment(simulator) || PHONE_TEST
            // UI tests share one simulator, and some end with an alarm that is still ringing.
            if Hooks.environment["DAYBREAK_FRESH"] != nil {
                try store.save(Ledger())
                UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
            }
            #endif
            data = try store.read()
            db = store
        } catch { message = error.localizedDescription }
    }
    func update(_ change: (inout Ledger)->Void) throws {
        var next = data
        change(&next)
        if isolated { data = next; return }
        guard let db else { throw Problem.database }
        try db.save(next)
        data = next
        #if WIDGET_BUILD
        publishWidget(next)
        #endif
    }
    /// Runs one alarm operation at a time, in call order. A background exit and the resume after it cannot interleave.
    private func serial(_ work: @escaping @MainActor () async -> Void) async {
        let previous = tail
        let task = Task { await previous?.value; await work() }
        tail = task
        await task.value
    }
    func select(_ id: String) {
        guard active == nil else { return }
        if let id = UUID(uuidString:id), let a = data.alarms.first(where: { $0.alertIDs.contains(id) }) { active = a.id }
    }
    func stopped(_ signal: String) async {
        Conductor.shared.start()
        tick() // A new day takes over here before its alert is looked up.
        select(signal)
        guard let a = locked, UUID(uuidString:signal).map(a.alertIDs.contains) == true else { return Conductor.shared.beat() }
        alerting.subtract(a.alertIDs) // It has just ended. The app rings on without waiting for the next reading.
        silenced = Date()
        Conductor.shared.beat()
        if UIApplication.shared.applicationState != .active { await depart(a.id,delay:20) }
    }
    /// Brings every alarm up to date: a new time zone, a day nobody answered, an unfinished day that must not hold back the next.
    private func maintain(_ now: Date) {
        var alarms: [Occurrence] = [], ended: [(Occurrence,String)] = [], changed = false
        for old in data.alarms {
            var a = old
            if let next = a.rezoned(at:now) { a = next; changed = true }
            if a.isMissed(at:now) {
                ended.append((a,"Missed")); changed = true
                guard let next = a.concluded(at:now) else { continue }
                a = next
            } else if let next = a.rolled(at:now) { ended.append((a,"Not finished")); a = next; changed = true }
            if let next = a.stocked(at:now) { a = next; changed = true }
            if let next = a.resting(pause(for:a.rule),at:now) { a = next; changed = true }
            alarms.append(a)
        }
        if data.vacation?.days.isOver(at:now) == true || data.routine?.isStale(at:now) == true {
            if data.routine?.isStale(at:now) == true { RoutineReminder.cancel() }
            do { try update { if $0.vacation?.days.isOver(at:now) == true { $0.vacation = nil }; if $0.routine?.isStale(at:now) == true { $0.routine = nil } } }
            catch { message = error.localizedDescription }
        }
        guard changed else { return }
        do {
            try update { ledger in
                ledger.alarms = alarms
                for (a,event) in ended { 
                    ledger.history.insert("\(now.formatted()) · \(event) · \(a.rule.name)",at:0)
                    if a.rule.habit == nil { ledger.record(a,.unfinished,at:now) }
                }
            }
        } catch { message = error.localizedDescription; return }
        if ended.contains(where:{$0.0.id == active}) { active = nil; noticesUntil = .distantPast }
        clearNotifications(ended.map(\.0.id))
        Task.immediate { await sync() }
    }
    func tick(_ now: Date = Date()) {
        maintain(now)
        if let a = current, a.phase(at:now) != .scheduled { return }
        let next = data.alarms.filter { $0.phase(at:now) != .scheduled }.min { $0.due < $1.due }?.id
        if active != next { active = next }
    }
    /// Reads the system's alerts soon. Calls during a read, or shortly after it, share the next one.
    func refresh() {
        guard !reading else { readAgain = true; return }
        reading = true
        Task {
            repeat {
                readAgain = false
                await reload()
                try? await Task.sleep(for:.milliseconds(300))
            } while readAgain
            reading = false
        }
    }
    private func reload() async {
        guard !isolated else { return }
        Pulse.count("read")
        let ready = !busy && syncs == 0
        defer { if ready && !busy && syncs == 0 && settling { settling = false } }
        do {
            let states = try await Offstage.states()
            guard !isolated else { return } // A preview began meanwhile.
            let ids = Set(states.keys), sounding = Set(states.filter { $0.value == .alerting }.keys)
            if registered != ids { registered = ids }
            let extra = ids.subtracting(Roster.owned(data.alarms,at:Date())).count
            if strays != extra { strays = extra }
            let changed = alerting != sounding || !hasRead
            alerting = sounding; hasRead = true
            if changed { Conductor.shared.beat() } else { tick() }
        } catch {
            if !registered.isEmpty { message = error.localizedDescription }
            registered = []; alerting = []
            tick()
        }
    }
    /// True when an alert that should be registered is not.
    func isIncomplete(_ a: Occurrence, now: Date) -> Bool {
        guard a.rule.enabled, a.due > now, !settling, hasRead || isolated else { return false }
        return !registered.contains(a.mainAlert(at:now)) || a.signals.contains { $0.date > now && wanted.contains($0.id) && !registered.contains($0.id) }
    }
    /// Makes the system match the ledger: strays go first, then the least important alerts if space is short, then new alerts are
    /// added in order of importance. Safe to repeat, and safe to interrupt at any point.
    private func reconcile(asking: Bool = false) async throws {
        guard !isolated, db != nil else { return }
        for _ in 0..<4 {
            let now = Date()
            var live = try await Offstage.states()
            let owned = Roster.owned(data.alarms,at:now)
            // A refusal here is found again next time, because the alert is still a stray.
            for (id,state) in live where !owned.contains(id) {
                if await Offstage.end(id,sounding:state == .alerting) { live[id] = nil }
            }
            // A weekly alert stays registered after its day is done, so its sound has to be ended separately.
            for a in data.alarms where !a.phase(at:now).isLocked && a.due.timeIntervalSince(now) > 5 {
                if let id = a.weekly, live[id] == .alerting { await Offstage.end(id,sounding:true) }
            }
            let ranked = Roster.ranked(data.alarms,at:now)
            guard !ranked.isEmpty else { wanted = []; return }
            if await !Offstage.isAuthorized() {
                guard asking, try await AlarmManager.shared.requestAuthorization() == .authorized else { throw Problem.denied }
            }
            let chosen = ranked.prefix(capacity)
            wanted = Set(chosen.map(\.signal.id))
            for alert in ranked.dropFirst(capacity) where live[alert.signal.id] == .scheduled {
                if await Offstage.end(alert.signal.id,sounding:false) { live[alert.signal.id] = nil }
            }
            var refused = false, failure: Error?
            for alert in chosen where live[alert.signal.id] == nil && alert.signal.date > Date() {
                do { try await register(alert) }
                catch AlarmManager.AlarmError.maximumLimitReached { refused = true; break }
                catch { failure = failure ?? error } // One bad alert must not cost the others.
            }
            guard refused else {
                if let failure { throw failure }
                return
            }
            // Fit within what the phone accepted and try again, giving up the lowest ranks.
            let room = try await Offstage.states().values.filter { $0 == .scheduled }.count
            capacity = max(1,min(capacity - 1,room))
        }
        await reload()
        if data.alarms.contains(where:{ $0.rule.enabled && $0.due > Date() && !registered.contains($0.mainAlert(at:Date())) }) { throw Problem.full }
    }
    /// Matches the system to the ledger without asking for permission.
    func sync() async {
        EveningReminder.plan()
        if !isolated { settling = true } // Until the next reading, a missing alert is only on its way.
        syncs += 1
        await serial { [self] in
            defer { syncs -= 1; refresh() }
            guard await Offstage.isAuthorized() else { return }
            do { try await reconcile() } catch { message = "\(error.localizedDescription) Check scheduled alerts and retry." }
        }
    }
    private static let weekdays: [Locale.Weekday] = [.sunday,.monday,.tuesday,.wednesday,.thursday,.friday,.saturday]
    private static var silence: AlertConfiguration.AlertSound {
        #if targetEnvironment(simulator)
        .default // The Home Screen of the simulator crashes on a sound file while an app is playing. An iPhone does not.
        #else
        .named("Silence.wav")
        #endif
    }
    private func register(_ alert: Roster.Alert) async throws {
        let a = alert.alarm, s = alert.signal
        let presentation = AlarmPresentation.Alert(title:"\(a.rule.label)",
            stopButton: AlarmButton(text:"Stop",textColor:.white,systemImageName:"stop.fill"),
            secondaryButton: AlarmButton(text:"Open Daybreak",textColor:.white,systemImageName:"sun.max.fill"),
            secondaryButtonBehavior:.custom)
        let attributes = AlarmAttributes(presentation:AlarmPresentation(alert:presentation), metadata:WakeMetadata(occurrence:a.id),tintColor:.dawn)
        let tone = a.rule.backupAfter > 0 && !alert.isPrimary ? Tones.loudest : a.rule.tone
        let schedule: Alarm.Schedule = alert.isWeekly
            ? .relative(.init(time:.init(hour:a.rule.hour,minute:a.rule.minute),repeats:.weekly(a.rule.weekdays.sorted().map { Self.weekdays[$0-1] }))) : .fixed(s.date)
        let config = AlarmManager.AlarmConfiguration.alarm(schedule:schedule,attributes:attributes,stopIntent:StopSignal(s.id),secondaryIntent:OpenMission(s.id),sound:alert.isSilent ? Self.silence : Tones.alert(tone))
        _ = try await AlarmManager.shared.schedule(id:s.id,configuration:config)
    }
    private func promptCheck(_ a: Occurrence) {
        guard !isolated, let when = a.checkAt, when > Date() else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            do {
                guard try await center.requestAuthorization(options:[.alert,.sound]) else {
                    message = "Wake Check prompt denied. A follow-up alarm is still set."
                    return
                }
                guard data.alarms.contains(where:{$0.id == a.id}) else { return }
                let content = UNMutableNotificationContent()
                content.title = "Are you awake?"
                content.body = "Confirm in Daybreak within \(Occurrence.checkWindow) seconds or the alarm rings again."
                content.sound = .default
                content.interruptionLevel = .timeSensitive
                try await center.add(UNNotificationRequest(identifier:a.id.uuidString,content:content,trigger:UNTimeIntervalNotificationTrigger(timeInterval:max(1,when.timeIntervalSinceNow),repeats:false)))
            } catch { message = error.localizedDescription }
        }
    }
    private func clearNotifications(_ ids: [UUID]) {
        guard !isolated, !ids.isEmpty else { return }
        let names = ids.flatMap { [$0.uuidString,Self.earlyNotice($0)] + Self.notices($0) }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers:names)
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers:names)
    }
    func repair() async {
        await serial { [self] in
            busy = true; settling = true
            defer { busy = false; refresh() }
            capacity = Roster.ceiling
            do { try await reconcile(asking:true) } catch { message = error.localizedDescription }
            data.alarms.forEach(promptCheck)
        }
    }
    /// `resolving` or an `outcome` marks the exits a ringing alarm allows. An outcome also goes into the wake-up history.
    func replace(_ old: Occurrence?, with new: Occurrence?, event: String) async {
        await replace(old,event:event) { _ in new }
    }
    /// `next` receives the stored alarm, which can be newer than the copy a view holds.
    private func replace(_ old: Occurrence?, event: String, resolving: Bool = false, outcome: WakeRecord.Outcome? = nil, next: @escaping (Occurrence?)->Occurrence?) async {
        await serial { [self] in
            let stored = old.flatMap { o in data.alarms.first { $0.id == o.id } }
            if old != nil && stored == nil { return }
            if !resolving, outcome == nil, let stored, stored.phase(at:Date()).isLocked {
                message = "This alarm is ringing. Finish it before making changes."
                return
            }
            busy = true; settling = true
            defer { busy = false; refresh(); EveningReminder.plan() }
            let fresh = next(stored), new = fresh.map { $0.resting(pause(for:$0.rule),at:Date()) ?? $0 }
            do {
                try update { ledger in
                    if let stored {
                        ledger.alarms.removeAll { $0.id == stored.id }
                        if let outcome, stored.rule.habit == nil { ledger.record(stored,outcome) }
                    }
                    if let new { ledger.alarms.append(new) }
                    ledger.history.insert("\(Date().formatted()) · \(event) · \(stored?.rule.name ?? new?.rule.name ?? "")",at:0)
                }
                if stored?.id == active { active = nil }
                if let stored { clearNotifications([stored.id]) }
                try await reconcile(asking:new != nil)
                if let new {
                    promptCheck(new)
                    if new.mission != .none || new.rule.routine != nil || (new.rule.earlyMinutes ?? 0) > 0 { offerReminders() }
                }
            } catch { message = "\(error.localizedDescription) Check scheduled alerts and retry." }
        }
    }
    /// Asks for the reminders used after leaving a mission. Never awaited by alarm work and never shown over a ringing alarm.
    private func offerReminders() {
        guard !isolated else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            guard await center.notificationSettings().authorizationStatus == .notDetermined else { return }
            // The AlarmKit prompt can still be closing.
            for _ in 0..<20 where UIApplication.shared.applicationState != .active { try? await Task.sleep(for:.milliseconds(250)) }
            guard UIApplication.shared.applicationState == .active, active == nil else { return }
            _ = try? await center.requestAuthorization(options:[.alert,.sound])
        }
    }
    func finish(_ a: Occurrence, escaped: Bool = false) async {
        guard active == a.id else { return }
        // Up before the alarm: the night ends here, not when it would have rung.
        if a.isEarly(Date()) { SleepTracker.shared.finishForAlarm() }
        await replace(a,event:escaped ? "Emergency Escape" : "Completed",outcome:escaped ? .escaped : .completed) { stored in
            let now = Date()
            return (escaped ? nil : stored?.followup(now:now)) ?? stored?.concluded(at:now)
        }
        guard active == nil else { return }
        // The routine starts right away, even if Daybreak still asks later whether the person is awake.
        if !escaped, !a.checking, !data.alarms.contains(where:{ $0.id == a.id && $0.phase(at:Date()).isLocked }) { startRoutine(a.rule) }
        guard !data.alarms.contains(where:{$0.id == a.id}) else { return }
        guard let habit = a.rule.habit, !a.checking else {
            if data.routine == nil { completed = true }
            if a.rule.habit == nil { WeatherModel.shared.gotUp() }
            return
        }
        let entry = HabitEntry(habit:habit,scheduled:a.due,state:escaped ? .gaveUp : .started)
        do { try update { $0.habitEntries = [entry] + ($0.habitEntries ?? []) } } catch { message = error.localizedDescription; return }
        if !escaped { doing = entry }
    }
    func snooze(_ a: Occurrence) async {
        guard a.snoozed(now:Date()) != nil else { return }
        await replace(a,event:"Snoozed",outcome:.snoozed) { $0?.snoozed(now:Date()) }
    }
    /// Opens the mission from the ringing screen. Persisted, so a relaunch returns to the mission.
    func engage(_ a: Occurrence) {
        guard let i = data.alarms.firstIndex(where:{$0.id == a.id}), data.alarms[i].engaged == nil else { return }
        Watcher.shared.touch()
        do { try update { $0.alarms[i].engaged = Date() } }
        catch { message = error.localizedDescription }
        Conductor.shared.beat()
    }
    func disengage(_ a: Occurrence) {
        guard let i = data.alarms.firstIndex(where:{$0.id == a.id}), let next = data.alarms[i].disengaged(at:Date()) else { return }
        do { try update { $0.alarms[i] = next } }
        catch { message = error.localizedDescription }
    }
    func passed(_ a: Occurrence) async {
        guard let i = data.alarms.firstIndex(where:{$0.id == a.id && $0.progress == a.progress && $0.stage == a.stage}) else { return }
        var changed = data.alarms[i]
        if changed.advance() { await finish(a) }
        else {
            do { try update { $0.alarms[i] = changed } }
            catch { message = error.localizedDescription }
        }
    }
}

// MARK: Enforcement while a mission is unfinished
extension AlarmStore {
    static func notices(_ id: UUID) -> [String] { Occurrence.noticeOffsets.indices.map { "\(id)-fallback-\($0)" } }

    /// Moves or refills backups. New alerts are registered before old ones are cancelled.
    func renew(_ id: UUID, net: TimeInterval?, margin: @escaping (Occurrence)->TimeInterval) async {
        await serial { [self] in
            guard let a = data.alarms.first(where:{$0.id == id}), let next = a.renewed(at:Date(),margin:margin(a),net:net) else { return }
            await apply(next)
        }
    }
    /// Moments before the alarm, while the app is awake. The silent alert is registered before the loud one is withdrawn.
    func takeOver(_ id: UUID) async {
        await serial { [self] in
            guard !isolated, let a = data.alarms.first(where:{$0.id == id}), let next = a.takenOver(at:Date()), let hush = next.hush else { return }
            do {
                try await register(.init(signal:hush,alarm:next,tier:.alarm,isPrimary:true,isSilent:true))
                try update { ledger in
                    guard let i = ledger.alarms.firstIndex(where:{$0.id == id}), ledger.alarms[i].due == next.due else { return }
                    ledger.alarms[i].hush = hush; ledger.alarms[i].signals = next.signals
                }
                try await reconcile()
            } catch { } // The loud alert is still registered.
            refresh()
        }
    }
    private func apply(_ next: Backups) async {
        do {
            try put(next.occurrence,keeping:next.withdrawn)
            try await reconcile()
            guard !next.withdrawn.isEmpty else { return refresh() }
            try put(next.occurrence)
            try await reconcile()
        } catch {
            renewAfter = Date().addingTimeInterval(Double(next.occurrence.rule.retrySeconds))
            message = "Backup registration failed. " + error.localizedDescription
        }
        refresh()
    }
    /// Only signals are written. Mission progress can change while registration is awaited.
    private func put(_ next: Occurrence, keeping: [Signal] = []) throws {
        try update { ledger in
            guard let i = ledger.alarms.firstIndex(where:{$0.id == next.id}) else { return }
            ledger.alarms[i].signals = next.signals + keeping
        }
    }
    /// The app went to the background with a mission unfinished.
    func depart(_ id: UUID, delay: TimeInterval = 10) async {
        await serial { [self] in
            guard let a = data.alarms.first(where:{$0.id == id}), let next = a.departed(at:Date(),delay:delay) else { return }
            postNotices(next,silently:Conductor.shared.isHeard)
            do {
                try update { ledger in
                    guard let i = ledger.alarms.firstIndex(where:{$0.id == id}) else { return }
                    ledger.alarms[i].signals = next.signals
                    ledger.alarms[i].departures = next.departures
                }
                try await reconcile()
            } catch { message = "Backup registration failed. " + error.localizedDescription }
            refresh()
        }
    }
    func comeBack(_ id: UUID) async {
        await serial { [self] in
            noticesUntil = .distantPast
            clearNotifications([id])
            guard let a = data.alarms.first(where:{$0.id == id}), let next = a.returned(at:Date()) else { return }
            await apply(next)
        }
    }
    /// Safe to call while the process is ending: requests are handed to the system without waiting.
    /// Without a sound while the app can be heard. If it stops, the loud backups of iOS follow.
    func postNotices(_ a: Occurrence, silently: Bool = false) {
        guard !isolated else { return }
        let now = Date()
        noticesUntil = now.addingTimeInterval(Occurrence.noticeOffsets.last ?? 0)
        for (name,offset) in zip(Self.notices(a.id),Occurrence.noticeOffsets) {
            let content = UNMutableNotificationContent()
            content.title = "\(a.rule.name) is not finished"
            content.body = a.mission == .none ? "Open Daybreak to end the alarm." : "Open Daybreak and complete \(a.mission.name) to stop the alarm."
            if !silently { content.sound = UNNotificationSound(named:UNNotificationSoundName(Tones.file(a.rule.tone))) }
            content.threadIdentifier = a.id.uuidString
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:name,content:content,trigger:UNTimeIntervalNotificationTrigger(timeInterval:offset,repeats:false)))
        }
    }
    /// Swiped away in the app switcher. iOS still rings, but Daybreak cannot ring on by itself.
    func postClosedNotice() {
        guard !isolated, data.alarms.contains(where:{ $0.rule.enabled && $0.due > Date() }) else { return }
        let content = UNMutableNotificationContent()
        content.title = "Daybreak was closed"
        content.body = "Open it again and leave it in the background, so your alarm can keep ringing until you are up."
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:"closed",content:content,trigger:UNTimeIntervalNotificationTrigger(timeInterval:2.5,repeats:false)))
    }
    func clearClosedNotice() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers:["closed"])
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers:["closed"])
    }
    /// The in-app ringer is audible, so the system alert for the same alarm can end.
    func silenceSystemAlert(_ a: Occurrence) {
        guard !silencing else { return }
        silencing = true
        // In the background the silent alert stays: it is the alarm screen of a locked iPhone.
        let ids = a.alertIDs.intersection(alerting).subtracting(UIApplication.shared.applicationState == .background ? [a.hush?.id].compactMap { $0 } : [])
        guard !ids.isEmpty else { silencing = false; return }
        Pulse.count("silence")
        Task {
            for id in ids { await Offstage.end(id,sounding:true) }
            silencing = false
            refresh()
        }
    }
}

extension AlarmStore {
    func remove(_ alarms: [Occurrence]) async {
        for a in alarms { await replace(a,with:nil,event:"Deleted") }
        let gone = alarms.filter { a in !data.alarms.contains { $0.id == a.id } }.map(\.rule)
        guard !gone.isEmpty else { return }
        removed = gone
        Task {
            try? await Task.sleep(for:.seconds(4))
            if removed.map(\.id) == gone.map(\.id) { removed = [] }
        }
    }
    func restore() async {
        let rules = removed
        removed = []
        for rule in rules where !rule.quick { if let date = rule.next(after:Date()) { await replace(nil,with:Occurrence(rule,at:date),event:"Restored") } }
    }
    /// Straight to the mission instead of waiting for the snooze to end.
    func endSnooze(_ a: Occurrence) async {
        await replace(a,event:"Snooze ended",resolving:true) { stored in
            guard let stored, stored.snoozes > 0 else { return stored }
            var next = Occurrence(stored.rule,at:Date())
            next.snoozes = stored.snoozes; next.weekly = stored.weekly ?? next.weekly
            return next
        }
        tick()
    }
    func duplicate(_ a: Occurrence) {
        var rule = a.rule
        rule.id = UUID()
        rule.enabled = false
        var files = [(backgroundURL(a.rule.id),backgroundURL(rule.id))]
        for i in rule.steps.indices {
            let old = rule.steps[i].id; rule.steps[i].id = UUID()
            files.append((reference(old),reference(rule.steps[i].id)))
        }
        for (source,target) in files {
            if FileManager.default.fileExists(atPath:source.path) {
                do { try FileManager.default.copyItem(at:source,to:target) }
                catch { message = error.localizedDescription; return }
            }
        }
        let copy = Occurrence(rule,at:a.due)
        Task {await replace(nil,with:copy,event:"Duplicated")}
    }
}
