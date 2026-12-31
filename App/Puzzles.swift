import SwiftUI
import WakeCore

/// A key with a lower edge. Pressed, it sinks onto it.
struct Raised: View {
    let fill: Color
    var corner: CGFloat = 14
    var down = false
    var body: some View {
        let shape = RoundedRectangle(cornerRadius:corner,style:.continuous)
        ZStack { shape.fill(fill.mix(with:.black,by:0.38)); shape.fill(fill).padding(.bottom,down ? 1 : 4).offset(y:down ? 1 : 0) }
    }
}
struct KeyStyle: ButtonStyle {
    let fill: Color
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.font(.system(size:26,weight:.semibold,design:.rounded)).padding(.bottom,4).frame(maxWidth:.infinity,minHeight:58)
            .foregroundStyle(.white).offset(y:configuration.isPressed ? 3 : 0).background { Raised(fill:fill,down:configuration.isPressed) }
            .contentShape(Rectangle()).animation(.snappy(duration:0.1),value:configuration.isPressed)
    }
}

/// How long a result stays on screen before the next question.
enum Pace { static let result = Duration.milliseconds(650), advance = Duration.milliseconds(200) }

/// Shakes sideways after a wrong answer.
private struct Wobble: ViewModifier {
    let trigger: Int
    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue:CGFloat.zero,trigger:trigger) { view,x in view.offset(x:x) } keyframes: { _ in
            KeyframeTrack { LinearKeyframe(-9,duration:0.06); LinearKeyframe(9,duration:0.09); LinearKeyframe(-6,duration:0.08); SpringKeyframe(0,duration:0.16) }
        }
    }
}
private func outline(_ solved: Bool,_ wrong: Bool) -> Color { solved ? .mint : wrong ? .dawn : .sky.opacity(0.55) }

struct Arithmetic: View {
    let pass: ()->Void
    @State private var problem: MathProblem
    @State private var digits = ""
    @State private var errors = 0
    @State private var taps = 0
    @State private var wrong = false
    @State private var solved = false
    @State private var held = false
    init(level: Int, pass: @escaping ()->Void) { self.pass = pass; _problem = State(initialValue:MathProblem(level:level)) }
    var body: some View {
        VStack(spacing:12) {
            Spacer(minLength:0)
            Text(problem.text).font(.system(size:54,weight:.bold,design:.rounded)).lineLimit(1).minimumScaleFactor(0.45)
                .accessibilityIdentifier("question")
            HStack(spacing:10) {
                Text(digits.isEmpty ? "?" : digits).foregroundStyle(solved ? Color.mint : wrong ? Color.dawn : digits.isEmpty ? Color.secondary : .white)
                    .contentTransition(.numericText())
                if solved { Image(systemName:"checkmark.circle.fill").font(.title).foregroundStyle(.mint).transition(.scale.combined(with:.opacity)) }
            }
            .font(.system(size:40,weight:.bold,design:.rounded)).monospacedDigit()
            .frame(maxWidth:.infinity,minHeight:64).background(Color.panel,in:RoundedRectangle(cornerRadius:16,style:.continuous))
            .overlay { RoundedRectangle(cornerRadius:16,style:.continuous).strokeBorder(outline(solved,wrong),lineWidth:2) }
            .modifier(Wobble(trigger:errors))
            Text(wrong ? "Not quite. Try again." : " ").font(.subheadline.weight(.medium)).foregroundStyle(Color.dawn)
            Spacer(minLength:0)
            Group { if problem.choices.isEmpty { keypad } else { choices } }.disabled(held)
        }
        .animation(.snappy(duration:0.18),value:digits).animation(.snappy(duration:0.2),value:solved).animation(.snappy(duration:0.2),value:wrong)
        .sensoryFeedback(.error,trigger:errors).sensoryFeedback(.success,trigger:solved).sensoryFeedback(.impact(weight:.light),trigger:taps)
    }
    private var choices: some View {
        VStack(spacing:10) {
            ForEach(problem.choices,id:\.self) { value in
                Button(String(value)) { digits = String(value); submit() }.buttonStyle(KeyStyle(fill:.key))
            }
        }
    }
    private var keypad: some View {
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:3),spacing:8) {
            ForEach(["7","8","9","4","5","6","1","2","3","⌫","0","✓"],id:\.self) { key in
                Button { press(key) } label: {
                    if key == "✓" { Image(systemName:"checkmark") }
                    else if key == "⌫" { Image(systemName:"delete.left.fill") }
                    else { Text(key) }
                }.buttonStyle(KeyStyle(fill:key == "✓" ? .dawn : .key))
                .accessibilityLabel(key == "✓" ? "Check" : key == "⌫" ? "Delete digit" : key)
            }
        }
    }
    private func press(_ key: String) {
        Watcher.shared.touch()
        switch key {
        case "⌫": if !digits.isEmpty { digits.removeLast() }; wrong = false; taps += 1
        case "✓": submit()
        default: if digits.count < 6 { digits += key; wrong = false; taps += 1 }
        }
    }
    private func submit() {
        Watcher.shared.touch()
        held = true
        solved = Int(digits) == problem.answer
        if !solved { wrong = true; errors += 1 }
        Task {
            try? await Task.sleep(for:Pace.result)
            if solved { try? await Task.sleep(for:Pace.advance); pass() } else { digits = ""; wrong = false; held = false }
        }
    }
}

struct SymbolQuiz: View {
    let pass: ()->Void
    @State private var problem: SymbolProblem
    @State private var chosen: [SymbolProblem.Operator] = []
    @State private var errors = 0
    @State private var wrong = false
    @State private var solved = false
    init(level: Int, pass: @escaping ()->Void) { self.pass = pass; _problem = State(initialValue:SymbolProblem(level:level)) }
    var body: some View {
        VStack(spacing:22) {
            Spacer(minLength:0)
            Text("Which symbols are missing?").font(.title3.bold())
            HStack(spacing:8) {
                ForEach(Array(problem.numbers.enumerated()),id:\.offset) { i,n in
                    if i > 0 { slot(i-1) }
                    Text(String(n))
                }
                Text("="); Text(String(problem.target))
            }.font(.system(size:40,weight:.bold,design:.rounded)).lineLimit(1).minimumScaleFactor(0.5).modifier(Wobble(trigger:errors))
                .accessibilityElement(children:.combine)
            Text(wrong ? "Not quite. Try again." : " ").font(.subheadline.weight(.medium)).foregroundStyle(Color.dawn)
            Spacer(minLength:0)
            HStack(spacing:10) {
                ForEach(problem.offered,id:\.self) { op in
                    Button(op.rawValue) { choose(op) }.buttonStyle(KeyStyle(fill:.key)).accessibilityLabel(name(op))
                }
                Button { Watcher.shared.touch(); if !chosen.isEmpty { chosen.removeLast() } } label: { Image(systemName:"delete.left.fill") }.buttonStyle(KeyStyle(fill:.key)).accessibilityLabel("Delete symbol")
            }.disabled(chosen.count == problem.blanks)
        }
        .animation(.snappy(duration:0.18),value:chosen).animation(.snappy(duration:0.2),value:solved)
        .sensoryFeedback(.error,trigger:errors).sensoryFeedback(.success,trigger:solved).sensoryFeedback(.impact(weight:.light),trigger:chosen)
    }
    private func slot(_ i: Int) -> some View {
        Text(chosen.indices.contains(i) ? chosen[i].rawValue : " ").frame(minWidth:44,minHeight:52)
            .background(Color.panel,in:RoundedRectangle(cornerRadius:12,style:.continuous))
            .overlay { RoundedRectangle(cornerRadius:12,style:.continuous).strokeBorder(outline(solved,wrong),lineWidth:2) }
    }
    private func name(_ op: SymbolProblem.Operator) -> String {
        switch op { case .plus: return "Plus"; case .minus: return "Minus"; case .times: return "Times"; case .divide: return "Divided by" }
    }
    private func choose(_ op: SymbolProblem.Operator) {
        Watcher.shared.touch()
        guard chosen.count < problem.blanks else { return }
        chosen.append(op)
        guard chosen.count == problem.blanks else { return }
        Task {
            try? await Task.sleep(for:.milliseconds(260))
            if problem.accepts(chosen) { solved = true } else { wrong = true; errors += 1 }
            try? await Task.sleep(for:.milliseconds(800))
            if solved { pass() } else { chosen = []; wrong = false }
        }
    }
}

struct GridMemory: View {
    let level: Int
    let pass: ()->Void
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var board: MemoryBoard
    @State private var round = 0
    @State private var showing = true
    @State private var ended: MemoryBoard.Outcome?
    init(level: Int, pass: @escaping ()->Void) { self.level = level; self.pass = pass; _board = State(initialValue:MemoryBoard(level:level)) }
    private var title: String {
        if ended == .solved { return "Got it" }
        if ended == .failed { return "These were the squares" }
        return showing ? "Memorize the squares" : "\(board.targets.count-board.found.count) left"
    }
    var body: some View {
        VStack(spacing:20) {
            HStack(spacing:12) {
                Raised(fill:ended == .solved ? .mint : .sky,corner:8).frame(width:32,height:32).accessibilityHidden(true)
                Text(title).font(.title2.bold()).contentTransition(.numericText()).foregroundStyle(ended == .failed ? Color.dawn : .white)
            }
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:board.width),spacing:8) {
                ForEach(0..<(board.width*board.width),id:\.self) { n in
                    Button { tap(n) } label:{
                        Raised(fill:color(n),corner:board.width > 5 ? 8 : 12).aspectRatio(1,contentMode:.fit)
                    }.buttonStyle(.plain).accessibilityLabel("Square \(n+1)").accessibilityValue(showing && board.targets.contains(n) ? "Lit" : board.found.contains(n) ? "Found" : "")
                }
            }.frame(maxWidth:350).disabled(showing || ended != nil)
        }
        .animation(still ? nil : .snappy(duration:0.2),value:board).animation(still ? nil : .smooth(duration:0.25),value:showing)
        .sensoryFeedback(.impact(weight:.light),trigger:board.found).sensoryFeedback(.error,trigger:board.missed) { _,now in !now.isEmpty }
        .task(id:round) {
            try? await Task.sleep(for:.seconds(board.seconds))
            if !Task.isCancelled { showing = false; Watcher.shared.touch() }
        }
    }
    private func color(_ n: Int) -> Color {
        if board.missed.contains(n) { return .dawn }
        if board.found.contains(n) { return ended == .solved ? .mint : .sky }
        return board.targets.contains(n) && (showing || ended == .failed) ? (showing ? .sky : .sky.mix(with:.key,by:0.5)) : .key
    }
    private func tap(_ n: Int) {
        Watcher.shared.touch()
        let outcome = board.tap(n)
        guard outcome == .solved || outcome == .failed else { return }
        ended = outcome
        Task {
            try? await Task.sleep(for:outcome == .solved ? .milliseconds(650) : .milliseconds(1200))
            if outcome == .solved { return pass() }
            board = MemoryBoard(level:level); ended = nil; showing = true; round += 1
        }
    }
}
