import Foundation

/// Simulator only: writes once a second how often the app did what, and how long the main thread has not answered.
/// `scripts/lock.sh` collects the file. On a phone this does nothing.
enum Pulse {
    #if targetEnvironment(simulator) || PHONE_TEST
    private static let queue = DispatchQueue(label:"daybreak.pulse",qos:.userInteractive)
    private static let clock = DispatchSource.makeTimerSource(queue:queue)
    nonisolated(unsafe) private static var counts: [String:Int] = [:]
    nonisolated(unsafe) private static var asked: Date?

    static func count(_ name: String) { queue.async { counts[name,default:0] += 1 } }
    static func start() {
        let file = URL.cachesDirectory.appending(path:"pulse.txt")
        if !FileManager.default.fileExists(atPath:file.path) { try? Data().write(to:file) }
        guard let out = try? FileHandle(forWritingTo:file) else { return }
        _ = try? out.seekToEnd()
        clock.setEventHandler {
            let now = Date(), lag = asked.map { now.timeIntervalSince($0) } ?? 0
            let done = counts.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator:" ")
            counts = [:]
            try? out.write(contentsOf:Data("\(Int(now.timeIntervalSince1970)) lag=\(Int(lag)) \(done)\n".utf8))
            guard asked == nil else { return }
            asked = now
            DispatchQueue.main.async { queue.async { asked = nil } }
        }
        clock.schedule(deadline:.now() + 1,repeating:1)
        clock.resume()
    }
    #else
    static func count(_ name: String) {}
    static func start() {}
    #endif
}
