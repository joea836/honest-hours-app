import ScreenModels
import SwiftUI
import WidgetKit

// What the live shift looks like on the Lock Screen and in the Dynamic Island. Plain views,
// kept apart from ActivityKit's plumbing, so the app's test page can draw them too.

typealias LiveShiftState = ShiftActivityAttributes.ContentState

extension ShiftActivityAttributes {
    var colour: Color { Color(red: red, green: green, blue: blue) }
}

/// The Lock Screen card: the job and a big timer on the left, the buttons on the right.
/// After clocking out it says what was saved, for a few minutes.
struct LiveShiftLockFace: View {
    let attributes: ShiftActivityAttributes
    let state: LiveShiftState

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(attributes.colour)
                        .frame(width: 8, height: 8)
                    Text(attributes.jobName)
                        .font(Face.body(13, semibold: true))
                        .foregroundStyle(Face.muted)
                        .lineLimit(1)
                    Text(state.statusWord.uppercased())
                        .font(Face.label(13))
                        .tracking(0.8)
                        .foregroundStyle(Face.accent)
                        .lineLimit(1)
                }
                Group {
                    if state.isRunning {
                        Face.timer(from: state.timerStart)
                            .font(Face.display(44))
                    } else {
                        Text(state.detail)
                            .font(Face.display(30))
                            .minimumScaleFactor(0.7)
                    }
                }
                .monospacedDigit()
                .foregroundStyle(Face.text)
                .lineLimit(1)
                .invalidatableContent()
                .accessibilityIdentifier("live-time")
                Text(state.isRunning ? state.detail : state.week)
                    .font(Face.body(13))
                    .foregroundStyle(Face.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if state.isRunning {
                VStack(spacing: 8) {
                    BreakButton(isOnBreak: state.isOnBreak, place: "live", height: 40)
                    ClockButton(isClockedIn: true, title: "Clock out", place: "live", height: 40)
                }
                .frame(width: 112)
            } else {
                Image(systemName: "checkmark")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Face.onAccent)
                    .frame(width: 44, height: 44)
                    .background(Face.accent, in: Circle())
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .accessibilityElement(children: .contain)
    }
}

/// Dynamic Island, left of the camera: a cup on a break, a clock otherwise.
struct LiveShiftIslandIcon: View {
    let state: LiveShiftState

    var body: some View {
        Image(systemName: state.isOnBreak ? "cup.and.saucer.fill" : state.isRunning ? "clock.fill" : "checkmark")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Face.accent)
    }
}

/// Dynamic Island, right of the camera: the timer, kept narrow so the island stays small.
struct LiveShiftIslandTimer: View {
    let state: LiveShiftState

    var body: some View {
        Group {
            if state.isRunning {
                Face.timer(from: state.timerStart)
            } else {
                Text("Saved")
            }
        }
        .font(.system(size: 15, weight: .semibold).width(.condensed))
        .monospacedDigit()
        .foregroundStyle(Face.accent)
        .multilineTextAlignment(.trailing)
        .frame(width: 56, alignment: .trailing)
    }
}

/// The Dynamic Island held open: job and status, the timer, and the two buttons along the bottom.
struct LiveShiftIslandExpanded: View {
    let attributes: ShiftActivityAttributes
    let state: LiveShiftState

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(attributes.jobName)
                        .font(Face.body(13, semibold: true))
                        .foregroundStyle(Face.muted)
                        .lineLimit(1)
                    Text(state.statusWord.uppercased())
                        .font(Face.label(13))
                        .tracking(0.8)
                        .foregroundStyle(Face.accent)
                }
                Spacer(minLength: 8)
                Group {
                    if state.isRunning {
                        Face.timer(from: state.timerStart)
                    } else {
                        Text(state.detail)
                    }
                }
                .font(Face.display(36))
                .monospacedDigit()
                .foregroundStyle(Face.text)
                .multilineTextAlignment(.trailing)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            }
            if state.isRunning {
                HStack(spacing: 8) {
                    BreakButton(isOnBreak: state.isOnBreak, place: "island", height: 40)
                    ClockButton(isClockedIn: true, title: "Clock out", place: "island", height: 40)
                }
            }
        }
    }
}
