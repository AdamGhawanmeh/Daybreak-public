import AlarmKit
import ActivityKit
import AVFoundation
import SwiftUI
import UniformTypeIdentifiers
import WakeCore

/// Alarm sounds: recorded and generated ones in the bundle, and the user's own files.
enum Tones {
    struct Tone: Identifiable, Hashable { let id: String; let name: String }
    struct Group: Identifiable { let id: String; let tones: [Tone]; var picture: String { "sound-"+id } }
    static let standard = "Pulse", loudest = "Beacon"
    /// Before the alarm: its own sound if that is a gentle one, otherwise birds.
    static func soft(_ id: String?) -> String { groups.first { $0.id == "Gentle" }?.tones.first { $0.id == id }?.id ?? "Birds" }
    static let groups = [
        Group(id:"Classic",tones:[.init(id:"Pulse",name:"Pulse"),.init(id:"Bell",name:"Bell"),.init(id:"Clock",name:"Old clock"),.init(id:"Digital",name:"Digital")]),
        Group(id:"Gentle",tones:[.init(id:"Harp",name:"Harp"),.init(id:"Birds",name:"Birds"),.init(id:"Chimes",name:"Chimes"),.init(id:"Windchime",name:"Wind chimes"),.init(id:"Glow",name:"Morning glow"),.init(id:"Prelude",name:"Piano prelude")]),
        Group(id:"Upbeat",tones:[.init(id:"Marimba",name:"Marimba"),.init(id:"March",name:"March"),.init(id:"Stroll",name:"Stroll"),.init(id:"Arcade",name:"Arcade")]),
        Group(id:"Loud",tones:[.init(id:"Beacon",name:"Beacon"),.init(id:"Siren",name:"Siren"),.init(id:"Buzzer",name:"Buzzer"),.init(id:"Rooster",name:"Rooster")])
    ]
    /// iOS looks for alert sounds that are not in the bundle here.
    private static let folder = URL.libraryDirectory.appending(path:"Sounds")
    static var own: [Tone] {
        ((try? FileManager.default.contentsOfDirectory(atPath:folder.path)) ?? []).filter { $0.hasPrefix("own-") && $0.hasSuffix(".wav") }.sorted()
            .map { file in let id = String(file.dropLast(4)); return Tone(id:id,name:String(id.dropFirst(4))) }
    }
    static func name(_ id: String?) -> String {
        guard let id else { return "System" }
        return groups.flatMap(\.tones).first { $0.id == id }?.name ?? (id.hasPrefix("own-") ? String(id.dropFirst(4)) : id)
    }
    static func url(_ id: String) -> URL? {
        let own = folder.appending(path:id + ".wav")
        if id.hasPrefix("own-"), FileManager.default.fileExists(atPath:own.path) { return own }
        return Bundle.main.url(forResource:id,withExtension:"wav") ?? Bundle.main.url(forResource:standard,withExtension:"wav")
    }
    /// The file name for alerts played by iOS. A deleted sound falls back to the standard one.
    static func file(_ id: String?) -> String { url(id ?? standard)?.lastPathComponent ?? standard + ".wav" }
    static func alert(_ id: String?) -> AlertConfiguration.AlertSound { id == nil ? .default : .named(file(id)) }

    /// iOS plays at most 30 seconds, so the first 29 are kept, as uncompressed audio it accepts.
    static func add(_ source: URL) throws -> String {
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let input = try AVAudioFile(forReading:source), format = input.processingFormat
        let title = source.deletingPathExtension().lastPathComponent.filter { $0.isLetter || $0.isNumber || " -_".contains($0) }.prefix(40)
        let id = "own-" + (title.isEmpty ? "Sound" : String(title)), target = folder.appending(path:id + ".wav")
        let settings: [String:Any] = [AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:format.sampleRate,AVNumberOfChannelsKey:format.channelCount,AVLinearPCMBitDepthKey:16,AVLinearPCMIsFloatKey:false]
        try? FileManager.default.removeItem(at:target)
        let output = try AVAudioFile(forWriting:target,settings:settings,commonFormat:format.commonFormat,interleaved:format.isInterleaved)
        var left = AVAudioFrameCount(min(Double(input.length),format.sampleRate*29))
        guard let buffer = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:16384), left > 0 else { throw CocoaError(.fileReadCorruptFile) }
        while left > 0 {
            try input.read(into:buffer,frameCount:min(left,16384))
            guard buffer.frameLength > 0 else { break }
            try output.write(from:buffer)
            left -= min(left,buffer.frameLength)
        }
        return id
    }
    /// The first free name, such as "Recording 2".
    static func newRecording() throws -> (id: String, url: URL) {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let taken = Set(own.map(\.id)), id = (1...).lazy.map { "own-Recording \($0)" }.first { !taken.contains($0) }!
        return (id,folder.appending(path:id + ".wav"))
    }
    static func remove(_ id: String) { try? FileManager.default.removeItem(at:folder.appending(path:id + ".wav")) }
}

/// Plays a sound at the alarm's volume while it is being chosen.
@MainActor final class Sampler: ObservableObject {
    @Published private(set) var playing: String?
    private var player: AVAudioPlayer?
    func toggle(_ id: String, volume: Double) {
        if playing == id { return stop() }
        guard AlarmStore.shared.locked == nil, let url = Tones.url(id) else { return }
        playing = id
        Task {
            let next = try? await Offstage.sound {
                try AVAudioSession.sharedInstance().setCategory(.playback,options:.duckOthers)
                try AVAudioSession.sharedInstance().setActive(true)
                let next = try AVAudioPlayer(contentsOf:url)
                next.numberOfLoops = -1; next.volume = Float(volume)
                next.play()
                return next
            }
            // Something else may have been tapped, or an alarm may have started.
            guard playing == id, AlarmStore.shared.locked == nil, let next else { next?.stop(); if playing == id { playing = nil }; return }
            player?.stop(); player = next
        }
    }
    func adjust(_ volume: Double) { player?.volume = Float(volume) }
    func stop() {
        guard playing != nil else { return }
        let old = player, quiet = !SleepTracker.shared.usesAudio && AlarmStore.shared.locked == nil
        player = nil; playing = nil
        Offstage.audio.async {
            old?.stop()
            if quiet { try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation) }
        }
    }
}

/// Records an alarm sound of up to 29 seconds, the longest iOS plays.
@MainActor final class Taper: ObservableObject {
    static let longest = 29.0
    @Published private(set) var began: Date?
    private var recorder: AVAudioRecorder?
    private var id = ""
    private var starting = false
    func start() async throws {
        guard began == nil, !starting, AlarmStore.shared.locked == nil, !SleepTracker.shared.usesAudio else { return }
        starting = true; defer { starting = false }
        guard await AVAudioApplication.requestRecordPermission() else { throw Problem.microphone }
        let target = try Tones.newRecording()
        let next = try await Offstage.sound {
            try AVAudioSession.sharedInstance().setCategory(.playAndRecord,options:.defaultToSpeaker)
            try AVAudioSession.sharedInstance().setActive(true)
            let next = try AVAudioRecorder(url:target.url,settings:[AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:44100,AVNumberOfChannelsKey:1,AVLinearPCMBitDepthKey:16,AVLinearPCMIsFloatKey:false])
            guard next.record(forDuration:Self.longest) else { throw Problem.microphone }
            return next
        }
        recorder = next; id = target.id; began = Date()
    }
    /// The finished sound, or nil when nothing was being recorded.
    func stop() async -> String? {
        guard began != nil, let old = recorder else { return nil }
        began = nil; recorder = nil
        let free = AlarmStore.shared.locked == nil
        _ = try? await Offstage.sound {
            old.stop()
            if free { try AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation) }
        }
        return id
    }
    enum Problem: LocalizedError { case microphone; var errorDescription: String? { "The microphone is not available. Check its permission in Settings." } }
}

struct SoundSettings: View {
    @Binding var rule: Rule
    @StateObject private var sampler = Sampler()
    @StateObject private var taper = Taper()
    @State private var own = Tones.own
    @State private var importing = false
    @State private var issue: String?
    var body: some View {
        Form {
            Section {
                HStack {
                    Image(systemName:"speaker.fill").foregroundStyle(.secondary)
                    Slider(value:$rule.volume,in:0.1...1) { Text("Volume") }.onChange(of:rule.volume) { _,value in sampler.adjust(value) }
                    Image(systemName:"speaker.wave.3.fill").foregroundStyle(.secondary)
                }
                Toggle(isOn:$rule.vibrate) { RowLabel("Vibration","iphone.radiowaves.left.and.right",.orange) }
                Picker(selection:$rule.gentleSeconds) {
                    Text("Off").tag(0)
                    ForEach(Rule.gentleDurations,id:\.self) { Text($0 < 60 ? "\($0) seconds" : $0 == 60 ? "1 minute" : "\($0/60) minutes").tag($0) }
                } label: { RowLabel("Gentle wake-up","sunrise.fill",.pink) }
            } header: { InfoHeader("Volume","Gentle wake-up raises the volume slowly. The system alert that appears when Daybreak is closed always plays at full volume.") }
            Section {
                Toggle(isOn:Binding(get:{ rule.backupAfter > 0 },set:{ rule.backupAfter = $0 ? Rule.backupDelay : 0 })) { RowLabel("Louder after \(Rule.backupDelay) seconds","speaker.wave.3.fill",.red) }
                Toggle(isOn:$rule.speakTime) { RowLabel("Say the time","clock.fill",.blue) }
                Toggle(isOn:$rule.speakLabel) { RowLabel("Say the label","quote.bubble.fill",.blue) }.disabled(rule.title.isEmpty)
            } header: { Text("Extra help") }
            Section("Your sounds") {
                ForEach(own) { row($0.id,$0.name,"sound-Own") }.onDelete { set in
                    for i in set { if rule.tone == own[i].id { rule.tone = Tones.standard }; Tones.remove(own[i].id) }
                    own = Tones.own
                }
                Button("Add an audio file",systemImage:"plus.circle.fill") { importing = true }
                Button {
                    sampler.stop()
                    if taper.began == nil { Task { do { try await taper.start() } catch { issue = error.localizedDescription } } } else { finishTape() }
                } label: {
                    if let began = taper.began {
                        HStack { Label("Stop recording",systemImage:"stop.circle.fill"); Spacer(); Text(timerInterval:began...began.addingTimeInterval(Taper.longest),countsDown:true).monospacedDigit() }
                    } else { Label("Record a sound",systemImage:"mic.circle.fill") }
                }
            }
            ForEach(Tones.groups) { group in Section(group.id) { ForEach(group.tones) { row($0.id,$0.name,group.picture) } } }
            Section { row(nil,"System alarm sound","part-phone") } header: { InfoHeader("iPhone","Daybreak plays \(Tones.name(Tones.standard)) instead while it is open.") }
        }
        .scrollContentBackground(.hidden).background(Color.night).navigationTitle("Sound")
        .onDisappear { sampler.stop(); if taper.began != nil { finishTape() } }
        .task(id:taper.began) {
            guard taper.began != nil else { return }
            try? await Task.sleep(for:.seconds(Taper.longest))
            if !Task.isCancelled { finishTape() }
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.audio]) { result in
            do { rule.tone = try Tones.add(result.get()); own = Tones.own } catch { issue = error.localizedDescription }
        }
        .alert("This sound cannot be used",isPresented:Binding(get:{ issue != nil },set:{ if !$0 { issue = nil } })) { Button("OK"){} } message:{ Text(issue ?? "") }
    }
    private func finishTape() { Task { if let id = await taper.stop() { rule.tone = id; own = Tones.own } } }
    private func row(_ id: String?,_ name: String,_ picture: String) -> some View {
        HStack {
            Button { rule.tone = id; if let id, sampler.playing != id { sampler.toggle(id,volume:rule.volume) } else if id == nil { sampler.stop() } } label: {
                HStack {
                    Drawing(picture,34)
                    Text(name).foregroundStyle(Color.primary)
                    Spacer()
                    if rule.tone == id { Image(systemName:"checkmark").fontWeight(.bold).foregroundStyle(Color.dawn) }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(rule.tone == id ? .isSelected : [])
            if let id { Button { sampler.toggle(id,volume:rule.volume) } label: { Image(systemName:sampler.playing == id ? "stop.circle.fill" : "play.circle.fill").font(.title2) }.buttonStyle(.borderless).accessibilityLabel(sampler.playing == id ? "Stop \(name)" : "Play \(name)") }
        }
    }
}
