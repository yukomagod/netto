import BackgroundTasks
import Foundation

/// Деньги на плашке смены iOS сама не пересчитывает — только время. Пока идёт смена, Netto в фоне
/// обновляет плашку, когда iOS даёт время (обычно раз в 15–30 минут, если приложением пользуются).
@MainActor
enum ShiftPlateRefresh {
    static let identifier = "com.yukomagod.netto.plate"

    /// Попросить iOS разбудить Netto через 15 минут; смены нет — отменить.
    static func schedule(model: AppModel?) {
        guard let model, model.activeShift != nil else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date().addingTimeInterval(15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// iOS разбудила: обновить плашку (деньги на сейчас) и попросить следующий раз.
    static func run() async {
        AppModel.bootstrap()
        let model: AppModel? = AppModel.shared
        if let model {
            await LiveActivityController.shared.sync(model: model)
        }
        schedule(model: model)
    }
}
