import AVFoundation
import SoundAnalysis
import WakeCore

/// Hears the room for a whole night. Nothing is kept but numbers and a few short clips.
/// `start` and `stop` belong on `Offstage.audio`. The engine delivers to `work`, and `lock` guards what others read.
final class SnoreListener: NSObject, SNResultsObserving, @unchecked Sendable {
    struct Report { var minute: SoundMeter.Minute; var clips: [SnoreClip]; var retired: [String]; var issue: SoundIssue? }
    struct Failure: LocalizedError { var errorDescription: String? { "The microphone is not available." } }
    static let rate = 16000
    private static let mono = AVAudioFormat(commonFormat:.pcmFormatFloat32,sampleRate:Double(rate),channels:1,interleaved:false)!
    private let session: UUID
    private let work = DispatchQueue(label:"daybreak.listener",qos:.utility)
    /// iOS can end the app when a classifier is created in the background, so this one is reused for every restart.
    private let classifier: SNClassifySoundRequest?
    private var engine: AVAudioEngine?

    private let lock = NSLock()
    private var meter = SoundMeter()
    private var heardAt = Date()
    private var latest = 0

    // Used on `work` only.
    private var ring = SoundRing(capacity:20*rate)
    private var energy = 0.0, filled = 0
    private var analyzer: SNAudioStreamAnalyzer?
    private var position: AVAudioFramePosition = 0
    private var kept: [SnoreClip], retired: [String] = []
    private var issue: SoundIssue?
    /// The loudest unchecked moment of the current minute.
    private var suspect: (clip: SnoreClip,samples: [Float])?
    /// The second at which the analyzer began. Guarded by `lock`.
    private var origin = 0

    /// Loads the classifier. Call it off the main thread, while the app is open.
    init(session: UUID,clips: [SnoreClip]) {
        self.session = session; kept = clips
        classifier = SnoreCheck.classifier()
        super.init()
        meter.classifies = classifier != nil
    }
    /// Seconds since the microphone last delivered anything, and how loud it was.
    var pulse: (silent: TimeInterval,level: Int) { lock.withLock { (Date().timeIntervalSince(heardAt),latest) } }

    /// Also restarts. After a route change or a reset of the media services an old engine never recovers, so each start builds a new one.
    func start() throws {
        stop()
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.playAndRecord,options:[.defaultToSpeaker,.mixWithOthers,.allowBluetoothA2DP])
        try? audio.setPrefersNoInterruptionsFromSystemAlerts(true)
        try? audio.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try audio.setActive(true)
        guard audio.isInputAvailable else { throw Failure() }
        let engine = AVAudioEngine(), input = engine.inputNode, format = input.outputFormat(forBus:0)
        guard format.sampleRate > 0, format.channelCount > 0, let converter = AVAudioConverter(from:format,to:Self.mono) else { throw Failure() }
        work.async { self.align() }
        input.installTap(onBus:0,bufferSize:AVAudioFrameCount(format.sampleRate/4),format:format) { [weak self] buffer,_ in
            guard let self, let part = Self.convert(buffer,with:converter) else { return }
            self.work.async { self.hear(part) }
        }
        engine.prepare()
        do { try engine.start() } catch { input.removeTap(onBus:0); throw error }
        self.engine = engine
        lock.withLock { heardAt = Date() }
    }
    func stop() {
        guard let engine else { return }
        engine.inputNode.removeTap(onBus:0)
        engine.stop()
        self.engine = nil
        work.async { self.analyzer?.removeAllRequests(); self.analyzer = nil }
    }
    private static func convert(_ buffer: AVAudioPCMBuffer,with converter: AVAudioConverter) -> AVAudioPCMBuffer? {
        let size = AVAudioFrameCount(Double(buffer.frameLength)*mono.sampleRate/buffer.format.sampleRate) + 64
        guard buffer.format == converter.inputFormat, let out = AVAudioPCMBuffer(pcmFormat:mono,frameCapacity:size) else { return nil }
        var given = false
        converter.convert(to:out,error:nil) { _,status in
            if given { status.pointee = .noDataNow; return nil }
            given = true
            status.pointee = .haveData
            return buffer
        }
        return out.frameLength > 0 ? out : nil
    }

    /// Starts on a whole second again after a gap, so that a second is always `rate` samples of the ring.
    private func align() {
        ring.append(repeatElement(Float(0),count:(Self.rate - ring.end % Self.rate) % Self.rate))
        energy = 0; filled = 0; position = 0
        analyzer = nil
        let begin = ring.end/Self.rate
        guard let classifier, lock.withLock({ origin = begin; return meter.classifies }) else { return }
        let next = SNAudioStreamAnalyzer(format:Self.mono)
        do { try next.add(classifier,withObserver:self); analyzer = next } catch { giveUp() }
    }
    private func hear(_ buffer: AVAudioPCMBuffer) {
        guard let data = buffer.floatChannelData?[0] else { return }
        let samples = UnsafeBufferPointer(start:data,count:Int(buffer.frameLength))
        var second = ring.end/Self.rate
        ring.append(samples)
        for value in samples {
            energy += Double(value*value); filled += 1
            guard filled == Self.rate else { continue }
            let decibels = 10*log10(max(1e-12,energy/Double(Self.rate)))
            lock.withLock {
                meter.hear(decibels,second:second)
                latest = SleepAnalysis.level(decibels:Float(decibels))
            }
            energy = 0; filled = 0; second += 1
        }
        lock.withLock { heardAt = Date() }
        analyzer?.analyze(buffer,atAudioFramePosition:position)
        position += AVAudioFramePosition(buffer.frameLength)
        if let peak = lock.withLock({ meter.settled(at:second) }) { keep(peak) }
    }
    private func keep(_ peak: SoundMeter.Peak) {
        let center = peak.second*Self.rate + Self.rate/2, rate = Double(Self.rate)
        let part = ring.slice(center - 5*Self.rate..<center + 5*Self.rate)
        guard !part.samples.isEmpty else { return }
        let length = Double(part.samples.count)/rate
        let clip = SnoreClip(file:SnoreFiles.name(),date:Date().addingTimeInterval(-Double(ring.end-center)/rate),decibels:peak.decibels,
            confidence:peak.confidence,offset:Double(center-part.start)/rate - length/2,length:length)
        if peak.confidence == 0 {
            if peak.decibels > suspect?.clip.decibels ?? -.infinity { suspect = (clip,part.samples) }
            return
        }
        let next = SnoreClip.kept(kept + [clip])
        guard next.contains(clip) else { return }
        guard SnoreFiles.write(part.samples,to:SnoreFiles.url(clip.file)) else { issue = .storage; return }
        retired += kept.filter { !next.contains($0) }.map(\.file)
        kept = next
    }
    /// Ends the minute. `retired` names files that can go once the new list is saved.
    func close(slot: Int,_ done: @escaping @Sendable (Report)->Void) {
        work.async { [self] in
            var minute = lock.withLock { meter.take() }
            if !lock.withLock({ meter.classifies }), minute.level >= 0 {
                // Without a loud moment there was no snoring worth a check. Otherwise the minute stays unknown.
                if let suspect {
                    if SnoreCheck.isAllowed, !SnoreCheck.store(suspect.clip,suspect.samples,session:session,slot:slot) { issue = .storage }
                } else { minute.snoring = 0 }
            }
            suspect = nil
            done(Report(minute:minute,clips:kept,retired:retired,issue:issue))
            retired = []
        }
    }

    func request(_ request: SNRequest,didProduce result: SNResult) {
        guard let window = SnoreCheck.window(result) else { return }
        lock.withLock { meter.classify(origin + window.seconds.lowerBound..<origin + window.seconds.upperBound,confidence:window.confidence) }
    }
    func request(_ request: SNRequest,didFailWithError error: Error) { giveUp() }
    /// iOS may refuse the classifier while the phone is locked. From here on loud moments are set aside and checked once the app is open.
    private func giveUp() {
        lock.withLock { meter.classifies = false }
        work.async { self.analyzer = nil }
    }
}

enum SnoreFiles {
    private static let prefix = "snore-"
    /// 70 MB have to be free.
    private static let reserve: Int64 = 70 << 20
    static func name() -> String { prefix + UUID().uuidString + ".m4a" }
    static func url(_ file: String) -> URL { URL.documentsDirectory.appending(path:file) }
    static func remove(_ files: [String]) { for file in files { try? FileManager.default.removeItem(at:url(file)) } }
    static var hasSpace: Bool {
        guard let values = try? URL.documentsDirectory.resourceValues(forKeys:[.volumeAvailableCapacityForImportantUsageKey]),
              let free = values.volumeAvailableCapacityForImportantUsage else { return true }
        return free >= reserve
    }
    /// Removes clips that belong to no night, left behind when the app was closed between two saves.
    static func sweep(keeping files: Set<String>) {
        let found = (try? FileManager.default.contentsOfDirectory(atPath:URL.documentsDirectory.path)) ?? []
        remove(found.filter { $0.hasPrefix(prefix) && !files.contains($0) })
    }
    static func write(_ samples: [Float],to url: URL) -> Bool {
        guard hasSpace, let format = AVAudioFormat(standardFormatWithSampleRate:Double(SnoreListener.rate),channels:1),
              let buffer = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:AVAudioFrameCount(samples.count)), let data = buffer.floatChannelData?[0] else { return false }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        for (i,value) in samples.enumerated() { data[i] = value }
        do {
            try AVAudioFile(forWriting:url,settings:[AVFormatIDKey:kAudioFormatMPEG4AAC,AVSampleRateKey:SnoreListener.rate,AVNumberOfChannelsKey:1,AVEncoderBitRateKey:32000]).write(from:buffer)
            var values = URLResourceValues(), target = url
            values.isExcludedFromBackup = true
            try? target.setResourceValues(values)
            return true
        } catch { try? FileManager.default.removeItem(at:url); return false }
    }
}

/// Loud moments that could not be classified during the night. At most ten seconds of a minute wait in the caches folder until the app
/// is open. Confirmed snoring can become a clip, everything else is deleted.
enum SnoreCheck {
    /// Off unless the person turns it on, because it keeps more of the room than the five clips.
    static let key = "sleepRecheck"
    static var isAllowed: Bool { UserDefaults.standard.bool(forKey:key) }
    struct Finding { var slot: Int; var seconds: Int; var clip: SnoreClip?; var sound: URL }
    private static let limit = 240
    private static var root: URL { URL.cachesDirectory.appending(path:"unchecked") }
    private static func folder(_ session: UUID) -> URL { root.appending(path:session.uuidString) }

    static func classifier() -> SNClassifySoundRequest? {
        guard let request = try? SNClassifySoundRequest(classifierIdentifier:.version1), request.knownClassifications.contains("snoring") else { return nil }
        request.windowDuration = CMTime(value:3,timescale:1)
        request.overlapFactor = 0
        return request
    }
    static func window(_ result: SNResult) -> (seconds: Range<Int>,confidence: Double)? {
        guard let result = result as? SNClassificationResult, let snoring = result.classification(forIdentifier:"snoring") else { return nil }
        let from = result.timeRange.start.seconds, to = from + result.timeRange.duration.seconds
        guard from.isFinite, to.isFinite, to > from else { return nil }
        let low = Int(from.rounded())
        return (low..<max(low + 1,Int(to.rounded())),snoring.confidence)
    }
    static func store(_ clip: SnoreClip,_ samples: [Float],session: UUID,slot: Int) -> Bool {
        let place = folder(session)
        try? FileManager.default.createDirectory(at:place,withIntermediateDirectories:true)
        guard waiting(session).count < limit, let data = try? JSONEncoder().encode(clip), SnoreFiles.write(samples,to:place.appending(path:"\(slot).m4a")) else { return false }
        return (try? data.write(to:place.appending(path:"\(slot).json"))) != nil
    }
    /// The notes that describe the waiting sounds.
    static func waiting(_ session: UUID) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at:folder(session),includingPropertiesForKeys:nil)) ?? []).filter { $0.pathExtension == "json" }
    }
    static func discard(_ session: UUID) { try? FileManager.default.removeItem(at:folder(session)) }
    static func sweep(keeping sessions: Set<String>) {
        for name in (try? FileManager.default.contentsOfDirectory(atPath:root.path)) ?? [] where !sessions.contains(name) {
            try? FileManager.default.removeItem(at:root.appending(path:name))
        }
    }
    static func remove(_ sound: URL) {
        try? FileManager.default.removeItem(at:sound)
        try? FileManager.default.removeItem(at:sound.deletingPathExtension().appendingPathExtension("json"))
    }

    private final class Windows: NSObject, SNResultsObserving {
        var found: [(seconds: Range<Int>,confidence: Double)] = [], failed = false
        func request(_ request: SNRequest,didProduce result: SNResult) { if let window = SnoreCheck.window(result) { found.append(window) } }
        func request(_ request: SNRequest,didFailWithError error: Error) { failed = true }
    }
    /// Takes a few seconds. Stops early when the classifier refuses, and what is left stays for the next time.
    static func run(_ session: UUID) -> [Finding] {
        guard let request = classifier() else { return [] }
        var findings: [Finding] = []
        for note in waiting(session) {
            let sound = note.deletingPathExtension().appendingPathExtension("m4a")
            guard let slot = Int(note.deletingPathExtension().lastPathComponent), let data = try? Data(contentsOf:note), var clip = try? JSONDecoder().decode(SnoreClip.self,from:data),
                  let analyzer = try? SNAudioFileAnalyzer(url:sound) else { remove(sound); continue }
            let windows = Windows()
            guard (try? analyzer.add(request,withObserver:windows)) != nil else { break }
            analyzer.analyze()
            if windows.failed { break }
            let snored = windows.found.filter { $0.confidence >= SoundMeter.confidence }
            // The sample stands for its minute.
            let seconds = min(60,Set(snored.flatMap { Array($0.seconds) }).count*6), peak = Int(clip.length/2 + clip.offset)
            let match = snored.filter { $0.seconds.contains(peak) }.map(\.confidence).max()
            if let match { clip.confidence = match }
            findings.append(Finding(slot:slot,seconds:seconds,clip:match == nil ? nil : clip,sound:sound))
        }
        return findings
    }
}
