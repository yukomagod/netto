import ActivityKit
import SwiftUI
import WidgetKit

@main
struct NettoWidgetsBundle: WidgetBundle {
    var body: some Widget {
        ShiftLiveActivityPlaceholder()
    }
}

/// Временная плашка, чтобы расширение собиралось. Полная версия — задача 10.
struct ShiftLiveActivityPlaceholder: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ShiftActivityAttributes.self) { context in
            Text(context.state.displayStart, style: .timer)
                .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.displayStart, style: .timer)
                }
            } compactLeading: {
                Image(systemName: "clock")
            } compactTrailing: {
                Text(context.state.displayStart, style: .timer)
            } minimal: {
                Image(systemName: "clock")
            }
        }
    }
}
