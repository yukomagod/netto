import ActivityKit
import Foundation
import NettoCore

/// Плашка поездки на экране блокировки: появляется на «Старт», обновляется раз в 20 секунд,
/// уходит на «Закончить». Live Activities для Netto выключены в настройках iPhone — плашки просто нет.
@MainActor
enum TripActivityController {
    /// Плашка идущей поездки — самая новая (у прошлой, если она ещё не ушла, начало раньше).
    private static var current: Activity<TripActivityAttributes>? {
        Activity<TripActivityAttributes>.activities.max { $0.attributes.start < $1.attributes.start }
    }

    private static func isSame(_ activity: Activity<TripActivityAttributes>, startedAt start: Date) -> Bool {
        abs(activity.attributes.start.timeIntervalSince(start)) < 1
    }

    static func start(at start: Date, state: TripActivityAttributes.ContentState) {
        let activities = Activity<TripActivityAttributes>.activities
        if let same = activities.first(where: { isSame($0, startedAt: start) }) {
            Task { await same.update(.init(state: state, staleDate: nil)) }
            return
        }
        // Плашка прошлой поездки ещё не ушла — убрать: у новой поездки своя.
        for old in activities {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let attributes = TripActivityAttributes(start: start, language: L10n.language.rawValue)
        _ = try? Activity.request(attributes: attributes, content: .init(state: state, staleDate: nil), pushType: nil)
    }

    static func update(_ state: TripActivityAttributes.ContentState) async {
        await current?.update(.init(state: state, staleDate: nil))
    }

    /// Убрать плашку поездки, начатой в `startedAt`; nil — все плашки поездок.
    static func end(startedAt: Date? = nil) async {
        for activity in Activity<TripActivityAttributes>.activities
        where startedAt.map({ isSame(activity, startedAt: $0) }) ?? true {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}

extension TripText {
    /// Что показать на плашке поездки: км, деньги по км и почему столько.
    static func activityState(meters: Double, settings: TripSettings) -> TripActivityAttributes.ContentState {
        let price = TripPay.price(km: Decimal(meters) / 1000, place: nil, toHome: false, settings: settings)
        return TripActivityAttributes.ContentState(kmText: Fmt.km(meters), moneyText: Fmt.money(price.amount),
                                                   hint: liveHint(price, meters: meters, settings: settings))
    }

    /// Почему сейчас столько: сколько осталось до порога, формула или «впиши ставку».
    static func liveHint(_ price: TripPrice, meters: Double, settings: TripSettings) -> String {
        switch price.kind {
        case .noRate:
            return L("Впиши ставку за км в настройках поездок — тогда здесь будут деньги.")
        case .perKm where price.amount == 0 && settings.thresholdKm > 0:
            let legs: Decimal = settings.paidLegs == .roundTrip ? 2 : 1
            let paidSoFar = Decimal(meters) / 1000 * legs
            let left = max(0, (settings.thresholdKm - paidSoFar) / legs)
            return L("До порога %@ ещё %@ пути. Приедешь в место из списка — будет его цена.",
                     Fmt.km(NSDecimalNumber(decimal: settings.thresholdKm * 1000).doubleValue),
                     Fmt.km(NSDecimalNumber(decimal: left * 1000).doubleValue))
        default:
            return formula(price) + " · " + L("Приедешь в место из списка — будет его цена.")
        }
    }
}
