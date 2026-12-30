import Foundation

/// Links that widgets, controls and the Home Screen quick action open.
public enum DeepLink: Equatable, Sendable {
    case alarms, add, sleep, quick(Int?)
    /// An unknown address is no link. Minutes outside 1...1439 are dropped and the quick alarm opens empty.
    public init?(_ url: URL) {
        guard url.scheme?.lowercased() == "daybreak" else { return nil }
        switch url.host {
        case "alarms": self = .alarms
        case "add": self = .add
        case "sleep": self = .sleep
        case "quick":
            let text = URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems?.first { $0.name == "minutes" }?.value
            self = .quick(text.flatMap { Int($0) }.flatMap { (1...1439).contains($0) ? $0 : nil })
        default: return nil
        }
    }
}
