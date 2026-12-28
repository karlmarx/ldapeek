import XCTest
@testable import LDAPCore

final class LDAPCoreTests: XCTestCase {
    func testCoreMetadata() {
        XCTAssertEqual(LDAPCoreInfo.appName, "LDAPeek")
        XCTAssertEqual(LDAPCoreInfo.bundleIdentifier, "io.github.karlmarx.ldapeek")
        XCTAssertEqual(LDAPCoreInfo.version, "0.1.0")
    }
}
