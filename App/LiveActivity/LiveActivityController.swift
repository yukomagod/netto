import ActivityKit
import Foundation
import NettoCore

/// Держит плашку на экране блокировки в соответствии с активной сменой.
@MainActor
final class LiveActivityController {
    static let shared = LiveActivityController()

    private let startedAtKey = "liveActivityStartedAt"

    private var startedAt: Date? {
        get { UserDefaults.standard.object(forKey: startedAtKey) as? Date }
        set { UserDefaults.standard.set(newValue, forKey: startedAtKey) }
    }

    private var current: Activity<ShiftActivityAttributes>? {
        Activity<ShiftActivityAttributes>.activities.first
    }

    /// Создать, обновить или убрать плашку по состоянию модели.
    func sync(model: AppModel) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        guard let shift = model.activeShift else {
            endAll()
            return
        }
        let state = LiveActivityPlan.contentState(for: shift, rules: model.data.job, now: Date())
        if let activity = current {
            let stale = LiveActivityPlan.staleDate(activityStartedAt: startedAt ?? Date())
            Task { await activity.update(ActivityContent(state: state, staleDate: stale)) }
        } else {
            start(model: model, state: state)
        }
        scheduleLongShiftReminder(model: model)
    }

    /// Закончить текущую плашку и начать новую (продление после 7,5 ч).
    func restart(model: AppModel) {
        let old = Activity<ShiftActivityAttributes>.activities
        for activity in old {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
        guard let shift = model.activeShift else { return }
        start(model: model, state: LiveActivityPlan.contentState(for: shift, rules: model.data.job, now: Date()))
    }

    /// При открытии приложения: старую плашку (больше 7 ч) перезапустить, иначе обновить.
    func appBecameActive(model: AppModel) {
        if model.activeShift != nil, let startedAt, Date().timeIntervalSince(startedAt) > 7 * 3600 {
            restart(model: model)
        } else {
            sync(model: model)
        }
    }

    private func start(model: AppModel, state: ShiftActivityAttributes.ContentState) {
        let now = Date()
        let attributes = ShiftActivityAttributes(jobName: model.data.job.name, currencyCode: model.data.settings.currencyCode)
        do {
            _ = try Activity.request(attributes: attributes,
                                     content: ActivityContent(state: state, staleDate: LiveActivityPlan.staleDate(activityStartedAt: now)),
                                     pushType: nil)
            startedAt = now
            NotificationScheduler.shared.scheduleRefreshReminder(at: LiveActivityPlan.refreshReminderDate(activityStartedAt: now))
        } catch {
            // Плашки выключены в настройках или iOS отказала — приложение работает и без неё.
        }
    }

    private func endAll() {
        for activity in Activity<ShiftActivityAttributes>.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
        startedAt = nil
        NotificationScheduler.shared.cancelRefreshReminder()
        NotificationScheduler.shared.cancel(NotificationScheduler.longShiftID)
    }

    private func scheduleLongShiftReminder(model: AppModel) {
        if let date = model.longShiftReminderDate {
            NotificationScheduler.shared.schedule(id: NotificationScheduler.longShiftID, at: date,
                                                  title: "Ты ещё на смене?",
                                                  body: "Смена идёт уже долго. Если закончил — останови таймер в Netto.")
        } else {
            NotificationScheduler.shared.cancel(NotificationScheduler.longShiftID)
        }
    }
}
