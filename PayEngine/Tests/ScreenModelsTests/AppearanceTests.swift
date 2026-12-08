import ScreenModels
import XCTest

final class AppearanceTests: XCTestCase {
    func testTheNightLookIsTheStartingPoint() {
        XCTAssertEqual(AppAppearance(stored: ""), .dark)
        XCTAssertEqual(AppAppearance(stored: "sepia"), .dark)
    }

    func testASavedChoiceComesBack() {
        for choice in AppAppearance.allCases {
            XCTAssertEqual(AppAppearance(stored: choice.rawValue), choice)
        }
    }

    func testNamesShownInSettings() {
        XCTAssertEqual(AppAppearance.allCases.map(\.title), ["Dark", "Light", "Match phone"])
    }
}
