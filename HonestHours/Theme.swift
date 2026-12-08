import CoreText
import SwiftUI
import UIKit

/// The "Night shift" look: near-black ground, off-white text, hi-vis yellow for the one thing that matters.
enum Theme {
    static let ground = Color(red: 14 / 255, green: 15 / 255, blue: 17 / 255)
    static let text = Color(red: 244 / 255, green: 244 / 255, blue: 240 / 255)
    static let surface = Color(red: 27 / 255, green: 29 / 255, blue: 33 / 255)
    static let line = Color(red: 38 / 255, green: 40 / 255, blue: 45 / 255)
    static let track = Color(red: 51 / 255, green: 54 / 255, blue: 60 / 255)
    static let muted = Color(red: 185 / 255, green: 187 / 255, blue: 180 / 255)
    static let accent = Color(red: 232 / 255, green: 255 / 255, blue: 58 / 255)
    /// Outline of secondary buttons.
    static let ring = Color(red: 244 / 255, green: 244 / 255, blue: 240 / 255).opacity(0.4)

    /// True once the Barlow font files are in the app. Until then Apple's own condensed font stands in.
    static let hasBarlow: Bool = {
        let files = (Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? [])
            + (Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") ?? [])
        for file in files {
            CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
        }
        return UIFont(name: "BarlowCondensed-Bold", size: 12) != nil
    }()

    /// Huge numbers and big button words.
    static func display(_ size: CGFloat) -> Font {
        if hasBarlow {
            return .custom("BarlowCondensed-Bold", fixedSize: size)
        }
        return .system(size: size, weight: .bold).width(.condensed)
    }

    /// Small capital status lines.
    static func label(_ size: CGFloat) -> Font {
        if hasBarlow {
            return .custom("BarlowCondensed-SemiBold", fixedSize: size)
        }
        return .system(size: size, weight: .semibold).width(.condensed)
    }

    /// Everyday text. Grows with the phone's text size setting.
    static func body(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        guard hasBarlow else {
            return .system(size: size, weight: weight)
        }
        if weight == .semibold || weight == .bold {
            return .custom("Barlow-SemiBold", size: size)
        }
        if weight == .medium {
            return .custom("Barlow-Medium", size: size)
        }
        return .custom("Barlow-Regular", size: size)
    }
}

/// Buttons dip slightly when pressed, unless the phone is set to reduce motion.
struct PressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// The big filled button at the bottom of a screen ("CLOCK IN").
struct BigButtonLabel: View {
    let title: String
    var height: CGFloat = 84
    var fontSize: CGFloat = 34
    var fill: Color = Theme.accent

    var body: some View {
        Text(title)
            .font(Theme.display(fontSize))
            .tracking(2)
            .foregroundStyle(Theme.ground)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(fill, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contentShape(Rectangle())
    }
}
