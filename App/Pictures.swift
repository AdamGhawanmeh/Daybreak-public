import SwiftUI
import WakeCore

/// A drawing from the asset catalog. Decoration unless a label says otherwise.
struct Drawing: View {
    let name: String
    var size: CGFloat? = nil
    init(_ name: String,_ size: CGFloat? = nil) { self.name = name; self.size = size }
    var body: some View { Image(name).resizable().scaledToFit().frame(width:size,height:size).accessibilityHidden(true) }
}
/// A large drawing above a screen or in place of an empty list.
struct Scenery: View {
    let name: String
    var height: CGFloat = 190
    init(_ name: String,height: CGFloat = 190) { self.name = "scene-"+name; self.height = height }
    var body: some View { Image(name).resizable().scaledToFit().frame(height:height).frame(maxWidth:.infinity).accessibilityHidden(true) }
}

extension Mission {
    var picture: String { "mission-"+rawValue }
}
/// The mission's drawing cropped to a small square or circle.
struct MissionThumb: View {
    let mission: Mission
    var size: CGFloat = 44
    var body: some View {
        Group {
            if mission == .none { Drawing("part-sun").padding(size*0.08).background(Color.orange.opacity(0.18)) }
            else { Image(mission.picture).resizable().scaledToFill().scaleEffect(1.18) }
        }.frame(width:size,height:size).clipShape(RoundedRectangle(cornerRadius:size*0.28,style:.continuous)).accessibilityHidden(true)
    }
}
extension Feeling {
    var picture: String {
        switch self {
        case .foggy: return "feeling-foggy"
        case .drowsy: return "feeling-drowsy"
        case .fair: return "feeling-fair"
        case .clear: return "feeling-clear"
        case .bright: return "feeling-bright"
        }
    }
}
extension Sky {
    func picture(day: Bool = true) -> String {
        switch self {
        case .clear: return day ? "sky-clear" : "sky-clearNight"
        case .partlyCloudy: return day ? "sky-partly" : "sky-partlyNight"
        case .cloudy, .unknown: return "sky-cloudy"
        case .fog: return "sky-fog"
        case .drizzle: return "sky-drizzle"
        case .rain: return "sky-rain"
        case .sleet: return "sky-sleet"
        case .snow: return "sky-snow"
        case .storm: return "sky-storm"
        }
    }
}
/// The suggested habits have drawings. Any other keeps the emoji it was given.
struct HabitPicture: View {
    let emoji: String
    let size: CGFloat
    private static let drawn = ["🌅":"early","💊":"pills","🤸":"stretch","💧":"water","📖":"read","🧘":"quiet","✨":"other"]
    var body: some View {
        if let name = Self.drawn[emoji] { Drawing("habit-"+name,size) }
        else { Text(emoji).font(.system(size:size*0.72)).frame(width:size,height:size).accessibilityHidden(true) }
    }
}

/// Pictures behind a ringing alarm that come with the app.
struct Wall: Identifiable, Hashable {
    let id: String, name: String
    static let standard = "sunrise", plain = "plain"
    /// `sunrise` moves: it gets light while the alarm rings.
    static let all = [Wall(id:"sunrise",name:"Sunrise"),Wall(id:"hills",name:"Hills"),Wall(id:"ocean",name:"Ocean"),Wall(id:"lake",name:"Lake"),Wall(id:"wood",name:"Forest"),Wall(id:"blossom",name:"Blossom"),
        Wall(id:"desert",name:"Desert"),Wall(id:"snow",name:"Snow"),Wall(id:"city",name:"City"),Wall(id:"night",name:"Northern lights")]
    /// Names this version does not know become the standard one.
    private static func known(_ scene: String?) -> String { scene == plain || all.contains { $0.id == scene } ? scene! : standard }
    static func rises(_ scene: String?) -> Bool { known(scene) == "sunrise" }
    /// Nil for a plain ground and for the sunrise, which is drawn while it moves.
    static func image(_ scene: String?) -> String? { let id = known(scene); return id == plain || id == "sunrise" ? nil : "wall-"+id }
    static func thumb(_ scene: String?) -> String? { let id = known(scene); return id == plain ? nil : "thumb-"+id }
}
/// The alarm's own photo, or the scene chosen for it.
struct AlarmBackground: View {
    let id: UUID
    var scene: String?
    /// Behind a mission, where everything has to be easy to read.
    var dim = false
    /// How far the sunrise has come.
    var light = 0.7
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var photo: UIImage?
    var body: some View {
        GeometryReader { area in
            Group {
                if let photo { Image(uiImage:photo).resizable().scaledToFill() }
                else if let name = Wall.image(scene) { Image(name).resizable().scaledToFill() }
                // Stops at a warm morning: a white clock would be lost in a noon sky.
                else if Wall.rises(scene) { Landscape(light:still ? 0.5 : 0.62*light).animation(still ? nil : .linear(duration:1),value:light) }
                else { Color.black }
            }.frame(width:area.size.width,height:area.size.height).clipped()
                .overlay(LinearGradient(colors:dim ? [.black.opacity(0.66)] : [.black.opacity(0.36),.black.opacity(0.16),.black.opacity(0.52)],startPoint:.top,endPoint:.bottom))
        }.ignoresSafeArea().accessibilityHidden(true).onAppear { photo = UIImage(contentsOfFile:backgroundURL(id).path) }
    }
}
/// A small upright preview of what an alarm looks like when it rings.
struct AlarmThumb: View {
    let rule: Rule
    /// Changes when the alarm was saved, perhaps with another photo.
    let stamp: UUID
    var width: CGFloat = 54
    var height: CGFloat = 78
    @State private var photo: UIImage?
    var body: some View {
        Group {
            if let photo { Image(uiImage:photo).resizable().scaledToFill() }
            else if let name = Wall.thumb(rule.scene) { Image(name).resizable().scaledToFill() }
            else { Color.dusk.overlay(Drawing("part-sun",width*0.8)) }
        }.frame(width:width,height:height).clipShape(RoundedRectangle(cornerRadius:14,style:.continuous)).accessibilityHidden(true)
        .task(id:stamp) {
            // Photos are large, and the list scrolls.
            let file = backgroundURL(rule.id), box = CGSize(width:width*4,height:height*4)
            photo = await Task.detached { UIImage(contentsOfFile:file.path)?.preparingThumbnail(of:box) }.value
        }
    }
}
/// Built-in scenes in a row. `chosen` is nil while a photo is used.
struct WallPicker: View {
    let chosen: String?
    /// What the standard one is called here.
    var first: String? = nil
    var plain = true
    let choose: (String)->Void
    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing:10) {
                ForEach(Wall.all + (plain ? [Wall(id:Wall.plain,name:"Plain")] : [])) { wall in
                    let on = chosen == wall.id, name = wall.id == Wall.standard ? first ?? wall.name : wall.name
                    Button { choose(wall.id) } label: {
                        VStack(spacing:6) {
                            Group { if wall.id == Wall.standard, first != nil { Color.dusk.overlay(Image(systemName:"shuffle").font(.title).foregroundStyle(.white)) } else if let name = Wall.thumb(wall.id) { Image(name).resizable().scaledToFill() } else { Color.dusk } }
                                .frame(width:74,height:118).clipShape(RoundedRectangle(cornerRadius:15,style:.continuous))
                                .overlay(RoundedRectangle(cornerRadius:15,style:.continuous).strokeBorder(on ? Color.dawn : .clear,lineWidth:3))
                                .overlay(alignment:.bottomTrailing) { if on { Image(systemName:"checkmark.circle.fill").symbolRenderingMode(.palette).foregroundStyle(.white,Color.dawn).font(.title3).padding(6) } }
                            Text(name).font(.caption.weight(on ? .bold : .medium)).foregroundStyle(on ? Color.primary : Color.secondary).lineLimit(1).minimumScaleFactor(0.7).frame(width:78)
                        }
                    }.buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
                }
            }.padding(.horizontal,16)
        }.scrollIndicators(.hidden)
    }
}

/// Explanations that would otherwise stand below every setting.
struct Info: View {
    let title: String, text: String
    @State private var open = false
    init(_ title: String,_ text: String) { self.title = title; self.text = text }
    var body: some View {
        Button { open = true } label: { Image(systemName:"info.circle").font(.body).foregroundStyle(.secondary).frame(width:32,height:32).contentShape(Rectangle()) }
            .buttonStyle(.borderless).accessibilityLabel("About \(title)")
            .popover(isPresented:$open) {
                VStack(alignment:.leading,spacing:6) { Text(title).font(.headline); Text(text).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true) }
                    .padding(18).frame(width:300,alignment:.leading).presentationCompactAdaptation(.popover)
            }
    }
}

/// The title of a group of settings, with its explanation one tap away.
struct InfoHeader: View {
    let title: String, text: String
    init(_ title: String,_ text: String) { self.title = title; self.text = text }
    var body: some View { HStack(spacing:2) { Text(title); Info(title,text); Spacer() }.textCase(nil) }
}

enum Look: String, CaseIterable {
    case system, light, dark
    static let key = "look"
    var name: String { self == .system ? "Same as iPhone" : self == .light ? "Light" : "Dark" }
    /// Set on the windows, because a colour scheme that SwiftUI once preferred is not always given up again.
    @MainActor static func apply(_ look: Look,dark: Bool) {
        let style: UIUserInterfaceStyle = dark || look == .dark ? .dark : look == .light ? .light : .unspecified
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows where window.overrideUserInterfaceStyle != style { window.overrideUserInterfaceStyle = style }
        }
    }
}

// MARK: Landscape

/// Hills under a sky. `light` runs from night (0) over sunrise (about 0.5) to full day (1).
struct Landscape: View, Animatable {
    var light: Double
    /// Height of the horizon, as a share of the area.
    var lift = 0.0
    var animatableData: Double { get { light } set { light = newValue } }
    /// How bright it is at an hour of the day, about right for most of the year.
    static func light(at date: Date) -> Double {
        let c = Calendar.current.dateComponents([.hour,.minute],from:date), hour = Double(c.hour ?? 12) + Double(c.minute ?? 0)/60
        let curve = [(0.0,0.0),(4.5,0),(5.5,0.25),(6.5,0.5),(7.5,0.72),(9,0.92),(11,1),(15,1),(17,0.8),(18.5,0.55),(19.5,0.32),(21,0.08),(22,0),(24,0)]
        for (a,b) in zip(curve,curve.dropFirst()) where hour <= b.0 { return a.1 + (b.1-a.1)*(hour-a.0)/(b.0-a.0) }
        return 0
    }
    private typealias Tone = SIMD3<Double>
    private struct Hour { let at: Double, sky: [Int], land: [Int] }
    private static let hours = [
        Hour(at:0,sky:[0x0E1236,0x232A5E,0x4A4580],land:[0x343A72,0x232A58,0x141A3C]), Hour(at:0.3,sky:[0x26275C,0x6A4488,0xD9718A],land:[0x6C4A88,0x46386E,0x241F48]),
        Hour(at:0.55,sky:[0x4A4A94,0xE0708A,0xFFB97A],land:[0xB0668E,0x6E4A86,0x3A2C60]), Hour(at:0.8,sky:[0x5E8FD8,0xB9C8EE,0xFFE0B0],land:[0x86A6BE,0x4F8A96,0x2A5F70]),
        Hour(at:1,sky:[0x4FA0E4,0x9AD0F2,0xE6F4EE],land:[0x8CC4B4,0x55A38E,0x2F7D76])]
    private static func tone(_ hex: Int) -> Tone { Tone(Double(hex>>16 & 255),Double(hex>>8 & 255),Double(hex & 255))/255 }
    private static func color(_ light: Double,_ part: KeyPath<Hour,[Int]>,_ i: Int) -> Color {
        let next = hours.firstIndex { light <= $0.at } ?? hours.count-1, b = hours[next], a = hours[max(0,next-1)]
        let share = b.at > a.at ? (light-a.at)/(b.at-a.at) : 0, x = tone(a[keyPath:part][i]), mix = x + (tone(b[keyPath:part][i])-x)*share
        return Color(red:mix.x,green:mix.y,blue:mix.z)
    }
    private static let base = [0.66,0.76,0.88], swing = [0.075,0.05,0.035], wide = [5.1,4.3,3.1], shift = [0.6,2.2,4.4], fine = [11.7,9.1,8.3], turn = [1.9,0.3,2.7]
    private static func ridge(_ i: Int,_ x: Double) -> Double { base[i] + swing[i]*(sin(x*wide[i]+shift[i]) + 0.45*sin(x*fine[i]+turn[i])) }
    var body: some View {
        Canvas { context, size in
            let light = min(1,max(0,light)), w = size.width, h = size.height
            context.fill(Path(CGRect(origin:.zero,size:size)),with:.linearGradient(Gradient(colors:(0..<3).map { Self.color(light,\.sky,$0) }),startPoint:.zero,endPoint:CGPoint(x:0,y:h*(1-lift))))
            let dark = max(0,1-light*2.4)
            if dark > 0 {
                for i in 0..<34 {
                    let x = (Double(i)*0.61803).truncatingRemainder(dividingBy:1), y = (Double(i*i)*0.3177).truncatingRemainder(dividingBy:1)*0.6, r = 0.6+Double(i%4)*0.35
                    context.fill(Path(ellipseIn:CGRect(x:x*w-r,y:y*h-r,width:2*r,height:2*r)),with:.color(.white.opacity(dark*(0.4+Double(i%3)*0.25))))
                }
            }
            func disc(_ x: Double,_ y: Double,_ r: Double) -> Path { Path(ellipseIn:CGRect(x:x-r,y:y-r,width:2*r,height:2*r)) }
            if light < 0.3 {
                // The moon stays bright and sinks behind the hills; it only fades at the very end.
                let spot = CGPoint(x:w*0.76,y:h*(0.3+light*1.9)-h*lift), pale = Color(red:1,green:0.95,blue:0.82), left = min(1,(0.3-light)*12)
                context.fill(disc(spot.x,spot.y,60),with:.radialGradient(Gradient(colors:[pale.opacity(0.28*left),pale.opacity(0)]),center:spot,startRadius:10,endRadius:60))
                context.fill(disc(spot.x,spot.y,17),with:.color(pale.opacity(left)))
            }
            if light > 0.15 {
                let up = max(0,(light-0.2)/0.8), spot = CGPoint(x:w*0.72,y:h*(0.86-0.62*up)-h*lift), glow = Color(red:1,green:0.94,blue:0.72), shine = min(1,(light-0.15)*5)
                context.fill(disc(spot.x,spot.y,140),with:.radialGradient(Gradient(colors:[glow.opacity(0.8*shine),glow.opacity(0)]),center:spot,startRadius:0,endRadius:140))
                context.fill(disc(spot.x,spot.y,25),with:.color(Color(red:1,green:0.965,blue:0.83).opacity(shine)))
            }
            for i in 0..<3 {
                let tint = Self.color(light,\.land,i)
                var hill = Path(); hill.move(to:CGPoint(x:0,y:h))
                for x in stride(from:0.0,through:1.0,by:1.0/48) { hill.addLine(to:CGPoint(x:x*w,y:(Self.ridge(i,x)-lift)*h)) }
                hill.addLine(to:CGPoint(x:w,y:h)); hill.closeSubpath()
                if i == 2 {
                    for t in 0..<9 {
                        let x = (Double(t)*0.61803+0.07).truncatingRemainder(dividingBy:1), tall = [17.0,24,13][t%3], foot = CGPoint(x:x*w,y:(Self.ridge(2,x)-lift)*h+3)
                        hill.move(to:CGPoint(x:foot.x,y:foot.y-tall)); hill.addLine(to:CGPoint(x:foot.x+tall*0.3,y:foot.y)); hill.addLine(to:CGPoint(x:foot.x-tall*0.3,y:foot.y)); hill.closeSubpath()
                    }
                }
                context.fill(hill,with:.color(tint))
            }
        }.accessibilityHidden(true)
    }
}
/// The top of a main screen: the landscape of this hour with the title in front.
struct Banner<Content: View>: View {
    var light: Double
    var height: CGFloat = 168
    @ViewBuilder let content: Content
    var body: some View {
        content.foregroundStyle(.white).shadow(color:.black.opacity(0.28),radius:5,y:1)
            .frame(maxWidth:.infinity,minHeight:height,alignment:.topLeading)
            .background { Landscape(light:light).overlay(LinearGradient(colors:[.black.opacity(0.26),.clear],startPoint:.top,endPoint:.bottom))
                .clipShape(UnevenRoundedRectangle(bottomLeadingRadius:26,bottomTrailingRadius:26,style:.continuous)).ignoresSafeArea(edges:.top) }
            .environment(\.colorScheme,.dark)
    }
}

// MARK: Demonstrations

/// Shows in a few seconds, over and over, what a mission asks for.
struct MissionDemo: View {
    let mission: Mission
    @Environment(\.accessibilityReduceMotion) private var still
    private var ground: String {
        switch mission {
        case .hunt,.beat,.none: return "ground-warm"
        case .steps,.barcode,.shake,.photo,.squat,.tapping: return "ground-move"
        default: return "ground-mind"
        }
    }
    var body: some View {
        if still || mission == .none { Image(mission == .none ? ground : mission.picture).resizable().scaledToFit().clipShape(shape).accessibilityHidden(true) }
        else {
            Image(ground).resizable().scaledToFit().overlay {
                GeometryReader { area in
                    TimelineView(.animation(minimumInterval:1/30)) { time in
                        let p = (time.date.timeIntervalSinceReferenceDate/4.4).truncatingRemainder(dividingBy:1)
                        stage(p).frame(width:360,height:260).scaleEffect(area.size.width/360,anchor:.topLeading)
                    }
                }
            }.clipShape(shape).accessibilityHidden(true)
        }
    }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius:22,style:.continuous) }
    /// 0 before `from`, 1 after `to`, eased in between.
    private func ease(_ p: Double,_ from: Double,_ to: Double) -> Double { let x = min(1,max(0,(p-from)/(to-from))); return x*x*(3-2*x) }
    private func check(_ p: Double,at start: Double) -> some View {
        Image(systemName:"checkmark.circle.fill").symbolRenderingMode(.palette).foregroundStyle(.white,Color(red:0.18,green:0.66,blue:0.57)).font(.system(size:46))
            .scaleEffect(ease(p,start,start+0.05)).opacity(p > 0.95 ? 1-ease(p,0.95,1) : 1).position(x:296,y:58)
    }
    private func counter(_ n: Int) -> some View {
        Text("\(n)").font(.system(size:34,weight:.heavy,design:.rounded)).monospacedDigit().foregroundStyle(.white).padding(.horizontal,16).padding(.vertical,5).background(.black.opacity(0.28),in:Capsule()).position(x:62,y:44)
    }
    @ViewBuilder private func stage(_ p: Double) -> some View {
        switch mission {
        case .hunt:
            ZStack {
                Drawing("part-mug",150).position(x:196,y:146)
                Drawing("part-lens",190).position(x:90+118*ease(p,0.1,0.5),y:110+34*sin(ease(p,0.1,0.5)*Double.pi)+18*ease(p,0.1,0.5))
                check(p,at:0.6)
            }
        case .beat:
            let words = ["cup","sun","key","door"], now = Int(p*8)
            ZStack {
                ForEach(0..<4,id:\.self) { i in
                    let on = now % 4 == i
                    Text(words[i]).font(.system(size:28,weight:.heavy,design:.rounded)).foregroundStyle(on ? Color(red:0.55,green:0.16,blue:0.3) : .white).frame(width:118,height:66)
                        .background(on ? Color.white : .white.opacity(0.26),in:RoundedRectangle(cornerRadius:18,style:.continuous)).scaleEffect(on ? 1.1 : 1).position(x:i % 2 == 0 ? 114 : 246,y:i < 2 ? 88 : 172)
                }
            }
        case .steps:
            ZStack { Drawing(Int(p*16) % 2 == 0 ? "part-walkA" : "part-walkB",190).position(x:190,y:136); counter(Int(p*16)+1) }
        case .squat:
            let down = Int(p*6) % 2 == 1
            ZStack { Drawing(down ? "part-squatB" : "part-squatA",190).position(x:180,y:130); counter(Int(p*6+1)/2) }
        case .shake:
            ZStack { Drawing("part-phone",190).rotationEffect(.degrees(sin(p*Double.pi*18)*15)).offset(x:sin(p*Double.pi*18)*9).position(x:185,y:130); counter(Int(p*18)+1) }
        case .barcode:
            ZStack {
                Drawing("part-code",210).position(x:180,y:130)
                Capsule().fill(Color.dawn).frame(width:170,height:6).shadow(color:.dawn,radius:9).position(x:180,y:130+46*cos(p*Double.pi*4)).opacity(p < 0.7 ? 1 : 0)
                check(p,at:0.7)
            }
        case .photo:
            ZStack {
                Drawing("part-mug",140).position(x:180,y:132)
                RoundedRectangle(cornerRadius:16,style:.continuous).strokeBorder(.white,lineWidth:6).frame(width:210-26*ease(p,0.1,0.4),height:186-22*ease(p,0.1,0.4)).position(x:180,y:130)
                Color.white.opacity(p > 0.45 ? 0.9*(1-ease(p,0.45,0.62)) : 0)
                check(p,at:0.66)
            }
        case .memory:
            let lit = [1,3,8], taps = Int((p-0.46)/0.13)
            ZStack {
                ForEach(0..<9,id:\.self) { i in
                    let on = p < 0.34 ? lit.contains(i) : (lit.firstIndex(of:i).map { p > 0.46 && taps >= $0 } ?? false)
                    RoundedRectangle(cornerRadius:13,style:.continuous).fill(on ? Color(red:1,green:0.76,blue:0.36) : Color(red:0.52,green:0.53,blue:0.93)).frame(width:54,height:54).position(x:180+Double(i%3-1)*62,y:130+Double(i/3-1)*62)
                }
                check(p,at:0.88)
            }
        case .typing:
            let text = "Good morning", shown = String(text.prefix(Int(ease(p,0.08,0.7)*Double(text.count))))
            ZStack {
                HStack(spacing:3) { Text(shown).font(.system(size:29,weight:.bold,design:.rounded)).foregroundStyle(Color(red:0.23,green:0.14,blue:0.31)); Capsule().fill(Color.dawn).frame(width:3.5,height:32).opacity(Int(p*12) % 2 == 0 ? 1 : 0.2) }
                    .padding(.horizontal,16).frame(width:256,height:72,alignment:.leading).background(.white,in:RoundedRectangle(cornerRadius:18,style:.continuous)).position(x:172,y:140)
                check(p,at:0.76)
            }
        case .math: ZStack { sum(["7","+","5","="],answer:p > 0.45 ? "12" : "?"); check(p,at:0.62) }
        case .symbol: ZStack { sum(["8",p > 0.45 ? "−" : "?","2","="],answer:"6"); check(p,at:0.62) }
        case .tapping:
            let down = Int(p*20) % 2 == 1
            ZStack { Drawing("part-sun",170).scaleEffect(down ? 0.94 : 1).position(x:200,y:112); Drawing("part-hand",150).position(x:214,y:down ? 178 : 194); counter(Int(p*20)+1) }
        case .pairs:
            let faces = ["part-sun","part-mug","part-mug","part-sun"], up = [ease(p,0.08,0.18),ease(p,0.2,0.3)-ease(p,0.4,0.5),ease(p,0.72,0.8),ease(p,0.55,0.65)]
            ZStack {
                ForEach(0..<4,id:\.self) { i in
                    let x = i == 0 ? up[0]-ease(p,0.4,0.5)+ease(p,0.55,0.6) : i == 3 ? up[3] : i == 1 ? up[1] : 0
                    Group { if x > 0.5 { RoundedRectangle(cornerRadius:18,style:.continuous).fill(Color(red:1,green:0.98,blue:0.93)).overlay { Drawing(faces[i]).padding(8) } } else { Drawing("part-back") } }
                        .frame(width:92,height:92).scaleEffect(x:abs(2*x-1),y:1).position(x:180+(i % 2 == 0 ? -54 : 54),y:130+(i < 2 ? -54 : 54))
                }
                check(p,at:0.72)
            }
        case .puzzle:
            let swap = ease(p,0.3,0.55)
            ZStack {
                ForEach(0..<9,id:\.self) { i in
                    let from = i == 2 ? 6 : i == 6 ? 2 : i, x = Double(from%3)+(Double(i%3)-Double(from%3))*swap, y = Double(from/3)+(Double(i/3)-Double(from/3))*swap
                    Color.clear.overlay(alignment:.topLeading) { Image("wall-hills").resizable().frame(width:186,height:403).offset(x:-Double(i%3)*62,y:-Double(i/3)*62-150) }.frame(width:60,height:60).clipShape(RoundedRectangle(cornerRadius:9,style:.continuous))
                        .overlay { RoundedRectangle(cornerRadius:9,style:.continuous).strokeBorder(.white,lineWidth:(i == 2 || i == 6) && p > 0.12 && p < 0.58 ? 4 : 0) }.position(x:180+(x-1)*62,y:130+(y-1)*62).zIndex(i == 2 || i == 6 ? 1 : 0)
                }
                check(p,at:0.62)
            }
        case .colours:
            ZStack {
                HStack(spacing:10) { Image(systemName:"square.fill"); Text("RED") }.font(.system(size:42,weight:.black,design:.rounded)).foregroundStyle(ColourTrap.Tint.blue.color).frame(width:230,height:88).background(Color(white:0.1),in:RoundedRectangle(cornerRadius:20,style:.continuous)).position(x:180,y:82)
                ForEach(Array([ColourTrap.Tint.red,.blue,.green].enumerated()),id:\.offset) { i,tint in
                    Image(systemName:tint.shape).font(.system(size:32)).foregroundStyle(tint.color).frame(width:72,height:66).background(Color(white:0.16),in:RoundedRectangle(cornerRadius:16,style:.continuous))
                        .overlay { RoundedRectangle(cornerRadius:16,style:.continuous).strokeBorder(.white,lineWidth:i == 1 && p > 0.5 ? 4 : 0) }.position(x:98+Double(i)*82,y:186)
                }
                check(p,at:0.58)
            }
        case .none: EmptyView()
        }
    }
    private func sum(_ parts: [String],answer: String) -> some View {
        HStack(spacing:8) {
            ForEach(Array((parts+[answer]).enumerated()),id:\.offset) { _,text in
                Text(text).font(.system(size:32,weight:.heavy,design:.rounded)).foregroundStyle(.white).frame(width:text == "=" ? 26 : 54,height:60)
                    .background(text == "=" ? .clear : text == "?" ? Color.dawn : Color.white.opacity(0.24),in:RoundedRectangle(cornerRadius:15,style:.continuous))
            }
        }.position(x:180,y:138)
    }
}
