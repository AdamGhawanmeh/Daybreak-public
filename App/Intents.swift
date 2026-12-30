import SwiftUI
import AppIntents
import AVFoundation
import Combine
import WakeCore

/// Holds a link until the dashboard can follow it. At a cold launch the link arrives before the first view.
@MainActor final class Router: ObservableObject {
    static let shared = Router()
    @Published var link: DeepLink?
    private init() {}
    func open(_ screen: Screen) { link = screen == .sleep ? .sleep : .alarms }
    /// The type of a Home Screen quick action is the link it opens.
    func open(_ item: UIApplicationShortcutItem) -> Bool {
        guard let next = URL(string:item.type).flatMap(DeepLink.init) else { return false }
        link = next
        return true
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey:Any]? = nil) -> Bool {
        SleepRemote.start()
        Bedtime.shared.start()
        #if WIDGET_BUILD
        Broadcast.shared.start()
        #endif
        return true
    }
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name:nil,sessionRole:session.role)
        if session.role == .windowApplication { configuration.delegateClass = SceneDelegate.self }
        return configuration
    }
}
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let item = options.shortcutItem { _ = Router.shared.open(item) }
    }
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool)->Void) {
        completionHandler(Router.shared.open(shortcutItem))
    }
}

enum Refusal: String, LocalizedError, CustomLocalizedStringResourceConvertible {
    case ringing = "An alarm is ringing. Finish it first."
    case tracking = "Sleep tracking could not start. Open Daybreak and try again."
    case sound = "The sleep sound could not start. Open Daybreak and try again."
    var errorDescription: String? { rawValue }
    var localizedStringResource: LocalizedStringResource { "\(rawValue)" }
}

/// What Siri, Shortcuts, Control Center and the Live Activity can do to sleep tracking and sleep sounds.
@MainActor enum SleepRemote {
    private static var tracker: SleepTracker { .shared }
    private static var store: AlarmStore { .shared }
    private static var memory: AnyCancellable?
    /// The playing sound, or the last one that played.
    static var sound: String { tracker.playing ?? UserDefaults.standard.string(forKey:"sleepSound") ?? "Noise" }
    static var soundName: String { SleepSound.named(sound).name }
    private static var wantsAudio: Bool { UserDefaults.standard.bool(forKey:"sleepAudio") }
    private static var inBackground: Bool { UIApplication.shared.applicationState == .background }
    static var needsScreen: Bool { tracker.current == nil && store.locked == nil && wantsAudio && inBackground }

    static func start() {
        guard memory == nil else { return }
        memory = tracker.$playing.sink { if let key = $0 { UserDefaults.standard.set(key,forKey:"sleepSound") } }
        let center = NotificationCenter.default
        center.addObserver(forName:AVAudioSession.interruptionNotification,object:nil,queue:.main) { note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap { AVAudioSession.InterruptionType(rawValue:$0) }
            let options = AVAudioSession.InterruptionOptions(rawValue:note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            MainActor.assumeIsolated {
                if type == .began { SleepTracker.shared.interrupt() }
                if type == .ended { SleepTracker.shared.resume(sound:options.contains(.shouldResume)) }
            }
        }
        // iOS does not promise a notice when an interruption ends.
        center.addObserver(forName:UIApplication.didBecomeActiveNotification,object:nil,queue:.main) { _ in
            MainActor.assumeIsolated { SleepTracker.shared.resume() }
        }
    }
    static func track(_ on: Bool) async throws {
        Conductor.shared.start()
        if on && tracker.current == nil {
            guard store.locked == nil else { throw Refusal.ringing }
            let audio = wantsAudio && !inBackground
            await tracker.begin(audio:audio,movement:UserDefaults.standard.object(forKey:"sleepMovement") as? Bool ?? true)
            guard tracker.current != nil else { throw Refusal.tracking }
            if wantsAudio && !audio { store.message = "This sleep session has no sound recording. Start it in Daybreak to record sound." }
        } else if !on { tracker.end() }
        await settle()
    }
    static func play() async throws {
        Conductor.shared.start()
        guard store.locked == nil else { throw Refusal.ringing }
        tracker.resume()
        if tracker.playing == nil { tracker.toggle(sound:sound) }
        await settle()
        guard tracker.playing != nil, tracker.interrupted == nil else { throw Refusal.sound }
    }
    static func pause() async {
        if let key = tracker.playing { tracker.toggle(sound:key) }
        await settle()
    }
    /// The system can suspend the app once an intent returns, so everything shown elsewhere is updated first.
    private static func settle() async {
        Conductor.shared.beat()
        #if WIDGET_BUILD
        await Broadcast.shared.settle()
        #endif
    }
}

struct DaybreakShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent:PlaySleepSound(),phrases:["Play \(.applicationName) sleep sound","Play my sleep sound in \(.applicationName)"],
            shortTitle:"Play sleep sound",systemImageName:"play.circle.fill")
        AppShortcut(intent:PauseSleepSound(),phrases:["Pause \(.applicationName) sleep sound","Pause my sleep sound in \(.applicationName)"],
            shortTitle:"Pause sleep sound",systemImageName:"pause.circle.fill")
    }
}
