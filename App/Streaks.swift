import SwiftUI
import WakeCore

extension Badge {
    var picture: String { "badge-"+rawValue }
    var name: String {
        switch self {
        case .first: return "First morning"
        case .days3: return "3 in a row"
        case .days7: return "7 in a row"
        case .days30: return "30 in a row"
        case .days100: return "100 in a row"
        case .early: return "Early bird"
        case .calm: return "No snooze"
        case .quick: return "Lightning"
        case .weekend: return "Weekender"
        case .brain: return "Puzzle head"
        case .routine: return "Routine"
        case .nights: return "Night watch"
        }
    }
    var task: String {
        switch self {
        case .first: return "Finish an alarm."
        case .days3,.days7,.days30,.days100: return "Finish your alarms within \(Streak.limit) minutes on \(goal) mornings in a row."
        case .early: return "Be up before 6:00 on five days."
        case .calm: return "Ten mornings in a row without snoozing."
        case .quick: return "Finish an alarm within a minute, ten times."
        case .weekend: return "Get up in time on five weekend days."
        case .brain: return "Solve missions for 50 alarms."
        case .routine: return "Finish your morning routine ten times."
        case .nights: return "Track ten nights."
        }
    }
}
extension AlarmStore {
    var streak: Streak { Streak(data.wakes ?? [],now:Date()) }
    var badges: [Badge:Int] { Badge.progress(data.wakes ?? [],routines:data.routinesDone?.count ?? 0,nights:data.sleep.filter { $0.end != nil }.count,now:Date()) }
}

/// The last seven days as suns: in time, late, or no alarm.
struct StreakCard: View {
    @EnvironmentObject private var store: AlarmStore
    let now: Date
    var body: some View {
        let streak = store.streak, badges = store.badges, won = Badge.allCases.filter { (badges[$0] ?? 0) >= $0.goal }
        VStack(spacing:14) {
            HStack(spacing:12) {
                Drawing(streak.current > 0 ? "feeling-bright" : "feeling-drowsy",62)
                VStack(alignment:.leading,spacing:0) {
                    Text("\(streak.current)").font(.system(size:40,weight:.bold,design:.rounded)).monospacedDigit()
                    Text(streak.current == 1 ? "morning in time" : "mornings in a row").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                }
                Spacer(minLength:0)
                HStack(spacing:-14) { ForEach(won.suffix(3),id:\.self) { Drawing($0.picture,48) } }
                Image(systemName:"chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
            }
            HStack(spacing:0) { ForEach((0..<7).reversed(),id:\.self) { back in day(back,streak) } }
        }.foregroundStyle(Color.primary).card().contentShape(Rectangle())
    }
    private func day(_ back: Int,_ streak: Streak) -> some View {
        let calendar = Calendar.current, date = calendar.startOfDay(for:calendar.date(byAdding:.day,value:-back,to:now) ?? now), good = streak.days[date]
        return VStack(spacing:5) {
            Text(date.formatted(.dateTime.weekday(.narrow))).font(.caption2.weight(.semibold)).foregroundStyle(back == 0 ? Color.primary : .secondary)
            Group {
                if good == true { Drawing("part-sun",30) }
                else if good == false { Image(systemName:"xmark").font(.caption.bold()).foregroundStyle(.secondary).frame(width:22,height:22).background(Color.primary.opacity(0.08),in:Circle()) }
                else { Circle().fill(Color.primary.opacity(0.14)).frame(width:6,height:6) }
            }.frame(height:30)
        }.frame(maxWidth:.infinity).accessibilityElement().accessibilityLabel("\(date.formatted(.dateTime.weekday(.wide))), \(good == nil ? "no alarm" : good! ? "in time" : "late")")
    }
}

struct BadgePage: View {
    @EnvironmentObject private var store: AlarmStore
    @Environment(\.dismiss) private var dismiss
    @State private var open: Badge?
    var body: some View {
        let streak = store.streak, progress = store.badges
        NavigationStack {
            ScrollView {
                VStack(spacing:16) {
                    HStack(spacing:10) { fact(streak.current,"now","part-sun"); fact(streak.best,"best","feeling-bright") }
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10),count:3),spacing:10) {
                        ForEach(Badge.allCases,id:\.self) { badge in
                            let value = progress[badge] ?? 0, won = value >= badge.goal
                            Button { open = badge } label: {
                                VStack(spacing:6) {
                                    Drawing(badge.picture,82).grayscale(won ? 0 : 1).opacity(won ? 1 : 0.4)
                                    Text(badge.name).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                                    if won { Label("Done",systemImage:"checkmark").font(.caption2.weight(.bold)).foregroundStyle(Color.leaf) }
                                    else { ProgressView(value:Double(value),total:Double(badge.goal)).tint(.dawn).padding(.horizontal,8).frame(height:14) }
                                }.foregroundStyle(Color.primary).frame(maxWidth:.infinity).card(10)
                            }.buttonStyle(.plain).accessibilityElement(children:.ignore).accessibilityLabel(badge.name).accessibilityValue(won ? "Done" : "\(value) of \(badge.goal)").accessibilityAddTraits(.isButton)
                        }
                    }
                }.padding(16)
            }.background(Color.night).navigationTitle("Streak and badges").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.topBarLeading) { Info("Streak","A morning counts when every alarm was finished within \(Streak.limit) minutes of its first ring. Days without an alarm do not break the streak.") }
                ToolbarItem(placement:.topBarTrailing) { Button("Close") { dismiss() } }
            }
            .sheet(item:$open) { badge in
                let value = progress[badge] ?? 0
                VStack(spacing:12) {
                    Drawing(badge.picture,170).grayscale(value >= badge.goal ? 0 : 1).opacity(value >= badge.goal ? 1 : 0.5)
                    Text(badge.name).font(.title2.bold())
                    Text(badge.task).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Text("\(value) / \(badge.goal)").font(.system(.title3,design:.rounded).bold()).monospacedDigit()
                }.padding(24).frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.night).presentationDetents([.medium])
            }
        }
    }
    private func fact(_ value: Int,_ label: String,_ picture: String) -> some View {
        HStack(spacing:10) {
            Drawing(picture,46)
            VStack(alignment:.leading,spacing:0) { Text("\(value)").font(.system(.title,design:.rounded).bold()).monospacedDigit(); Text(label).font(.footnote).foregroundStyle(.secondary) }
        }.frame(maxWidth:.infinity,alignment:.leading).card(12).accessibilityElement(children:.combine)
    }
}
extension Badge: Identifiable { public var id: String { rawValue } }
