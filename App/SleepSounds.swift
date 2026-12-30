import SwiftUI
import AVFoundation

/// A loop made by scripts/tones.py. The id is its file name.
struct SleepSound: Identifiable, Hashable {
    let id: String, name: String, icon: String
    struct Group: Identifiable { let id: String; let color: Color; let sounds: [SleepSound] }
    static let groups = [
        Group(id:"Water",color:.blue,sounds:[
            SleepSound(id:"Surf",name:"Surf",icon:"water.waves"),
            SleepSound(id:"Rain",name:"Rain",icon:"cloud.rain.fill"),
            SleepSound(id:"Roof",name:"Rain on a roof",icon:"house.fill"),
            SleepSound(id:"Stream",name:"Stream",icon:"drop.fill")]),
        Group(id:"Night",color:.teal,sounds:[
            SleepSound(id:"Breeze",name:"Breeze",icon:"wind"),
            SleepSound(id:"Fire",name:"Campfire",icon:"flame.fill"),
            SleepSound(id:"Crickets",name:"Crickets",icon:"leaf.fill")]),
        Group(id:"Machines",color:.gray,sounds:[
            SleepSound(id:"Fan",name:"Fan",icon:"fanblades.fill"),
            SleepSound(id:"Cabin",name:"Cabin",icon:"airplane")]),
        Group(id:"Noise",color:.indigo,sounds:[
            SleepSound(id:"Noise",name:"White noise",icon:"waveform"),
            SleepSound(id:"Pink",name:"Pink noise",icon:"waveform.path"),
            SleepSound(id:"Brown",name:"Brown noise",icon:"waveform.path.ecg")]),
        Group(id:"Slow",color:.purple,sounds:[
            SleepSound(id:"Heartbeat",name:"Heartbeat",icon:"heart.fill"),
            SleepSound(id:"Drone",name:"Soft drone",icon:"circle.hexagongrid.fill")])
    ]
    static func named(_ id: String) -> SleepSound { groups.flatMap(\.sounds).first { $0.id == id } ?? groups[3].sounds[0] }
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
    @State private var browsing = false
    var body: some View {
        let sound = SleepSound.named(tracker.playing ?? chosen)
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:12) {
                Button { tracker.toggle(sound:sound.id) } label: {
                    Image(systemName:tracker.playing == nil ? "play.fill" : "stop.fill").font(.title3).frame(width:46,height:46)
                        .background(.white.opacity(0.1),in:Circle()).contentTransition(.symbolEffect(.replace))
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
        let color = SleepSound.groups.first { $0.sounds.contains(sound) }?.color ?? .indigo, plays = tracker.playing == sound.id
        return Button { tracker.toggle(sound:sound.id) } label: {
            VStack(spacing:10) {
                Image(systemName:plays ? "stop.circle.fill" : sound.icon).font(.title2).frame(height:28).contentTransition(.symbolEffect(.replace))
                Text(sound.name).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.75)
            }.padding(.horizontal,6).frame(maxWidth:.infinity,minHeight:88)
            .background(LinearGradient(colors:[color.opacity(0.8),color.opacity(0.24)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:16))
            .foregroundStyle(.white)
        }.buttonStyle(.plain).accessibilityLabel(plays ? "Stop \(sound.name)" : "Play \(sound.name)")
    }
}
