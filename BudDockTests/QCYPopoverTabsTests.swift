import XCTest
@testable import BudDock

final class QCYPopoverTabsTests: XCTestCase {
    func testStoredTabIsKeptWhenAvailable() {
        XCTAssertEqual(PopoverTab.resolved(stored: "apps", hasHeadphones: false), .apps)
        XCTAssertEqual(PopoverTab.resolved(stored: "headphones", hasHeadphones: true), .headphones)
    }

    func testHeadphonesTabFallsBackToSoundWithoutHeadphones() {
        XCTAssertEqual(PopoverTab.resolved(stored: "headphones", hasHeadphones: false), .sound)
    }

    func testUnknownStoredValueFallsBackToSound() {
        XCTAssertEqual(PopoverTab.resolved(stored: "", hasHeadphones: true), .sound)
        XCTAssertEqual(PopoverTab.resolved(stored: "legacy", hasHeadphones: true), .sound)
    }
}
