import AppIntents

// Compiled into the app and the widget extension. The system runs these in the app, where the work is done.

enum Screen: String, AppEnum {
    case alarms, sleep
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Screen"
    static let caseDisplayRepresentations: [Screen:DisplayRepresentation] = [.alarms:"Alarms",.sleep:"Sleep"]
}

struct OpenDaybreak: OpenIntent {
    static let title: LocalizedStringResource = "Open Daybreak"
    static let description = IntentDescription("Opens your alarms or the Sleep tab.")
    @Parameter(title:"Screen",default:.alarms) var target: Screen
    init() {}
    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await Router.shared.open(target)
        #endif
        return .result()
    }
}

struct SetSleepTracking: SetValueIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Set sleep tracking"
    static let description = IntentDescription("Starts or ends a sleep session.")
    static let supportedModes: IntentModes = [.background,.foreground(.dynamic)]
    @Parameter(title:"Tracking") var value: Bool
    init() {}
    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        // iOS does not let an app start the microphone from the background.
        if value, await SleepRemote.needsScreen, systemContext.currentMode.canContinueInForeground {
            try? await continueInForeground(alwaysConfirm:false)
        }
        try await SleepRemote.track(value)
        #endif
        return .result()
    }
}

struct PlaySleepSound: AudioPlaybackIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Play sleep sound"
    static let description = IntentDescription("Plays the sleep sound you used last.")
    init() {}
    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        try await SleepRemote.play()
        #endif
        return .result()
    }
}

struct PauseSleepSound: AudioPlaybackIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Pause sleep sound"
    static let description = IntentDescription("Stops the sleep sound. A sleep session continues.")
    init() {}
    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await SleepRemote.pause()
        #endif
        return .result()
    }
}
