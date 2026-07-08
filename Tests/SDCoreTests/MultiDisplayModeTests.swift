import Testing
@testable import SDCore

@Test func multiDisplayModeRawValuesAreStable() {
    // Raw values are persisted in JSON and passed to shaders — they must not change.
    #expect(MultiDisplayMode.cloned.rawValue == 0)
    #expect(MultiDisplayMode.independent.rawValue == 1)
    #expect(MultiDisplayMode.spanned.rawValue == 2)
}
