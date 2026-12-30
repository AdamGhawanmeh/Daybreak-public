import Foundation

/// Where the weather is for. Only ever holds coordinates rounded to one decimal, about 11 km.
public struct WeatherPlace: Codable, Equatable, Identifiable, Sendable {
    public let name: String, detail: String
    public let latitude: Double, longitude: Double
    /// Found by location, and looked up again with each refresh.
    public let follows: Bool
    public init(name: String, detail: String = "", latitude: Double, longitude: Double, follows: Bool = false) {
        func coarse(_ value: Double) -> Double { (value * 10).rounded() / 10 + 0 }
        self.name = name; self.detail = detail; self.follows = follows
        self.latitude = coarse(latitude); self.longitude = coarse(longitude)
    }
    public var id: String { "\(name)|\(detail)|\(latitude)|\(longitude)" }
}

public enum Sky: Equatable, Sendable {
    case clear, partlyCloudy, cloudy, fog, drizzle, rain, sleet, snow, storm, unknown
    /// WMO weather interpretation codes.
    public init(code: Int?) {
        switch code {
        case 0, 1: self = .clear
        case 2: self = .partlyCloudy
        case 3: self = .cloudy
        case 45, 48: self = .fog
        case 51, 53, 55: self = .drizzle
        case 61, 63, 65, 80, 81, 82: self = .rain
        case 56, 57, 66, 67: self = .sleet
        case 71, 73, 75, 77, 85, 86: self = .snow
        case .some(95...99): self = .storm
        default: self = .unknown
        }
    }
}

/// Temperatures are Celsius and wind is km/h throughout. Views convert them, so changing the unit needs no request.
public struct Forecast: Equatable, Sendable {
    public struct Sample: Equatable, Identifiable, Sendable {
        public var date: Date
        public var temperature: Double
        public var sky: Sky
        public var isDay: Bool
        public var wind: Double?
        /// Percent.
        public var humidity: Int?, rainChance: Int?
        public var id: Date { date }
    }
    public struct Day: Equatable, Identifiable, Sendable {
        /// Midnight at the place.
        public var date: Date
        public var high: Double, low: Double
        public var sky: Sky
        public var rainChance: Int?
        public var id: Date { date }
    }
    public var measured: Sample?
    public var hours: [Sample]
    public var days: [Day]
    /// For clock times at the place.
    public var zone: TimeZone
    /// For the names of days. The service counts all days with today's offset, even across a clock change.
    public var dayZone: TimeZone

    private func hourIndex(_ now: Date) -> Int? { hours.lastIndex { $0.date <= now && now < $0.date.addingTimeInterval(3600) } }
    /// The measurement while it is recent, then the forecast for the hour.
    public func current(at now: Date) -> Sample? {
        let hour = hourIndex(now).map { hours[$0] }
        guard var measured, abs(now.timeIntervalSince(measured.date)) < 3600 else { return hour }
        measured.rainChance = measured.rainChance ?? hour?.rainChance
        return measured
    }
    /// The current hour and those after it.
    public func hours(from now: Date, count: Int = 24) -> [Sample] { hourIndex(now).map { Array(hours[$0...].prefix(count)) } ?? [] }
    private func dayIndex(_ now: Date) -> Int? { days.lastIndex { $0.date <= now && now < $0.date.addingTimeInterval(86400) } }
    public func today(at now: Date) -> Day? { dayIndex(now).map { days[$0] } }
    public func days(from now: Date) -> [Day] { dayIndex(now).map { Array(days[$0...]) } ?? [] }
    /// Difference between today's and yesterday's high, in Celsius degrees.
    public func changeFromYesterday(at now: Date) -> Double? {
        guard let today = today(at: now), let before = self.today(at: now.addingTimeInterval(-86400)), before.date < today.date else { return nil }
        return today.high - before.high
    }
}

/// Requests to and answers from the free Open-Meteo service.
public enum OpenMeteo {
    public enum Failure: Error { case unusable }

    public static func forecastURL(_ place: WeatherPlace) -> URL {
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        let sample = "temperature_2m,relative_humidity_2m,weather_code,wind_speed_10m,is_day"
        c.queryItems = [
            .init(name: "latitude", value: String(format: "%.1f", place.latitude)), .init(name: "longitude", value: String(format: "%.1f", place.longitude)),
            .init(name: "current", value: sample), .init(name: "hourly", value: sample + ",precipitation_probability"),
            .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
            .init(name: "timezone", value: "auto"), .init(name: "timeformat", value: "unixtime"),
            .init(name: "past_days", value: "1"), .init(name: "forecast_days", value: "7")]
        return c.url!
    }
    /// Nil for text too short to find anything.
    public static func searchURL(_ text: String, language: String = "en") -> URL? {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count >= 2 else { return nil }
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [.init(name: "name", value: name), .init(name: "count", value: "10"), .init(name: "language", value: language.lowercased()), .init(name: "format", value: "json")]
        return c.url
    }

    private struct Reply: Decodable {
        struct Current: Decodable { var time: Double; var temperature_2m, relative_humidity_2m, weather_code, wind_speed_10m, is_day: Double? }
        struct Hourly: Decodable { var time: [Double]; var temperature_2m: [Double?]; var relative_humidity_2m, precipitation_probability, weather_code, wind_speed_10m, is_day: [Double?]? }
        struct Daily: Decodable { var time: [Double]; var temperature_2m_max, temperature_2m_min: [Double?]; var weather_code, precipitation_probability_max: [Double?]? }
        var timezone: String?
        var utc_offset_seconds: Int
        var current: Current?
        var hourly: Hourly
        var daily: Daily
    }
    /// Entries without a temperature are left out. Other gaps stay nil.
    public static func forecast(_ data: Data) throws -> Forecast {
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        func at(_ list: [Double?]?, _ i: Int) -> Double? { list.flatMap { $0.indices.contains(i) ? $0[i] : nil } }
        func whole(_ value: Double?) -> Int? { value.flatMap { Int(exactly: $0.rounded()) } }
        let h = reply.hourly, d = reply.daily
        let hours = h.time.enumerated().compactMap { i, time in
            at(h.temperature_2m, i).map {
                Forecast.Sample(date: Date(timeIntervalSince1970: time), temperature: $0, sky: Sky(code: whole(at(h.weather_code, i))), isDay: at(h.is_day, i) != 0,
                                wind: at(h.wind_speed_10m, i), humidity: whole(at(h.relative_humidity_2m, i)), rainChance: whole(at(h.precipitation_probability, i)))
            }
        }
        let days = d.time.enumerated().compactMap { i, time -> Forecast.Day? in
            guard let high = at(d.temperature_2m_max, i), let low = at(d.temperature_2m_min, i) else { return nil }
            return .init(date: Date(timeIntervalSince1970: time), high: high, low: low, sky: Sky(code: whole(at(d.weather_code, i))), rainChance: whole(at(d.precipitation_probability_max, i)))
        }
        guard !hours.isEmpty, !days.isEmpty, let offset = TimeZone(secondsFromGMT: reply.utc_offset_seconds) else { throw Failure.unusable }
        let measured = reply.current.flatMap { c in
            c.temperature_2m.map {
                Forecast.Sample(date: Date(timeIntervalSince1970: c.time), temperature: $0, sky: Sky(code: whole(c.weather_code)), isDay: c.is_day != 0, wind: c.wind_speed_10m, humidity: whole(c.relative_humidity_2m))
            }
        }
        return Forecast(measured: measured, hours: hours, days: days, zone: reply.timezone.flatMap { TimeZone(identifier: $0) } ?? offset, dayZone: offset)
    }

    private struct Matches: Decodable {
        struct Match: Decodable { var name: String; var latitude, longitude: Double; var admin1, country: String? }
        var results: [Match]? // Missing when nothing was found.
    }
    public static func places(_ data: Data) throws -> [WeatherPlace] {
        var seen = Set<String>()
        return (try JSONDecoder().decode(Matches.self, from: data).results ?? []).map {
            WeatherPlace(name: $0.name, detail: [$0.admin1, $0.country].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "), latitude: $0.latitude, longitude: $0.longitude)
        }.filter { seen.insert($0.id).inserted }
    }
}

/// Everything kept about the weather, in one value, so removing it leaves nothing behind.
public struct WeatherCache: Codable, Equatable, Sendable {
    public static let lifetime: TimeInterval = 1800
    public var place: WeatherPlace
    public var fetched: Date?
    public var payload: Data?
    public init(place: WeatherPlace, fetched: Date? = nil, payload: Data? = nil) { self.place = place; self.fetched = fetched; self.payload = payload }
    public func isFresh(at now: Date) -> Bool {
        guard payload != nil, let age = fetched.map({ now.timeIntervalSince($0) }) else { return false }
        return age >= 0 && age < Self.lifetime
    }
}

/// A look at the weather shortly after getting up, once a day and only in the first part of it.
public enum MorningNote {
    public static let delay: TimeInterval = 900
    static let hours = 3...19
    public static func date(afterAlarmEndedAt now: Date, last: Date?, calendar: Calendar = .current) -> Date? {
        let date = now.addingTimeInterval(delay)
        guard hours.contains(calendar.component(.hour, from: date)) else { return nil }
        if let last, calendar.isDate(last, inSameDayAs: date) { return nil }
        return date
    }
}

public enum TemperatureUnit: Sendable {
    case celsius, fahrenheit
    public func degrees(_ celsius: Double) -> Int { Int((self == .celsius ? celsius : celsius * 9 / 5 + 32).rounded()) }
    /// For a difference between two temperatures.
    public func steps(_ celsius: Double) -> Int { Int((self == .celsius ? celsius : celsius * 9 / 5).rounded()) }
}
