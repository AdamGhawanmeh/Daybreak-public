import SwiftUI
import WakeCore

/// One line a day, all written for Daybreak. New lines go at the end, so the order of the others stays the same.
enum Quotes {
    static func today(_ now: Date) -> String { lines[DailyPick.index(on:now,count:lines.count)] }
    static let lines = [
        "The day has not made up its mind yet. Go and help it.",
        "Open the curtains before you open an app.",
        "Yesterday sent no invoice. Start with a clean page.",
        "Being up is half of being ready.",
        "A made bed is a small room put in order.",
        "You do not owe the morning a smile, only your feet on the floor.",
        "Let the first thing you finish be a glass of water.",
        "Early light is patient. It waited for you.",
        "Pick one thing that would make tonight feel well earned.",
        "A slow start still counts as a start.",
        "The kettle is already doing its part.",
        "Your future self is watching the clock and rooting for you.",
        "Stretch first. Plans fit better in a longer body.",
        "Nobody has used today before you.",
        "Leave five minutes empty and see who turns up.",
        "Ordinary mornings hold most of a life. Treat this one well.",
        "The bed will be there tonight, and kinder for the wait.",
        "Do the small brave thing before breakfast.",
        "Fog lifts from the ground up. So do you.",
        "Say good morning to someone who will not expect it.",
        "What you dread is usually shorter than the dreading.",
        "Birds start singing before they can see. Take the hint.",
        "Trade ten minutes of scrolling for ten minutes of sky.",
        "Your list may be long, but it still has a first line.",
        "Rested or not, you are here, and here is where it begins.",
        "Put on the good socks. It is that kind of day now.",
        "A calm morning is built the evening before. Lay one brick tonight.",
        "Move the hard task up. It weighs less at nine than at four.",
        "Sunrise has never once been cancelled.",
        "You can be sleepy and still be on your way.",
        "Give the day a title and then write toward it.",
        "Breakfast is a meeting with yourself. Do not skip it.",
        "The alarm asked a question. You answered it.",
        "Make the first hour yours and lend out the rest.",
        "Progress often looks like putting on shoes.",
        "Let some cold air in. The room has been asleep too.",
        "Keep one promise before noon.",
        "Energy likes company. Start moving and it joins in.",
        "Not every day needs a mountain. A good walk will do.",
        "Forgive last night's plan and make a smaller one.",
        "The quiet before eight is free and there is plenty of it.",
        "Look out of the window until you notice something new.",
        "Begin badly if you must. Tidy it up at ten.",
        "Your body woke up. Now invite your attention.",
        "A song and a shower have rescued worse mornings than this.",
        "Decide once, then let the decision carry you.",
        "Some days are bread, some are cake. Both start with flour.",
        "The person you want to be also has to find their slippers.",
        "Leave the house a little better lit than you found it.",
        "Ask what the day needs before you ask what it wants.",
        "Curiosity is lighter to carry than worry.",
        "You have woken up every single time so far. Impressive record.",
        "Write down the thought that woke you, then let it go.",
        "Good days are mostly unremarkable things done kindly.",
        "Walk to the brightest spot in your home and stand there a while.",
        "Nothing is late yet.",
        "Aim for done by lunch and pleased by dinner.",
        "Borrow some courage from the coffee and pay it back by evening.",
        "Today is small enough to hold. Pick it up.",
        "Even the sun takes a while to get all the way up.",
        "Do one thing slowly this morning, on purpose.",
        "Your mood is weather. Your next step is a road.",
        "If the plan is too big for the morning, cut it in two.",
        "Greet the mirror like an old friend who slept badly.",
        "There is a version of today you will be glad about. Head that way.",
        "Lights on, blanket off, onward.",
        "The first yes of the day was getting up.",
        "Tomorrow gets easier each time you do this."
    ]
}

struct QuoteCard: View {
    @AppStorage("savedLines") private var stored = Data()
    let now: Date
    let showSaved: ()->Void
    var body: some View {
        let line = Quotes.today(now), saved = SavedLines.read(stored), on = saved.contains(line)
        VStack(alignment:.leading,spacing:14) {
            Text(line).font(.system(.title3,design:.serif).weight(.medium)).fixedSize(horizontal:false,vertical:true)
            HStack(spacing:4) {
                if !saved.isEmpty { Button("Saved lines (\(saved.count))",action:showSaved).font(.footnote.weight(.semibold)).tint(.secondary) }
                Spacer()
                Button { stored = SavedLines.write(on ? saved.filter { $0 != line } : [line] + saved) } label: {
                    Image(systemName:on ? "bookmark.fill" : "bookmark").frame(width:44,height:44).contentTransition(.symbolEffect(.replace))
                }.accessibilityLabel(on ? "Remove bookmark" : "Bookmark this line").sensoryFeedback(.selection,trigger:on)
                ShareLink(item:line) { Image(systemName:"square.and.arrow.up").frame(width:44,height:44) }.accessibilityLabel("Share this line")
            }
        }.card()
    }
}
/// Bookmarks hold the text itself, so they outlive changes to the list.
enum SavedLines {
    static func read(_ data: Data) -> [String] { (try? JSONDecoder().decode([String].self,from:data)) ?? [] }
    static func write(_ lines: [String]) -> Data { (try? JSONEncoder().encode(lines)) ?? Data() }
}
struct SavedLinesPage: View {
    @AppStorage("savedLines") private var stored = Data()
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let saved = SavedLines.read(stored)
        NavigationStack {
            List {
                ForEach(saved,id:\.self) { line in
                    HStack {
                        Text(line)
                        Spacer()
                        ShareLink(item:line) { Image(systemName:"square.and.arrow.up") }.buttonStyle(.borderless).accessibilityLabel("Share this line")
                    }.listRowBackground(Color.panel)
                }.onDelete { set in stored = SavedLines.write(saved.enumerated().filter { !set.contains($0.offset) }.map(\.element)) }
            }.scrollContentBackground(.hidden).background(Color.night)
            .overlay { if saved.isEmpty { ContentUnavailableView { VStack { Scenery("noLines"); Text("No saved lines") } } description: { Text("Bookmark a line on Today.") } } }
            .navigationTitle("Saved lines").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
        }
    }
}
