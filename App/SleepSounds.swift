import SwiftUI
import AVFoundation

/// A recorded loop, or noise made by scripts/tones.py. The id is its file name and that of its drawing.
struct SleepSound: Identifiable, Hashable {
    let id: String, name: String
    var picture: String { "sound-"+id }
    struct Group: Identifiable { let id: String; let sounds: [SleepSound] }
    static let groups = [
        Group(id:"Water",sounds:[SleepSound(id:"Surf",name:"Waves"),SleepSound(id:"Rain",name:"Rain"),SleepSound(id:"Roof",name:"Rain on a roof"),SleepSound(id:"Thunder",name:"Thunder"),SleepSound(id:"Stream",name:"Stream")]),
        Group(id:"Night",sounds:[SleepSound(id:"Breeze",name:"Breeze"),SleepSound(id:"Crickets",name:"Crickets"),SleepSound(id:"Fire",name:"Campfire"),SleepSound(id:"Purr",name:"Purring cat")]),
        Group(id:"Calm",sounds:[SleepSound(id:"Piano",name:"Piano"),SleepSound(id:"Bowl",name:"Singing bowl"),SleepSound(id:"Heartbeat",name:"Heartbeat"),SleepSound(id:"Drone",name:"Soft drone")]),
        Group(id:"Steady",sounds:[SleepSound(id:"Fan",name:"Fan"),SleepSound(id:"Cabin",name:"Plane cabin"),SleepSound(id:"Noise",name:"White noise"),SleepSound(id:"Pink",name:"Pink noise"),SleepSound(id:"Brown",name:"Brown noise")])
    ]
    static func named(_ id: String) -> SleepSound { groups.flatMap(\.sounds).first { $0.id == id } ?? SleepSound(id:"Noise",name:"White noise") }
}

/// What was chosen last. Also read by the widgets, Siri and the Live Activity.
enum SleepChoice {
    static let sound = "sleepSound", recent = "sleepRecent", volume = "sleepVolume", timer = "sleepTimer", together = "sleepSoundTogether"
    static let timers = Array(stride(from:10,through:120,by:10))
    private static var defaults: UserDefaults { .standard }
    static var current: String { defaults.string(forKey:sound) ?? "Noise" }
    static var level: Float { Float(defaults.object(forKey:volume) as? Double ?? 0.7) }
    /// Minutes until the sound fades out. 0 plays on.
    static var minutes: Int { min(120,max(0,defaults.object(forKey:timer) as? Int ?? 30)) }
    static var startsWithTracking: Bool { defaults.bool(forKey:together) }
    static func remember(_ id: String) {
        defaults.set(id,forKey:sound)
        let past = (defaults.stringArray(forKey:recent) ?? []).filter { $0 != id }
        defaults.set(Array(([id] + past).prefix(4)),forKey:recent)
    }
}

/// Recordings ship compressed, and compressed audio leaves a gap where it starts again. So each is unpacked before it first
/// plays. The file repeats itself after `length` seconds, which makes every stretch that long a seamless loop, wherever it is cut.
enum LoopFile {
    private static let margin = 0.25, folder = URL.cachesDirectory.appending(path:"Loops-1")
    private static func length(_ id: String) -> Double { id == "Piano" ? 300 : 90 }
    static func exists(_ id: String) -> Bool { ["m4a","wav"].contains { Bundle.main.url(forResource:id,withExtension:$0) != nil } }
    static func url(_ id: String) throws -> URL {
        guard let packed = Bundle.main.url(forResource:id,withExtension:"m4a") else {
            guard let plain = Bundle.main.url(forResource:id,withExtension:"wav") else { throw SoundPlayer.Failure() }
            return plain
        }
        let target = folder.appending(path:id + ".wav"), draft = folder.appending(path:id + ".part.wav")
        if FileManager.default.fileExists(atPath:target.path) { return target }
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        try? FileManager.default.removeItem(at:draft)
        try unpack(packed,to:draft,seconds:length(id))
        try FileManager.default.moveItem(at:draft,to:target)
        return target
    }
    /// The output is closed when this returns, which completes its header.
    private static func unpack(_ source: URL,to target: URL,seconds: Double) throws {
        let input = try AVAudioFile(forReading:source), format = input.processingFormat
        let settings: [String:Any] = [AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:format.sampleRate,AVNumberOfChannelsKey:format.channelCount,AVLinearPCMBitDepthKey:16,AVLinearPCMIsFloatKey:false]
        let output = try AVAudioFile(forWriting:target,settings:settings,commonFormat:format.commonFormat,interleaved:format.isInterleaved)
        guard let buffer = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:32768) else { throw SoundPlayer.Failure() }
        var left = AVAudioFrameCount((seconds*format.sampleRate).rounded())
        input.framePosition = AVAudioFramePosition(margin*format.sampleRate)
        while left > 0 {
            try input.read(into:buffer,frameCount:min(left,32768))
            guard buffer.frameLength > 0 else { throw SoundPlayer.Failure() }
            try output.write(from:buffer)
            left -= min(left,buffer.frameLength)
        }
    }
}

/// One looping sound or a clip. Every method belongs on `Offstage.audio`.
final class SoundPlayer: @unchecked Sendable {
    struct Failure: LocalizedError { var errorDescription: String? { "This sound cannot be played." } }
    private var player: AVAudioPlayer?
    /// `alone` is false while the microphone owns the session. Returns the length.
    @discardableResult func play(_ url: URL,loops: Bool,volume: Float,alone: Bool) throws -> TimeInterval {
        if alone { try AVAudioSession.sharedInstance().setCategory(.playback) }
        try AVAudioSession.sharedInstance().setActive(true)
        let next = try AVAudioPlayer(contentsOf:url)
        next.numberOfLoops = loops ? -1 : 0
        next.volume = loops ? 0 : volume
        guard next.play() else { throw Failure() }
        if loops { next.setVolume(volume,fadeDuration:1) }
        player?.stop()
        player = next
        return next.duration
    }
    func resume() throws { if let player, !player.isPlaying, !player.play() { throw Failure() } }
    func fade(to volume: Float,over seconds: TimeInterval) { player?.setVolume(volume,fadeDuration:seconds) }
    func stop() { player?.stop(); player = nil }
}

struct SleepSoundsCard: View {
    @ObservedObject private var tracker = SleepTracker.shared
    @AppStorage(SleepChoice.sound) private var chosen = "Noise"
    @AppStorage(SleepChoice.volume) private var volume = 0.7
    @AppStorage(SleepChoice.timer) private var timer = 30
    @AppStorage(SleepChoice.together) private var together = false
    @State private var browsing = AlarmStore.scene == "sounds"
    var body: some View {
        let sound = SleepSound.named(tracker.playing ?? chosen)
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:12) {
                Button { tracker.toggle(sound:sound.id) } label: {
                    Drawing(sound.picture,74).overlay {
                        Image(systemName:tracker.playing == nil ? "play.fill" : "stop.fill").font(.headline).foregroundStyle(.white).frame(width:36,height:36)
                            .background(.black.opacity(0.5),in:Circle()).contentTransition(.symbolEffect(.replace))
                    }
                }.buttonStyle(.plain).accessibilityLabel(tracker.playing == nil ? "Play \(sound.name)" : "Stop \(sound.name)")
                VStack(alignment:.leading,spacing:2) {
                    Text(sound.name).font(.headline)
                    status.font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Choose") { browsing = true }.font(.subheadline.weight(.semibold)).buttonStyle(.bordered)
            }
            HStack(spacing:10) {
                Image(systemName:"speaker.fill")
                Slider(value:$volume,in:0.05...1).accessibilityLabel("Sleep sound volume")
                    .onChange(of:volume) { _,_ in tracker.volumeChanged() }
                Image(systemName:"speaker.wave.3.fill")
            }.font(.footnote).foregroundStyle(.secondary)
            LabeledContent("Stop after") {
                Picker("Stop after",selection:$timer) {
                    Text("No timer").tag(0)
                    ForEach(SleepChoice.timers,id:\.self) { Text("\($0) min").tag($0) }
                }.pickerStyle(.menu).labelsHidden().onChange(of:timer) { _,_ in tracker.timerChanged() }
            }.font(.subheadline)
            Toggle("Start with sleep tracking",isOn:$together).font(.subheadline)
        }
        .sheet(isPresented:$browsing) { SoundLibrary().presentationDetents([.medium,.large]) }
    }
    @ViewBuilder private var status: some View {
        if tracker.playing == nil { Text(timer == 0 ? "Plays until you stop it" : "Fades out after \(timer) min") }
        else if tracker.interrupted != nil { Text("Paused by a call or another app") }
        else if let end = tracker.soundEnds { Text("Stops in \(end,style:.timer)") }
        else { Text("Playing") }
    }
}

struct SoundLibrary: View {
    @ObservedObject private var tracker = SleepTracker.shared
    @Environment(\.dismiss) private var dismiss
    /// Read once, so tiles do not move while sounds are tried out.
    @State private var recent = (UserDefaults.standard.stringArray(forKey:SleepChoice.recent) ?? []).map(SleepSound.named)
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    if !recent.isEmpty { section("Recently used",recent) }
                    ForEach(SleepSound.groups) { section($0.id,$0.sounds) }
                }.padding(.horizontal,16).padding(.bottom,24)
            }.background(Color.night).navigationTitle("Sleep sounds").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
    @ViewBuilder private func section(_ title: String,_ sounds: [SleepSound]) -> some View {
        SectionTitle(title)
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:3),spacing:8) { ForEach(sounds) { tile($0) } }
    }
    private func tile(_ sound: SleepSound) -> some View {
        let plays = tracker.playing == sound.id
        return Button { tracker.toggle(sound:sound.id) } label: {
            VStack(spacing:4) {
                Drawing(sound.picture).frame(maxWidth:.infinity).overlay { if plays { Image(systemName:"stop.fill").font(.headline).foregroundStyle(.white).frame(width:42,height:42).background(.black.opacity(0.55),in:Circle()) } }
                Text(sound.name).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(Color.primary)
            }.padding(8).background(Color.panel,in:RoundedRectangle(cornerRadius:18,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:18,style:.continuous).strokeBorder(plays ? Color.dawn : .clear,lineWidth:3)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(plays ? "Stop \(sound.name)" : "Play \(sound.name)")
    }
}
