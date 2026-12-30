import SwiftUI
import AVFoundation
import CoreMotion
import UserNotifications
import WakeCore

/// Runs the current sleep session and sleep sounds. Lives outside the view so tab changes and alarms cannot lose it.
@MainActor final class SleepTracker: ObservableObject {
    static let shared = SleepTracker()
    @Published private(set) var recording = false
    @Published private(set) var playing: String?
    @Published private(set) var level = 0
    /// Set while a call or another app holds the audio of a recording or sleep sound.
    @Published private(set) var interrupted: Date?
    /// The accelerometer is running for the current session.
    @Published private(set) var feelsMovement = false
    static let canFeelMovement = CMMotionManager().isAccelerometerAvailable
    private let motion = CMMotionManager()
    private var meter = MovementMeter()
    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var minute = 0, peak = SleepAnalysis.missing
    private var store: AlarmStore { .shared }
    var current: Session? { store.data.sleep.first { $0.end == nil } }
    var usesAudio: Bool { recording || playing != nil }
    private init() {}

    func begin(audio: Bool, movement: Bool) async {
        guard current == nil else { return }
        var s = Session()
        do {
            if audio {
                guard await AVAudioApplication.requestRecordPermission() else { store.message = "Microphone permission denied"; return }
                stopSound()
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playAndRecord,options:[.defaultToSpeaker,.mixWithOthers]); try session.setActive(true)
                let file = s.id.uuidString + ".m4a"
                let rec = try AVAudioRecorder(url:URL.documentsDirectory.appending(path:file),settings:[AVFormatIDKey:kAudioFormatMPEG4AAC,AVSampleRateKey:16000,AVNumberOfChannelsKey:1])
                rec.isMeteringEnabled = true
                guard rec.record(forDuration:12*3600) else { store.message = "Recording failed"; return }
                recorder = rec; s.file = file; s.levels = []
            }
            let moves = movement && motion.isAccelerometerAvailable
            if moves { s.movement = [] }
            try store.update { $0.sleep.insert(s,at:0) }
            if recorder != nil || moves {
                minute = 0; peak = SleepAnalysis.missing; recording = recorder != nil
                if moves { startMovement(s.start) }
                let next = Timer(timeInterval:1,repeats:true) { _ in MainActor.assumeIsolated { SleepTracker.shared.sample() } }
                RunLoop.main.add(next,forMode:.common)
                timer = next
            }
            #if WIDGET_BUILD
            publishSleep(s)
            #endif
        } catch { stopSensors(); store.message = error.localizedDescription }
    }
    private func sample() {
        guard let s = current else { stopSensors(); return }
        if let recorder, interrupted == nil {
            if recorder.isRecording {
                recorder.updateMeters()
                level = SleepAnalysis.level(decibels:recorder.averagePower(forChannel:0))
            } else { stopRecorder() } // Movement carries on without sound.
        }
        guard recording || feelsMovement else { stopSensors(); return }
        let index = Int(Date().timeIntervalSince(s.start) / 60)
        if index != minute { flush(s.id); minute = index }
        if recording && interrupted == nil { peak = max(peak,level) }
    }
    /// Saves the finished minute. Minutes the app could not sample stay marked as missing.
    private func flush(_ id: UUID) {
        let value = peak, slot = minute, moved = meter.take()
        peak = SleepAnalysis.missing
        do {
            try store.update { ledger in
                guard let i = ledger.sleep.firstIndex(where:{$0.id == id}) else { return }
                func fill(_ list: inout [Int]?,_ value: Int) {
                    guard var minutes = list else { return }
                    while minutes.count < slot { minutes.append(SleepAnalysis.missing) }
                    if minutes.count == slot { minutes.append(value) }
                    list = minutes
                }
                fill(&ledger.sleep[i].levels,value)
                fill(&ledger.sleep[i].movement,moved)
                if value >= 50 { ledger.sleep[i].loudSeconds += 1 }
            }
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
        stopRecorder()
    }
    private func stopRecorder() {
        recorder?.stop(); recorder = nil
        recording = false; level = 0
        if playing == nil { interrupted = nil }
    }
    func interrupt() {
        guard usesAudio, interrupted == nil else { return }
        interrupted = Date(); level = 0
    }
    /// Stays interrupted if the audio is still taken. Opening the app tries again.
    func resume(sound: Bool = true) {
        guard interrupted != nil, (try? AVAudioSession.sharedInstance().setActive(true)) != nil else { return }
        interrupted = nil
        if recorder?.record() == false { stopRecorder() }
        if playing != nil, !sound || player?.play() != true { stopSound() }
    }
    func end() {
        guard let s = current else { return }
        if recording || feelsMovement { flush(s.id) }
        stopSensors()
        #if WIDGET_BUILD
        publishSleep(nil)
        #endif
        do {
            try store.update { ledger in
                if let i = ledger.sleep.firstIndex(where:{$0.id == s.id}) { ledger.sleep[i].end = Date() }
            }
        } catch { store.message = error.localizedDescription }
        if playing == nil { release() }
    }
    /// The alarm has priority. The ringer takes the audio session, so it is not released here.
    func finishForAlarm() {
        if playing != nil { stopSound() }
        if current != nil { end() }
    }
    func toggle(sound key: String) {
        let stop = playing == key
        stopSound()
        guard !stop, let url = Bundle.main.url(forResource:key,withExtension:"wav") else { if !recording { release() }; return }
        do {
            if !recording { try AVAudioSession.sharedInstance().setCategory(.playback) }
            let next = try AVAudioPlayer(contentsOf:url)
            next.numberOfLoops = -1
            if next.play() { player = next; playing = key }
        } catch { store.message = error.localizedDescription }
    }
    private func stopSound() {
        player?.stop(); player = nil; playing = nil
        if !recording { interrupted = nil }
    }
    private func release() {
        guard store.locked == nil else { return }
        Offstage.audio.async { try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation) }
    }
}

struct SleepView: View {
    @EnvironmentObject var store: AlarmStore
    @ObservedObject private var tracker = SleepTracker.shared
    @AppStorage("sleepAudio") private var audio = false
    @AppStorage("sleepMovement") private var movement = true
    @State private var bedtime = Calendar.current.date(bySettingHour:22,minute:30,second:0,of:Date()) ?? Date()
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    session.card()
                    SectionTitle("Sleep sounds")
                    HStack(spacing:8) {
                        noise("Noise","White noise","waveform",.indigo)
                        noise("Surf","Surf","water.waves",.blue)
                        noise("Breeze","Breeze","wind",.teal)
                    }
                    SectionTitle("Bedtime reminder")
                    VStack(spacing:12) {
                        DatePicker("Every day at",selection:$bedtime,displayedComponents:.hourAndMinute)
                        HStack(spacing:8) {
                            Button("Set reminder") { Task { await remind() } }.buttonStyle(Secondary())
                            Button("Remove") { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers:["bedtime"]); store.message = "Bedtime reminder removed" }.buttonStyle(Secondary())
                        }
                    }.card()
                    if let night = store.data.sleep.first(where:{$0.end != nil}) {
                        SectionTitle("Last session")
                        NavigationLink(value:night.id) { NightRow(session:night) }.buttonStyle(.plain)
                    }
                }.padding(.horizontal,16).padding(.bottom,24)
            }
            .background(LinearGradient(colors:[Color.indigo.opacity(0.3),.night],startPoint:.top,endPoint:.center).ignoresSafeArea())
            .navigationTitle("Sleep")
            .navigationDestination(for:UUID.self) { NightDetail(id:$0) }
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
                if tracker.recording {
                    ProgressView(value:Double(tracker.level),total:100).tint(.quiet).accessibilityLabel("Sound level")
                        .animation(.linear(duration:0.8),value:tracker.level)
                } else if s.file != nil || (s.movement != nil && !tracker.feelsMovement) {
                    Text(tracker.feelsMovement ? "Sound tracking stopped. Movement is still measured." : "Tracking stopped when the app closed. Time in bed is still counted.").font(.footnote).foregroundStyle(.secondary)
                }
                Button("End session") { tracker.end() }.buttonStyle(Primary())
            }
        } else {
            VStack(alignment:.leading,spacing:12) {
                HStack(spacing:12) {
                    Image(systemName:"moon.stars.fill").font(.title).foregroundStyle(.yellow)
                    VStack(alignment:.leading,spacing:2) {
                        Text("Ready for bed?").font(.headline)
                        Text("The session ends when your alarm rings.").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Toggle(isOn:$audio) {
                    Text("Sound").font(.subheadline.weight(.medium))
                    Text("Records on this iPhone").font(.footnote).foregroundStyle(.secondary)
                }
                Toggle(isOn:SleepTracker.canFeelMovement ? $movement : .constant(false)) {
                    Text("Movement").font(.subheadline.weight(.medium))
                    Text(SleepTracker.canFeelMovement ? "Place the phone on the mattress" : "No motion sensor on this device").font(.footnote).foregroundStyle(.secondary)
                }.disabled(!SleepTracker.canFeelMovement)
                Button("Start sleep session") { Task { await tracker.begin(audio:audio,movement:movement) } }.buttonStyle(Primary())
            }
        }
    }
    private var tracking: String {
        switch (tracker.recording,tracker.feelsMovement) {
        case (true,true): return "Tracking sound and movement"
        case (true,false): return "Tracking sound"
        case (false,true): return "Tracking movement"
        default: return "Tracking time in bed"
        }
    }
    private func noise(_ key:String,_ name:String,_ icon:String,_ color:Color) -> some View {
        Button { tracker.toggle(sound:key) } label: {
            VStack(spacing:10) {
                Image(systemName:tracker.playing == key ? "stop.circle.fill" : icon).font(.title2).frame(height:28)
                    .contentTransition(.symbolEffect(.replace))
                Text(name).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.75)
            }.frame(maxWidth:.infinity,minHeight:92)
            .background(LinearGradient(colors:[color.opacity(0.8),color.opacity(0.24)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:16))
            .foregroundStyle(.white)
        }.buttonStyle(.plain)
    }
    func remind() async {
        do {
            let center = UNUserNotificationCenter.current()
            guard try await center.requestAuthorization(options:[.alert,.sound]) else {store.message = "Notifications denied";return}
            let content = UNMutableNotificationContent();content.title = "Time to wind down";content.sound = .default
            let parts = Calendar.current.dateComponents([.hour,.minute],from:bedtime)
            try await center.add(UNNotificationRequest(identifier:"bedtime",content:content,trigger:UNCalendarNotificationTrigger(dateMatching:parts,repeats:true)))
            store.message = "Bedtime reminder scheduled"
        } catch {store.message = error.localizedDescription}
    }
}
