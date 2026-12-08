import CoreText
import PayEngine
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

/// A round 44-point button with one icon ("previous week", "add a shift").
struct RoundIcon: View {
    let systemName: String
    var fill: Color = Theme.surface
    var ink: Color = Theme.text
    var size: CGFloat = 14

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(ink)
            .frame(width: 44, height: 44)
            .background(fill, in: Circle())
            .contentShape(Circle())
    }
}

/// A small rounded button used in rows of choices ("−15", "30", "Next 4 days").
struct ChipLabel: View {
    let title: String
    var isSelected = false
    var width: CGFloat?

    var body: some View {
        Text(title)
            .font(Theme.body(15, .semibold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(isSelected ? Theme.ground : Theme.text)
            .padding(.horizontal, width == nil ? 6 : 0)
            .frame(maxWidth: width == nil ? .infinity : nil)
            .frame(width: width, height: 44)
            .background(isSelected ? Theme.text : Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
    }
}

/// Something that just happened, with a way to take it back ("Shift deleted. Undo").
struct UndoOffer: Identifiable {
    let id = UUID()
    let message: String
    /// Nil when there is nothing to undo and the bar is only a notice.
    let undo: (() -> Void)?
}

struct UndoBar: View {
    let offer: UndoOffer
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(offer.message)
                .font(Theme.body(15, .medium))
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("undoMessage")
            Spacer(minLength: 8)
            if offer.undo != nil {
                Button(action: onUndo) {
                    Text("Undo")
                        .font(Theme.body(16, .semibold))
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityIdentifier("undoButton")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
        .frame(minHeight: 52)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Theme.track, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
    }
}

extension Calendar {
    /// The calendar Apple's date pickers draw with: this phone's language, the job's first day of the week.
    static func picker(zone: TimeZone, locale: Locale, weekStartsOn: Int) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        calendar.locale = locale
        calendar.firstWeekday = min(7, max(1, weekStartsOn))
        return calendar
    }
}

extension JobColour {
    var colour: Color {
        let parts = self.parts
        return Color(red: parts.red, green: parts.green, blue: parts.blue)
    }
}

/// The small dot that goes beside a job's name.
struct JobDot: View {
    let colour: JobColour
    var size: CGFloat = 10

    var body: some View {
        Circle()
            .fill(colour.colour)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
