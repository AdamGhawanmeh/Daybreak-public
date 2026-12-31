import XCTest
@testable import WakeCore

/// Data written by version 0.8, letter for letter. Every later version has to read it without changing anything.
final class SavedDataTests: XCTestCase {
    struct Box: Codable { var alarms: [Occurrence], wakes: [WakeRecord], habits: [Habit], habitEntries: [HabitEntry] }
    func testReadsVersion08() throws {
        let box = try JSONDecoder().decode(Box.self, from: Data(Self.saved.utf8)), a = try XCTUnwrap(box.alarms.first)
        XCTAssertEqual(a.rule.title, "Work"); XCTAssertEqual(a.rule.weekdays, [2, 3, 4]); XCTAssertEqual(a.rule.checkMinutes, 3); XCTAssertEqual(a.rule.tone, "Harp")
        XCTAssertEqual(a.rule.missions, [.typing, .barcode, .shake]); XCTAssertEqual(a.rule.steps[0].phrases, ["I am up"]); XCTAssertEqual(a.rule.steps[1].codes, ["123"]); XCTAssertEqual(a.rule.steps[2].count, 40)
        XCTAssertNil(a.rule.scene); XCTAssertNil(a.rule.day); XCTAssertNil(a.rule.pause); XCTAssertNil(a.rule.earlyMinutes); XCTAssertNil(a.rule.routine); XCTAssertNil(a.early)
        XCTAssertEqual(a.phase(at: a.due.addingTimeInterval(5)), .mission); XCTAssertEqual(a.progress, 1); XCTAssertNotNil(a.weekly); XCTAssertEqual(a.upcoming?.count, 7)
        XCTAssertEqual(box.wakes[0].snoozes, 1); XCTAssertEqual(box.habits[0].times, [480, 600]); XCTAssertNil(box.habits[0].pauses); XCTAssertEqual(box.habitEntries[0].state, .done)
        // Nothing that was stored is lost or altered when this version saves it again.
        XCTAssertEqual(try Self.plain(JSONEncoder().encode(box)), try Self.plain(Data(Self.saved.utf8)))
    }
    /// Sets are stored in any order, so their lists are sorted first.
    private static func plain(_ data: Data) throws -> NSDictionary? {
        func sorted(_ value: Any, _ key: String?) -> Any {
            if let map = value as? [String: Any] { return map.reduce(into: [String: Any]()) { $0[$1.key] = sorted($1.value, $1.key) } }
            if key == "weekdays", let days = value as? [Int] { return days.sorted() }
            return (value as? [Any])?.map { sorted($0, nil) } ?? value
        }
        return (sorted(try JSONSerialization.jsonObject(with: data), nil) as? [String: Any]).map { NSDictionary(dictionary: $0) }
    }
    private static let saved = #"""
{"alarms":[{"checking":false,"engaged":725785200,"id":"B166C985-6AF2-4F41-8ACF-B61B29BBA6EB","progress":1,"rule":{"backupAfter":40,"checkMinutes":3,"emoji":"🌅","enabled":true,"gentleSeconds":30,"goal":"","hour":7,"id":"00000000-0000-0000-0000-000000000001","minute":0,"quick":false,"retryCount":3,"retrySeconds":60,"snoozeLimit":3,"snoozeMinutes":5,"speakLabel":false,"speakTime":true,"steps":[{"codes":[],"count":1,"id":"00000000-0000-0000-0000-000000000002","level":0,"mission":"typing","music":0.2,"phrases":["I am up"],"targets":[]},{"codes":["123"],"count":1,"id":"00000000-0000-0000-0000-000000000003","level":0,"mission":"barcode","music":0.2,"phrases":[],"targets":[]},{"codes":[],"count":40,"id":"00000000-0000-0000-0000-000000000004","level":1,"mission":"shake","music":0.2,"phrases":[],"targets":[]}],"title":"Work","tone":"Harp","vibrate":true,"volume":1,"weekdays":[3,2,4]},"signals":[{"date":725785200,"id":"60BF9E52-6831-41B3-A29C-18DA9ECD7C61"},{"date":725785260,"id":"41733DF6-2FA8-4654-AF5A-54965DED1358"},{"date":725785320,"id":"6618265B-81FC-4A62-B26F-AB202BE3A8CA"},{"date":725785380,"id":"004E142F-0FDF-43D1-A0F5-6539367A0DD8"},{"date":725785680,"id":"C1E21E3F-3B49-44E2-9D66-365495709B81","reserve":true},{"date":725785980,"id":"46B2F875-40AB-47F9-982C-99613BEA175E","reserve":true},{"date":725786280,"id":"20864CD5-E8AC-4C4B-8E2E-31A27D8FC23B","reserve":true},{"date":725786580,"id":"921B8FD1-2642-4EC4-B975-74F18AEA08DA","reserve":true},{"date":725786880,"id":"DEC8F4BC-F788-4C55-B5B0-89C1EA973E58","reserve":true},{"date":725787180,"id":"624F5329-CBAC-4D58-A0CF-5EF6BBEC9770","reserve":true},{"date":725787480,"id":"1E13B4F0-D71C-4FB8-9113-DE1974538D64","reserve":true},{"date":725787780,"id":"E630B946-B228-4981-AEB1-CB5A491D3420","reserve":true}],"snoozes":0,"stage":0,"upcoming":[{"signals":[{"date":725871600,"id":"A4085E46-EB4A-4E16-8177-3CFC98A9E2E4"},{"date":725871660,"id":"4C2CA41F-DD9D-4F9A-9064-1AAB1B547DE2"},{"date":725871720,"id":"6B3D87C2-0676-4E7C-A194-D43F644BE541"},{"date":725871780,"id":"99F381BF-13BE-4956-920D-3DDAA13FF7B4"}]},{"signals":[{"date":725958000,"id":"3F8FA772-3AFD-4C0A-9924-EC9D2220B8DD"}]},{"signals":[{"date":726390000,"id":"9093C964-6188-42B0-97B6-D7E7F736C92E"}]},{"signals":[{"date":726476400,"id":"FCC29AF3-035B-49A5-95CF-6D3B12E3EC40"}]},{"signals":[{"date":726562800,"id":"329BF72A-5D0B-42F2-83F9-375B00704A16"}]},{"signals":[{"date":726994800,"id":"5E00BA02-461C-47C3-B469-972B13352C1C"}]},{"signals":[{"date":727081200,"id":"7C2E5C1B-28F6-4EDA-B770-64CB94C0DAEE"}]}],"weekly":"B1E22F57-8F3C-43E7-807C-C2C692276AE8","zone":"GMT"}],"habitEntries":[{"habit":"00000000-0000-0000-0000-000000000005","id":"16BD060B-629D-4F74-8B6E-36C8EC1046EF","scheduled":725785200,"state":"done"}],"habits":[{"created":725785200,"emoji":"💧","goal":"One glass","id":"00000000-0000-0000-0000-000000000005","steps":[],"times":[480,600],"title":"Water","weekdays":[5,3,7,6,1,4,2]}],"wakes":[{"alarm":"00000000-0000-0000-0000-000000000001","finished":725785290,"id":"C8E069D5-0515-41B8-96EA-6C4BABD6941B","mission":true,"outcome":"completed","scheduled":725785200,"snoozes":1,"title":"Work"}]}
"""#
}
