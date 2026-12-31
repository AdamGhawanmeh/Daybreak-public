import SwiftUI
import CoreMotion
import Vision
import WakeCore

/// The lock screen for an occurrence. What it shows depends only on `Occurrence.phase(at:)`.
struct Challenge: View {
    let a: Occurrence
    let now: Date
    var preview = false
    @Environment(\.dismiss) var dismiss
    @Environment(\.accessibilityReduceMotion) private var still
    @EnvironmentObject var store: AlarmStore
    @State private var escape = false
    private var phase: WakePhase {
        if preview { return a.mission == .none ? .ringing : .mission }
        return a.phase(at:now)
    }
    private var step: String { "\(a.stage)-\(a.progress)" }
    var body: some View {
        ZStack {
            // A mission gets a plain background. The picture stays behind the clock.
            if phase == .mission || phase == .early { Color.calm.ignoresSafeArea().transition(.opacity) }
            else { AlarmBackground(id:a.rule.id,scene:a.rule.scene,dim:false,light:preview ? 0.8 : a.daylight(at:now)).transition(.opacity) }
            switch phase {
            case .checking,.scheduled: check.transition(.opacity)
            case .ringing: ringing.transition(still ? .opacity : .asymmetric(insertion:.opacity,removal:.move(edge:.leading).combined(with:.opacity)))
            case .gentle: gentle.transition(.opacity)
            case .mission,.early: mission.transition(still ? .opacity : .asymmetric(insertion:.move(edge:.trailing).combined(with:.opacity),removal:.opacity))
            }
        }
        .environment(\.colorScheme,.dark).foregroundStyle(.white)
        .animation(.smooth(duration:0.35),value:phase)
        .disabled(store.busy)
        .sheet(isPresented:$escape) { Escape(a:a) }
    }
    private var check: some View {
        VStack(spacing:14) {
            Scenery("awake",height:130)
            Label("Wake Up Check",systemImage:"bell.fill").font(.headline)
            Text("\(max(0,Int(ceil(a.due.timeIntervalSince(now)))))").font(.system(size:80,weight:.bold,design:.rounded)).monospacedDigit().contentTransition(.numericText(countsDown:true))
            Text("Are you awake?").multilineTextAlignment(.center)
            Button("Yes, I’m up!") { Task { await store.finish(a) } }.buttonStyle(Primary())
        }.padding(20).foregroundStyle(.black).background(.white,in:RoundedRectangle(cornerRadius:22,style:.continuous)).padding(24)
        .animation(.snappy,value:now)
    }
    /// A light moment before the alarm. Nothing has to be done yet.
    private var gentle: some View {
        VStack(spacing:0) {
            Spacer().frame(height:70)
            ClockText(date:now,size:88)
            Text("Good morning").font(.title.weight(.semibold)).padding(.top,4)
            Label(a.due.formatted(date:.omitted,time:.shortened),systemImage:"alarm.fill").font(.headline).padding(.horizontal,14).frame(height:34).background(.black.opacity(0.3),in:Capsule()).padding(.top,14)
                .accessibilityLabel("Your alarm rings at \(a.due.formatted(date:.omitted,time:.shortened))")
            Spacer()
            VStack(spacing:10) {
                Button(a.mission == .none ? "I’m up" : "Start mission") { if a.mission == .none { Task { await store.finish(a) } } else { store.engage(a) } }.buttonStyle(Primary())
                Button("Sleep until \(a.due.formatted(date:.omitted,time:.shortened))") { store.sleepOn(a) }.buttonStyle(Secondary())
            }
        }.shadow(color:.black.opacity(0.35),radius:7,y:1).padding(.horizontal,24).padding(.bottom,16)
    }
    private var ringing: some View {
        VStack(spacing:0) {
            Text(now.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.title3.weight(.semibold)).padding(.top,54)
            ClockText(date:now,size:104)
            Text(a.rule.label).font(.title3.weight(.semibold)).multilineTextAlignment(.center).opacity(0.85)
            if !a.rule.goal.isEmpty { Text(a.rule.goal).font(.title2.bold()).multilineTextAlignment(.center).padding(.top,14) }
            Spacer()
            if a.mission != .none {
                HStack(spacing:14) {
                    ForEach(Array(a.rule.missions.enumerated()),id:\.offset) { i,m in
                        VStack(spacing:6) {
                            Image(m.picture).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius:14,style:.continuous)).frame(maxWidth:a.rule.missions.count == 1 ? 96 : 72).accessibilityHidden(true)
                                .overlay(alignment:.topTrailing) { if i < a.stage { Image(systemName:"checkmark.circle.fill").symbolRenderingMode(.palette).foregroundStyle(.white,Color.leaf).font(.title3).padding(5) } }
                            Text(m.name).font(.footnote.weight(.semibold))
                        }
                    }
                }.lineLimit(1).minimumScaleFactor(0.6).padding(.bottom,22)
            }
            VStack(spacing:10) {
                if a.mission == .none {
                    Button(preview ? "Close" : a.rule.habit == nil ? "Dismiss" : "Start now") { if preview { dismiss() } else { Task { await store.finish(a) } } }.buttonStyle(Primary())
                } else {
                    if (a.departures ?? 0) > 0 { unfinished }
                    Button("Start mission") { store.engage(a) }.buttonStyle(Primary())
                }
                snooze
            }
        }.shadow(color:.black.opacity(0.35),radius:7,y:1).padding(.horizontal,24).padding(.bottom,16)
    }
    private var working: Bool { !preview && phase != .early }
    private var mission: some View {
        VStack(spacing:0) {
            header
            warning.frame(height:24).padding(.top,4)
            GeometryReader { area in
                ScrollView {
                    MissionStage(a:a,pass:passed).id(step).frame(maxWidth:.infinity,minHeight:area.size.height)
                        .transition(still ? .opacity : .asymmetric(insertion:.move(edge:.trailing).combined(with:.opacity),removal:.move(edge:.leading).combined(with:.opacity)))
                }.scrollBounceBehavior(.basedOnSize).scrollIndicators(.hidden)
            }
            smallSnooze.padding(.top,10)
        }
        .animation(.snappy(duration:0.32),value:step)
        .contentShape(Rectangle()).simultaneousGesture(TapGesture().onEnded { Watcher.shared.touch() })
        .padding(.horizontal,20).padding(.top,14).padding(.bottom,10)
        .overlay(alignment:.top) { if working { idle } }
    }
    /// One row: the way out, the round, the clock.
    private var header: some View {
        HStack(spacing:8) {
            Group {
                if preview { Button("Close") { dismiss() }.buttonStyle(Pill()) }
                else if phase == .early { Button("Later") { store.disengage(a) }.buttonStyle(Pill()) }
                else if a.step.map(EmergencyExit.isOffered) == true { Button("Emergency Escape") { escape = true }.buttonStyle(Pill()) }
            }.lineLimit(1).fixedSize().frame(maxWidth:.infinity,alignment:.leading)
            VStack(spacing:5) {
                if (a.step?.rounds ?? 1) > 1 {
                    Text("\(a.progress+1) / \(a.step?.rounds ?? 1)").font(.headline).monospacedDigit().contentTransition(.numericText()).accessibilityIdentifier("round")
                }
                if a.rule.missions.count > 1 {
                    HStack(spacing:4) { ForEach(0..<a.rule.missions.count,id:\.self) { n in Capsule().fill(n < a.stage ? Color.mint : n == a.stage ? .white : .white.opacity(0.2)).frame(width:14,height:4) } }
                        .accessibilityElement().accessibilityLabel("Mission \(a.stage+1) of \(a.rule.missions.count)")
                }
            }.fixedSize()
            ClockText(date:now,size:17).foregroundStyle(.secondary).fixedSize().frame(maxWidth:.infinity,alignment:.trailing)
        }.frame(height:36)
    }
    private var unfinished: some View {
        Label("Still ringing. Finish the mission to stop.",systemImage:"lock.fill")
            .font(.footnote.weight(.medium)).foregroundStyle(.white).frame(maxWidth:.infinity,alignment:.leading)
            .padding(.horizontal,14).padding(.vertical,10).background(Color.dawn.opacity(0.24),in:RoundedRectangle(cornerRadius:12))
            .accessibilityIdentifier("unfinished")
    }
    /// Keeps its height, so nothing jumps when it appears.
    @ViewBuilder private var warning: some View {
        let left = Watcher.shared.left(at:now)
        if working, left <= 10 {
            Text("Rings again in \(left) s").font(.footnote.weight(.semibold)).monospacedDigit().foregroundStyle(left <= 5 ? Color.dawn : .secondary)
        } else if working, (a.departures ?? 0) > 0 {
            Label("Still ringing. Finish the mission to stop.",systemImage:"lock.fill").font(.footnote.weight(.medium)).foregroundStyle(Color.dawn).lineLimit(1).minimumScaleFactor(0.7).accessibilityIdentifier("unfinished")
        } else { Color.clear }
    }
    /// A line along the top that runs out while nothing happens. At the end the alarm rings again.
    private var idle: some View {
        let left = Watcher.shared.left(at:now), limit = Watcher.shared.limit
        return GeometryReader { bar in
            Rectangle().fill(left <= 5 ? Color.dawn : .white.opacity(0.7)).frame(width:bar.size.width*Double(left)/Double(max(1,limit)))
        }.frame(height:3).animation(.linear(duration:1),value:left).accessibilityHidden(true)
    }
    private var snoozeTitle: String { "Snooze \(a.rule.snoozeMinutes) min" + (a.snoozesLeft.map { " · \($0) left" } ?? "") }
    /// Next to a mission it stays small. The task comes first.
    @ViewBuilder private var smallSnooze: some View {
        if working, a.snoozed(now:now) != nil { Button(snoozeTitle) { Task { await store.snooze(a) } }.buttonStyle(Pill()) }
    }
    @ViewBuilder private var snooze: some View {
        if !preview, phase != .early, a.snoozed(now:now) != nil {
            Button(snoozeTitle) { Task { await store.snooze(a) } }.buttonStyle(Secondary())
        }
    }
    private func passed() {
        if preview { dismiss(); return }
        Task {
            guard store.active == a.id else { return }
            await store.passed(a)
        }
    }
}

struct Pill: ButtonStyle {
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.font(.footnote.weight(.semibold)).padding(.horizontal,14).frame(height:36)
            .background(.white.opacity(configuration.isPressed ? 0.18 : 0.1),in:Capsule()).foregroundStyle(.white)
    }
}

/// One round. A new identity per round gives each its own question, input and sensors.
struct MissionStage: View {
    let a: Occurrence
    let pass: ()->Void
    var body: some View {
        if let step = a.step {
            switch step.mission {
            case .math: Arithmetic(level:step.level,pass:pass)
            case .symbol: SymbolQuiz(level:step.level,pass:pass)
            case .tapping: Tapper(level:step.level,pass:pass)
            case .pairs: Pairs(level:step.level,pass:pass)
            case .puzzle: Puzzler(step:step,pass:pass)
            case .colours: ColourQuiz(level:step.level,pass:pass)
            case .memory: GridMemory(level:step.level,pass:pass)
            case .typing: Typist(phrases:step.phrases,round:a.progress,seed:a.id,pass:pass)
            case .shake,.steps,.squat: Mover(step:step,pass:pass)
            case .barcode: CodeMission(codes:step.codes,pass:pass)
            case .hunt: HuntMission(step:step,pass:pass)
            case .photo: PhotoMission(id:step.id,pass:pass)
            case .beat: Beat(step:step,pass:pass)
            case .none: EmptyView()
            }
        }
    }
}

struct Typist: View {
    let phrase: String
    let pass: ()->Void
    @State private var input = ""
    @State private var solved = false
    @FocusState private var focused: Bool
    /// Every round gets another sentence, in an order that differs from day to day.
    init(phrases: [String], round: Int, seed: UUID, pass: @escaping ()->Void) {
        let all = phrases.isEmpty ? Phrases.packs[0].lines : phrases
        phrase = all[(Int(seed.uuid.0) + round) % all.count]
        self.pass = pass
    }
    /// Curly quotes come from the keyboard, not from the user. Capitals do not count: waking up is hard enough.
    private static func plain(_ text: String) -> [Character] {
        let straight = text.replacingOccurrences(of:"’",with:"'").replacingOccurrences(of:"“",with:"\"").replacingOccurrences(of:"”",with:"\"")
        return straight.map { Character($0.lowercased().count == 1 ? $0.lowercased() : String($0)) }
    }
    private var guide: AttributedString {
        let typed = Self.plain(input), wanted = Self.plain(phrase)
        var result = AttributedString()
        for (i,c) in phrase.enumerated() {
            var piece = AttributedString(String(c))
            if i < typed.count {
                let right = i < wanted.count && typed[i] == wanted[i]
                piece.foregroundColor = right ? .mint : .dawn
                if !right { piece.underlineStyle = .single }
            } else {
                piece.foregroundColor = .white.opacity(0.4)
                if i == typed.count { piece.backgroundColor = .white.opacity(0.22) } // The next letter.
            }
            result += piece
        }
        return result
    }
    var body: some View {
        VStack(spacing:22) {
            Spacer(minLength:0)
            // The letters go straight into the sentence. The field below it only listens to the keyboard.
            Text(guide).font(.system(size:34,weight:.bold,design:.rounded)).multilineTextAlignment(.leading).minimumScaleFactor(0.6).frame(maxWidth:.infinity,alignment:.leading).accessibilityLabel(phrase)
                .contentShape(Rectangle()).onTapGesture { focused = true }
                .background { TextField("Type the sentence",text:$input).focused($focused).autocorrectionDisabled().textInputAutocapitalization(.sentences).keyboardType(.asciiCapable)
                    .foregroundStyle(.clear).tint(.clear).allowsHitTesting(false).accessibilityIdentifier("sentence").opacity(0.02) }
            Text(solved ? "Great!" : "\(min(input.count,phrase.count)) / \(phrase.count)").font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(solved ? Color.mint : .secondary).contentTransition(.numericText())
            Spacer(minLength:0)
        }
        .disabled(solved).sensoryFeedback(.success,trigger:solved)
        .onAppear { focused = true }
        .onChange(of:input) { old,text in
            Watcher.shared.touch()
            // Typing means typing. A pasted sentence arrives all at once.
            if text.count > old.count + 3 { input = old; return }
            guard !solved, Self.plain(text) == Self.plain(phrase) else { return }
            solved = true
            Task { try? await Task.sleep(for:Pace.result); pass() }
        }
    }
}

/// Shaking, walking and squats: a goal counted by the motion sensors.
struct Mover: View {
    let step: Step
    let pass: ()->Void
    @StateObject private var motion = Motion()
    private var left: Int { max(0,step.count - motion.count) }
    private var hint: String {
        switch step.mission {
        case .shake: return "Shake your phone"
        case .steps: return "Walk with your phone"
        default: return "Hold your phone in front of you and squat"
        }
    }
    var body: some View {
        VStack(spacing:26) {
            Spacer(minLength:0)
            ZStack {
                Circle().stroke(step.mission.color.opacity(0.16),lineWidth:16)
                Circle().trim(from:0,to:Double(max(0,motion.count))/Double(max(1,step.count))).stroke(step.mission.color,style:StrokeStyle(lineWidth:16,lineCap:.round)).rotationEffect(.degrees(-90))
                VStack(spacing:4) {
                    Image(systemName:step.mission.symbol).font(.title).foregroundStyle(step.mission.color)
                    Text(String(left)).font(.system(size:76,weight:.bold,design:.rounded)).monospacedDigit().contentTransition(.numericText(countsDown:true)).accessibilityIdentifier("left")
                    Text("left").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                }
            }.frame(width:250,height:250).accessibilityElement(children:.combine)
            Text(motion.problem ?? motion.notice ?? hint).font(.title3.bold()).multilineTextAlignment(.center)
            Spacer(minLength:0)
        }
        .animation(.snappy(duration:0.25),value:motion.count).sensoryFeedback(.impact,trigger:motion.count)
        .onAppear { motion.start(step) }.onDisappear { motion.stop() }
        .sensoryFeedback(.warning,trigger:motion.notice) { _,now in now != nil }
        .onChange(of:motion.count) { old,count in
            if count > old { Watcher.shared.touch() }
            if count >= step.count { motion.stop(); Task { try? await Task.sleep(for:.milliseconds(500)); pass() } }
        }
    }
}

struct PhotoMission: View {
    let id: UUID
    let pass: ()->Void
    @State private var open = false
    @State private var note = ""
    var body: some View {
        VStack(spacing:16) {
            Text("Take this photo again").font(.title2.bold())
            if let image = UIImage(contentsOfFile:reference(id).path) {
                Image(uiImage:image).resizable().scaledToFill().frame(maxWidth:.infinity,maxHeight:380).clipShape(RoundedRectangle(cornerRadius:20,style:.continuous)).accessibilityLabel("Your reference photo")
            }
            if !note.isEmpty { Text(note).font(.subheadline.weight(.medium)).foregroundStyle(Color.dawn) }
            Button("Open camera") { Watcher.shared.touch(); open = true }.buttonStyle(Primary()).disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
        }
        .fullScreenCover(isPresented:$open) { Camera { image in
            open = false
            Watcher.shared.touch()
            guard let image else { return }
            Task {
                do { if try await resembles(image,reference:id) { pass() } else { note = "That does not match. Stand in the same place and try again." } }
                catch { note = error.localizedDescription }
            }
        }.ignoresSafeArea() }
        .movingCountsAsActivity()
    }
}

struct Escape: View {
    let a: Occurrence
    @EnvironmentObject var store: AlarmStore
    @State private var taps = 0
    @State private var typed = 0
    @State private var used = 0
    private static let lines = [
        ["I am awake now","I am getting up"],
        ["I am awake and I will set up my mission again","This was the exception and not my new habit","I am standing up right after this sentence"],
        ["I am awake, I am leaving my bed, and tonight I will choose a mission that I can finish at home","I skipped my mission again today, so tomorrow I will put my phone further away from my bed","Nobody made me set this alarm, I wanted to be up at this time and I still want it now"]
    ]
    private var month: String {
        let c = Calendar.current.dateComponents([.year,.month],from:Date())
        return "\(c.year ?? 0)-\(c.month ?? 0)"
    }
    var body: some View {
        let count = EmergencyExit.rounds(used:used), lines = Self.lines[EmergencyExit.length(used:used)]
        VStack(spacing:16) {
            Text("Emergency Escape").font(.title2.bold())
            if taps < EmergencyExit.taps {
                Image(systemName:"figure.run").font(.system(size:44)).foregroundStyle(Color.dawn).frame(width:96,height:96).background(Color.dawn.opacity(0.14),in:Circle())
                Text("This ends the alarm without the mission. Every use this month makes the next one longer.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button { taps += 1; Watcher.shared.touch() } label: { Text("Tap \(EmergencyExit.taps-taps) more times").contentTransition(.numericText(countsDown:true)) }.buttonStyle(Primary())
            } else {
                Text("Sentence \(min(typed+1,count)) of \(count)").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                Typist(phrases:lines,round:typed,seed:a.id) {
                    typed += 1
                    guard typed >= count else { return }
                    do {
                        try store.update { $0.escapeMonth = month; $0.escapes = used + 1 }
                        Task { await store.finish(a,escaped:true) }
                    } catch { store.message = error.localizedDescription }
                }.id(typed).disabled(store.busy || typed >= count)
            }
        }.padding(24).frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.night)
        .animation(.snappy(duration:0.2),value:taps).presentationDetents([.medium,.large])
        .onAppear { used = store.data.escapeMonth == month ? store.data.escapes : 0 }
    }
}

@MainActor final class Motion: ObservableObject {
    @Published private(set) var count = 0
    @Published private(set) var problem: String?
    /// What to change right now, such as walking on.
    @Published private(set) var notice: String?
    private let meter = CMPedometer(), sensor = CMMotionManager()
    private var shakes = ShakeCounter(level:0), squats = SquatCounter(), steps = StepCounter()
    /// The phone's own pedometer reports late but never misses a long walk. Whichever counted more is shown.
    private var walked = 0, lost = 0
    private var active = Date()
    private var watch: Task<Void,Never>?
    func start(_ step: Step) {
        switch step.mission {
        case .steps:
            guard sensor.isAccelerometerAvailable else { problem = "The motion sensor is unavailable"; return }
            encourage("Keep walking")
            sensor.accelerometerUpdateInterval = StepCounter.interval
            sensor.startAccelerometerUpdates(to:.main) { data,_ in
                guard let data else { return }
                let a = data.acceleration, time = data.timestamp
                MainActor.assumeIsolated {
                    switch self.steps.add(x:a.x,y:a.y,z:a.z,at:time) {
                    case .none: return
                    case .step: self.moved()
                    case .caught: self.lost += StepCounter.penalty; self.active = Date(); self.notice = "Shaking does not count. \(StepCounter.penalty) steps lost."
                    }
                    self.total()
                }
            }
            guard CMPedometer.isStepCountingAvailable() else { return }
            meter.startUpdates(from:Date()) { data,_ in
                guard let steps = data?.numberOfSteps.intValue else { return }
                Task { @MainActor in self.walked = steps; self.total() }
            }
        case .shake:
            guard sensor.isAccelerometerAvailable else { problem = "The motion sensor is unavailable"; return }
            shakes = ShakeCounter(level:step.level)
            encourage("Keep shaking")
            sensor.accelerometerUpdateInterval = 0.1
            sensor.startAccelerometerUpdates(to:.main) { data,_ in
                guard let data else { return }
                let a = data.acceleration, time = data.timestamp
                MainActor.assumeIsolated { if self.shakes.add(x:a.x,y:a.y,z:a.z,at:time) { self.moved(); self.count = self.shakes.count } }
            }
        default:
            guard sensor.isDeviceMotionAvailable else { problem = "The motion sensor is unavailable"; return }
            sensor.deviceMotionUpdateInterval = SquatCounter.interval
            sensor.startDeviceMotionUpdates(to:.main) { data,_ in
                guard let data else { return }
                // Acceleration along gravity, whichever way the phone is held.
                let a = data.userAcceleration, g = data.gravity, vertical = -(a.x*g.x + a.y*g.y + a.z*g.z), time = data.timestamp
                MainActor.assumeIsolated { if self.squats.add(vertical,at:time) { self.count = self.squats.count } }
            }
        }
    }
    private func total() { count = max(steps.count,walked - lost) }
    private func moved() { active = Date(); if notice != nil { notice = nil } }
    /// Says what to do after three seconds without progress.
    private func encourage(_ text: String) {
        active = Date()
        watch = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for:.milliseconds(500))
                if notice == nil, Date().timeIntervalSince(active) >= 3 { notice = text }
            }
        }
    }
    func stop() { watch?.cancel(); meter.stopUpdates(); sensor.stopDeviceMotionUpdates(); sensor.stopAccelerometerUpdates() }
}

/// Walking to another room is progress, but nothing is tapped on the way. A phone lying in bed does not move.
private struct MovingCounts: ViewModifier {
    @State private var sensor = CMMotionManager()
    func body(content: Content) -> some View {
        content.onAppear {
            guard sensor.isAccelerometerAvailable else { return }
            sensor.accelerometerUpdateInterval = 0.2
            var last: CMAcceleration?
            sensor.startAccelerometerUpdates(to:.main) { data,_ in
                guard let now = data?.acceleration else { return }
                if let last, abs(now.x-last.x) + abs(now.y-last.y) + abs(now.z-last.z) > 0.12 { MainActor.assumeIsolated { Watcher.shared.touch() } }
                last = now
            }
        }.onDisappear { sensor.stopAccelerometerUpdates() }
    }
}
extension View { func movingCountsAsActivity() -> some View { modifier(MovingCounts()) } }

func reference(_ id: UUID) -> URL { URL.documentsDirectory.appending(path:id.uuidString+".jpg") }
struct ReferencePhoto: View {
    let id: UUID
    @State private var open = false
    @State private var note = ""
    var body: some View {
        Button("Capture reference photo"){open = true}.disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
            .sheet(isPresented:$open){ Camera { image in
                open = false
                do {
                    if let data = image?.jpegData(compressionQuality:0.8) {
                        try data.write(to:reference(id),options:[.atomic,.completeFileProtection]); note = "Photo saved"
                    }
                } catch { note = error.localizedDescription }
            } }
        Text(note)
    }
}
struct Camera: UIViewControllerRepresentable {
    var receive: (UIImage?)->Void
    func makeCoordinator() -> Delegate { Delegate(receive) }
    func makeUIViewController(context:Context) -> UIImagePickerController {
        let p = UIImagePickerController(); p.sourceType = .camera; p.delegate = context.coordinator; return p
    }
    func updateUIViewController(_ controller:UIImagePickerController,context:Context){}
    class Delegate: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let receive: (UIImage?)->Void
        init(_ f:@escaping (UIImage?)->Void){receive = f}
        func imagePickerControllerDidCancel(_ picker:UIImagePickerController){receive(nil)}
        func imagePickerController(_ picker:UIImagePickerController,didFinishPickingMediaWithInfo info:[UIImagePickerController.InfoKey:Any]){ receive(info[.originalImage] as? UIImage) }
    }
}
/// Failed photo comparisons since the last match.
@MainActor private var photoFailures = 0
/// Compares two photos by what they show, not by their pixels. Only the centred square counts, so the format does not matter.
@MainActor func resembles(_ image: UIImage, reference id: UUID) async throws -> Bool {
    let path = reference(id).path, tolerance = PhotoMatch.tolerance(failures:photoFailures)
    let match = try await Task.detached {
        func features(_ image: UIImage?) throws -> VNFeaturePrintObservation? {
            guard let image, let whole = image.cgImage else { return nil }
            let side = min(whole.width,whole.height)
            guard let cg = whole.cropping(to:CGRect(x:(whole.width-side)/2,y:(whole.height-side)/2,width:side,height:side)) else { return nil }
            let request = VNGenerateImageFeaturePrintRequest()
            try VNImageRequestHandler(cgImage:cg,orientation:image.cgOrientation).perform([request])
            return request.results?.first as? VNFeaturePrintObservation
        }
        guard let saved = try features(UIImage(contentsOfFile:path)), let taken = try features(image) else { return false }
        var distance: Float = 0
        try saved.computeDistance(&distance,to:taken)
        return distance < tolerance
    }.value
    photoFailures = match ? 0 : photoFailures + 1
    return match
}
private extension UIImage {
    var cgOrientation: CGImagePropertyOrientation {
        switch imageOrientation {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }
}
