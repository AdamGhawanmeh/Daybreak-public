import AVFoundation
import SwiftUI
import Vision
import WakeCore

/// The back camera with either code reading or a look at a few frames each second. Nothing is stored.
final class Lens: NSObject, ObservableObject, AVCaptureMetadataOutputObjectsDelegate, AVCaptureVideoDataOutputSampleBufferDelegate {
    enum Status { case starting, running, denied, missing }
    static var isAvailable: Bool { AVCaptureDevice.default(for:.video) != nil }
    @Published var status = Status.starting
    @Published var torch = false { didSet { light(torch) } }
    let session = AVCaptureSession()
    /// Called on the main queue.
    var onCode: ((String)->Void)?
    /// Called on the camera queue, at most three times a second.
    var onFrame: ((CVPixelBuffer)->Void)?
    private let queue = DispatchQueue(label:"camera")
    private var looked = Date.distantPast
    private static let codes: [AVMetadataObject.ObjectType] = [.qr,.microQR,.aztec,.dataMatrix,.pdf417,.ean8,.ean13,.upce,.code39,.code39Mod43,.code93,.code128,.interleaved2of5,.itf14,.codabar]

    func start() {
        guard Self.isAvailable else { status = .missing; return }
        AVCaptureDevice.requestAccess(for:.video) { allowed in
            guard allowed else { DispatchQueue.main.async { self.status = .denied }; return }
            self.queue.async {
                if self.session.inputs.isEmpty { self.assemble() }
                self.session.startRunning()
                let running = self.session.isRunning
                DispatchQueue.main.async { self.status = running ? .running : .missing }
            }
        }
    }
    func stop() {
        onCode = nil; onFrame = nil
        queue.async { if self.session.isRunning { self.session.stopRunning() } }
    }
    private func assemble() {
        guard let device = AVCaptureDevice.default(for:.video), let input = try? AVCaptureDeviceInput(device:device) else { return }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.automaticallyConfiguresApplicationAudioSession = false // The alarm is playing.
        session.sessionPreset = .high
        if session.canAddInput(input) { session.addInput(input) }
        if onCode != nil {
            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else { return }
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self,queue:.main)
            output.metadataObjectTypes = Self.codes.filter(output.availableMetadataObjectTypes.contains)
        } else {
            let output = AVCaptureVideoDataOutput()
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self,queue:queue)
            if session.canAddOutput(output) { session.addOutput(output) }
        }
    }
    private func light(_ on: Bool) {
        guard let device = AVCaptureDevice.default(for:.video), device.hasTorch, (try? device.lockForConfiguration()) != nil else { return }
        device.torchMode = on ? .on : .off
        device.unlockForConfiguration()
    }
    func metadataOutput(_ output: AVCaptureMetadataOutput,didOutput objects: [AVMetadataObject],from connection: AVCaptureConnection) {
        guard let text = objects.compactMap({ ($0 as? AVMetadataMachineReadableCodeObject)?.stringValue }).first(where:{ !$0.isEmpty }) else { return }
        onCode?(text)
    }
    func captureOutput(_ output: AVCaptureOutput,didOutput buffer: CMSampleBuffer,from connection: AVCaptureConnection) {
        guard Date().timeIntervalSince(looked) > 0.33, let frame = CMSampleBufferGetImageBuffer(buffer) else { return }
        looked = Date()
        onFrame?(frame)
    }
}
struct Viewfinder: UIViewRepresentable {
    let session: AVCaptureSession
    final class Preview: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
    func makeUIView(context: Context) -> Preview {
        let view = Preview()
        view.preview.session = session; view.preview.videoGravity = .resizeAspectFill
        return view
    }
    func updateUIView(_ view: Preview,context: Context) {}
}
/// Camera image with a light switch, or why there is none.
struct LensView: View {
    @ObservedObject var lens: Lens
    var body: some View {
        ZStack {
            Color.black
            switch lens.status {
            case .starting: ProgressView()
            case .denied:
                VStack(spacing:12) {
                    Text("Allow camera access to use this mission.").multilineTextAlignment(.center)
                    Link("Open Settings",destination:URL(string:UIApplication.openSettingsURLString)!).buttonStyle(Pill())
                }.padding(24)
            case .missing: Text("The camera is unavailable.").foregroundStyle(.secondary)
            case .running: Viewfinder(session:lens.session)
            }
        }
        .overlay(alignment:.bottomTrailing) {
            if lens.status == .running {
                Button { lens.torch.toggle() } label: { Image(systemName:lens.torch ? "flashlight.on.fill" : "flashlight.off.fill").frame(width:48,height:48).background(.black.opacity(0.5),in:Circle()) }
                    .foregroundStyle(.white).padding(12).accessibilityLabel("Light")
            }
        }
        .clipShape(RoundedRectangle(cornerRadius:20,style:.continuous))
    }
}

/// Reads one code and hands it back.
struct CodeScanner: View {
    static var isAvailable: Bool { Lens.isAvailable }
    let found: (String)->Void
    @StateObject private var lens = Lens()
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            LensView(lens:lens).padding(16).background(Color.night).navigationTitle("Scan a code").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Close") { dismiss() } }
        }
        .onAppear { lens.onCode = { code in lens.onCode = nil; found(code) }; lens.start() }
        .onDisappear { lens.stop() }
    }
}

struct CodeMission: View {
    let codes: [String]
    let pass: ()->Void
    @StateObject private var lens = Lens()
    @State private var note = "Scan one of your codes"
    var body: some View {
        VStack(spacing:14) {
            Text(note).font(.title3.bold()).multilineTextAlignment(.center).contentTransition(.opacity)
            LensView(lens:lens).frame(maxWidth:.infinity,minHeight:300,maxHeight:.infinity)
        }
        .animation(.snappy,value:note)
        .onAppear {
            lens.onCode = { code in
                Watcher.shared.touch()
                if codes.contains(code) { lens.onCode = nil; pass() } else { note = "That is a different code" }
            }
            lens.start()
        }.onDisappear { lens.stop() }
    }
}

/// Shows an item to find and checks the live picture for it.
struct HuntMission: View {
    let step: Step
    let pass: ()->Void
    @StateObject private var lens = Lens()
    @State private var target = ""
    @State private var left = 0
    @State private var hit = false
    var body: some View {
        VStack(spacing:14) {
            Text(hit ? "Found it" : "Find: \(Household.name(target))").font(.title2.bold()).foregroundStyle(hit ? Color.mint : .white).contentTransition(.opacity).accessibilityIdentifier("target")
            LensView(lens:lens).frame(maxWidth:.infinity,minHeight:300,maxHeight:.infinity)
                .overlay { RoundedRectangle(cornerRadius:20,style:.continuous).strokeBorder(hit ? Color.mint : .white.opacity(0.2),lineWidth:hit ? 4 : 1) }
            HStack {
                ProgressView(value:Double(max(0,left)),total:Double(max(1,step.count))).tint(left < 10 ? .dawn : .orange)
                Text("\(max(0,left)) s").font(.footnote.weight(.semibold)).monospacedDigit().frame(width:46,alignment:.trailing)
            }
        }
        .animation(.snappy,value:target).animation(.linear(duration:1),value:left).animation(.snappy,value:hit).sensoryFeedback(.success,trigger:hit)
        .onAppear { next(); lens.start() }.onDisappear { lens.stop() }
        .task { // Time is up: another item, so a hopeless one cannot trap anybody.
            while !Task.isCancelled {
                try? await Task.sleep(for:.seconds(1))
                if hit || Task.isCancelled { return }
                left -= 1
                if left <= 0 { next() }
            }
        }
    }
    private func next() {
        let options = step.targets.isEmpty ? Household.starters : step.targets
        target = options.filter { $0 != target }.randomElement() ?? options[0]
        left = step.count
        let wanted = target
        lens.onFrame = { frame in
            let request = VNClassifyImageRequest()
            try? VNImageRequestHandler(cvPixelBuffer:frame).perform([request])
            guard request.results?.contains(where:{ $0.identifier == wanted && $0.confidence > 0.3 }) == true else { return }
            DispatchQueue.main.async {
                guard !hit, target == wanted else { return }
                hit = true; lens.onFrame = nil; Watcher.shared.touch()
                Task { try? await Task.sleep(for:.milliseconds(700)); pass() }
            }
        }
    }
}
