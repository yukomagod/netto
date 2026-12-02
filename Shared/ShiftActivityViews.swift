import AppIntents
import SwiftUI

/// Вид плашки на экране блокировки. Используется расширением и превью в приложении — рисуют одно и то же.
/// Фон плашки всегда тёмный, поэтому текст белый в любой теме телефона.
struct ShiftLockScreenView: View {
    let attributes: ShiftActivityAttributes
    let state: ShiftActivityAttributes.ContentState
    let isStale: Bool

    /// Время — в часовом поясе страны из настроек приложения (передаётся в атрибутах плашки);
    /// у плашек старых версий пояса нет — тогда пояс телефона.
    private func time(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = L10n.locale
        f.timeZone = attributes.timeZone.flatMap { TimeZone(identifier: $0) } ?? .current
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }

    private func money(_ value: Decimal) -> String {
        value.formatted(.currency(code: attributes.currencyCode).presentation(.narrow).precision(.fractionLength(0))
            .locale(L10n.locale))
    }

    var body: some View {
        let _ = L10n.apply(code: attributes.language)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "clock.fill")
                    .font(.caption.weight(.bold))
                    .frame(width: 26, height: 26)
                    .background(Color.blue, in: RoundedRectangle(cornerRadius: 7))
                Text(L("Смена · %@", attributes.jobName))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                Text(statusText)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(statusColor)
            }
            HStack(alignment: .lastTextBaseline) {
                Text(timerInterval: state.displayStart...Date.distantFuture, pauseTime: state.pausedAt, countsDown: false)
                    .font(.system(size: 42, weight: .bold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    if let earned = state.earned, let counted = state.countedAt {
                        // Ставка — мелко, деньги смены — крупно, с временем пересчёта: iOS сама считает только время.
                        Text(state.rateLabel)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("≈\(money(earned))")
                                .font(.subheadline.weight(.bold).monospacedDigit())
                                .foregroundStyle(.green)
                            Text(L("на %@", time(counted)))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    } else {
                        Text(L("ставка")).font(.caption2).foregroundStyle(.secondary)
                        Text(state.rateLabel)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.green)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
            }
            if let goal = state.goalAt, goal > state.displayStart {
                progress(goal: goal)
                HStack {
                    Text(goalText(goal)).lineLimit(1)
                    Spacer()
                    if let next = state.nextRateText {
                        Text(next).lineLimit(1)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button(intent: ToggleBreakIntent()) {
                    Text(state.pausedAt == nil ? L("Перерыв") : L("Вернуться"))
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.gray)
                Button(intent: EndShiftIntent()) {
                    Text(L("Закончить"))
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
                if isStale {
                    Button(intent: ExtendActivityIntent()) {
                        Image(systemName: "arrow.clockwise")
                            .font(.subheadline.weight(.bold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .accessibilityLabel(L("Продлить таймер"))
                }
            }
        }
        .padding(16)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    /// Во время перерыва полоска стоит: iOS умеет двигать её только без пауз.
    @ViewBuilder
    private func progress(goal: Date) -> some View {
        if let paused = state.pausedAt {
            let total = max(goal.timeIntervalSince(state.displayStart), 1)
            ProgressView(value: min(max(paused.timeIntervalSince(state.displayStart) / total, 0), 1))
                .tint(.blue)
        } else {
            ProgressView(timerInterval: state.displayStart...goal, countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
            .tint(.blue)
        }
    }

    private func goalText(_ goal: Date) -> String {
        var text = L("цель в %@", time(goal))
        if let earned = state.goalEarned {
            text += " · ≈\(money(earned))"
        }
        return text
    }

    /// Справа вверху: «продли», «перерыв» или, пока смена идёт, «на руки» за месяц.
    private var statusText: String {
        if isStale { return L("продли ⟳") }
        if state.pausedAt != nil { return L("перерыв") }
        if let net = state.monthNet { return L("месяц ≈%@", money(net)) }
        return L("идёт")
    }

    private var statusColor: Color {
        if isStale || state.pausedAt != nil { return .orange }
        return state.monthNet == nil ? .green : .white.opacity(0.75)
    }
}
