import XCTest

// Plain arguments allow Swift 5.7 to await values before XCTest's synchronous autoclosures.
func assertMediaCondition(_ condition: Bool, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(condition, message, file: file, line: line)
}
func unwrapMedia<T>(_ value: T?, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) throws -> T {
    try XCTUnwrap(value, message, file: file, line: line)
}

private enum MediaRequirementFailure: Error { case unmet }
func unwrapMedia(_ condition: Bool, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) throws {
    XCTAssertTrue(condition, message, file: file, line: line)
    if !condition { throw MediaRequirementFailure.unmet }
}
