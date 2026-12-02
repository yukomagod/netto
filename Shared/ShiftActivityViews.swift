import AppIntents
import SwiftUI

/// Вид плашки на экране блокировки. Используется расширением и превью в приложении.
struct ShiftLockScreenView: View {
    let attributes: ShiftActivityAttributes
    let state: ShiftActivityAttributes.ContentState
    let isStale: Bool

    private static let ru = Locale(identifier: "ru_RU")

    private func time(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Self.ru
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }

    private var money: String {
        state.earned.formatted(.currency(code: attributes.currencyCode).locale(Self.ru))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "clock.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(Color.blue, in: RoundedRectangle(cornerRadius: 7))
                Text("Смена · \(attributes.jobName)").font(.subheadline.weight(.semibold))
                Spacer()
                Text(state.pausedAt == nil ? "идёт" : "перерыв")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(state.pausedAt == nil ? .green : .orange)
            }
            HStack(alignment: .lastTextBaseline) {
                Text(timerInterval: state.displayStart...Date.distantFuture, pauseTime: state.pausedAt, countsDown: false)
                    .font(.system(size: 42, weight: .bold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text("к \(time(state.earnedAt)) заработано").font(.caption2).foregroundStyle(.secondary)
                    Text(money).font(.title3.bold()).foregroundStyle(.green).monospacedDigit()
                }
            }
            if let goal = state.goalAt, goal > state.displayStart {
                ProgressView(timerInterval: state.displayStart...goal, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .tint(.blue)
                HStack {
                    Text("цель в \(time(goal))")
                    Spacer()
                    Text(state.rateLabel)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            if isStale {
                Button(intent: ExtendActivityIntent()) {
                    Label("Продлить таймер", systemImage: "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
            } else {
                HStack(spacing: 8) {
                    Button(intent: ToggleBreakIntent()) {
                        Text(state.pausedAt == nil ? "Перерыв" : "Вернуться")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(.gray)
                    Button(intent: EndShiftIntent()) {
                        Text("Закончить")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.blue)
                }
            }
        }
        .padding(16)
    }
}
