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
            Color.night.ignoresSafeArea()
            AlarmBackground(id:a.rule.id)
            switch phase {
            case .checking,.scheduled: check.transition(.opacity)
            case .ringing: ringing.transition(still ? .opacity : .asymmetric(insertion:.opacity,removal:.move(edge:.leading).combined(with:.opacity)))
            case .mission: mission.transition(still ? .opacity : .asymmetric(insertion:.move(edge:.trailing).combined(with:.opacity),removal:.opacity))
            }
        }
        .animation(.smooth(duration:0.35),value:phase)
        .disabled(store.busy)
        .sheet(isPresented:$escape) { Escape(a:a) }
    }
    private var check: some View {
        VStack(spacing:16) {
            Label("Wake Up Check",systemImage:"bell.fill").font(.headline)
            Text("\(max(0,Int(ceil(a.due.timeIntervalSince(now)))))").font(.system(size:80,weight:.bold,design:.rounded)).monospacedDigit().contentTransition(.numericText(countsDown:true))
            Text("Confirm you’re awake before the next alarm.").multilineTextAlignment(.center)
            Button("Yes, I’m up!") { Task { await store.finish(a) } }.buttonStyle(Primary())
        }.padding(20).foregroundStyle(.black).background(.white,in:RoundedRectangle(cornerRadius:22,style:.continuous)).padding(24)
        .animation(.snappy,value:now)
    }
    private var ringing: some View {
        VStack(spacing:0) {
            Spacer()
            Image(systemName:"alarm.waves.left.and.right.fill").font(.system(size:52)).foregroundStyle(Color.dawn)
                .symbolEffect(.pulse,options:.repeating,isActive:!still).accessibilityHidden(true)
            ClockText(date:now,size:84).padding(.top,20)
            Text(a.rule.title).font(.title3.weight(.semibold)).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.top,2)
            if a.mission != .none {
                HStack(spacing:8) {
                    ForEach(Array(a.rule.missions.enumerated()),id:\.offset) { _,m in
                        Label(m.name,systemImage:m.symbol).font(.footnote.weight(.semibold)).padding(.horizontal,12).frame(height:34)
                            .background(m.color.opacity(0.18),in:Capsule()).foregroundStyle(m.color)
                    }
                }.lineLimit(1).minimumScaleFactor(0.6).padding(.top,22)
            }
            Spacer(); Spacer()
            VStack(spacing:10) {
                if a.mission == .none {
                    Button(preview ? "Close" : "Dismiss") { if preview { dismiss() } else { Task { await store.finish(a) } } }.buttonStyle(Primary())
                } else {
                    if (a.departures ?? 0) > 0 { unfinished }
                    Button("Start mission") { store.engage(a) }.buttonStyle(Primary())
                }
                snooze
            }
        }.padding(.horizontal,24).padding(.bottom,16)
    }
    private var mission: some View {
        VStack(spacing:14) {
            HStack(alignment:.center) {
                VStack(alignment:.leading,spacing:0) {
                    ClockText(date:now,size:30)
                    Text(a.rule.title).font(.footnote.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if preview { Button("Close") { dismiss() }.buttonStyle(Pill()) }
                else if a.mission.canEscape || (a.mission == .math && a.rule.level(at:a.stage) >= 6) {
                    Button("Emergency Escape") { escape = true }.buttonStyle(Pill())
                }
            }
            if !preview && (a.departures ?? 0) > 0 { unfinished }
            VStack(spacing:8) {
                HStack {
                    Label(a.mission.name,systemImage:a.mission.symbol).foregroundStyle(a.mission.color).id(a.stage).transition(.opacity)
                    if a.rule.missions.count > 1 {
                        Text("Mission \(a.stage+1) of \(a.rule.missions.count)").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(a.progress+1) / \(a.rule.rounds(at:a.stage))").monospacedDigit().contentTransition(.numericText()).accessibilityIdentifier("round")
                }.font(.headline)
                ProgressView(value:Double(a.progress),total:Double(max(1,a.rule.rounds(at:a.stage)))).tint(a.mission.color)
            }
            GeometryReader { area in
                ScrollView {
                    MissionStage(a:a,pass:passed).id(step).frame(maxWidth:.infinity,minHeight:area.size.height)
                        .transition(still ? .opacity : .asymmetric(insertion:.move(edge:.trailing).combined(with:.opacity),removal:.move(edge:.leading).combined(with:.opacity)))
                }.scrollBounceBehavior(.basedOnSize).scrollIndicators(.hidden)
            }
            snooze
        }
        .animation(.snappy(duration:0.32),value:step)
        .padding(.horizontal,20).padding(.top,preview ? 20 : 8).padding(.bottom,10)
    }
    private var unfinished: some View {
        Label("Still ringing. Finish the mission to stop.",systemImage:"lock.fill")
            .font(.footnote.weight(.medium)).foregroundStyle(.white).frame(maxWidth:.infinity,alignment:.leading)
            .padding(.horizontal,14).padding(.vertical,10).background(Color.dawn.opacity(0.24),in:RoundedRectangle(cornerRadius:12))
            .accessibilityIdentifier("unfinished")
    }
    @ViewBuilder private var snooze: some View {
        if !preview, a.snoozed(now:now) != nil {
            Button("Snooze \(a.rule.snoozeMinutes) min · \(a.rule.snoozeLimit-a.snoozes) left") { Task { await store.snooze(a) } }.buttonStyle(Secondary())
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
    @State private var input = ""
    @State private var feedback = ""
    @State private var left = Int.random(in:2...9)
    @State private var right = Int.random(in:2...9)
    @State private var camera = false
    @StateObject private var motion = Motion()
    var body: some View {
        VStack(spacing:16) {
            task
            if !feedback.isEmpty { Text(feedback).font(.subheadline.weight(.medium)).foregroundStyle(.orange) }
        }
        .sheet(isPresented:$camera) { Camera { image in
            camera = false
            guard let image else { return }
            do {
                if try matches(image,a.rule,mode:a.mission) { pass() }
                else { feedback = "No match. Try again." }
            } catch { feedback = error.localizedDescription }
        } }
    }
    @ViewBuilder private var task: some View {
        switch a.mission {
        case .beat: Beat { pass() }
        case .barcode,.photo,.hunt:
            prompt(a.mission == .hunt ? "Find a " + (a.rule.objectLabel ?? "cup") : a.mission == .barcode ? "Scan your code" : "Match your photo")
            Button("Take photo") { camera = true }.buttonStyle(Primary()).disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
        case .steps,.squat,.shake:
            prompt(motion.status)
                .onAppear { motion.start(a.mission) }
                .onDisappear { motion.stop() }
                .onChange(of:motion.done) { _, ok in if ok { pass() } }
        case .math:
            Arithmetic(x:left*a.rule.level(at:a.stage),y:right*a.rule.level(at:a.stage),multiply:a.rule.level(at:a.stage) >= 4,pass:pass)
        case .memory:
            GridMemory(level:a.rule.level(at:a.stage),pass:pass)
        case .typing:
            Text(a.rule.phrase).font(.title2.bold()).multilineTextAlignment(.center)
            TextField("Type the phrase",text:$input).autocorrectionDisabled().textInputAutocapitalization(.never)
                .font(.title3).padding(14).background(Color.panel,in:RoundedRectangle(cornerRadius:13))
            Button("Check") {
                if input == a.rule.phrase { pass() } else { feedback = "Try again"; input = "" }
            }.buttonStyle(Primary())
        case .none: EmptyView()
        }
    }
    private func prompt(_ text: String) -> some View {
        VStack(spacing:20) {
            Image(systemName:a.mission.symbol).font(.system(size:64)).foregroundStyle(a.mission.color).frame(width:148,height:148)
                .background(a.mission.color.opacity(0.14),in:Circle())
            Text(text).font(.title2.bold()).multilineTextAlignment(.center)
        }.padding(.bottom,8)
    }
}

struct Escape: View {
    let a: Occurrence
    @EnvironmentObject var store: AlarmStore
    @State private var taps = 0
    @State private var completed = 0
    @State private var entry = ""
    let pledge = "I am awake and will reset my mission."
    var month: String {
        let c = Calendar.current
        return "\(c.component(.year,from:Date()))-\(c.component(.month,from:Date()))"
    }
    var body: some View {
        let count = (store.data.escapeMonth == month ? store.data.escapes : 0) + 1
        VStack(spacing:16) {
            Image(systemName:"figure.run").font(.system(size:44)).foregroundStyle(Color.dawn).frame(width:96,height:96).background(Color.dawn.opacity(0.14),in:Circle())
            Text("Emergency Escape").font(.title2.bold())
            if taps < 10 {
                Text("This ends the alarm without the mission.").font(.subheadline).foregroundStyle(.secondary)
                Button { taps += 1 } label: { Text("Tap \(10-taps) more times").contentTransition(.numericText(countsDown:true)) }.buttonStyle(Primary())
            } else {
                Text(pledge).font(.headline).multilineTextAlignment(.center)
                TextField("Type the pledge",text:$entry,axis:.vertical).padding(14).background(Color.panel,in:RoundedRectangle(cornerRadius:13))
                Button("Confirm \(completed+1) of \(count)") {
                    completed += 1; entry = ""
                    if completed >= count {
                        do {
                            try store.update { $0.escapeMonth = month; $0.escapes = count }
                            Task { await store.finish(a,escaped:true) }
                        } catch { store.message = error.localizedDescription }
                    }
                }.buttonStyle(Primary()).disabled(entry != pledge || store.busy).opacity(entry == pledge ? 1 : 0.45)
            }
        }.padding(24).frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.night)
        .animation(.snappy(duration:0.2),value:taps).presentationDetents([.medium,.large])
    }
}

final class Motion: ObservableObject {
    @Published var status = "Starting sensor…"
    @Published var done = false
    let meter = CMPedometer(), sensor = CMMotionManager()
    var down = false
    func start(_ mode: Mission) {
        if mode == .steps {
            status = "Walk five steps"
            guard CMPedometer.isStepCountingAvailable() else { status = "Steps unavailable"; return }
            meter.startUpdates(from:Date()) { [weak self] data,error in
                let n = data?.numberOfSteps.intValue ?? 0
                DispatchQueue.main.async {
                    self?.status = error?.localizedDescription ?? "\(n) / 5 steps"
                    self?.done = n >= 5
                }
            }
        } else {
            status = mode == .shake ? "Shake the phone" : "Hold phone upright and squat"
            guard sensor.isDeviceMotionAvailable else { status = "Motion unavailable"; return }
            sensor.deviceMotionUpdateInterval = 0.05
            sensor.startDeviceMotionUpdates(to:.main) { [weak self] value,error in
                guard let self, let value else { return }
                let v = value.userAcceleration
                if mode == .shake { self.done = v.x*v.x + v.y*v.y + v.z*v.z > 4 }
                else {
                    if v.y < -0.22 { self.down = true }
                    if self.down && v.y > 0.22 { self.done = true }
                }
            }
        }
    }
    func stop(){ meter.stopUpdates(); sensor.stopDeviceMotionUpdates() }
}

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
func matches(_ image: UIImage,_ rule: Rule,mode: Mission) throws -> Bool {
    guard let cg = image.cgImage else {return false}
    if mode == .hunt {
        let request = VNClassifyImageRequest()
        try VNImageRequestHandler(cgImage:cg).perform([request])
        return request.results?.contains { $0.confidence > 0.25 && $0.identifier.lowercased().contains(rule.objectLabel ?? "cup") } == true
    }
    if mode == .barcode {
        let request = VNDetectBarcodesRequest()
        try VNImageRequestHandler(cgImage:cg).perform([request])
        return request.results?.contains{$0.payloadStringValue == rule.code} == true
    }
    func printOf(_ image: CGImage) throws -> VNFeaturePrintObservation? {
        let request = VNGenerateImageFeaturePrintRequest()
        try VNImageRequestHandler(cgImage:image).perform([request])
        return request.results?.first as? VNFeaturePrintObservation
    }
    guard let saved = UIImage(contentsOfFile:reference(rule.id).path)?.cgImage,
          let first = try printOf(saved), let second = try printOf(cg) else {return false}
    var distance: Float = 0
    try first.computeDistance(&distance,to:second)
    return distance < 0.6
}
