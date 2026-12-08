import Foundation
import Testing
@testable import PayEngine

@Suite struct JobColourTests {
    @Test func thereAreEightColoursAndEachHasAName() {
        #expect(JobColour.allCases.count == 8)
        #expect(JobColour.yellow.name == "Yellow")
        #expect(JobColour.teal.name == "Teal")
        #expect(Set(JobColour.allCases.map(\.hex)).count == 8)
    }

    @Test func aSavedColourIsReadBackWhateverItsCase() {
        #expect(JobColour(hex: "#5CB8FF") == .blue)
        #expect(JobColour(hex: "#5cb8ff") == .blue)
    }

    @Test func anUnknownColourShowsAsYellow() {
        // The default from the very first builds, and anything a hand-edited backup might hold.
        #expect(JobColour(hex: "#2E9E5B") == .yellow)
        #expect(JobColour(hex: "") == .yellow)
        #expect(JobColour(hex: "blue") == .yellow)
    }

    @Test func aNewJobGetsTheFirstColourNobodyIsUsing() {
        #expect(JobColour.firstUnused(by: []) == .yellow)
        #expect(JobColour.firstUnused(by: ["#E8FF3A"]) == .orange)
        #expect(JobColour.firstUnused(by: ["#E8FF3A", "#FF9F43", "#5CB8FF"]) == .coral)
        #expect(JobColour.firstUnused(by: JobColour.allCases.map(\.hex)) == .yellow)
    }

    @Test func theColourSplitsIntoRedGreenAndBlue() {
        let parts = JobColour.yellow.parts
        #expect(abs(parts.red - 232.0 / 255) < 0.0001)
        #expect(abs(parts.green - 1) < 0.0001)
        #expect(abs(parts.blue - 58.0 / 255) < 0.0001)
    }

    @Test func everyColourIsBrightEnoughToReadOnTheDarkGround() {
        // WCAG contrast against the app's ground (#0E0F11) must be at least 4.5 to 1.
        func light(_ value: Double) -> Double {
            value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        func luminance(_ red: Double, _ green: Double, _ blue: Double) -> Double {
            0.2126 * light(red) + 0.7152 * light(green) + 0.0722 * light(blue)
        }
        let ground = luminance(14.0 / 255, 15.0 / 255, 17.0 / 255)
        for colour in JobColour.allCases {
            let parts = colour.parts
            let ratio = (luminance(parts.red, parts.green, parts.blue) + 0.05) / (ground + 0.05)
            #expect(ratio >= 4.5, "\(colour.name) is too dim: \(ratio)")
        }
    }
}
