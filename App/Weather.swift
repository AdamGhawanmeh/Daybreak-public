import SwiftUI
import CoreLocation
import UserNotifications
import WakeCore

/// Weather for one place. Until a place is chosen this class sends nothing and does not touch location services.
@MainActor final class WeatherModel: NSObject, ObservableObject {
    static let shared = WeatherModel()
    enum Trouble: Equatable { case offline, unavailable, denied, lost
        var text: String {
            switch self {
            case .offline: return "You are offline."
            case .unavailable: return "The weather service did not answer."
            case .denied: return "Location access is off for Daybreak. Search for a place instead, or allow it in Settings."
            case .lost: return "Your location could not be found. Search for a place instead."
            }
        }
    }
    @Published private(set) var cache: WeatherCache?
    @Published private(set) var forecast: Forecast?
    @Published private(set) var loading = false
    @Published private(set) var trouble: Trouble?
    private static let key = "weather"
    private var manager: CLLocationManager?
    /// A location was asked for and has not arrived.
    private var locating = false
    private var task: Task<Void,Never>?
    private var tried = Date.distantPast
    /// Keeps no cookies, credentials or responses, and replaces headers that would name the device's system and languages.
    private let session: URLSession = {
        let setup = URLSessionConfiguration.ephemeral
        setup.urlCache = nil; setup.httpCookieStorage = nil; setup.httpShouldSetCookies = false; setup.urlCredentialStorage = nil
        setup.timeoutIntervalForRequest = 15
        setup.httpAdditionalHeaders = ["User-Agent":"Daybreak","Accept-Language":"en"]
        return URLSession(configuration:setup)
    }()
    override private init() {
        super.init()
        guard let data = UserDefaults.standard.data(forKey:Self.key), let saved = try? JSONDecoder().decode(WeatherCache.self,from:data) else { return }
        cache = saved
        forecast = saved.payload.flatMap { try? OpenMeteo.forecast($0) }
    }
    private func keep(_ next: WeatherCache?) {
        cache = next
        if let next, let data = try? JSONEncoder().encode(next) { UserDefaults.standard.set(data,forKey:Self.key) }
        else { UserDefaults.standard.removeObject(forKey:Self.key) }
    }
    func choose(_ place: WeatherPlace) {
        locating = false
        if cache?.place != place { keep(WeatherCache(place:place)); forecast = nil }
        load(place)
    }
    func remove() {
        task?.cancel(); locating = false; manager = nil
        loading = false; trouble = nil; forecast = nil; tried = .distantPast
        keep(nil); writeNote()
    }
    // MARK: Note after getting up
    private static let note = "morning-weather"
    /// An alarm was finished. Today opens and refreshes the forecast, which rewrites the note with current values.
    func gotUp(at now: Date = Date()) {
        let settings = UserDefaults.standard
        guard settings.bool(forKey:"weatherNote"), cache != nil, let date = MorningNote.date(afterAlarmEndedAt:now,last:settings.object(forKey:"weatherNoteAt") as? Date) else { return }
        settings.set(date,forKey:"weatherNoteAt")
        writeNote()
    }
    /// Replaces a note that has not appeared yet, or withdraws it when there is no forecast for that day.
    func writeNote() {
        let center = UNUserNotificationCenter.current(), settings = UserDefaults.standard
        center.removePendingNotificationRequests(withIdentifiers:[Self.note])
        guard settings.bool(forKey:"weatherNote"), let date = settings.object(forKey:"weatherNoteAt") as? Date, date > Date(), let today = forecast?.today(at:date) else { return }
        let unit = WeatherUnit(rawValue:settings.string(forKey:"weatherUnit") ?? "")?.unit ?? WeatherUnit.automatic.unit
        let content = UNMutableNotificationContent()
        content.title = "\(today.sky.name), up to \(unit.text(today.high))"
        content.body = ["Low \(unit.text(today.low))",today.rainChance.map { "\($0)% chance of rain" },forecast?.changeFromYesterday(at:date).map(unit.comparison)].compactMap { $0 }.joined(separator:" · ")
        center.add(UNNotificationRequest(identifier:Self.note,content:content,trigger:UNTimeIntervalNotificationTrigger(timeInterval:max(1,date.timeIntervalSinceNow),repeats:false)))
    }
    /// Called while Today is on screen. A failure waits five minutes unless the user asks again.
    func refresh(asked: Bool = false) {
        guard let cache, !loading, UIApplication.shared.applicationState == .active else { return }
        guard asked || (!cache.isFresh(at:Date()) && Date().timeIntervalSince(tried) > 300) else { return }
        if cache.place.follows { locate() } else { load(cache.place) }
    }
    /// The only path to a location prompt. It runs from the button, and later for a place that was found this way.
    func locate() {
        task?.cancel()
        let manager = self.manager ?? CLLocationManager()
        self.manager = manager
        manager.desiredAccuracy = kCLLocationAccuracyReduced
        manager.delegate = self
        locating = true; loading = true; trouble = nil; tried = Date()
        proceed(manager)
    }
    private func proceed(_ manager: CLLocationManager) {
        guard locating else { return }
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse,.authorizedAlways: manager.requestLocation()
        default: fail(.denied)
        }
    }
    private func fail(_ reason: Trouble) { locating = false; loading = false; trouble = reason }
    private func located(_ latitude: Double,_ longitude: Double) {
        guard locating else { return }
        locating = false
        let place = WeatherPlace(name:"Current location",latitude:latitude,longitude:longitude,follows:true)
        // Crossing into the next grid cell keeps the old weather on screen until the new one is here.
        if cache?.place.follows != true { keep(WeatherCache(place:place)); forecast = nil }
        load(place)
    }
    private func load(_ place: WeatherPlace) {
        task?.cancel()
        loading = true; trouble = nil; tried = Date()
        task = Task {
            var problem: Trouble?
            do {
                let data = try await fetch(OpenMeteo.forecastURL(place)), next = try OpenMeteo.forecast(data)
                guard !Task.isCancelled else { return }
                forecast = next
                keep(WeatherCache(place:place,fetched:Date(),payload:data))
                writeNote()
            } catch { problem = Self.reason(error) }
            guard !Task.isCancelled else { return }
            trouble = problem; loading = false
        }
    }
    static func reason(_ error: Error) -> Trouble {
        guard let code = (error as? URLError)?.code else { return .unavailable }
        return [.notConnectedToInternet,.networkConnectionLost,.dataNotAllowed,.internationalRoamingOff].contains(code) ? .offline : .unavailable
    }
    private func fetch(_ url: URL) async throws -> Data {
        let (data,response) = try await session.data(from:url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }
    func search(_ text: String) async throws -> [WeatherPlace] {
        guard let url = OpenMeteo.searchURL(text,language:Locale.current.language.languageCode?.identifier ?? "en") else { return [] }
        return try OpenMeteo.places(await fetch(url))
    }
}
extension WeatherModel: CLLocationManagerDelegate {
    // The manager is created on the main thread, so it calls back there.
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            // Also called right after creation, while the answer is still open.
            if manager.authorizationStatus != .notDetermined { proceed(manager) }
        }
    }
    nonisolated func locationManager(_ manager: CLLocationManager,didUpdateLocations locations: [CLLocation]) {
        guard let spot = locations.last?.coordinate else { return }
        MainActor.assumeIsolated { located(spot.latitude,spot.longitude) }
    }
    nonisolated func locationManager(_ manager: CLLocationManager,didFailWithError error: Error) {
        let denied = (error as? CLError)?.code == .denied
        MainActor.assumeIsolated { if locating { fail(denied ? .denied : .lost) } }
    }
}

extension Sky {
    var name: String {
        switch self {
        case .clear: return "Clear"
        case .partlyCloudy: return "Partly cloudy"
        case .cloudy: return "Cloudy"
        case .fog: return "Fog"
        case .drizzle: return "Drizzle"
        case .rain: return "Rain"
        case .sleet: return "Freezing rain"
        case .snow: return "Snow"
        case .storm: return "Thunderstorm"
        case .unknown: return "No description"
        }
    }
    func symbol(day: Bool = true) -> String {
        switch self {
        case .clear: return day ? "sun.max.fill" : "moon.stars.fill"
        case .partlyCloudy: return day ? "cloud.sun.fill" : "cloud.moon.fill"
        case .cloudy: return "cloud.fill"
        case .fog: return "cloud.fog.fill"
        case .drizzle: return "cloud.drizzle.fill"
        case .rain: return "cloud.rain.fill"
        case .sleet: return "cloud.sleet.fill"
        case .snow: return "cloud.snow.fill"
        case .storm: return "cloud.bolt.rain.fill"
        case .unknown: return "thermometer.medium"
        }
    }
}
enum WeatherUnit: String, CaseIterable {
    case automatic, celsius, fahrenheit
    var name: String { self == .automatic ? "Automatic" : self == .celsius ? "°C" : "°F" }
    var unit: TemperatureUnit {
        switch self {
        case .automatic: return UnitTemperature(forLocale:.current,usage:.weather) == .fahrenheit ? .fahrenheit : .celsius
        case .celsius: return .celsius
        case .fahrenheit: return .fahrenheit
        }
    }
}
extension TemperatureUnit {
    func text(_ celsius: Double) -> String { "\(degrees(celsius))°" }
    /// Compares today's high with yesterday's.
    func comparison(_ change: Double) -> String {
        let gap = steps(change)
        return gap == 0 ? "About as warm as yesterday" : "\(abs(gap))° \(gap > 0 ? "warmer" : "colder") than yesterday"
    }
}
private func windText(_ kmh: Double) -> String {
    Locale.current.measurementSystem == .metric ? "\(Int(kmh.rounded())) km/h" : "\(Int((kmh*0.621371).rounded())) mph"
}

struct WeatherCredit: View {
    var full = false
    var body: some View {
        VStack(alignment:.leading,spacing:4) {
            Link("Weather data by Open-Meteo.com",destination:URL(string:"https://open-meteo.com/")!)
            if full {
                Link("Place search based on GeoNames",destination:URL(string:"https://www.geonames.org/")!)
                Link("Both under CC BY 4.0. Daybreak rounds the values.",destination:URL(string:"https://creativecommons.org/licenses/by/4.0/")!)
            }
        }.font(.caption).tint(.secondary)
    }
}

/// The weather at the top of Today.
struct WeatherHeader: View {
    @ObservedObject private var model = WeatherModel.shared
    @AppStorage("weatherUnit") private var choice = WeatherUnit.automatic
    let now: Date
    let add: ()->Void, open: ()->Void
    var body: some View {
        if let cache = model.cache {
            VStack(alignment:.leading,spacing:10) {
                if let forecast = model.forecast, let current = forecast.current(at:now) {
                    Button(action:open) { summary(cache,forecast,current) }.buttonStyle(.plain).accessibilityHint("Opens the forecast")
                    if !model.loading, let trouble = model.trouble { Text(trouble.text).font(.footnote).foregroundStyle(.orange) }
                } else {
                    HStack(spacing:12) {
                        if model.loading { ProgressView() } else { Image(systemName:model.trouble == .offline ? "wifi.slash" : "cloud.fill").foregroundStyle(.secondary) }
                        Text(model.loading ? "Getting the weather" : model.trouble?.text ?? "No current weather.").font(.subheadline)
                        Spacer(minLength:0)
                    }
                }
                if !model.loading, model.trouble != nil || model.forecast?.current(at:now) == nil {
                    HStack(spacing:8) {
                        Button("Try again") { model.refresh(asked:true) }.buttonStyle(Secondary())
                        Button("Change place",action:add).buttonStyle(Secondary())
                    }
                }
                HStack {
                    WeatherCredit()
                    Spacer()
                    if let fetched = cache.fetched, !cache.isFresh(at:now), !model.loading {
                        Text("Updated \(fetched.formatted(.relative(presentation:.named)))").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }.card()
        } else {
            Button(action:add) {
                HStack(spacing:14) {
                    Image(systemName:"cloud.sun.fill").symbolRenderingMode(.multicolor).font(.title2)
                    VStack(alignment:.leading,spacing:2) {
                        Text("Add weather").font(.headline)
                        Text("Off until you choose a place").font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName:"plus").font(.footnote.bold()).foregroundStyle(.tertiary)
                }.contentShape(Rectangle()).card()
            }.buttonStyle(.plain)
        }
    }
    private func summary(_ cache: WeatherCache,_ forecast: Forecast,_ current: Forecast.Sample) -> some View {
        let unit = choice.unit, today = forecast.today(at:now)
        return HStack(spacing:14) {
            Image(systemName:current.sky.symbol(day:current.isDay)).symbolRenderingMode(.multicolor).font(.system(size:38)).frame(width:52)
            VStack(alignment:.leading,spacing:2) {
                Text(cache.place.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text([current.sky.name,today.map { "\(unit.text($0.high)) / \(unit.text($0.low))" }].compactMap { $0 }.joined(separator:" · ")).font(.footnote).foregroundStyle(.secondary)
                if let change = forecast.changeFromYesterday(at:now) { Text(unit.comparison(change)).font(.footnote).foregroundStyle(.secondary) }
            }
            Spacer(minLength:0)
            Text(unit.text(current.temperature)).font(.system(size:40,weight:.bold,design:.rounded)).monospacedDigit()
        }.contentShape(Rectangle()).accessibilityElement(children:.combine)
    }
}

struct WeatherDetail: View {
    @ObservedObject private var model = WeatherModel.shared
    @AppStorage("weatherUnit") private var choice = WeatherUnit.automatic
    @Environment(\.dismiss) private var dismiss
    @State private var changing = false
    let now: Date
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    if let forecast = model.forecast, let current = forecast.current(at:now) { content(forecast,current) }
                    else { Text(model.trouble?.text ?? "No current weather.").foregroundStyle(.secondary) }
                    SectionTitle("Units and place")
                    VStack(spacing:12) {
                        Picker("Temperature",selection:$choice) { ForEach(WeatherUnit.allCases,id:\.self) { Text($0.name).tag($0) } }.pickerStyle(.segmented)
                        HStack(spacing:8) {
                            Button("Change place") { changing = true }.buttonStyle(Secondary())
                            Button("Remove weather",role:.destructive) { model.remove(); dismiss() }.buttonStyle(Secondary())
                        }
                    }.card()
                    Text("Removing the weather deletes the saved place and forecast.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal,4)
                    WeatherCredit(full:true).padding(.horizontal,4).padding(.top,4)
                }.padding(.horizontal,16).padding(.bottom,24)
            }.background(Color.night).navigationTitle(model.cache?.place.name ?? "Weather").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
            .sheet(isPresented:$changing) { WeatherSetup() }
        }
    }
    @ViewBuilder private func content(_ forecast: Forecast,_ current: Forecast.Sample) -> some View {
        let unit = choice.unit, today = forecast.today(at:now)
        VStack(spacing:4) {
            Image(systemName:current.sky.symbol(day:current.isDay)).symbolRenderingMode(.multicolor).font(.system(size:54)).frame(height:62)
            Text(unit.text(current.temperature)).font(.system(size:64,weight:.bold,design:.rounded)).monospacedDigit()
            Text(current.sky.name).font(.headline)
            if let today { Text("High \(unit.text(today.high)) · Low \(unit.text(today.low))").foregroundStyle(.secondary) }
            if let change = forecast.changeFromYesterday(at:now) { Text(unit.comparison(change)).font(.subheadline).foregroundStyle(.secondary) }
        }.frame(maxWidth:.infinity).padding(.vertical,8).accessibilityElement(children:.combine)
        HStack(spacing:8) {
            StatTile(title:"Rain",value:percent(current.rainChance),note:"Chance this hour")
            StatTile(title:"Wind",value:current.wind.map(windText) ?? "–",note:"At 10 m height")
            StatTile(title:"Humidity",value:percent(current.humidity),note:"Outdoors")
        }
        SectionTitle("Next hours")
        ScrollView(.horizontal) {
            HStack(spacing:18) {
                ForEach(forecast.hours(from:now)) { hour in
                    VStack(spacing:8) {
                        Text(text(hour.date,.dateTime.hour(),forecast.zone)).font(.caption).foregroundStyle(.secondary)
                        Image(systemName:hour.sky.symbol(day:hour.isDay)).symbolRenderingMode(.multicolor).frame(height:22)
                        Text(unit.text(hour.temperature)).font(.subheadline.weight(.semibold)).monospacedDigit()
                        Text(percent(hour.rainChance)).font(.caption).foregroundStyle(Color.sky)
                    }.accessibilityElement(children:.ignore)
                    .accessibilityLabel("\(text(hour.date,.dateTime.hour(),forecast.zone)), \(hour.sky.name), \(unit.text(hour.temperature)), rain \(percent(hour.rainChance))")
                }
            }.padding(16)
        }.scrollIndicators(.hidden).background(Color.panel,in:RoundedRectangle(cornerRadius:18,style:.continuous))
        SectionTitle("Next days")
        VStack(spacing:14) {
            ForEach(forecast.days(from:now)) { day in
                HStack(spacing:10) {
                    Text(day.id == today?.id ? "Today" : text(day.date,.dateTime.weekday(.wide),forecast.dayZone)).frame(maxWidth:.infinity,alignment:.leading)
                    Text(percent(day.rainChance)).font(.footnote).foregroundStyle(Color.sky).frame(width:44,alignment:.trailing)
                    Image(systemName:day.sky.symbol()).symbolRenderingMode(.multicolor).frame(width:34)
                    Text(unit.text(day.low)).foregroundStyle(.secondary).frame(width:42,alignment:.trailing)
                    Text(unit.text(day.high)).fontWeight(.semibold).frame(width:42,alignment:.trailing)
                }.monospacedDigit().accessibilityElement(children:.ignore)
                .accessibilityLabel("\(text(day.date,.dateTime.weekday(.wide),forecast.dayZone)), \(day.sky.name), high \(unit.text(day.high)), low \(unit.text(day.low)), rain \(percent(day.rainChance))")
            }
        }.font(.subheadline).card()
    }
    private func percent(_ value: Int?) -> String { value.map { "\($0)%" } ?? "–" }
    private func text(_ date: Date,_ style: Date.FormatStyle,_ zone: TimeZone) -> String {
        var style = style; style.timeZone = zone
        return date.formatted(style)
    }
}

struct WeatherSetup: View {
    @ObservedObject private var model = WeatherModel.shared
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var results: [WeatherPlace]?
    @State private var searching = false
    @State private var problem: String?
    /// The location button was used in this sheet, so its outcome belongs here.
    @State private var asked = false
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Daybreak gets the weather from Open-Meteo, a free weather service. It receives your place rounded to about 11 km, the text and language of a search and, like any website, your IP address. Your name, alarms and device ID are never sent. The place is stored on this iPhone.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Link("How Open-Meteo handles data",destination:URL(string:"https://open-meteo.com/en/terms")!).font(.subheadline)
                }.listRowBackground(Color.panel)
                Section {
                    HStack {
                        TextField("City or postcode",text:$text).textInputAutocapitalization(.words).autocorrectionDisabled().submitLabel(.search).onSubmit(search)
                        if searching { ProgressView() } else { Button("Search",action:search).disabled(text.trimmingCharacters(in:.whitespaces).count < 2) }
                    }
                    if let results {
                        if results.isEmpty { Text("No place found.").foregroundStyle(.secondary) }
                        ForEach(results) { place in
                            Button { model.choose(place); dismiss() } label: {
                                VStack(alignment:.leading,spacing:2) {
                                    Text(place.name).foregroundStyle(.white)
                                    if !place.detail.isEmpty { Text(place.detail).font(.footnote).foregroundStyle(.secondary) }
                                }
                            }
                        }
                    }
                    if let problem { Text(problem).font(.footnote).foregroundStyle(.orange) }
                } header: { Text("Search for a place") } footer: { Text("Nothing is sent before you tap Search.") }.listRowBackground(Color.panel)
                Section {
                    Button { asked = true; model.locate() } label: {
                        HStack { Label("Use approximate location",systemImage:"location.fill"); Spacer(); if asked && model.loading { ProgressView() } }
                    }.disabled(asked && model.loading)
                    if asked, let trouble = model.trouble, trouble == .denied || trouble == .lost {
                        Text(trouble.text).font(.footnote).foregroundStyle(.orange)
                        if trouble == .denied { Link("Open iOS settings",destination:URL(string:UIApplication.openSettingsURLString)!) }
                    }
                } header: { Text("Or follow where you are") } footer: { Text("Read only while Daybreak is open, each time the weather is refreshed.") }.listRowBackground(Color.panel)
                Section { WeatherCredit(full:true) }.listRowBackground(Color.clear)
            }.scrollContentBackground(.hidden).background(Color.night)
            .navigationTitle("Add weather").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Close") { dismiss() } }
            .onChange(of:model.loading) { _,loading in if asked, !loading, model.trouble != .denied, model.trouble != .lost { dismiss() } }
        }
    }
    private func search() {
        guard !searching else { return }
        searching = true; problem = nil
        Task {
            do { results = try await model.search(text) } catch { results = nil; problem = WeatherModel.reason(error).text }
            searching = false
        }
    }
}
