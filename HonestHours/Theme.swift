import CoreText
import PayEngine
import ScreenModels
import SwiftUI
import UIKit

/// The "Night shift" look: near-black ground, off-white text, hi-vis yellow for the one thing that matters.
/// In daylight the same colours swap round: off-white ground, near-black ink, and yellow only as a fill.
enum Theme {
    private static func shade(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> UIColor {
        UIColor(red: red / 255, green: green / 255, blue: blue / 255, alpha: alpha)
    }

    /// A colour that is one thing at night and another in daylight.
    private static func pair(dark: UIColor, light: UIColor) -> UIColor {
        UIColor { $0.userInterfaceStyle == .light ? light : dark }
    }

    private static let night = shade(14, 15, 17)
    private static let paper = shade(244, 244, 240)
    private static let yellow = shade(232, 255, 58)

    static let groundUI = pair(dark: night, light: paper)
    static let textUI = pair(dark: paper, light: night)
    static let lineUI = pair(dark: shade(38, 40, 45), light: shade(226, 226, 220))
    static let mutedUI = pair(dark: shade(185, 187, 180), light: shade(88, 90, 84))
    /// Words and icons that are yellow at night. Yellow cannot be read on a light ground, so they are ink by day.
    static let accentInkUI = pair(dark: yellow, light: night)

    static let ground = Color(uiColor: groundUI)
    static let text = Color(uiColor: textUI)
    static let surface = Color(uiColor: pair(dark: shade(27, 29, 33), light: shade(255, 255, 255)))
    static let line = Color(uiColor: lineUI)
    static let track = Color(uiColor: pair(dark: shade(51, 54, 60), light: shade(206, 207, 200)))
    static let muted = Color(uiColor: mutedUI)
    /// The hi-vis yellow, only ever as a fill. Whatever sits on it is `onAccent`.
    static let accent = Color(uiColor: yellow)
    /// Ink on a yellow fill: near-black at night and by day.
    static let onAccent = Color(uiColor: night)
    static let accentInk = Color(uiColor: accentInkUI)
    /// Outline of secondary buttons.
    static let ring = Color(uiColor: pair(dark: shade(244, 244, 240, 0.4), light: shade(14, 15, 17, 0.4)))
    /// A hairline round pale things (a yellow dot) so they do not vanish on the light ground.
    static let dotEdge = Color(uiColor: pair(dark: .clear, light: shade(14, 15, 17, 0.28)))
    static let shadow = Color(uiColor: pair(dark: shade(0, 0, 0, 0.45), light: shade(14, 15, 17, 0.14)))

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
    var ink: Color = Theme.onAccent

    var body: some View {
        Text(title)
            .font(Theme.display(fontSize))
            .tracking(2)
            .foregroundStyle(ink)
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
                        .foregroundStyle(Theme.accentInk)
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
        .shadow(color: Theme.shadow, radius: 14, y: 6)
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
            .overlay { Circle().strokeBorder(Theme.dotEdge, lineWidth: 1) }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

extension AppAppearance {
    /// Nil follows the phone.
    var scheme: ColorScheme? {
        switch self {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }
}

/// Night or day, as chosen in Settings. Goes on the app and on every sheet, which do not inherit it.
struct AppearanceChoice: ViewModifier {
    @AppStorage("appearance") private var stored = AppAppearance.dark.rawValue

    func body(content: Content) -> some View {
        content
            .preferredColorScheme(AppAppearance(stored: stored).scheme)
            .tint(Theme.accentInk)
    }
}

extension View {
    func appAppearance() -> some View {
        modifier(AppearanceChoice())
    }
}
