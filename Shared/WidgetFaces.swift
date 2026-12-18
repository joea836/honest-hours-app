import AppIntents
import CoreText
import PayEngine
import ScreenModels
import SwiftUI
import UIKit
import WidgetKit

// What the widgets look like. Kept here, apart from WidgetKit's plumbing, so the app can show the
// same faces on a test screen and the cloud test run can photograph them.

/// The widget's own colours and type: always the night look, like the app icon.
enum Face {
    private static func shade(_ red: Double, _ green: Double, _ blue: Double) -> Color {
        Color(red: red / 255, green: green / 255, blue: blue / 255)
    }

    static let ground = shade(14, 15, 17)
    static let surface = shade(38, 40, 45)
    static let text = shade(244, 244, 240)
    static let muted = shade(185, 187, 180)
    static let accent = shade(232, 255, 58)
    static let onAccent = shade(14, 15, 17)

    private static let hasBarlow: Bool = {
        let files = (Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? [])
            + (Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") ?? [])
        for file in files {
            CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
        }
        return UIFont(name: "BarlowCondensed-Bold", size: 12) != nil
    }()

    static func display(_ size: CGFloat) -> Font {
        hasBarlow ? .custom("BarlowCondensed-Bold", fixedSize: size) : .system(size: size, weight: .bold).width(.condensed)
    }

    static func label(_ size: CGFloat) -> Font {
        hasBarlow ? .custom("BarlowCondensed-SemiBold", fixedSize: size) : .system(size: size, weight: .semibold).width(.condensed)
    }

    static func body(_ size: CGFloat, semibold: Bool = false) -> Font {
        guard hasBarlow else { return .system(size: size, weight: semibold ? .semibold : .regular) }
        return .custom(semibold ? "Barlow-SemiBold" : "Barlow-Medium", fixedSize: size)
    }

    static func colour(_ colour: JobColour) -> Color {
        Color(red: colour.parts.red, green: colour.parts.green, blue: colour.parts.blue)
    }

    /// A shift is never longer than 24 hours, so the timer never needs room for more.
    static func timer(from start: Date) -> Text {
        Text(timerInterval: start...start.addingTimeInterval(24 * 3600), countsDown: false)
    }
}

/// The small Home Screen widget: the job, the running timer or the week's hours, and one button.
struct SmallClockFace: View {
    let model: ClockWidgetModel?

    var body: some View {
        if let model {
            content(model)
        } else {
            NoJobFace()
        }
    }

    private func content(_ model: ClockWidgetModel) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            JobLine(model: model)
            Spacer(minLength: 4)
            Text(model.statusWord.uppercased())
                .font(Face.label(13))
                .tracking(0.8)
                .foregroundStyle(model.isClockedIn ? Face.accent : Face.muted)
            Group {
                if let start = model.timerStart {
                    Face.timer(from: start)
                } else {
                    Text(model.weekHours)
                }
            }
            .font(Face.display(36))
            .monospacedDigit()
            .foregroundStyle(Face.text)
            .multilineTextAlignment(.leading)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .invalidatableContent()
            .accessibilityIdentifier("widget-time")
            Text(model.isClockedIn ? "Week " + model.weekHours : "this week")
                .font(Face.body(12))
                .foregroundStyle(Face.muted)
                .lineLimit(1)
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                if model.isClockedIn {
                    BreakButton(isOnBreak: model.isOnBreak, iconOnly: true)
                }
                ClockButton(isClockedIn: model.isClockedIn, title: model.buttonTitle)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(model.spokenSummary)
    }
}

/// Clock in (yellow) or Clock out (dark). Runs the action without opening the app.
struct ClockButton: View {
    let isClockedIn: Bool
    let title: String
    /// Tells the test run's copies of the widget apart: "widget", "medium", "live".
    var place = "widget"
    var height: CGFloat = 38

    var body: some View {
        if isClockedIn {
            Button(intent: ClockOutIntent()) { label }
                .buttonStyle(.plain)
                .foregroundStyle(Face.text)
                .background(Face.surface, in: Capsule())
                .accessibilityIdentifier(place + "-clock-out")
        } else {
            Button(intent: ClockInIntent()) { label }
                .buttonStyle(.plain)
                .foregroundStyle(Face.onAccent)
                .background(Face.accent, in: Capsule())
                .accessibilityIdentifier(place + "-clock-in")
        }
    }

    private var label: some View {
        Text(title)
            .font(Face.label(18))
            .tracking(0.4)
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: height)
            .contentShape(Capsule())
    }
}

/// Break (dark) on shift, End break (yellow) on a break, since getting back to work is then
/// the thing to do. On the small widget it is just the cup or play sign, to leave room for
/// Clock out.
struct BreakButton: View {
    let isOnBreak: Bool
    var iconOnly = false
    var place = "widget"
    var height: CGFloat = 38

    var body: some View {
        if isOnBreak {
            Button(intent: EndBreakIntent()) { label }
                .buttonStyle(.plain)
                .foregroundStyle(Face.onAccent)
                .background(Face.accent, in: Capsule())
                .accessibilityLabel("End break")
                .accessibilityIdentifier(place + "-end-break")
        } else {
            Button(intent: StartBreakIntent()) { label }
                .buttonStyle(.plain)
                .foregroundStyle(Face.text)
                .background(Face.surface, in: Capsule())
                .accessibilityLabel("Start a break")
                .accessibilityIdentifier(place + "-start-break")
        }
    }

    @ViewBuilder private var label: some View {
        if iconOnly {
            Image(systemName: isOnBreak ? "play.fill" : "cup.and.saucer.fill")
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 44, height: height)
                .contentShape(Capsule())
        } else {
            Text(isOnBreak ? "End break" : "Break")
                .font(Face.label(18))
                .tracking(0.4)
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: height)
                .contentShape(Capsule())
        }
    }
}

/// The wide Home Screen widget: the shift on the left, every button it needs on the right.
struct MediumClockFace: View {
    let model: ClockWidgetModel?

    var body: some View {
        if let model {
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 0) {
                    JobLine(model: model)
                    Spacer(minLength: 4)
                    Text(model.statusWord.uppercased())
                        .font(Face.label(13))
                        .tracking(0.8)
                        .foregroundStyle(model.isClockedIn ? Face.accent : Face.muted)
                    Group {
                        if let start = model.timerStart {
                            Face.timer(from: start)
                        } else {
                            Text(model.weekHours)
                        }
                    }
                    .font(Face.display(46))
                    .monospacedDigit()
                    .foregroundStyle(Face.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .invalidatableContent()
                    .accessibilityIdentifier("medium-time")
                    Text(model.isClockedIn ? model.detailLine : "this week" + (model.weekPay.map { " · " + $0 } ?? ""))
                        .font(Face.body(12))
                        .foregroundStyle(Face.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .invalidatableContent()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

                VStack(spacing: 8) {
                    if model.isClockedIn {
                        BreakButton(isOnBreak: model.isOnBreak, place: "medium", height: 44)
                    }
                    ClockButton(isClockedIn: model.isClockedIn, title: model.buttonTitle, place: "medium", height: 44)
                }
                .frame(width: 124)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(model.spokenSummary)
        } else {
            NoJobFace()
        }
    }
}

/// The job's colour and name, at the top of the Home Screen widgets.
struct JobLine: View {
    let model: ClockWidgetModel

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(Face.colour(model.jobColour))
                .frame(width: 8, height: 8)
            Text(model.jobName)
                .font(Face.body(13, semibold: true))
                .foregroundStyle(Face.muted)
                .lineLimit(1)
        }
    }
}

/// The Lock Screen's round button: one press clocks in, the next clocks out.
struct CircularButtonFace: View {
    let model: ClockWidgetModel?

    var body: some View {
        let clockedIn = model?.isClockedIn == true
        Group {
            if clockedIn {
                Button(intent: ClockOutIntent()) { face(clockedIn: true) }
                    .accessibilityIdentifier("lock-clock-out")
            } else {
                Button(intent: ClockInIntent()) { face(clockedIn: false) }
                    .accessibilityIdentifier("lock-clock-in")
            }
        }
        .buttonStyle(.plain)
        .disabled(model == nil)
        .accessibilityLabel(clockedIn ? "Clock out" : "Clock in")
    }

    private func face(clockedIn: Bool) -> some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 1) {
                Image(systemName: clockedIn ? "stop.fill" : "play.fill")
                    .font(.system(size: 15, weight: .bold))
                Text(clockedIn ? "OUT" : "IN")
                    .font(.system(size: 15, weight: .heavy).width(.condensed))
                    .tracking(0.6)
            }
            .invalidatableContent()
        }
        .contentShape(Circle())
    }
}

/// Before the first job is set up.
struct NoJobFace: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("HONEST HOURS")
                .font(Face.label(13))
                .tracking(0.8)
                .foregroundStyle(Face.accent)
            Text("Open the app to set up your job.")
                .font(Face.body(14, semibold: true))
                .foregroundStyle(Face.text)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// The Lock Screen's wide widget: job, timer or "Off shift", and the week.
struct RectangularClockFace: View {
    let model: ClockWidgetModel?

    var body: some View {
        if let model {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Image(systemName: model.isClockedIn ? "clock.fill" : "clock")
                    Text(model.jobName)
                        .lineLimit(1)
                }
                .font(.system(size: 13, weight: .semibold))
                Group {
                    if let start = model.timerStart {
                        Face.timer(from: start)
                    } else {
                        Text(model.statusWord)
                    }
                }
                .font(.system(size: 22, weight: .bold).width(.condensed))
                .monospacedDigit()
                .multilineTextAlignment(.leading)
                .lineLimit(1)
                Text("Week " + model.weekHours)
                    .font(.system(size: 13))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(model.spokenSummary)
        } else {
            Text("Set up Honest Hours")
                .font(.system(size: 13, weight: .semibold))
        }
    }
}

/// The Lock Screen's round widget: in or out at a glance.
struct CircularClockFace: View {
    let model: ClockWidgetModel?

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: model?.isClockedIn == true ? "clock.fill" : "clock")
                    .font(.system(size: 14, weight: .semibold))
                Group {
                    if let start = model?.timerStart {
                        Face.timer(from: start)
                    } else {
                        Text(model == nil ? "–" : "Off")
                    }
                }
                .font(.system(size: 12, weight: .semibold).width(.condensed))
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.horizontal, 4)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model?.spokenSummary ?? "Honest Hours")
    }
}
