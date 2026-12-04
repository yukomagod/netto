import ActivityKit
import SwiftUI
import WidgetKit

@main
struct NettoWidgetsBundle: WidgetBundle {
    var body: some Widget {
        ShiftLiveActivity()
        TripLiveActivity()
    }
}

/// Плашка поездки: км, время, деньги по км и «Закончить поездку».
struct TripLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TripActivityAttributes.self) { context in
            TripLockScreenView(attributes: context.attributes, state: context.state)
                .activityBackgroundTint(Color.black.opacity(0.78))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            L10n.apply(code: context.attributes.language)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(L("Поездка"), systemImage: "car.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.blue)
                        .languageEnvironment()
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.moneyText)
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.blue)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.kmText)
                        .font(.title2.weight(.bold).monospacedDigit())
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        Text(timerInterval: context.attributes.start...Date.distantFuture, countsDown: false)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button(intent: FinishTripIntent()) {
                            Text(L("Закончить поездку")).frame(maxWidth: .infinity)
                        }
                        .tint(PayColors.blue)
                    }
                    .languageEnvironment()
                }
            } compactLeading: {
                Image(systemName: "car.fill").foregroundStyle(.blue)
            } compactTrailing: {
                Text(context.state.kmText)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.blue)
                    .frame(maxWidth: 64)
            } minimal: {
                Image(systemName: "car.fill").foregroundStyle(.blue)
            }
        }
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
                        .languageEnvironment()
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.rateLabel)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(context.state.rateColor.map(PayColors.color) ?? PayColors.blue)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(timerInterval: context.state.displayStart...Date.distantFuture,
                         pauseTime: context.state.timerPause, countsDown: false)
                        .font(.title2.weight(.bold).monospacedDigit())
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 8) {
                        Button(intent: ToggleBreakIntent()) {
                            Text(context.state.pausedAt == nil ? L("Перерыв") : L("Вернуться")).frame(maxWidth: .infinity)
                        }
                        .tint(.gray)
                        Button(intent: EndShiftOnPlateIntent()) {
                            Text(context.state.endArmedAt == nil ? L("Закончить") : L("Точно закончить?"))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .frame(maxWidth: .infinity)
                        }
                        .tint(context.state.endArmedAt == nil ? PayColors.blue : PayColors.armed)
                    }
                    .languageEnvironment()
                }
            } compactLeading: {
                Image(systemName: "clock.fill").foregroundStyle(.green)
            } compactTrailing: {
                Text(timerInterval: context.state.displayStart...Date.distantFuture,
                     pauseTime: context.state.timerPause, countsDown: false)
                    .monospacedDigit()
                    .frame(maxWidth: 56)
                    .foregroundStyle(.green)
            } minimal: {
                Image(systemName: "clock.fill").foregroundStyle(.green)
            }
        }
    }
}
