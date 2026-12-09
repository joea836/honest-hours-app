import HoursStore
import ScreenModels
import SwiftData
import SwiftUI

/// Test builds only: the widgets drawn at their real sizes inside the app, so the cloud test run
/// can photograph them and press their button. The button runs the same action as on the
/// Home Screen.
struct WidgetGallery: View {
    @Query(sort: \Job.sortIndex) private var jobs: [Job]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let model = Self.onRealClock(SharedStore.widgetModel(jobs: jobs, now: AppClock.now(timeline.date)))
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    heading("Home Screen")
                    SmallClockFace(model: model)
                        .padding(16)
                        .frame(width: 170, height: 170)
                        .background(Face.ground, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .stroke(.white.opacity(0.08), lineWidth: 1)
                        )
                        .accessibilityIdentifier("widget-small")

                    heading("Lock Screen")
                    HStack(spacing: 16) {
                        CircularClockFace(model: model)
                            .frame(width: 76, height: 76)
                            .background(Circle().fill(.white.opacity(0.14)))
                            .clipShape(Circle())
                            .accessibilityIdentifier("widget-circular")
                        RectangularClockFace(model: model)
                            .frame(width: 172, height: 76)
                            .accessibilityIdentifier("widget-rectangular")
                    }
                    .foregroundStyle(.white)
                    .padding(16)
                    .background(
                        LinearGradient(
                            colors: [Color(red: 0.16, green: 0.2, blue: 0.3), Color(red: 0.06, green: 0.07, blue: 0.1)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        in: RoundedRectangle(cornerRadius: 22, style: .continuous)
                    )
                }
                .padding(24)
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
