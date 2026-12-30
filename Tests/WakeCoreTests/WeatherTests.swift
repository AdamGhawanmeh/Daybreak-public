import XCTest
@testable import WakeCore

final class WeatherTests: XCTestCase {
    /// Midnight at a place one hour ahead of UTC.
    let midnight = 1704063600.0
    func payload(current: Bool = true, offset: Int = 3600) -> Data {
        let hours = (-24..<48).map { midnight + Double($0) * 3600 }
        var body: [String: Any] = [
            "timezone": "Europe/Paris", "utc_offset_seconds": offset,
            "hourly": ["time": hours, "temperature_2m": (-24..<48).map { $0 == 9 ? NSNull() : Double($0) as Any }, "relative_humidity_2m": (0..<72).map { _ in 80 },
                       "precipitation_probability": (-24..<48).map { $0 == 8 ? 35 : NSNull() as Any }, "weather_code": (0..<72).map { _ in 61 }, "wind_speed_10m": (0..<72).map { _ in 12.5 }, "is_day": (0..<72).map { _ in 0 }],
            "daily": ["time": [midnight - 86400, midnight, midnight + 86400], "weather_code": [0, 95, 3], "temperature_2m_max": [6.0, 9.4, 8.0], "temperature_2m_min": [1.0, 2.0, 3.0], "precipitation_probability_max": [NSNull(), 90, 10] as [Any]]]
        if current { body["current"] = ["time": midnight + 8 * 3600 + 900, "interval": 900, "temperature_2m": 7.6, "relative_humidity_2m": 71, "weather_code": 2, "wind_speed_10m": 9.1, "is_day": 1] }
        return try! JSONSerialization.data(withJSONObject: body)
    }
    func at(_ hour: Double) -> Date { Date(timeIntervalSince1970: midnight + hour * 3600) }

    func testForecast() throws {
        let f = try OpenMeteo.forecast(payload())
        XCTAssertEqual(f.zone.identifier, "Europe/Paris"); XCTAssertEqual(f.dayZone.secondsFromGMT(), 3600)
        let now = try XCTUnwrap(f.current(at: at(8.5)))
        XCTAssertEqual(now, .init(date: at(8.25), temperature: 7.6, sky: .partlyCloudy, isDay: true, wind: 9.1, humidity: 71, rainChance: 35))
        XCTAssertEqual(f.hours.count, 71, "the hour without a temperature is dropped")
        XCTAssertEqual(f.hours(from: at(8.5)).count, 24)
        XCTAssertEqual(f.hours(from: at(8.5)).first?.date, at(8))
        XCTAssertEqual(f.today(at: at(0))?.high, 9.4); XCTAssertEqual(f.today(at: at(-0.01))?.high, 6)
        XCTAssertEqual(f.today(at: at(1))?.sky, .storm); XCTAssertEqual(f.today(at: at(1))?.rainChance, 90)
        XCTAssertEqual(f.days(from: at(12)).count, 2)
        XCTAssertEqual(try XCTUnwrap(f.changeFromYesterday(at: at(12))), 3.4, accuracy: 1e-9)
        XCTAssertNil(f.changeFromYesterday(at: at(-12)))
    }
    func testOldAnswersFallBackToTheForecast() throws {
        let f = try OpenMeteo.forecast(payload())
        XCTAssertEqual(f.current(at: at(12.5))?.temperature, 12)
        XCTAssertEqual(f.current(at: at(12.5))?.isDay, false)
        XCTAssertNil(f.current(at: at(60))); XCTAssertNil(f.today(at: at(60)))
        XCTAssertTrue(f.hours(from: at(60)).isEmpty); XCTAssertTrue(f.days(from: at(60)).isEmpty)
        XCTAssertEqual(try OpenMeteo.forecast(payload(current: false)).current(at: at(8.5))?.temperature, 8)
    }
    func testUnusableAnswers() {
        for text in ["", "{}", #"{"error":true,"reason":"Latitude must be in range"}"#, #"{"utc_offset_seconds":0,"hourly":{"time":[],"temperature_2m":[]},"daily":{"time":[],"temperature_2m_max":[],"temperature_2m_min":[]}}"#] {
            XCTAssertThrowsError(try OpenMeteo.forecast(Data(text.utf8)), text)
        }
        // Shorter columns than the time axis.
        let short = #"{"utc_offset_seconds":0,"hourly":{"time":[0,3600],"temperature_2m":[1]},"daily":{"time":[0,86400],"temperature_2m_max":[2],"temperature_2m_min":[1]}}"#
        XCTAssertEqual(try OpenMeteo.forecast(Data(short.utf8)).hours.count, 1)
    }
    func testPlacesAreCoarse() throws {
        let text = #"{"results":[{"id":1,"name":"Paris","latitude":48.85341,"longitude":2.3488,"country":"France","admin1":"Île-de-France"},{"id":2,"name":"Paris","latitude":48.8,"longitude":2.3,"country":"France","admin1":"Île-de-France"},{"id":3,"name":"Nowhere","latitude":-0.01,"longitude":-179.96}],"generationtime_ms":0.1}"#
        let places = try OpenMeteo.places(Data(text.utf8))
        XCTAssertEqual(places.count, 3)
        XCTAssertEqual(places[0].latitude, 48.9); XCTAssertEqual(places[0].longitude, 2.3)
        XCTAssertEqual(places[0].detail, "Île-de-France, France"); XCTAssertEqual(places[2].detail, "")
        XCTAssertEqual(try OpenMeteo.places(Data(#"{"generationtime_ms":0.03}"#.utf8)), [])
        let url = OpenMeteo.forecastURL(places[2]).absoluteString
        XCTAssertTrue(url.contains("latitude=0.0&longitude=-180.0&"), url)
        XCTAssertFalse(OpenMeteo.forecastURL(places[0]).absoluteString.contains("48.85"))
    }
    func testSearchText() {
        XCTAssertNil(OpenMeteo.searchURL(" a "))
        XCTAssertEqual(OpenMeteo.searchURL(" São Paulo ")?.query?.contains("name=S%C3%A3o%20Paulo&"), true)
    }
    func testCacheLastsHalfAnHour() {
        let place = WeatherPlace(name: "Here", latitude: 1, longitude: 2), now = Date()
        XCTAssertFalse(WeatherCache(place: place).isFresh(at: now))
        let cache = WeatherCache(place: place, fetched: now, payload: Data())
        XCTAssertTrue(cache.isFresh(at: now)); XCTAssertTrue(cache.isFresh(at: now.addingTimeInterval(1799)))
        XCTAssertFalse(cache.isFresh(at: now.addingTimeInterval(1800)))
        XCTAssertFalse(cache.isFresh(at: now.addingTimeInterval(-1)), "a clock set back does not keep old weather")
    }
    func testUnitsAndCodes() {
        XCTAssertEqual(TemperatureUnit.fahrenheit.degrees(20), 68); XCTAssertEqual(TemperatureUnit.celsius.degrees(-0.4), 0)
        XCTAssertEqual(TemperatureUnit.fahrenheit.steps(5), 9); XCTAssertEqual(TemperatureUnit.celsius.steps(-2.5), -3)
        XCTAssertEqual([0, 2, 3, 48, 55, 67, 82, 86, 97, 99, 12, nil].map { Sky(code: $0) }, [.clear, .partlyCloudy, .cloudy, .fog, .drizzle, .sleet, .rain, .snow, .storm, .storm, .unknown, .unknown])
    }

    func testMorningNote() {
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
        let midnight = ISO8601DateFormatter().date(from: "2026-07-13T00:00:00Z")!
        func note(_ hour: Double, last: Date? = nil) -> Date? { MorningNote.date(afterAlarmEndedAt: midnight.addingTimeInterval(hour * 3600), last: last, calendar: utc) }
        XCTAssertEqual(note(7), midnight.addingTimeInterval(7.25 * 3600))
        XCTAssertNil(note(2.5)); XCTAssertNotNil(note(2.75), "what counts is when it arrives")
        XCTAssertNotNil(note(19.7)); XCTAssertNil(note(19.75))
        XCTAssertNil(note(9, last: midnight.addingTimeInterval(7.25 * 3600)), "once a day")
        XCTAssertNotNil(note(9, last: midnight.addingTimeInterval(-3600)))
    }
}
