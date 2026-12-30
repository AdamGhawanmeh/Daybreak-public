import SwiftUI

struct KeyStyle: ButtonStyle {
    let fill: Color
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.font(.system(size:26,weight:.semibold,design:.rounded)).frame(maxWidth:.infinity,minHeight:62)
            .foregroundStyle(.white).background(fill,in:RoundedRectangle(cornerRadius:14,style:.continuous))
            .overlay { RoundedRectangle(cornerRadius:14,style:.continuous).fill(.white.opacity(configuration.isPressed ? 0.16 : 0)) }
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.snappy(duration:0.12),value:configuration.isPressed)
    }
}

struct Arithmetic: View {
    let x: Int
    let y: Int
    let multiply: Bool
    let pass: ()->Void
    @State private var digits = ""
    @State private var errors = 0
    @State private var taps = 0
    @State private var wrong = false
    @State private var solved = false
    private var answer: Int { multiply ? x*y : x+y }
    var body: some View {
        VStack(spacing:16) {
            Spacer(minLength:0)
            Text("\(x) \(multiply ? "×" : "+") \(y)").font(.system(size:58,weight:.bold,design:.rounded)).lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityIdentifier("question")
            HStack(spacing:10) {
                Text(digits.isEmpty ? "?" : digits).foregroundStyle(solved ? Color.mint : wrong ? Color.dawn : digits.isEmpty ? Color.secondary : .white)
                    .contentTransition(.numericText())
                if solved { Image(systemName:"checkmark.circle.fill").font(.title).foregroundStyle(.mint).transition(.scale.combined(with:.opacity)) }
            }
            .font(.system(size:40,weight:.bold,design:.rounded)).monospacedDigit()
            .frame(maxWidth:.infinity,minHeight:72).background(Color.panel,in:RoundedRectangle(cornerRadius:16,style:.continuous))
            .overlay { RoundedRectangle(cornerRadius:16,style:.continuous).strokeBorder(solved ? Color.mint : wrong ? Color.dawn : Color.sky.opacity(0.55),lineWidth:2) }
            .keyframeAnimator(initialValue:CGFloat.zero,trigger:errors) { view,x in view.offset(x:x) } keyframes: { _ in
                KeyframeTrack { LinearKeyframe(-9,duration:0.06); LinearKeyframe(9,duration:0.09); LinearKeyframe(-6,duration:0.08); SpringKeyframe(0,duration:0.16) }
            }
            Text(wrong ? "Not quite. Try again." : " ").font(.subheadline.weight(.medium)).foregroundStyle(Color.dawn)
            Spacer(minLength:0)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:3),spacing:8) {
                ForEach(["7","8","9","4","5","6","1","2","3","⌫","0","✓"],id:\.self) { key in
                    Button { press(key) } label: {
                        if key == "✓" { Image(systemName:"checkmark") }
                        else if key == "⌫" { Image(systemName:"delete.left.fill") }
                        else { Text(key) }
                    }.buttonStyle(KeyStyle(fill:key == "✓" ? .dawn : .panel)).disabled(key == "✓" && digits.isEmpty)
                    .accessibilityLabel(key == "✓" ? "Check" : key == "⌫" ? "Delete digit" : key)
                }
            }.disabled(solved)
        }
        .animation(.snappy(duration:0.18),value:digits).animation(.snappy(duration:0.2),value:solved).animation(.snappy(duration:0.2),value:wrong)
        .sensoryFeedback(.error,trigger:errors).sensoryFeedback(.success,trigger:solved).sensoryFeedback(.impact(weight:.light),trigger:taps)
    }
    private func press(_ key: String) {
        switch key {
        case "⌫": if !digits.isEmpty { digits.removeLast() }; wrong = false; taps += 1
        case "✓":
            guard Int(digits) == answer else { wrong = true; errors += 1; return }
            solved = true
            Task { // Hold the result long enough to read before the next round slides in.
                try? await Task.sleep(for:.milliseconds(380))
                pass()
            }
        default:
            if wrong { digits = ""; wrong = false }
            if digits.count < 6 { digits += key; taps += 1 }
        }
    }
}

struct GridMemory: View {
    let level: Int
    let pass: ()->Void
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var target = Set<Int>()
    @State private var selected = Set<Int>()
    @State private var missed: Int?
    @State private var round = 0
    @State private var showing = true
    @State private var done = false
    private var width: Int {level > 4 ? 4 : 3}
    private var title: String {
        if done { return "Got it" }
        if missed != nil { return "Not that one" }
        return showing ? "Memorize the squares" : "\(target.count-selected.count) left"
    }
    var body: some View {
        VStack(spacing:20) {
            Text(title).font(.title2.bold()).contentTransition(.numericText()).foregroundStyle(missed == nil ? Color.white : Color.dawn)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:width),spacing:8) {
                ForEach(0..<(width*width),id:\.self) { n in
                    Button { tap(n) } label:{
                        RoundedRectangle(cornerRadius:14,style:.continuous).fill(color(n)).aspectRatio(1,contentMode:.fit)
                    }.buttonStyle(.plain).accessibilityLabel("Square \(n+1)")
                }
            }.disabled(showing || done || missed != nil)
        }
        .animation(still ? nil : .snappy(duration:0.2),value:selected).animation(still ? nil : .smooth(duration:0.25),value:showing)
        .animation(.snappy(duration:0.2),value:missed)
        .sensoryFeedback(.impact(weight:.light),trigger:selected).sensoryFeedback(.error,trigger:round)
        .task(id:round) {
            if missed != nil { // Show the mistake before the next pattern.
                try? await Task.sleep(for:.milliseconds(650))
                if Task.isCancelled { return }
            }
            selected = []; missed = nil; showing = true
            target = Set((0..<(width*width)).shuffled().prefix(2+level))
            try? await Task.sleep(for:.seconds(2))
            if !Task.isCancelled { showing = false }
        }
    }
    private func color(_ n: Int) -> Color {
        if n == missed { return .dawn }
        if done && selected.contains(n) { return .mint }
        return (showing ? target : selected).contains(n) ? .sky : .panel
    }
    private func tap(_ n: Int) {
        guard target.contains(n) else { missed = n; round += 1; return }
        selected.insert(n)
        guard target == selected else { return }
        done = true
        Task { try? await Task.sleep(for:.milliseconds(380)); pass() }
    }
}
