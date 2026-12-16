import AppIntents
import SwiftUI
import WidgetKit

/// A switch for Control Centre, the Lock Screen's bottom corners and the Action button:
/// on clocks in, off clocks out.
@available(iOSApplicationExtension 18.0, *)
struct ShiftControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "ShiftControl", provider: OnShiftValue()) { onShift in
            ControlWidgetToggle("Honest Hours", isOn: onShift, action: ShiftSwitchIntent()) { isOn in
                Label(isOn ? "On shift" : "Clock in", systemImage: isOn ? "clock.fill" : "clock")
            }
            .tint(Face.accent)
        }
        .displayName("Clock in and out")
        .description("Clock in or out from Control Centre, the Lock Screen or the Action button.")
    }
}

@available(iOSApplicationExtension 18.0, *)
struct OnShiftValue: ControlValueProvider {
    var previewValue: Bool { false }

    func currentValue() async throws -> Bool {
        await MainActor.run {
            guard let container = try? SharedStore.makeContainer() else { return false }
            let jobs = SharedStore.fetchJobs(container.mainContext)
            return SharedStore.currentJob(in: jobs)?.runningShift != nil
        }
    }
}
