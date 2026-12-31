import XCTest

/// Runs on a connected iPhone, started from a computer without Xcode. The simulator sets none of these variables.
enum Phone {
    private static let environment = ProcessInfo.processInfo.environment
    /// Signing can change the identifier of the test app.
    static var app: XCUIApplication { environment["DAYBREAK_APP"].map { XCUIApplication(bundleIdentifier:$0) } ?? XCUIApplication() }
    /// `DAYBREAK_ONLY` holds the names of the tests to run, separated by commas.
    static func choose(_ test: XCTestCase) throws {
        guard let only = environment["DAYBREAK_ONLY"] else { return }
        try XCTSkipUnless(only.split(separator:",").contains { test.name.hasSuffix(" \($0)]") },"not chosen")
    }
    static func keep(_ screen: XCUIScreenshot,_ name: String) {
        guard environment["DAYBREAK_APP"] != nil else { return }
        try? screen.pngRepresentation.write(to:URL.documentsDirectory.appending(path:"\(Int(Date().timeIntervalSince1970)) \(name).png"))
    }
}
