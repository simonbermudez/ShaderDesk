// ShaderDesk self-test runner.
//
// Xcode (and therefore XCTest/swift-testing) is not required on dev machines —
// only the Command Line Tools. This executable fills the gap: `swift run
// sd-selftest` runs every registered check and exits non-zero on failure.
// Later phases register shader-corpus and policy checks here.

import Foundation
import SDCore

struct Check {
    let name: String
    let run: () throws -> Void
}

struct Failure: Error, CustomStringConvertible {
    let message: String
    var description: String { message }
}

func expect(_ condition: Bool, _ message: @autoclosure () -> String) throws {
    if !condition { throw Failure(message: message()) }
}

var checks: [Check] = []

// MARK: - SDCore

checks.append(Check(name: "MultiDisplayMode raw values are stable") {
    // Raw values are persisted in JSON and passed to shaders — they must not change.
    try expect(MultiDisplayMode.cloned.rawValue == 0, "cloned != 0")
    try expect(MultiDisplayMode.independent.rawValue == 1, "independent != 1")
    try expect(MultiDisplayMode.spanned.rawValue == 2, "spanned != 2")
})

// MARK: - Runner

var failures = 0
for check in checks {
    do {
        try check.run()
        print("PASS \(check.name)")
    } catch {
        failures += 1
        print("FAIL \(check.name): \(error)")
    }
}
print("\(checks.count - failures)/\(checks.count) checks passed")
exit(failures == 0 ? 0 : 1)
