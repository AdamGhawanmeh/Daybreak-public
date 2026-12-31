import SwiftUI
import CoreMotion
import WakeCore

extension Mission {
    var name: String {
        switch self {
        case .hunt: return "Item hunt"
        case .barcode: return "Scan a code"
        case .beat: return "Say it on beat"
        case .steps: return "Walk"
        case .symbol: return "Missing sign"
        case .tapping: return "Fast tapping"
        case .pairs: return "Pairs"
        case .puzzle: return "Puzzle"
        case .colours: return "Colour trap"
        default: return rawValue.capitalized
        }
    }
    var symbol: String {
        switch self {
        case .math: return "plus.forwardslash.minus"
        case .typing: return "keyboard"
        case .memory: return "square.grid.3x3.fill"
        case .shake: return "iphone.radiowaves.left.and.right"
        case .steps: return "figure.walk"
        case .squat: return "figure.strengthtraining.traditional"
        case .photo: return "camera.fill"
        case .barcode: return "qrcode"
        case .hunt: return "viewfinder"
        case .beat: return "waveform"
        case .symbol: return "equal.square.fill"
        case .tapping: return "hand.tap.fill"
        case .pairs: return "rectangle.on.rectangle.fill"
        case .puzzle: return "puzzlepiece.fill"
        case .colours: return "paintpalette.fill"
        case .none: return "alarm.fill"
        }
    }
    var color: Color {
        switch self {
        case .math,.typing,.memory,.symbol,.pairs,.puzzle,.colours: return .sky
        case .shake,.steps,.squat,.barcode,.photo,.tapping: return .leaf
        default: return .amber
        }
    }
    var summary: String {
        switch self {
        case .hunt: return "Find things around your home with the camera."
        case .beat: return "Say the words on the beat."
        case .steps: return "Get out of bed and walk."
        case .barcode: return "Scan a code you placed away from your bed."
        case .shake: return "Shake your phone hard enough to wake up."
        case .photo: return "Take the same photo again, away from your bed."
        case .squat: return "Hold your phone and do squats."
        case .memory: return "Remember which squares lit up."
        case .typing: return "Type sentences without mistakes."
        case .math: return "Solve problems at your level."
        case .symbol: return "Fill in the operators an equation has lost."
        case .tapping: return "Tap as fast as you can for ten seconds."
        case .pairs: return "Turn over cards and find the pairs."
        case .puzzle: return "Put a mixed-up picture back together."
        case .colours: return "The word says one colour and shows another."
        case .none: return ""
        }
    }
    static func levelName(_ level: Int) -> String {
        ["Very easy","Easy","Medium","Hard","Very hard","Extreme","Brutal"][min(6,max(0,level))]
    }
    func amount(_ count: Int) -> String {
        switch unit {
        case .rounds: return count == 1 ? "1 round" : "\(count) rounds"
        case .times: return "\(count) times"
        case .steps: return "\(count) steps"
        case .seconds: return "\(count) seconds"
        case .none: return ""
        }
    }
}
extension Mission.Group {
    var name: String { rawValue.capitalized }
}
extension Step {
    var detail: String {
        var parts = [mission.amount(count)].filter { !$0.isEmpty }
        if mission.levels > 1 { parts.append(Mission.levelName(level)) }
        if mission == .barcode { parts.append(codes.isEmpty ? "No code yet" : codes.count == 1 ? "1 code" : "\(codes.count) codes") }
        if mission == .hunt { parts.append("\(targets.count) items") }
        return parts.joined(separator:" · ")
    }
    /// Why this mission could not be completed, or nil when it is ready.
    var issue: String? {
        switch mission {
        case .photo where !FileManager.default.fileExists(atPath:reference(id).path): return "Take a reference photo first."
        case .barcode where codes.isEmpty: return "Scan at least one code first."
        case .hunt where targets.isEmpty: return "Choose at least one item to find."
        case .steps where !CMMotionManager().isAccelerometerAvailable, .shake where !CMMotionManager().isAccelerometerAvailable, .squat where !CMMotionManager().isDeviceMotionAvailable:
            return "Motion data is unavailable. Choose another mission."
        default: return nil
        }
    }
}

/// Things most homes have, as labels of the system image classifier.
enum Household {
    static let all = ["backpack","ball","banana","bathroom_faucet","bed","blanket","book","bottle","bowl","broom","cabinet","calendar","candle","chair","clock","computer_keyboard",
        "computer_monitor","computer_mouse","couch","cup","curtain","cutting_board","door","drinking_glass","eyeglasses","flower","fork","frying_pan","guitar","hairbrush","hat","headphones",
        "houseplant","jacket","jar","kettle","key","knife","lamp","laptop","mirror","mug","oven","pan","pen","pillow","plate","plant","refrigerator","remote_control","rug","scissors","shoes",
        "sink","sneaker","soap","spoon","stove","suitcase","sunglasses","table","teapot","television","toaster","toilet_seat","toothbrush","towel","toy","trash_can","umbrella","vase","washing_machine","window","wine_glass"]
    static let starters = ["bottle","bowl","chair","cup","fork","houseplant","jacket","jar","key","lamp","mug","plate","refrigerator","remote_control","scissors","shoes","spoon","toothbrush","towel"]
    static func name(_ label: String) -> String { label.replacingOccurrences(of:"_",with:" ") }
}

/// Names for scanned codes, shared by all alarms.
enum CodeBook {
    private static let key = "codeNames"
    static var all: [String:String] {
        get { UserDefaults.standard.dictionary(forKey:key) as? [String:String] ?? [:] }
        set { UserDefaults.standard.set(newValue,forKey:key) }
    }
    static func name(_ code: String) -> String { all[code] ?? code }
}

struct MissionPicker: View {
    let add: (Step)->Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    ForEach(Mission.Group.allCases,id:\.self) { group in
                        SectionTitle(group.name)
                        LazyVGrid(columns:[GridItem(.flexible(),spacing:10),GridItem(.flexible())],spacing:10) {
                            ForEach(group.missions,id:\.self) { m in
                                NavigationLink(value:m) { MissionTile(mission:m) }.buttonStyle(.plain)
                            }
                        }
                    }
                }.padding(.horizontal,16).padding(.bottom,24)
            }.background(Color.night).navigationTitle("Missions").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
            .navigationDestination(for:Mission.self) { m in StepEditor(step:Self.fresh(m),action:"Add mission") { add($0); dismiss() } }
        }
    }
    static func fresh(_ m: Mission) -> Step {
        var step = Step(m)
        if m == .typing { step.phrases = Phrases.packs[0].lines }
        if m == .hunt { step.targets = Household.starters }
        return step
    }
}

struct MissionTile: View {
    let mission: Mission
    var on = false
    var body: some View {
        VStack(spacing:0) {
            Image(mission.picture).resizable().scaledToFit().accessibilityHidden(true)
            Text(mission.name).font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal,8).frame(maxWidth:.infinity,minHeight:42)
        }.background(Color.panel).clipShape(RoundedRectangle(cornerRadius:18,style:.continuous)).contentShape(Rectangle())
        .overlay(RoundedRectangle(cornerRadius:18,style:.continuous).strokeBorder(on ? Color.dawn : .clear,lineWidth:3))
        .overlay(alignment:.topTrailing) { if on { Image(systemName:"checkmark.circle.fill").symbolRenderingMode(.palette).foregroundStyle(.white,Color.dawn).font(.title2).padding(8) } }
    }
}

/// Settings of one mission, with a preview of the real thing.
struct StepEditor: View {
    @State var step: Step
    let action: String
    let save: (Step)->Void
    @EnvironmentObject private var store: AlarmStore
    @State private var preview: Occurrence?
    @State private var issue: String?
    @State private var scanning = false
    @State private var names = CodeBook.all
    var body: some View {
        Form {
            VStack(spacing:12) {
                MissionDemo(mission:step.mission).frame(maxWidth:300)
                Text(step.mission.summary).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                if step.mission == .tapping { Text("\(TapRace(level:step.level).goal) taps in 10 s").font(.system(size:26,weight:.bold,design:.rounded)).contentTransition(.numericText()) }
                if step.mission == .math { Text(sample).font(.system(size:30,weight:.bold,design:.rounded)).contentTransition(.numericText()) }
            }.frame(maxWidth:.infinity).listRowBackground(Color.clear)
            if step.mission.levels > 1 {
                Section {
                    LabeledContent("Difficulty",value:Mission.levelName(step.level))
                    Slider(value:Binding(get:{ Double(step.level) },set:{ step.level = Int($0.rounded()) }),in:0...Double(step.mission.levels-1),step:1) { Text("Difficulty") }
                        .sensoryFeedback(.selection,trigger:step.level)
                }
            }
            if step.mission.unit != .none {
                Section(step.mission.unit == .seconds ? "Time for each item" : "How many") {
                    Picker("Amount",selection:$step.count) {
                        ForEach(Array(stride(from:step.mission.counts.lowerBound,through:step.mission.counts.upperBound,by:step.mission.countStep)),id:\.self) { Text(step.mission.amount($0)).tag($0) }
                    }.pickerStyle(.wheel).frame(height:130).clipped()
                }
            }
            switch step.mission {
            case .typing: PhraseChooser(chosen:$step.phrases)
            case .puzzle: PuzzlePicture(step:$step)
            case .barcode: codes
            case .beat:
                Section { Picker("Music",selection:$step.music) { ForEach(Array(zip(Step.musicLevels,["Quiet","Medium","Loud"])),id:\.0) { Text($1).tag($0) } } } header: { InfoHeader("Music","Words are recognized on this iPhone, in English. Quiet music makes them easier to hear.") }
            case .hunt: HouseholdChooser(chosen:$step.targets)
            case .photo: Section { ReferencePhoto(id:step.id) } header: { InfoHeader("Your photo","Choose something with clear detail in another room, such as the bathroom sink.") }
            default: EmptyView()
            }
        }
        .scrollContentBackground(.hidden).background(Color.night)
        .navigationTitle(step.mission.name).navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge:.bottom) {
            HStack(spacing:10) {
                Button("Preview") { check { preview = sampleAlarm } }.buttonStyle(Secondary()).frame(maxWidth:130)
                Button(action) { check { save(step) } }.buttonStyle(Primary())
            }.padding(.horizontal,18).padding(.vertical,8).background(Color.night)
        }
        .alert("Check your mission",isPresented:Binding(get:{ issue != nil },set:{ if !$0 { issue = nil } })) { Button("OK"){} } message:{ Text(issue ?? "") }
        .fullScreenCover(item:$preview) { a in Ticking { Challenge(a:a,now:$0,preview:true) } }
        .sheet(isPresented:$scanning) {
            CodeScanner { code in
                scanning = false
                if !step.codes.contains(code) { step.codes.append(code) }
            }
        }
    }
    private var sample: String { MathProblem.example(level:step.level) }
    private var sampleAlarm: Occurrence {
        var rule = Rule(); rule.steps = [step]
        var a = Occurrence(rule,at:Date()); a.engaged = Date()
        return a
    }
    private func check(_ proceed: ()->Void) {
        step.clamp()
        if let problem = step.issue { issue = problem } else { proceed() }
    }
    private var codes: some View {
        Section {
            ForEach(step.codes,id:\.self) { code in
                VStack(alignment:.leading,spacing:2) {
                    TextField("Name, such as toothpaste",text:Binding(get:{ names[code] ?? "" },set:{ names[code] = $0.isEmpty ? nil : String($0.prefix(30)); CodeBook.all = names }))
                    Text(code).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                }
            }.onDelete { step.codes.remove(atOffsets:$0) }
            Button("Scan a code",systemImage:"barcode.viewfinder") { scanning = true }.disabled(!CodeScanner.isAvailable)
            let known = Set(store.data.alarms.flatMap(\.rule.steps).flatMap(\.codes)).subtracting(step.codes).sorted()
            ForEach(known,id:\.self) { code in
                Button { step.codes.append(code) } label: { Label(CodeBook.name(code),systemImage:"plus.circle").lineLimit(1) }
            }
        } header: { InfoHeader("Codes",CodeScanner.isAvailable ? "Any of these ends the mission. Use something that stays in another room, such as toothpaste." : "Scanning needs a camera.") }
    }
}

struct HouseholdChooser: View {
    @Binding var chosen: [String]
    var body: some View {
        Section("Items to find") {
            LazyVGrid(columns:[GridItem(.adaptive(minimum:98),spacing:8)],spacing:8) {
                ForEach(Household.all,id:\.self) { label in
                    let on = chosen.contains(label)
                    Button { if on { chosen.removeAll { $0 == label } } else { chosen.append(label) } } label: {
                        Text(Household.name(label)).font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth:.infinity,minHeight:38)
                            .foregroundStyle(on ? Color.white : .primary).background(on ? Color.dawn : .primary.opacity(0.07),in:Capsule())
                    }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
            }.padding(.vertical,6)
            HStack {
                Button("Choose all") { chosen = Household.all }.buttonStyle(.borderless)
                Spacer()
                Button("Clear") { chosen = [] }.buttonStyle(.borderless)
            }.font(.footnote.weight(.semibold))
        }
    }
}

enum Phrases {
    struct Pack: Identifiable { let id: String; let lines: [String] }
    static let packs = [
        Pack(id:"Get going",lines:["Today starts now","I keep the promises I make to myself","One small step gets me moving","I am stronger than my snooze button","Good mornings are built, not found","My feet are about to touch the floor","I choose to begin before I feel ready","The hardest part is already behind me","I would rather be early than sorry","This morning belongs to me"]),
        Pack(id:"Calm",lines:["I breathe in and the day begins","There is enough time for what matters","Slow is fine as long as I am up","I greet this day without hurry","The room is quiet and I am awake","I leave yesterday where it is","Light is coming through the window","I can meet today with a clear head","A glass of water and a deep breath","Nothing has to be perfect this morning"]),
        Pack(id:"Focus",lines:["First I get up, then I decide","I know the one thing that matters today","My plan works only if I do","I finish what I start this morning","Attention is the best gift I can give","I will do the difficult thing first","A clear desk and a clear head","Ten good minutes beat an hour of doubt","I set the pace for my own day","What I practise daily becomes easy"])
    ]
    static let limit = 100, length = 120
}
struct PhraseChooser: View {
    @Binding var chosen: [String]
    @AppStorage("ownPhrases") private var stored = "[]"
    @State private var entry = ""
    private var own: [String] { (try? JSONDecoder().decode([String].self,from:Data(stored.utf8))) ?? [] }
    private func keep(_ list: [String]) { stored = String(decoding:(try? JSONEncoder().encode(list)) ?? Data("[]".utf8),as:UTF8.self) }
    var body: some View {
        Section {
            ForEach(own,id:\.self) { row($0) }.onDelete { set in
                let gone = set.map { own[$0] }
                chosen.removeAll(where:gone.contains)
                keep(own.filter { !gone.contains($0) })
            }
            if own.count < Phrases.limit {
                HStack {
                    TextField("Write your own",text:$entry,axis:.vertical).onChange(of:entry) { _,text in if text.count > Phrases.length { entry = String(text.prefix(Phrases.length)) } }
                    Button("Add") {
                        let text = entry.trimmingCharacters(in:.whitespacesAndNewlines)
                        if !text.isEmpty, !own.contains(text) { keep(own + [text]); chosen.append(text) }
                        entry = ""
                    }.buttonStyle(.borderless).disabled(entry.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }
            }
        } header: { Text("Your sentences") }
        ForEach(Phrases.packs) { pack in
            Section {
                DisclosureGroup {
                    ForEach(pack.lines,id:\.self) { row($0) }
                } label: {
                    let count = pack.lines.filter(chosen.contains).count
                    Button {
                        chosen.removeAll(where:pack.lines.contains)
                        if count < pack.lines.count { chosen += pack.lines }
                    } label: {
                        HStack {
                            Image(systemName:count == pack.lines.count ? "checkmark.circle.fill" : count > 0 ? "minus.circle.fill" : "circle").foregroundStyle(count > 0 ? Color.dawn : .secondary)
                            Text(pack.id); Spacer(); Text("\(count) of \(pack.lines.count)").foregroundStyle(.secondary)
                        }
                    }.buttonStyle(.borderless).foregroundStyle(Color.primary)
                }
            }
        }
    }
    private func row(_ text: String) -> some View {
        let on = chosen.contains(text)
        return Button { if on { chosen.removeAll { $0 == text } } else { chosen.append(text) } } label: {
            HStack(alignment:.firstTextBaseline) {
                Image(systemName:on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Color.dawn : .secondary)
                Text(text).foregroundStyle(Color.primary).multilineTextAlignment(.leading)
            }
        }.buttonStyle(.borderless).accessibilityAddTraits(on ? .isSelected : [])
    }
}
