import Foundation
import ActivityKit

struct SleepStatus: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var start: Date
        var alarm: Date?
        /// The sound that is playing, or the one the play button would start.
        var sound: String?
        var playing = false
        /// Set while a call or another app holds the audio.
        var paused: Date?
    }
    var name: String
}
enum SharedStatus {
    static let alarms = "alarms", sleeping = "sleeping"
    static let sleepControl = "com.adamghawanmeh.daybreak.control.sleep"
    static var defaults: UserDefaults? {
        let name = "group.com.adamghawanmeh.daybreak"
        guard FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:name) != nil else { return nil }
        return UserDefaults(suiteName:name)
    }
}
