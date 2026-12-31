import SwiftUI
import AVFoundation
import CoreMotion
import WakeCore

/// Runs the current sleep session and sleep sounds. Lives outside the view so tab changes and alarms cannot lose it.
/// State changes at once on the main actor. The audio follows in order on `Offstage.audio`, which can be slow.
@MainActor final class SleepTracker: ObservableObject {
    static let shared = SleepTracker()
    /// The microphone delivers sound, or is expected to in a moment.
    @Published private(set) var recording = false
    @Published private(set) var playing: String?
    @Published private(set) var level = 0
    /// Set while a call or another app holds the audio of a recording or sleep sound.
    @Published private(set) var interrupted: Date?
    /// The accelerometer is running for the current session.
    @Published private(set) var feelsMovement = false
    /// When the sleep sound will have faded out.
    @Published private(set) var soundEnds: Date?
    /// The night whose loud moments are being classified.
    @Published private(set) var checking: UUID?
    static let canFeelMovement = CMMotionManager().isAccelerometerAvailable
    private let motion = CMMotionManager()
    private var meter = MovementMeter()
    private var listener: SnoreListener?
    private var policy = RestartPolicy(), restarting = false
    private let player = SoundPlayer()
    /// The sound came with the session and leaves with it.
    private var together = false
    private var timer: Timer?, fader: Timer?
    private var minute = 0, starting = false
    private var store: AlarmStore { .shared }
    var current: Session? { store.data.sleep.first { $0.end == nil } }
    var usesAudio: Bool { recording || playing != nil }
    /// The session has a microphone, even if it is silent at the moment.
    var listens: Bool { listener != nil }
    /// A session with a sensor that nothing is feeding, because the app was closed.
    var isCutOff: Bool {
        guard let s = current, !starting else { return false }
        return (s.levels != nil || s.movement != nil) && listener == nil && !feelsMovement
    }
    private init() {
        let center = NotificationCenter.default
        // Interruptions arrive through `interrupt` and `resume`. The microphone needs neither of these: it is restarted when it goes silent.
        center.addObserver(forName:AVAudioSession.mediaServicesWereResetNotification,object:nil,queue:.main) { _ in
            MainActor.assumeIsolated { SleepTracker.shared.replay() }
        }
        center.addObserver(forName:AVAudioSession.routeChangeNotification,object:nil,queue:.main) { note in
            guard note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
            // Headphones ran out of power. The room should not hear the rest.
            MainActor.assumeIsolated { SleepTracker.shared.silence() }
        }
        center.addObserver(forName:UIApplication.didBecomeActiveNotification,object:nil,queue:.main) { _ in
            MainActor.assumeIsolated { SleepTracker.shared.check() }
        }
        Task { recover(); Bedtime.shared.start() }
    }

    // MARK: Session
    /// With the choices made on the sleep page.
    func begin() async {
        await begin(audio:UserDefaults.standard.bool(forKey:"sleepAudio"),movement:UserDefaults.standard.object(forKey:"sleepMovement") as? Bool ?? true)
    }
    /// A missing sensor or permission leaves the rest of the session as it is.
    func begin(audio: Bool, movement: Bool) async {
        guard current == nil, !starting, store.locked == nil else { return }
        starting = true
        defer { starting = false }
        var s = Session()
        var hears = false
        if audio {
            hears = await AVAudioApplication.requestRecordPermission()
            if hears { s.levels = []; s.floors = []; s.snoring = []; s.loudness = [] } else { s.soundIssue = .denied }
        }
        guard current == nil, store.locked == nil else { return }
        if movement && motion.isAccelerometerAvailable { s.movement = [] }
        s.start = Date()
        do { try store.update { $0.sleep.insert(s,at:0) } } catch { store.message = error.localizedDescription; return }
        await run(s)
        if SleepChoice.startsWithTracking, playing == nil, current?.id == s.id { play(SleepChoice.current); together = true }
        Bedtime.shared.refresh()
        #if WIDGET_BUILD
        publishSleep(s)
        #endif
        if s.soundIssue == .denied { store.message = "The microphone is off for Daybreak, so this night is tracked without sound." }
    }
    /// Picks a session up again after the app was closed. The time in between stays marked as missing.
    func proceed() async {
        guard isCutOff, !starting, let s = current, store.locked == nil else { return }
        starting = true
        defer { starting = false }
        await run(s)
    }
    private func run(_ s: Session) async {
        minute = Int(Date().timeIntervalSince(s.start)/60)
        if s.movement != nil, motion.isAccelerometerAvailable { startMovement(s.start) }
        if s.levels != nil {
            recording = true
            policy = RestartPolicy()
            let id = s.id, clips = s.clips ?? []
            let fresh = await Task.detached { SnoreListener(session:id,clips:clips) }.value
            // The session can end while the classifier loads.
            guard current?.id == id else { recording = false; return }
            listener = fresh
            restart()
        }
        guard listener != nil || feelsMovement else { return }
        let next = Timer(timeInterval:1,repeats:true) { _ in MainActor.assumeIsolated { SleepTracker.shared.sample() } }
        RunLoop.main.add(next,forMode:.common)
        timer?.invalidate(); timer = next
    }
    private func restart() {
        guard let listener, !restarting else { return }
        restarting = true
        let player = player
        Task {
            let heard = (try? await Offstage.sound { () -> Bool in try listener.start(); try? player.resume(); return true }) ?? false
            restarting = false
            guard self.listener === listener else { return Offstage.audio.async { listener.stop() } }
            if heard, interrupted != nil { interrupted = nil }
        }
    }
    private func sample() {
        guard let s = current, listener != nil || feelsMovement else { stopSensors(); return }
        let now = Date()
        if let listener {
            let pulse = listener.pulse
            if pulse.silent < 3 {
                if !recording { recording = true }
                if interrupted == nil { policy.reset() }
                if level != pulse.level { level = pulse.level }
            } else {
                if level != 0 { level = 0 }
                if policy.isDue(silentFor:pulse.silent,at:now) { restart() }
                // The ringer keeps the app awake for the other sensor until the microphone is back.
                if policy.isCoolingDown, interrupted == nil, recording { recording = false }
            }
        }
        if feelsMovement { store.wakeEarly(movement:Array((s.movement ?? []).suffix(3)) + [meter.seconds],at:now) }
        let index = Int(now.timeIntervalSince(s.start)/60)
        if index != minute { flush(s.id); minute = index }
    }
    /// Saves the finished minute. Minutes the app could not sample stay marked as missing.
    private func flush(_ id: UUID) {
        let slot = minute, moved = feelsMovement ? meter.take() : SleepAnalysis.missing
        guard let listener else { return save(id,slot,moved,nil) }
        listener.close(slot:slot) { report in Task { @MainActor in SleepTracker.shared.save(id,slot,moved,report) } }
    }
    private func save(_ id: UUID,_ slot: Int,_ moved: Int,_ report: SnoreListener.Report?) {
        guard store.data.sleep.contains(where:{ $0.id == id }) else {
            // Deleted, or too short to keep.
            SnoreFiles.remove((report?.clips.map(\.file) ?? []) + (report?.retired ?? []))
            return SnoreCheck.discard(id)
        }
        do {
            try store.update { ledger in
                guard let i = ledger.sleep.firstIndex(where:{ $0.id == id }) else { return }
                func fill(_ list: inout [Int]?,_ value: Int) {
                    guard var minutes = list else { return }
                    while minutes.count < slot { minutes.append(SleepAnalysis.missing) }
                    if minutes.count == slot { minutes.append(value) }
                    list = minutes
                }
                fill(&ledger.sleep[i].movement,moved)
                guard let report else { return }
                fill(&ledger.sleep[i].levels,report.minute.level)
                fill(&ledger.sleep[i].floors,report.minute.floor)
                fill(&ledger.sleep[i].snoring,report.minute.snoring)
                fill(&ledger.sleep[i].loudness,report.minute.loudness)
                if report.minute.level >= 50 { ledger.sleep[i].loudSeconds += 1 }
                ledger.sleep[i].clips = report.clips
                let heard = ledger.sleep[i].levels?.contains(where:{ $0 >= 0 }) == true
                ledger.sleep[i].soundIssue = report.issue ?? (heard ? nil : .unavailable)
            }
            SnoreFiles.remove(report?.retired ?? [])
        } catch { store.message = error.localizedDescription }
    }
    private func startMovement(_ start: Date) {
        _ = meter.take()
        feelsMovement = true
        motion.accelerometerUpdateInterval = 0.2
        motion.startAccelerometerUpdates(to:.main) { data,_ in
            guard let a = data?.acceleration else { return }
            MainActor.assumeIsolated { SleepTracker.shared.meter.add(x:a.x,y:a.y,z:a.z,second:Int(Date().timeIntervalSince(start))) }
        }
    }
    private func stopSensors() {
        timer?.invalidate(); timer = nil
        if feelsMovement { motion.stopAccelerometerUpdates(); feelsMovement = false }
        if let listener { Offstage.audio.async { listener.stop() } }
        listener = nil
        recording = false; level = 0
        if playing == nil { interrupted = nil }
    }
    func end() {
        guard let s = current else { return }
        let cut = isCutOff, last = max(s.levels?.count ?? 0,s.movement?.count ?? 0)
        if listener != nil || feelsMovement { flush(s.id) }
        stopSensors()
        close(s,at:cut ? SleepRecovery.end(start:s.start,minutes:last,now:Date()) ?? Date() : Date(),recovered:cut)
        if together { stopSound() }
        #if WIDGET_BUILD
        publishSleep(nil)
        #endif
        Bedtime.shared.refresh()
        if playing == nil { release() }
        // The last minute is still being saved.
        Task { try? await Task.sleep(for:.seconds(2)); if UIApplication.shared.applicationState == .active { check() } }
    }
    /// The page asks before a session this short is ended, because it is not kept.
    static func isTooShort(_ s: Session,at now: Date = Date()) -> Bool { now.timeIntervalSince(s.start) < Double(SleepAnalysis.minimum*60) }
    private func close(_ s: Session,at end: Date,recovered: Bool) {
        let short = Self.isTooShort(s,at:end)
        do {
            try store.update { ledger in
                guard let i = ledger.sleep.firstIndex(where:{ $0.id == s.id }) else { return }
                if short { ledger.sleep.remove(at:i); return }
                ledger.sleep[i].end = end
                if recovered { ledger.sleep[i].recovered = true }
            }
            if short { SnoreFiles.remove((s.clips ?? []).map(\.file)); SnoreCheck.discard(s.id) }
        } catch { store.message = error.localizedDescription }
    }
    /// The soft sound before the alarm replaces a sleep sound. The night goes on being measured.
    func quieten() { if playing != nil { stopSound() } }
    /// The alarm has priority. The ringer takes the audio session, so it is not released here.
    func finishForAlarm() {
        if playing != nil { stopSound() }
        if current != nil { end() }
    }
    /// After a launch: marks a session that was cut off, closes it if its night is long over, and removes files nobody refers to.
    private func recover() {
        guard !store.isolated else { return }
        if isCutOff, let s = current {
            if let end = SleepRecovery.end(start:s.start,minutes:max(s.levels?.count ?? 0,s.movement?.count ?? 0),now:Date()) { close(s,at:end,recovered:true) }
            else { try? store.update { ledger in if let i = ledger.sleep.firstIndex(where:{ $0.id == s.id }) { ledger.sleep[i].recovered = true } } }
        }
        let clips = Set(store.data.sleep.flatMap { ($0.clips ?? []).map(\.file) })
        let recent = Set(store.data.sleep.filter(Self.isRecent).map(\.id.uuidString))
        Task.detached(priority:.utility) { SnoreFiles.sweep(keeping:clips); SnoreCheck.sweep(keeping:recent) }
    }
    /// A sound that could not be classified for days never will be.
    private static func isRecent(_ s: Session) -> Bool { (s.end ?? Date()).timeIntervalSinceNow > -3*86400 }
    static func isWaiting(_ s: Session) -> Bool { s.levels != nil && isRecent(s) && !SnoreCheck.waiting(s.id).isEmpty }
    /// Classifies what had to wait for the app to be open. The main actor only sees the result.
    func check() {
        guard checking == nil, store.locked == nil, !store.isolated,
              let s = store.data.sleep.first(where:{ $0.end != nil && Self.isWaiting($0) }) else { return }
        checking = s.id
        Task {
            let found = await Task.detached(priority:.utility) { SnoreCheck.run(s.id) }.value
            apply(found,to:s.id)
            checking = nil
            if !found.isEmpty { check() }
        }
    }
    private func apply(_ findings: [SnoreCheck.Finding],to id: UUID) {
        guard !findings.isEmpty, let s = store.data.sleep.first(where:{ $0.id == id }) else { return }
        let before = s.clips ?? [], next = SnoreClip.kept(before + findings.compactMap(\.clip)), added = Set(next.map(\.id)).subtracting(before.map(\.id))
        // Clips move first. If the app is closed before the save, the next launch removes them.
        for f in findings { if let clip = f.clip, added.contains(clip.id) { try? FileManager.default.copyItem(at:f.sound,to:SnoreFiles.url(clip.file)) } }
        do {
            try store.update { ledger in
                guard let i = ledger.sleep.firstIndex(where:{ $0.id == id }) else { return }
                for f in findings {
                    if ledger.sleep[i].snoring?.indices.contains(f.slot) == true { ledger.sleep[i].snoring?[f.slot] = f.seconds }
                    if let clip = f.clip, ledger.sleep[i].loudness?.indices.contains(f.slot) == true { ledger.sleep[i].loudness?[f.slot] = SleepAnalysis.loudness(decibels:clip.decibels) }
                }
                ledger.sleep[i].clips = next
            }
            SnoreFiles.remove(before.filter { !next.contains($0) }.map(\.file))
            findings.forEach { SnoreCheck.remove($0.sound) }
        } catch { store.message = error.localizedDescription }
    }

    // MARK: Interruptions
    func interrupt() {
        guard usesAudio, interrupted == nil else { return }
        interrupted = Date(); level = 0
        policy.hold(at:Date())
    }
    /// Stays interrupted if the audio is still taken. Opening the app tries again, and so does the microphone from time to time.
    func resume(sound: Bool = true) {
        guard let since = interrupted else { return }
        interrupted = nil
        policy.reset()
        if playing != nil, !sound { stopSound() }
        let listener = listener, player = player, plays = playing != nil
        guard listener != nil || plays else { return }
        Task {
            do {
                try await Offstage.sound { () -> Void in
                    if let listener { try listener.start() } else { try AVAudioSession.sharedInstance().setActive(true) }
                    if plays { try player.resume() }
                }
            } catch {
                guard usesAudio, interrupted == nil else { return }
                interrupted = since
                policy.hold(at:Date())
            }
        }
    }

    // MARK: Sleep sounds
    func toggle(sound key: String) {
        let stop = playing == key
        together = false
        if stop { stopSound(); if !recording { release() } } else { play(key) }
    }
    private func play(_ key: String) {
        guard store.locked == nil, LoopFile.exists(key) else { return }
        playing = key
        SleepChoice.remember(key)
        timerChanged()
        let player = player, volume = SleepChoice.level, alone = !recording
        Task {
            do { _ = try await Offstage.sound { try player.play(LoopFile.url(key),loops:true,volume:volume,alone:alone) } }
            catch {
                guard playing == key else { return }
                stopSound()
                store.message = error.localizedDescription
            }
        }
    }
    private func replay() { if let key = playing { play(key) } }
    private func silence() { if playing != nil { stopSound(); settle() } }
    func volumeChanged() {
        guard playing != nil else { return }
        let player = player, volume = SleepChoice.level
        Offstage.audio.async { player.fade(to:volume,over:0.1) }
    }
    /// Counts from now. The last seconds fade.
    func timerChanged() {
        fader?.invalidate(); fader = nil; soundEnds = nil
        guard playing != nil, SleepChoice.minutes > 0 else { return }
        let length = Double(SleepChoice.minutes*60), fade = 20.0
        soundEnds = Date().addingTimeInterval(length)
        // A fade already running from an earlier timer is undone.
        volumeChanged()
        let next = Timer(timeInterval:length - fade,repeats:false) { _ in MainActor.assumeIsolated { SleepTracker.shared.fadeOut(fade) } }
        RunLoop.main.add(next,forMode:.common)
        fader = next
    }
    private func fadeOut(_ seconds: TimeInterval) {
        let player = player
        Offstage.audio.async { player.fade(to:0,over:seconds) }
        let next = Timer(timeInterval:seconds,repeats:false) { _ in MainActor.assumeIsolated { SleepTracker.shared.silence() } }
        RunLoop.main.add(next,forMode:.common)
        fader = next
    }
    private func stopSound() {
        fader?.invalidate(); fader = nil; soundEnds = nil
        playing = nil; together = false
        if !recording { interrupted = nil }
        let player = player
        Offstage.audio.async { player.stop() }
    }
    /// With the sound gone the ringer may have to keep the app awake, so it looks again before anything is released.
    private func settle() {
        Conductor.shared.beat()
        if !usesAudio { release() }
    }
    /// In the background the silent track may already be playing in this session.
    private func release() {
        guard store.locked == nil, UIApplication.shared.applicationState != .background else { return }
        Offstage.audio.async { try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation) }
    }
}

struct SleepView: View {
    @EnvironmentObject var store: AlarmStore
    @ObservedObject private var tracker = SleepTracker.shared
    @AppStorage("sleepAudio") private var audio = false
    @AppStorage("sleepMovement") private var movement = true
    @AppStorage(SnoreCheck.key) private var recheck = false
    @State private var confirm = false
    @State private var denied = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    session.card()
                    SectionTitle("Sleep sounds")
                    SleepSoundsCard().card()
                    SectionTitle("Bedtime reminder")
                    BedtimeCard().card()
                    if let night = store.data.sleep.first(where:{$0.end != nil}) {
                        SectionTitle("Last night")
                        NavigationLink(value:night.id) { NightRow(session:night) }.buttonStyle(.plain)
                    }
                }.padding(.horizontal,16).padding(.bottom,24)
            }
            .background { ZStack(alignment:.top) { Color.night; Image("wall-night").resizable().scaledToFill().frame(height:420,alignment:.bottom).clipped().overlay(LinearGradient(colors:[.black.opacity(0.1),.night],startPoint:.top,endPoint:.bottom)) }.ignoresSafeArea().accessibilityHidden(true) }
            .toolbarColorScheme(.dark,for:.navigationBar,.tabBar)
            .navigationTitle("Sleep")
            .navigationDestination(for:UUID.self) { NightDetail(id:$0) }
            .confirmationDialog("End this session? Under \(SleepAnalysis.minimum) minutes it is not saved.",isPresented:$confirm,titleVisibility:.visible) {
                Button("End without saving",role:.destructive) { tracker.end() }
            }
            .task { tracker.check() }
            .task { denied = await Task.detached { AVAudioApplication.shared.recordPermission == .denied }.value }
        }
    }
    @ViewBuilder private var session: some View {
        if let s = tracker.current {
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    Label(tracking,systemImage:"moon.zzz.fill").font(.headline)
                    Spacer()
                    Text("Since \(s.start.formatted(date:.omitted,time:.shortened))").font(.footnote).foregroundStyle(.secondary)
                }
                Text(s.start,style:.timer).font(.system(size:46,weight:.bold,design:.rounded)).monospacedDigit()
                if let since = tracker.interrupted {
                    notice("Sound is paused since \(since.formatted(date:.omitted,time:.shortened)) by a call or another app.","phone.fill")
                } else if tracker.isCutOff {
                    notice("Daybreak was closed during this session. The missing time will be marked.","exclamationmark.triangle.fill")
                    Button("Continue tracking") { Task { await tracker.proceed() } }.buttonStyle(Secondary())
                } else if tracker.recording {
                    ProgressView(value:Double(tracker.level),total:100).tint(.quiet).accessibilityLabel("Sound level")
                        .animation(.linear(duration:0.8),value:tracker.level)
                } else if s.levels != nil {
                    notice(tracker.feelsMovement ? "No sound from the microphone. Movement is still measured." : "No sound from the microphone. Daybreak keeps trying.","mic.slash.fill")
                }
                if s.soundIssue == .storage { notice("Less than 70 MB free. Snoring clips are not saved.","internaldrive.fill") }
                if let a = smart { SmartRow(alarm:a,ready:tracker.feelsMovement) }
                Button("End session") { if SleepTracker.isTooShort(s) { confirm = true } else { tracker.end() } }.buttonStyle(Primary())
            }
        } else {
            VStack(alignment:.leading,spacing:12) {
                HStack(spacing:12) {
                    Drawing("sky-clearNight",58)
                    Text("Ready for bed?").font(.title3.bold())
                    Spacer()
                    Info("Sleep tracking","The session ends when your alarm rings. Leave the phone on the mattress and plugged in.")
                }
                Toggle(isOn:$audio) {
                    HStack(spacing:2) { RowLabel("Sound and snoring","mic.fill",.pink); Info("Sound and snoring","Listens on this iPhone. Keeps loudness and up to five clips of 10 seconds.") }.font(.subheadline.weight(.medium))
                }
                if audio && denied { MicrophoneAccess() }
                if audio {
                    Toggle(isOn:$recheck) {
                        HStack(spacing:2) { RowLabel("Check again in the morning","waveform.badge.magnifyingglass",.purple); Info("Check again in the morning","iOS may not detect snoring while the phone is locked. When that happens, this keeps up to 10 seconds of each loud minute on this iPhone. They are checked and deleted when you open Daybreak, or after 3 days.") }.font(.subheadline.weight(.medium))
                    }
                }
                Toggle(isOn:SleepTracker.canFeelMovement ? $movement : .constant(false)) {
                    RowLabel(SleepTracker.canFeelMovement ? "Movement" : "Movement (no sensor)","bed.double.fill",.indigo).font(.subheadline.weight(.medium))
                }.disabled(!SleepTracker.canFeelMovement)
                if let a = smart { SmartRow(alarm:a,ready:movement && SleepTracker.canFeelMovement) }
                Button("Start sleep session") { Task { await tracker.begin(audio:audio,movement:movement) } }.buttonStyle(Primary())
            }
        }
    }
    /// The next alarm, if it may start early.
    private var smart: Occurrence? {
        store.data.alarms.filter { $0.rule.enabled }.min { $0.due < $1.due }.flatMap { ($0.rule.earlyMinutes ?? 0) > 0 && $0.due.timeIntervalSinceNow < 86400 ? $0 : nil }
    }
    private func notice(_ text: String,_ icon: String) -> some View {
        Label(text,systemImage:icon).font(.footnote).foregroundStyle(.secondary)
    }
    private var tracking: String {
        switch (tracker.recording && tracker.interrupted == nil,tracker.feelsMovement) {
        case (true,true): return "Tracking sound and movement"
        case (true,false): return "Tracking sound"
        case (false,true): return "Tracking movement"
        default: return "Tracking time in bed"
        }
    }
}
/// Says from when the next alarm may start softly, or what is missing for it.
private struct SmartRow: View {
    let alarm: Occurrence, ready: Bool
    var body: some View {
        let from = alarm.due.addingTimeInterval(Double(-60*(alarm.rule.earlyMinutes ?? 0)))
        HStack(spacing:12) {
            Drawing("part-sun",34)
            VStack(alignment:.leading,spacing:1) {
                Text("Smart wake-up").font(.subheadline.weight(.semibold))
                Text(ready ? "\(from.formatted(date:.omitted,time:.shortened)) to \(alarm.due.formatted(date:.omitted,time:.shortened))" : "Needs movement").font(.footnote).foregroundStyle(ready ? Color.secondary : .gold)
            }
        }.accessibilityElement(children:.combine)
    }
}
struct MicrophoneAccess: View {
    @Environment(\.openURL) private var openURL
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            Text("The microphone is off for Daybreak. Turn it on to hear snoring.").font(.footnote).foregroundStyle(.secondary)
            Button("Open Settings") { if let url = URL(string:UIApplication.openSettingsURLString) { openURL(url) } }.buttonStyle(Secondary())
        }
    }
}
