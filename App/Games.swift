import SwiftUI
import PhotosUI
import UIKit.UIGestureRecognizerSubclass
import WakeCore

private extension View {
    /// A short line above a game.
    func gameTitle(_ color: Color = .white) -> some View { font(.title2.bold()).multilineTextAlignment(.center).foregroundStyle(color).contentTransition(.numericText()) }
}

// MARK: Fast tapping
struct Tapper: View {
    let level: Int
    let pass: ()->Void
    @State private var race: TapRace
    @State private var done = false
    @State private var lost = false
    init(level: Int, pass: @escaping ()->Void) { self.level = level; self.pass = pass; _race = State(initialValue:TapRace(level:level)) }
    var body: some View {
        TimelineView(.periodic(from:.now,by:0.1)) { time in
            let left = race.left(at:time.date), share = Double(race.count)/Double(race.goal)
            VStack(spacing:18) {
                Text(done ? "Great!" : lost ? "Too slow. Once more!" : race.began == nil ? "Tap \(race.goal) times in 10 seconds" : String(format:"%.1f s",left)).gameTitle(lost ? .dawn : .white).monospacedDigit()
                Spacer(minLength:0)
                Text("\(race.count)").font(.system(size:104,weight:.heavy,design:.rounded)).monospacedDigit().contentTransition(.numericText()).accessibilityIdentifier("taps")
                ProgressView(value:share).tint(share < 1 ? Color.amber : .mint).scaleEffect(y:2.4).padding(.horizontal,30)
                Spacer(minLength:0)
            }.padding(.top,24).padding(.bottom,214).onChange(of:race.state(at:time.date)) { _,state in if state == .lost { fail() } }
        }
        .overlay(alignment:.bottom) {
            // Several fingers count one by one.
            Drawing("part-sun",210).scaleEffect(1+0.035*Double(race.count % 2)).animation(.snappy(duration:0.08),value:race.count).padding(.bottom,6)
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity).allowsHitTesting(false).background { TapField { tap() } }
        .sensoryFeedback(.impact(weight:.light),trigger:race.count).sensoryFeedback(.success,trigger:done).sensoryFeedback(.error,trigger:lost) { _,now in now }
    }
    private func tap() {
        guard !done, !lost else { return }
        Watcher.shared.touch()
        let now = Date()
        race.tap(at:now)
        guard race.state(at:now) == .won else { return }
        done = true
        Task { try? await Task.sleep(for:Pace.result); pass() }
    }
    private func fail() {
        guard !lost else { return }
        lost = true
        Task { try? await Task.sleep(for:.seconds(1.2)); race = TapRace(level:level); lost = false }
    }
}
/// Counts every finger that comes down. A SwiftUI tap gesture misses fingers that overlap, and the scroll view around
/// a mission keeps short touches from its views, so a recognizer counts them: it hears of each finger at once.
private struct TapField: UIViewRepresentable {
    let tap: ()->Void
    final class Fingers: UIGestureRecognizer {
        var tap: ()->Void = {}
        private var down = Set<UITouch>()
        override func touchesBegan(_ touches: Set<UITouch>,with event: UIEvent) { down.formUnion(touches); for _ in touches { tap() } }
        override func touchesEnded(_ touches: Set<UITouch>,with event: UIEvent) { lift(touches) }
        override func touchesCancelled(_ touches: Set<UITouch>,with event: UIEvent) { lift(touches) }
        /// It never recognizes anything, so it takes no touch from others. It may only fail once every finger is up.
        private func lift(_ touches: Set<UITouch>) { down.subtract(touches); if down.isEmpty { state = .failed } }
        override func reset() { super.reset(); down = [] }
        override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
    }
    final class Field: UIView {
        let fingers = Fingers()
        override func accessibilityActivate() -> Bool { fingers.tap(); return true }
    }
    func makeUIView(context: Context) -> Field {
        let view = Field(); view.isMultipleTouchEnabled = true; view.backgroundColor = UIColor(Color.panel).withAlphaComponent(0.55); view.layer.cornerRadius = 26
        view.fingers.cancelsTouchesInView = false; view.fingers.delaysTouchesEnded = false; view.addGestureRecognizer(view.fingers)
        view.isAccessibilityElement = true; view.accessibilityLabel = "Tap here"; view.accessibilityTraits = .button; view.accessibilityIdentifier = "tapfield"
        return view
    }
    func updateUIView(_ view: Field,context: Context) { view.fingers.tap = tap }
}

// MARK: Picture pairs
struct Pairs: View {
    static let pictures = ["part-sun","part-mug","part-camera","habit-water","habit-read","habit-early","step-shower","step-brush","step-breakfast","step-window","step-music","step-walk","sky-storm","sky-clearNight","sound-Purr","feeling-drowsy"]
    let level: Int
    let pass: ()->Void
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var board: PairBoard
    @State private var misses = 0
    @State private var done = false
    init(level: Int, pass: @escaping ()->Void) { self.level = level; self.pass = pass; _board = State(initialValue:PairBoard(level:level,pictures:Self.pictures.count)) }
    var body: some View {
        VStack(spacing:18) {
            Text(done ? "All found!" : "Find the pairs").gameTitle(done ? .mint : .white)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10),count:board.columns),spacing:10) {
                ForEach(board.cards.indices,id:\.self) { i in
                    let up = board.open.contains(i) || board.found.contains(i)
                    Button { turn(i) } label: {
                        ZStack {
                            if up { RoundedRectangle(cornerRadius:16,style:.continuous).fill(Color(red:1,green:0.98,blue:0.93)).overlay { Drawing(Self.pictures[board.cards[i]]).padding(8) }.scaleEffect(x:still ? 1 : -1) }
                            else { Drawing("part-back").scaleEffect(1.04) }
                        }.aspectRatio(1,contentMode:.fit).rotation3DEffect(.degrees(up && !still ? 180 : 0),axis:(0,1,0)).opacity(board.found.contains(i) ? 0.55 : 1)
                    }.buttonStyle(.plain).accessibilityLabel("Card \(i+1)").accessibilityValue(up ? Self.name(Self.pictures[board.cards[i]]) : "Face down")
                }
            }
        }
        .animation(still ? nil : .snappy(duration:0.28),value:board)
        .sensoryFeedback(.impact(weight:.light),trigger:board.open).sensoryFeedback(.success,trigger:board.found).sensoryFeedback(.error,trigger:misses)
    }
    private static func name(_ picture: String) -> String { String(picture.split(separator:"-").last ?? "") }
    private func turn(_ i: Int) {
        Watcher.shared.touch()
        switch board.turn(i) {
        case .differs:
            misses += 1
            Task { try? await Task.sleep(for:.milliseconds(850)); board.cover() }
        case .solved:
            done = true
            Task { try? await Task.sleep(for:.milliseconds(900)); pass() }
        default: break
        }
    }
}

// MARK: Picture puzzle
struct Puzzler: View {
    let step: Step
    let pass: ()->Void
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var puzzle: PicturePuzzle
    @State private var picture: UIImage?
    @State private var showing = false
    @State private var done = false
    init(step: Step,pass: @escaping ()->Void) {
        self.step = step; self.pass = pass
        _puzzle = State(initialValue:PicturePuzzle(level:step.level))
    }
    /// The photo, the chosen scene, or any of them.
    private func load() {
        guard picture == nil else { return }
        let scene = step.scene ?? Wall.all.filter { $0.id != Wall.standard }.randomElement()?.id
        picture = Self.square(UIImage(contentsOfFile:reference(step.id).path) ?? UIImage(named:Wall.image(scene) ?? "wall-hills"))
    }
    var body: some View {
        VStack(spacing:18) {
            Text(done ? "Done!" : "Swap the pieces").gameTitle(done ? .mint : .white)
            GeometryReader { area in
                let side = area.size.width, gap: CGFloat = done ? 0 : 3, piece = side/CGFloat(puzzle.width)
                ZStack(alignment:.topLeading) {
                    ForEach(puzzle.pieces.indices,id:\.self) { n in
                        let place = puzzle.pieces.firstIndex(of:n) ?? n, home = place == n
                        Button { tap(place) } label: {
                            cut(n,side:side).frame(width:piece-gap,height:piece-gap).clipShape(RoundedRectangle(cornerRadius:done ? 0 : 7,style:.continuous))
                                .overlay { RoundedRectangle(cornerRadius:7,style:.continuous).strokeBorder(puzzle.picked == place ? Color.dawn : home && !done ? Color.mint.opacity(0.8) : .clear,lineWidth:puzzle.picked == place ? 5 : 2) }
                                .scaleEffect(puzzle.picked == place && !still ? 1.06 : 1)
                        }.buttonStyle(.plain).offset(x:CGFloat(place % puzzle.width)*piece+gap/2,y:CGFloat(place/puzzle.width)*piece+gap/2).zIndex(puzzle.picked == place ? 1 : 0)
                        .accessibilityLabel("Piece \(n+1)").accessibilityValue(home ? "In place" : "At place \(place+1)").accessibilitySortPriority(Double(-place))
                    }
                }.frame(width:side,height:side,alignment:.topLeading).opacity(showing ? 0 : 1)
                .background { if showing, let picture { Image(uiImage:picture).resizable() } }
                .clipShape(RoundedRectangle(cornerRadius:12,style:.continuous))
            }.aspectRatio(1,contentMode:.fit).frame(maxWidth:380)
            // Holding it shows the finished picture.
            Label("Hold to see the picture",systemImage:"eye.fill").font(.subheadline.weight(.semibold)).padding(.horizontal,18).frame(height:46).background(.white.opacity(showing ? 0.2 : 0.1),in:Capsule())
                .onLongPressGesture(minimumDuration:60,perform:{},onPressingChanged:{ showing = $0; Watcher.shared.touch() }).accessibilityHidden(true).opacity(done ? 0 : 1)
        }
        .animation(still ? nil : .snappy(duration:0.26),value:puzzle).animation(still ? nil : .smooth(duration:0.3),value:done)
        .sensoryFeedback(.impact(weight:.light),trigger:puzzle).sensoryFeedback(.success,trigger:done).onAppear { load() }
    }
    private func cut(_ n: Int,side: CGFloat) -> some View {
        let piece = side/CGFloat(puzzle.width)
        return Color.clear.overlay(alignment:.topLeading) {
            if let picture { Image(uiImage:picture).resizable().frame(width:side,height:side).offset(x:-CGFloat(n % puzzle.width)*piece,y:-CGFloat(n/puzzle.width)*piece) }
            else { Text("\(n+1)").font(.title.bold()) }
        }.contentShape(Rectangle())
    }
    /// The middle of a photo, or the lower part of a scene, where most of it happens.
    private static func square(_ image: UIImage?) -> UIImage? {
        guard let image else { return nil }
        let side = min(image.size.width,image.size.height), format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(size:CGSize(width:900,height:900),format:format).image { _ in
            let scale = 900/side, tall = image.size.height > image.size.width*1.9
            image.draw(in:CGRect(x:-(image.size.width-side)/2*scale,y:-(image.size.height-side)*(tall ? 0.82 : 0.5)*scale,width:image.size.width*scale,height:image.size.height*scale))
        }
    }
    private func tap(_ place: Int) {
        Watcher.shared.touch()
        guard !done else { return }
        _ = puzzle.tap(place)
        guard puzzle.isSolved else { return }
        done = true
        Task { try? await Task.sleep(for:.seconds(1.1)); pass() }
    }
}
/// The picture of a puzzle: one that changes, a built-in scene or a photo.
struct PuzzlePicture: View {
    @Binding var step: Step
    @State private var pick: PhotosPickerItem?
    @State private var photo = false
    @State private var issue: String?
    private var file: URL { reference(step.id) }
    var body: some View {
        Section {
            WallPicker(chosen:photo ? nil : step.scene ?? Wall.standard,first:"Surprise",plain:false) { scene in
                step.scene = scene == Wall.standard ? nil : scene
                try? FileManager.default.removeItem(at:file); photo = false; pick = nil
            }.padding(.vertical,12).listRowInsets(EdgeInsets())
            PhotosPicker(selection:$pick,matching:.images) {
                HStack { Label(photo ? "Your photo" : "Use your own photo",systemImage:"photo.fill"); Spacer(); if photo { Image(systemName:"checkmark.circle.fill").foregroundStyle(Color.dawn) } }
            }
            if let issue { Text(issue).font(.footnote).foregroundStyle(Color.dawn) }
        } header: { Text("Picture").textCase(nil) }
        .onAppear { photo = FileManager.default.fileExists(atPath:file.path) }
        .onChange(of:pick) { _,pick in
            guard let pick else { return }
            Task {
                do {
                    guard let data = try await pick.loadTransferable(type:Data.self), let bytes = UIImage(data:data)?.preparingThumbnail(of:CGSize(width:1400,height:1400))?.jpegData(compressionQuality:0.8) else { throw CocoaError(.fileReadCorruptFile) }
                    try bytes.write(to:file,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication]); photo = true; issue = nil
                } catch { issue = "This picture cannot be used. " + error.localizedDescription }
            }
        }
    }
}

// MARK: Colour trap
extension ColourTrap.Tint {
    var color: Color {
        switch self {
        case .red: return Color(red:0.93,green:0.2,blue:0.28)
        case .blue: return Color(red:0.2,green:0.5,blue:0.98)
        case .green: return Color(red:0.12,green:0.68,blue:0.42)
        case .yellow: return Color(red:1,green:0.8,blue:0.16)
        case .purple: return Color(red:0.62,green:0.35,blue:0.92)
        case .orange: return Color(red:1,green:0.52,blue:0.1)
        }
    }
    /// Never changes, so the colours can be told apart by it.
    var shape: String {
        switch self {
        case .red: return "circle.fill"
        case .blue: return "square.fill"
        case .green: return "triangle.fill"
        case .yellow: return "star.fill"
        case .purple: return "hexagon.fill"
        case .orange: return "diamond.fill"
        }
    }
}
struct ColourQuiz: View {
    let level: Int
    let pass: ()->Void
    @State private var trap: ColourTrap
    @State private var picked: ColourTrap.Tint?
    @State private var errors = 0
    init(level: Int, pass: @escaping ()->Void) { self.level = level; self.pass = pass; _trap = State(initialValue:ColourTrap(level:level)) }
    var body: some View {
        let right = picked == trap.answer
        VStack(spacing:20) {
            Text(trap.asksWord ? "What does it **say**?" : "Which **colour** is it?").gameTitle().accessibilityIdentifier("trap")
            HStack(spacing:16) {
                Image(systemName:trap.ink.shape).font(.system(size:44))
                Text(trap.word.rawValue.uppercased()).font(.system(size:60,weight:.black,design:.rounded)).lineLimit(1).minimumScaleFactor(0.5)
            }.foregroundStyle(trap.ink.color).frame(maxWidth:.infinity,minHeight:130).background(Color(white:0.1),in:RoundedRectangle(cornerRadius:22,style:.continuous))
                .overlay { RoundedRectangle(cornerRadius:22,style:.continuous).strokeBorder(picked == nil ? .white.opacity(0.18) : right ? .mint : Color.dawn,lineWidth:3) }
                .accessibilityElement().accessibilityLabel("The word \(trap.word.rawValue), printed in \(trap.ink.rawValue)")
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:12),count:trap.choices.count > 4 ? 3 : 2),spacing:12) {
                ForEach(trap.choices,id:\.self) { tint in
                    Button { choose(tint) } label: {
                        Image(systemName:tint.shape).font(.system(size:46)).foregroundStyle(tint.color).frame(maxWidth:.infinity,minHeight:96).background(Color.panel,in:RoundedRectangle(cornerRadius:20,style:.continuous))
                            .overlay { RoundedRectangle(cornerRadius:20,style:.continuous).strokeBorder(picked != nil && tint == trap.answer ? .mint : picked == tint ? Color.dawn : .clear,lineWidth:3) }
                    }.buttonStyle(.plain).accessibilityLabel(tint.rawValue)
                }
            }.disabled(picked != nil)
        }.animation(.snappy(duration:0.2),value:picked).sensoryFeedback(.error,trigger:errors).sensoryFeedback(.success,trigger:right) { _,now in now }
    }
    private func choose(_ tint: ColourTrap.Tint) {
        Watcher.shared.touch()
        picked = tint
        let right = tint == trap.answer
        if !right { errors += 1 }
        Task {
            try? await Task.sleep(for:right ? .milliseconds(420) : .milliseconds(1100))
            if right { pass() } else { picked = nil; trap = ColourTrap(level:level) }
        }
    }
}
