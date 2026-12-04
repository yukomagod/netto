import ActivityKit
import Foundation
import NettoCore
import UIKit

/// Держит плашку на экране блокировки и напоминания в соответствии с активной сменой.
@MainActor
final class LiveActivityController {
    static let shared = LiveActivityController()

    /// Плашку старше этого возраста при любом обновлении заменяем свежей: у iOS предел 8 ч,
    /// а свежая плашка отодвигает «Продлить» и запасное напоминание.
    static let restartAge: TimeInterval = 3 * 3600

    private let startedAtKey = "liveActivityStartedAt"

    private var startedAt: Date? {
        get { UserDefaults.standard.object(forKey: startedAtKey) as? Date }
        set { UserDefaults.standard.set(newValue, forKey: startedAtKey) }
    }

    /// Живая плашка: не завершённая.
    private var current: Activity<ShiftActivityAttributes>? {
        Activity<ShiftActivityAttributes>.activities.first { $0.activityState == .active || $0.activityState == .stale }
    }

    /// Когда на плашке первый раз нажали «Закончить»; nil — не нажимали (или вопрос уже снят).
    var endArmedAt: Date? {
        current?.content.state.endArmedAt
    }

    /// Первое нажатие «Закончить» на плашке: кнопка спрашивает «Точно закончить?», через окно — снова «Закончить».
    func armEnd(at date: Date) async {
        guard let activity = current else { return }
        var state = activity.content.state
        state.endArmedAt = date
        await activity.update(ActivityContent(state: state, staleDate: activity.content.staleDate))
        // Пока на плашке вопрос, попросить iOS не усыплять приложение: иначе он провисит до следующего открытия.
        let hold = BackgroundHold(name: "netto.endConfirm")
        Task {
            defer { hold.end() }
            // Чуть раньше конца окна: в фоне iOS даёт около 30 с. После сброса нажатие спросит заново.
            try? await Task.sleep(for: .seconds(LiveActivityPlan.endConfirmWindow - 3))
            guard let activity = self.current, activity.content.state.endArmedAt == date else { return }
            var calm = activity.content.state
            calm.endArmedAt = nil
            await activity.update(ActivityContent(state: calm, staleDate: activity.content.staleDate))
        }
    }

    /// Для кнопок внутри приложения: обновить, не дожидаясь.
    func syncSoon(model: AppModel) {
        Task { await sync(model: model) }
    }

    /// Создать, обновить или убрать плашку и напоминания по состоянию модели. Ждёт, пока iOS примет изменения.
    func sync(model: AppModel) async {
        scheduleLongShiftReminder(model: model)
        guard let shift = model.activeShift else {
            await endAll()
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let state = LiveActivityPlan.contentState(for: shift, among: model.data.shifts, rules: model.data.job, now: Date())
        // Язык, валюта, страна или название работы поменялись — на живой плашке их не обновить, нужна новая.
        if let activity = current, let startedAt, Date().timeIntervalSince(startedAt) < Self.restartAge,
           activity.attributes == LiveActivityPlan.attributes(for: model.data, timeZone: model.calendar.calendar.timeZone) {
            await activity.update(ActivityContent(state: state, staleDate: LiveActivityPlan.staleDate(activityStartedAt: startedAt)))
        } else {
            await replace(model: model, state: state)
        }
    }

    /// «Продлить»: свежая плашка вместо старой.
    func restart(model: AppModel) async {
        guard let shift = model.activeShift, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        await replace(model: model,
                      state: LiveActivityPlan.contentState(for: shift, among: model.data.shifts, rules: model.data.job, now: Date()))
    }

    /// При открытии приложения: обновить, а старую плашку (больше 3 ч) заменить свежей.
    func appBecameActive(model: AppModel) async {
        await sync(model: model)
    }

    /// Сначала новая плашка, и только когда iOS её создала — убрать старые. Если iOS отказала, старая остаётся.
    private func replace(model: AppModel, state: ShiftActivityAttributes.ContentState) async {
        let old = Activity<ShiftActivityAttributes>.activities
        let now = Date()
        let attributes = LiveActivityPlan.attributes(for: model.data, timeZone: model.calendar.calendar.timeZone)
        do {
            let fresh = try Activity.request(
                attributes: attributes,
                content: ActivityContent(state: state, staleDate: LiveActivityPlan.staleDate(activityStartedAt: now)),
                pushType: nil)
            startedAt = now
            NotificationScheduler.shared.scheduleRefreshReminder(at: LiveActivityPlan.refreshReminderDate(activityStartedAt: now))
            for activity in old where activity.id != fresh.id {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        } catch {
            // Плашки выключены или iOS не дала начать новую из фона — обновляем ту, что есть.
            if let activity = current {
                let since = startedAt ?? now
                await activity.update(ActivityContent(state: state, staleDate: LiveActivityPlan.staleDate(activityStartedAt: since)))
            }
        }
    }

    private func endAll() async {
        for activity in Activity<ShiftActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        startedAt = nil
        NotificationScheduler.shared.cancelRefreshReminder()
    }

    /// «Ты ещё на смене?» — только если включено; работает и без плашки, снимается в конце смены.
    private func scheduleLongShiftReminder(model: AppModel) {
        if let date = model.longShiftReminderDate {
            NotificationScheduler.shared.schedule(id: NotificationScheduler.longShiftID, at: date,
                                                  title: L("Ты ещё на смене?"),
                                                  body: L("Смена идёт уже долго. Если закончил — останови таймер в Netto."))
        } else {
            NotificationScheduler.shared.cancel(NotificationScheduler.longShiftID)
        }
    }
}

/// Просьба к iOS дать доработать в фоне. Снимается один раз: по `end()` или когда время вышло.
@MainActor
private final class BackgroundHold {
    private var id = UIBackgroundTaskIdentifier.invalid

    init(name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
