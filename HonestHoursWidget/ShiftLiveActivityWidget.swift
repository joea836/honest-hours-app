import ActivityKit
import SwiftUI
import WidgetKit

/// The live shift: a card on the Lock Screen and a timer in the Dynamic Island, from clock-in
/// to clock-out, with Break and Clock out buttons on it.
struct ShiftLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ShiftActivityAttributes.self) { context in
            LiveShiftLockFace(attributes: context.attributes, state: context.state)
                .activityBackgroundTint(Face.ground)
                .activitySystemActionForegroundColor(Face.accent)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    LiveShiftIslandExpanded(attributes: context.attributes, state: context.state)
                        .padding(.horizontal, 4)
                }
            } compactLeading: {
                LiveShiftIslandIcon(state: context.state)
            } compactTrailing: {
                LiveShiftIslandTimer(state: context.state)
            } minimal: {
                LiveShiftIslandIcon(state: context.state)
            }
            .keylineTint(Face.accent)
        }
    }
}
