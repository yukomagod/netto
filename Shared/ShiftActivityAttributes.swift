import ActivityKit
import Foundation

/// Данные плашки активной смены на экране блокировки и в Dynamic Island.
/// Задача 10 дополняет состояние (перерыв, цель, заработок).
struct ShiftActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var displayStart: Date
    }

    var jobName: String
}
