import XCTest
@testable import SDCore

final class MultiDisplayModeTests: XCTestCase {
    func testRawValuesAreStable() {
        // Raw values are persisted in JSON and passed to shaders — they must not change.
        XCTAssertEqual(MultiDisplayMode.cloned.rawValue, 0)
        XCTAssertEqual(MultiDisplayMode.independent.rawValue, 1)
        XCTAssertEqual(MultiDisplayMode.spanned.rawValue, 2)
    }
}
