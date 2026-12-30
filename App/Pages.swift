import SwiftUI
import WakeCore

struct TodayView: View {
    @EnvironmentObject var store: AlarmStore
    @Binding var tab: Int
    @AppStorage("mood") private var mood = ""
    let now: Date
    var body: some View {
        let hour = Calendar.current.component(.hour,from:now)
        ScrollView {
            VStack(alignment:.leading,spacing:12) {
                Text(now.formatted(.dateTime.weekday(.wide).month(.wide).day())).font(.subheadline.bold()).foregroundStyle(.secondary)
                Text(hour < 12 ? "Good morning!" : hour < 18 ? "Good afternoon!" : "Good evening!").font(.largeTitle.bold())
                Image(systemName:hour < 18 ? "sun.max.fill":"moon.stars.fill")
                    .symbolRenderingMode(.multicolor).font(.system(size:64)).frame(maxWidth:.infinity).padding(.vertical,12)
                VStack(alignment:.leading,spacing:14) {
                    Text("How do you feel?").font(.headline)
                    HStack {
                        ForEach(["😴","😔","😐","🙂","🤩"],id:\.self) { emoji in
                            let value = now.formatted(date:.numeric,time:.omitted)+emoji
                            Button(emoji){mood = value}.font(.title).frame(maxWidth:.infinity).padding(.vertical,6)
                                .background(mood == value ? Color.dawn.opacity(0.35) : .clear,in:Circle())
                        }
                    }
                }.card()
                if let check = store.data.alarms.compactMap(\.checkAt).filter({$0 > now}).min() {
                    Label("Wake Up Check in \(check,style:.timer)",systemImage:"bell.fill").padding().foregroundStyle(Color.sky)
                }
                Button {tab = 0} label:{
                    HStack {
                        Label("Next alarm",systemImage:"alarm.fill")
                        Spacer()
                        if let due = store.data.alarms.filter({$0.rule.enabled}).map(\.due).min(){Text(due,style:.time)}
                        else { Text("Set alarm") }
                        Image(systemName:"chevron.right")
                    }.foregroundStyle(.white).card()
                }
            }.padding(.horizontal,16).padding(.vertical,12)
        }.background(LinearGradient(colors:[Color.indigo.opacity(0.38),.night],startPoint:.top,endPoint:.center))
    }
}
