import Foundation
import ActivityKit

struct SleepStatus: ActivityAttributes {
    struct ContentState: Codable, Hashable { var start: Date }
    var name: String
}
enum SharedStatus {
    static var defaults: UserDefaults? {
        let name = "group.com.adamghawanmeh.daybreak"
        guard FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:name) != nil else { return nil }
        return UserDefaults(suiteName:name)
    }
}
