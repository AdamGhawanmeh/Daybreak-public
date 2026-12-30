import XCTest
@testable import WakeCore
final class DeepLinkTests: XCTestCase {
    private func link(_ text: String) -> DeepLink? { URL(string:text).flatMap(DeepLink.init) }
    func testQuick() {
        XCTAssertEqual(link("daybreak://quick"),.quick(nil))
        for n in [1,5,480,1439] { XCTAssertEqual(link("daybreak://quick?minutes=\(n)"),.quick(n)) }
        for bad in ["0","-5","1440","99999999999999999999","ten",""] { XCTAssertEqual(link("daybreak://quick?minutes=\(bad)"),.quick(nil)) }
    }
    func testOthers() {
        XCTAssertEqual(link("daybreak://sleep"),.sleep)
        XCTAssertEqual(link("daybreak://add"),.add)
        XCTAssertEqual(link("daybreak://alarms"),.alarms)
        XCTAssertNil(link("daybreak://other")); XCTAssertNil(link("https://quick?minutes=5"))
    }
}
