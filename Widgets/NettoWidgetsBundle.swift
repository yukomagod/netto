import ActivityKit
import SwiftUI
import WidgetKit

@main
struct NettoWidgetsBundle: WidgetBundle {
    var body: some Widget {
        ShiftLiveActivity()
    }
}

/// Плашка смены: экран блокировки и Dynamic Island. Время тикает силами iOS.
struct ShiftLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ShiftActivityAttributes.self) { context in
            ShiftLockScreenView(attributes: context.attributes, state: context.state, isStale: context.isStale)
                .activityBackgroundTint(Color.black.opacity(0.78))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            L10n.apply(code: context.attributes.language)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(L("Смена"), systemImage: "clock.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.rateLabel)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(timerInterval: context.state.displayStart...Date.distantFuture,
                         pauseTime: context.state.pausedAt, countsDown: false)
                        .font(.title2.weight(.bold).monospacedDigit())
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 8) {
                        Button(intent: ToggleBreakIntent()) {
                            Text(context.state.pausedAt == nil ? L("Перерыв") : L("Вернуться")).frame(maxWidth: .infinity)
                        }
                        .tint(.gray)
                        Button(intent: EndShiftIntent()) {
                            Text(L("Закончить")).frame(maxWidth: .infinity)
                        }
                        .tint(.blue)
                    }
                }
            } compactLeading: {
                Image(systemName: "clock.fill").foregroundStyle(.green)
            } compactTrailing: {
                Text(timerInterval: context.state.displayStart...Date.distantFuture,
                     pauseTime: context.state.pausedAt, countsDown: false)
                    .monospacedDigit()
                    .frame(maxWidth: 56)
                    .foregroundStyle(.green)
            } minimal: {
                Image(systemName: "clock.fill").foregroundStyle(.green)
            }
        }
    }
}
