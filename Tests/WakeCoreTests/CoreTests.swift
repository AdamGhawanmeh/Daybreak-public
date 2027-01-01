import XCTest
@testable import WakeCore
final class CoreTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1704067200)
    func testNext() {
        var c = Calendar(identifier:.gregorian); c.timeZone = TimeZone(secondsFromGMT:0)!
        var r = Rule()
        XCTAssertEqual(r.next(after:now,calendar:c),now.addingTimeInterval(7*3600))
        r.weekdays = [3]
        XCTAssertEqual(r.next(after:now,calendar:c),now.addingTimeInterval(31*3600))
    }
    func testDST() {
        var c = Calendar(identifier:.gregorian); c.timeZone = TimeZone(identifier:"America/New_York")!
        let date = c.date(from: DateComponents(year:2025,month:3,day:9))!
        var r = Rule(); r.hour = 2; r.minute = 30
        XCTAssertEqual(c.component(.hour,from:r.next(after:date,calendar:c)!),3)
    }
    func testSignalsAndPersistence() throws {
        var r = Rule(); r.steps = [Step(.math,count:2),Step(.typing,count:2)]
        var a = Occurrence(r,at:now)
        XCTAssertEqual(a.signals.filter{$0.reserve != true}.map{$0.date.timeIntervalSince(now)},[0,60,120,180])
        XCTAssertEqual(a.signals.filter{$0.reserve == true}.map{$0.date.timeIntervalSince(now)},(1...8).map{180+Double($0)*300})
        XCTAssertEqual(Set(a.signals.map(\.id)).count,12)
        XCTAssertFalse(a.advance()); XCTAssertFalse(a.advance())
        a = try JSONDecoder().decode(Occurrence.self,from:JSONEncoder().encode(a))
        XCTAssertEqual(a.mission,.typing)
        XCTAssertFalse(a.advance()); XCTAssertTrue(a.advance())
    }
    func testFollowupAndSnooze() {
        var r = Rule(); r.checkMinutes = 2; r.snoozeLimit = 1
        let a = Occurrence(r,at:now)
        let b = a.followup(now:now)!
        XCTAssertEqual(b.due,now.addingTimeInterval(220))
        XCTAssertNil(b.followup(now:now)); XCTAssertNil(b.snoozed(now:now))
        XCTAssertNil(a.snoozed(now:now)!.snoozed(now:now))
        XCTAssertTrue(Set(a.signals.map(\.id)).isDisjoint(with:b.signals.map(\.id)))
    }
}

extension CoreTests {
    func testNoMissionAndRetryBudget() {
        var rule = Rule(); rule.missions = []
        XCTAssertEqual(Occurrence(rule,at:now).signals.filter{$0.reserve != true}.count,4,"an alarm without a mission has backups too")
        rule.missions = [.beat,.hunt]
        rule.retryCount = 8
        let occurrence = Occurrence(rule,at:now)
        XCTAssertEqual(occurrence.signals.filter{$0.reserve != true}.count,9)
    }
    func testWeekdayRollover() {
        var c = Calendar(identifier:.gregorian); c.timeZone = TimeZone(secondsFromGMT:0)!
        var r = Rule(); r.weekdays = [2]
        let monday = now.addingTimeInterval(7*3600)
        XCTAssertEqual(r.next(after:monday,calendar:c),monday.addingTimeInterval(7*86400))
    }
}

extension CoreTests {
    func testSkip() throws {
        var c = Calendar(identifier:.gregorian); c.timeZone = TimeZone(secondsFromGMT:0)!
        var rule = Rule()
        let today = now.addingTimeInterval(7*3600)
        XCTAssertNil(Occurrence(rule,at:today).togglingSkip(now:now,calendar:c))
        rule.weekdays = [2,4]
        let a = Occurrence(rule,at:today)
        let b = try XCTUnwrap(a.togglingSkip(now:now,calendar:c))
        XCTAssertEqual(b.due,today.addingTimeInterval(172800))
        XCTAssertEqual(b.togglingSkip(now:now,calendar:c)?.due,today)
        XCTAssertNil(b.togglingSkip(now:b.due,calendar:c))
    }
}

extension CoreTests {
    func testMixedSteps() {
        var rule = Rule()
        rule.steps = [Step(.math,count:1,level:6),Step(.shake,count:40),Step(.memory,count:2,level:3)]
        var a = Occurrence(rule,at:now)
        XCTAssertFalse(a.advance())
        XCTAssertEqual(a.step?.count,40)
        XCTAssertFalse(a.advance(),"40 shakes are one round")
        XCTAssertEqual(a.step?.level,3)
        XCTAssertFalse(a.advance())
        XCTAssertTrue(a.advance())
        XCTAssertNil(a.step); XCTAssertEqual(a.mission,.none)
    }
    func testStepLimits() {
        let high = Step(.math,count:500,level:9), low = Step(.shake,count:0,level:-1)
        XCTAssertEqual([high.count,high.level],[99,6]); XCTAssertEqual([low.count,low.level],[5,0])
        for m in Mission.allCases { XCTAssertTrue(m.counts.contains(m.defaultCount)); XCTAssertTrue(m.levels > m.defaultLevel) }
        XCTAssertEqual(Set(Mission.Group.allCases.flatMap(\.missions)),Set(Mission.allCases).subtracting([.none]),"every mission is offered once")
    }
    func testEmergencyExit() {
        XCTAssertEqual((0...5).map(EmergencyExit.rounds(used:)),[1,2,3,3,5,6])
        XCTAssertEqual((0...5).map(EmergencyExit.length(used:)),[0,1,1,1,2,2])
        XCTAssertEqual(Mission.allCases.filter { EmergencyExit.isOffered(for:Step($0)) },[.squat,.barcode,.photo,.hunt,.beat])
        XCTAssertEqual((0..<7).filter { EmergencyExit.isOffered(for:Step(.math,level:$0)) },[5,6])
    }
    /// An alarm exactly as 0.5 stored it.
    func testReadsAlarmsFromEarlierVersions() throws {
        let old = """
        {"id":"8C3BF0DE-B7B3-4A5B-8E72-3449D9C2F9E2","title":"Gym","hour":6,"minute":15,"weekdays":[2,4],"missions":["math","typing","barcode","hunt","shake"],
        "rounds":3,"difficulty":2,"stageRounds":[5,2,1,1,3],"stageLevels":[7,2,2,2,2],"retrySeconds":30,"retryCount":4,"checkMinutes":5,"snoozeMinutes":9,"snoozeLimit":2,
        "code":"4006381333931","crescendo":true,"objectLabel":"shoe","tone":"Beacon","phrase":"Up we get","enabled":false}
        """
        let rule = try JSONDecoder().decode(Rule.self,from:Data(old.utf8))
        XCTAssertEqual(rule.title,"Gym"); XCTAssertEqual(rule.weekdays,[2,4]); XCTAssertEqual(rule.snoozeLimit,2); XCTAssertFalse(rule.enabled)
        XCTAssertEqual(rule.missions,[.math,.typing,.barcode,.hunt,.shake])
        XCTAssertEqual(rule.steps[0].count,5); XCTAssertEqual(rule.steps[0].level,6)
        XCTAssertEqual(rule.steps[1].phrases,["Up we get"]); XCTAssertEqual(rule.steps[1].count,2)
        XCTAssertEqual(rule.steps[2].codes,["4006381333931"]); XCTAssertEqual(rule.steps[3].targets,["shoe"])
        XCTAssertEqual(rule.gentleSeconds,30); XCTAssertEqual(rule.backupAfter,0); XCTAssertFalse(rule.speakTime)
        XCTAssertEqual(rule.steps[4].count,30,"rounds of a movement mission become its default goal")
        XCTAssertEqual(try JSONDecoder().decode(Rule.self,from:JSONEncoder().encode(rule)),rule)
        XCTAssertEqual(try JSONDecoder().decode(Rule.self,from:Data("{}".utf8)).missions,[.math])
    }
    func testSceneIsOptional() throws {
        // Alarms saved by 0.8 have no scene.
        let old = try JSONDecoder().decode(Rule.self, from: Data(#"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","title":"Work","hour":6,"minute":45,"weekdays":[2,3],"steps":[]}"#.utf8))
        XCTAssertNil(old.scene); XCTAssertEqual(old.hour, 6)
        var rule = old; rule.scene = "lake"
        XCTAssertEqual(try JSONDecoder().decode(Rule.self, from: JSONEncoder().encode(rule)), rule)
    }
}
