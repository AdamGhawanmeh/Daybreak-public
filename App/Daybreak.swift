import SwiftUI
import CoreMotion
import AVFoundation
import WakeCore
import AlarmKit
import UserNotifications

@main struct Daybreak: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @StateObject private var store = AlarmStore.shared
    @Environment(\.scenePhase) var phase
    var body: some Scene {
        WindowGroup {
            Dashboard().environmentObject(store)
                .tint(.dawn)
                .task {
                    Conductor.shared.start()
                    #if targetEnvironment(simulator) || PHONE_TEST
                    await store.seedFromEnvironment()
                    #endif
                    for await _ in AlarmManager.shared.alarmUpdates { Pulse.count("update"); store.refresh() } // Beats when something changed.
                }
                .onChange(of:phase,initial:true) { _, p in Conductor.shared.move(to:p) }
        }
    }
}

/// Redraws its content on each clock tick. Keep it around the views that show time: a redraw every second above
/// a menu or picker rebuilds it while it is open, and taps are lost.
struct Ticking<Content: View>: View {
    @ObservedObject private var conductor = Conductor.shared
    @ViewBuilder let content: (Date)->Content
    var body: some View { content(conductor.now) }
}
extension Date {
    /// Unchanged for a whole minute, so views given this value are not redrawn every second.
    var minute: Date { Date(timeIntervalSinceReferenceDate:(timeIntervalSinceReferenceDate/60).rounded(.down)*60) }
}

struct Dashboard: View {
    @EnvironmentObject var store: AlarmStore
    @ObservedObject private var router = Router.shared
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var route: Route?
    @State private var tab = 0
    @State private var finished = false
    /// A screen for the screenshots of the simulator checks.
    @State private var sample = false
    @State private var welcoming = Onboarding.isDue
    @AppStorage(Look.key) private var look = Look.system
    /// Sleep and ringing stay dark, whatever was chosen.
    private var dark: Bool { store.active != nil || (tab == 1 && !welcoming) }
    var body: some View {
        ZStack {
            TabView(selection:$tab) {
                Ticking { Home(route:$route,now:$0.minute) }.tag(0).tabItem{Label("Alarm",systemImage:"alarm.fill")}
                SleepView().tag(1).tabItem{Label("Sleep",systemImage:"moon.stars.fill")}
                Ticking { TodayView(tab:$tab,now:$0.minute) }.tag(2).tabItem{Label("Today",systemImage:"sun.max.fill")}
                ReportPage().tag(3).tabItem{Label("Report",systemImage:"chart.bar.fill")}
                SettingsPage().tag(4).tabItem{Label("Settings",systemImage:"gearshape.fill")}
            }.disabled(store.active != nil || welcoming).accessibilityHidden(store.active != nil || store.doing != nil || store.data.routine != nil || finished || welcoming)
            .sheet(item:$route){ item in
                switch item {
                case .quick: Quick()
                case .timed(let minutes): Quick(minutes:minutes)
                case .add: Editor(old:nil)
                case .edit(let a): Editor(old:a)
                case .preview(let a): Ticking { Challenge(a:a,now:$0,preview:true) }
                case .newHabit: HabitEditor(old:nil)
                case .habit(let h): HabitDetail(id:h.id)
                case .vacation: VacationPage(old:store.data.vacation)
                }
            }
            if let a = store.current {
                Ticking { Challenge(a:a,now:$0) }.id(a.id).zIndex(1).accessibilityAddTraits(.isModal)
                    .transition(still ? .opacity : .opacity.combined(with:.scale(scale:1.04)))
            }
            if welcoming && store.active == nil {
                OnboardingView { Onboarding.close(); welcoming = false }.zIndex(1).accessibilityAddTraits(.isModal).transition(.opacity)
            }
            if let entry = store.doing, store.active == nil {
                HabitProgress(entry:entry).id(entry.id).zIndex(1).accessibilityAddTraits(.isModal).transition(.opacity)
            }
            if let run = store.data.routine, store.active == nil {
                Ticking { RoutineView(run:run,now:$0) }.id(run.id).zIndex(1).accessibilityAddTraits(.isModal).transition(.opacity)
            }
            // Shown after the alarm is already finished, so it cannot hold up the cancellation of its alerts.
            if finished && store.active == nil {
                VStack(spacing:18) {
                    Scenery("awake",height:280)
                    Text("Good morning!").font(.largeTitle.bold())
                    Text(store.data.routinesDone?.first.map { Date().timeIntervalSince($0) < 60 } == true ? "Routine complete" : "Alarm complete").font(.headline).foregroundStyle(.secondary)
                }.frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.night).zIndex(2)
                .contentShape(Rectangle()).onTapGesture { finished = false }
                .transition(.opacity).accessibilityElement(children:.combine)
            }
        }
        .animation(.smooth(duration:0.4),value:store.active).animation(.smooth(duration:0.35),value:finished).animation(.smooth(duration:0.35),value:welcoming).animation(.smooth(duration:0.35),value:store.doing).animation(.smooth(duration:0.35),value:store.data.routine?.id)
        .sensoryFeedback(.success,trigger:finished) { _,now in now }
        .task(id:finished) {
            guard finished else { return }
            try? await Task.sleep(for:.milliseconds(1700))
            finished = false
        }
        .onChange(of:dark,initial:true) { Look.apply(look,dark:dark) }.onChange(of:look) { Look.apply(look,dark:dark) }
        #if targetEnvironment(simulator) || PHONE_TEST
        .sheet(isPresented:$sample) { DemoScreen() }
        .task {
            if let demo = ProcessInfo.processInfo.environment["DAYBREAK_DEMO"] {
                try? await Task.sleep(for:.milliseconds(450))
                let first = store.demonstrate(demo)
                if ["math","memory","symbol","typing","tapping","pairs","puzzle","colours"].contains(demo) {route = .preview(first)}
                if demo == "missions" {route = .add; try? await Task.sleep(for:.milliseconds(900)); NotificationCenter.default.post(name:.init("demo"),object:nil)}
                if demo == "editor" {route = .edit(first)}
                if demo == "quick" {route = .quick}
                if demo == "vacation" {route = .vacation}
                if ["sleep","sounds"].contains(demo) {tab = 1}
                if demo == "settings" {tab = 4}
                if ["tones","step","walls","habit","score","steps","badges","backup","puzzle-step","done"].contains(demo) {sample = true}
                if ["report","wakes","month"].contains(demo) {tab = 3}
                if demo == "today" {tab = 2}
                Conductor.shared.beat()
            }
        }
        #endif
        .onChange(of:store.completed) { _, completed in
            if completed { tab = 2; finished = true; store.completed = false }
        }
        .onChange(of:store.data.alarms.isEmpty) { _,empty in if !empty && welcoming { Onboarding.close(); welcoming = false } }
        .onOpenURL { router.link = DeepLink($0) }
        .onChange(of:router.link,initial:true) { _, link in if let link { router.link = nil; follow(link) } }
        .onChange(of:store.active) { _, value in if value != nil { route = nil } }
        .alert("Daybreak",isPresented:Binding(get:{store.message != nil},set:{if !$0 {store.message = nil}})) { Button("OK"){} } message:{Text(store.message ?? "")}
    }
    private func follow(_ link: DeepLink) {
        guard store.active == nil, store.data.routine == nil, !welcoming else { return }
        switch link {
        case .alarms: tab = 0 // An open editor stays.
        case .add: tab = 0; route = Route.add
        case .sleep: route = nil; tab = 1
        case .quick(let minutes):
            tab = 0
            if let minutes { route = Route.timed(minutes) } else { route = Route.quick }
        }
    }
}
