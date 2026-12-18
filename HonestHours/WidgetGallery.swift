import AppIntents
import HoursStore
import ScreenModels
import SwiftData
import SwiftUI

/// Test builds only: the widgets, the live shift and the Control Centre switch drawn at their real sizes inside the app, so the cloud test run
/// can photograph them and press their button. The button runs the same action as on the
/// Home Screen.
struct WidgetGallery: View {
    @Query(sort: \Job.sortIndex) private var jobs: [Job]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let model = Self.onRealClock(SharedStore.widgetModel(jobs: jobs, now: AppClock.now(timeline.date)))
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if AppLaunch.widgetPage == "live" {
                        livePage(model)
                    } else {
                        homePage(model)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(
            LinearGradient(
                colors: [Color(red: 0.22, green: 0.24, blue: 0.3), Color(red: 0.1, green: 0.11, blue: 0.14)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
        )
        .environment(\.colorScheme, .dark)
    }

    // MARK: Home Screen and Lock Screen widgets

    @ViewBuilder
    private func homePage(_ model: ClockWidgetModel?) -> some View {
        heading("Home Screen")
        SmallClockFace(model: model)
            .padding(16)
            .frame(width: 170, height: 170)
            .background(Face.ground, in: widgetShape)
            .overlay(widgetShape.stroke(.white.opacity(0.08), lineWidth: 1))
            .accessibilityIdentifier("widget-small")
        MediumClockFace(model: model)
            .padding(16)
            .frame(maxWidth: 364)
            .frame(height: 170)
            .background(Face.ground, in: widgetShape)
            .overlay(widgetShape.stroke(.white.opacity(0.08), lineWidth: 1))
            .accessibilityIdentifier("widget-medium")

        heading("Lock Screen")
        HStack(spacing: 14) {
            CircularButtonFace(model: model)
                .frame(width: 72, height: 72)
                .background(Circle().fill(.white.opacity(0.14)))
                .clipShape(Circle())
            CircularClockFace(model: model)
                .frame(width: 72, height: 72)
                .background(Circle().fill(.white.opacity(0.14)))
                .clipShape(Circle())
                .accessibilityIdentifier("widget-circular")
            RectangularClockFace(model: model)
                .frame(width: 160, height: 72)
                .accessibilityIdentifier("widget-rectangular")
        }
        .foregroundStyle(.white)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(lockWallpaper, in: widgetShape)
    }

    // MARK: Live shift, Dynamic Island and Control Centre

    @ViewBuilder
    private func livePage(_ model: ClockWidgetModel?) -> some View {
        let live = Self.liveShift(model)
        heading("Lock Screen while on shift")
        Group {
            if let live {
                LiveShiftLockFace(attributes: live.attributes, state: live.state)
                    .background(Face.ground, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            } else {
                Text("Clock in to see the live shift")
                    .font(Theme.label(16))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(maxWidth: .infinity, minHeight: 120)
            }
        }
        .padding(10)
        .background(lockWallpaper, in: widgetShape)
        .accessibilityIdentifier("live-lock")

        if let live {
            heading("Dynamic Island")
            HStack {
                LiveShiftIslandIcon(state: live.state)
                Spacer()
                LiveShiftIslandTimer(state: live.state)
            }
            .padding(.horizontal, 16)
            .frame(width: 250, height: 37)
            .background(.black, in: Capsule())
            .frame(maxWidth: .infinity)
            LiveShiftIslandExpanded(attributes: live.attributes, state: live.state)
                .padding(.horizontal, 22)
                .padding(.vertical, 18)
                .background(.black, in: RoundedRectangle(cornerRadius: 44, style: .continuous))
                .accessibilityIdentifier("live-island")
        }

        heading("Control Centre")
        ControlTile(isOn: model?.isClockedIn == true)
    }

    private var widgetShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
    }

    private var lockWallpaper: LinearGradient {
        LinearGradient(
            colors: [Color(red: 0.16, green: 0.2, blue: 0.3), Color(red: 0.06, green: 0.07, blue: 0.1)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// The same live shift the app puts on the Lock Screen, built from the widget's numbers.
    private static func liveShift(_ model: ClockWidgetModel?) -> (attributes: ShiftActivityAttributes, state: LiveShiftState)? {
        guard let model, model.isClockedIn, let start = model.timerStart else { return nil }
        let colour = model.jobColour.parts
        return (
            ShiftActivityAttributes(jobID: model.jobID, jobName: model.jobName, red: colour.red, green: colour.green, blue: colour.blue),
            LiveShiftState(
                phase: model.isOnBreak ? .onBreak : .onShift,
                timerStart: start,
                detail: model.detailLine,
                week: "Week " + model.weekHours
            )
        )
    }

    /// Tests pin the app's clock to a day in the example week, but the widget's timer always runs on
    /// the phone's real clock. Moving the start by the same gap makes the timer read as it would.
    private static func onRealClock(_ model: ClockWidgetModel?) -> ClockWidgetModel? {
        guard var model, let start = model.timerStart else { return model }
        model.timerStart = start.addingTimeInterval(Date().timeIntervalSince(AppClock.now()))
        return model
    }

    private func heading(_ text: String) -> some View {
        Text(text.uppercased())
            .font(Theme.label(14))
            .tracking(0.8)
            .foregroundStyle(.white.opacity(0.7))
    }
}

/// Test page only: a drawing of the Control Centre switch, since the test run can't open Control
/// Centre. Pressing it runs the same action the real switch does.
private struct ControlTile: View {
    let isOn: Bool

    var body: some View {
        Button(intent: ShiftSwitchIntent(value: !isOn)) {
            HStack(spacing: 12) {
                Image(systemName: isOn ? "clock.fill" : "clock")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(isOn ? Face.onAccent : .white)
                    .frame(width: 44, height: 44)
                    .background(isOn ? Face.accent : .white.opacity(0.18), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text("Honest Hours")
                        .font(.system(size: 14, weight: .semibold))
                    Text(isOn ? "On shift" : "Clock in")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.7))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .frame(width: 172, height: 72)
            .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .accessibilityIdentifier(isOn ? "control-on" : "control-off")
    }
}
