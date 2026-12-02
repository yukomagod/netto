import CoreLocation
import Foundation
import NettoCore
import Observation

extension GeoPoint {
    init(_ coordinate: CLLocationCoordinate2D) {
        self.init(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

/// Идущая поездка — отдельно от основных данных: она пишется каждые 20 секунд и не должна
/// крутить резервные копии файла данных. Хватает UserDefaults.
struct ActiveTripStore {
    var defaults: UserDefaults = .standard
    static let key = "netto.activeTrip"

    func load() -> ActiveTrip? {
        defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(ActiveTrip.self, from: $0) }
    }

    func save(_ trip: ActiveTrip?) {
        if let trip, let data = try? JSONEncoder().encode(trip) {
            defaults.set(data, forKey: Self.key)
        } else {
            defaults.removeObject(forKey: Self.key)
        }
    }
}

/// GPS-поездка: «Старт» — км и время, «Закончить» — запись поездки. Геопозиция работает только между ними;
/// в фоне — с синим значком iOS (`CLBackgroundActivitySession`). Идущая поездка хранится отдельно
/// и продолжается, если iOS закрыла приложение в пути.
@MainActor
@Observable
final class TripTracker {
    static let shared = TripTracker()

    enum State: Equatable {
        case idle, running, denied
    }

    private(set) var state: State = .idle
    private(set) var meters: Double = 0
    private(set) var start: Date?
    /// Последняя точка — по ней узнаётся место конца поездки.
    private(set) var lastPoint: GeoPoint?
    /// Первая точка поездки дальше 1 км от дома: км считаются от места старта.
    private(set) var startedAwayFromHome = false

    @ObservationIgnored var store = ActiveTripStore()
    @ObservationIgnored private var distance = TripDistance()
    @ObservationIgnored private var startPoint: GeoPoint?
    @ObservationIgnored private var session: CLBackgroundActivitySession?
    @ObservationIgnored private var updates: Task<Void, Never>?
    @ObservationIgnored private var lastSaved = Date.distantPast
    @ObservationIgnored private let manager = CLLocationManager()

    private var model: AppModel? { AppModel.shared }

    /// «Точная геопозиция» выключена: точки хуже 100 м, км не считаются.
    var preciseLocationOff: Bool {
        manager.accuracyAuthorization == .reducedAccuracy
    }

    /// Поездка шла, когда приложение закрылось, — продолжить с накопленными км.
    func resumeIfNeeded() {
        guard state != .running, let active = store.load() else { return }
        distance = TripDistance(active)
        meters = active.meters
        start = active.start
        startPoint = active.startPoint
        lastPoint = active.last
        run()
        TripActivityController.start(at: active.start,
                                     state: TripText.activityState(meters: active.meters, settings: tripSettings))
    }

    private var tripSettings: TripSettings { model?.data.tripSettings ?? TripSettings() }

    func begin(now: Date = Date()) {
        guard state != .running else { return }
        switch manager.authorizationStatus {
        case .denied, .restricted:
            state = .denied
            return
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        default:
            break
        }
        distance = TripDistance()
        meters = 0
        start = now
        startPoint = nil
        lastPoint = nil
        startedAwayFromHome = false
        store.save(ActiveTrip(start: now))
        run()
        TripActivityController.start(at: now, state: TripText.activityState(meters: 0, settings: tripSettings))
    }

    /// Закончить: поездка записывается (место — по последней точке), геопозиция выключается.
    @discardableResult
    func finish(now: Date = Date()) -> Trip? {
        guard let start, let model else {
            stop()
            return nil
        }
        let settings = model.data.tripSettings
        let toHome = lastPoint.map { TripPay.isHome($0, settings: settings) } ?? false
        let place = toHome ? nil : lastPoint.flatMap { TripPay.place(at: $0, in: settings.places) }
        let trip = Trip(start: start, end: max(now, start), meters: distance.meters, placeID: place?.id,
                        placeName: place?.name, toHome: toHome, endPoint: lastPoint)
        model.addTrip(trip)
        stop()
        return trip
    }

    /// Точная геопозиция на эту поездку — только по кнопке, чтобы iPhone не спрашивал при каждом старте.
    func requestPrecise() {
        manager.requestTemporaryFullAccuracyAuthorization(withPurposeKey: "trip")
    }

    /// Начатая по ошибке поездка — без записи.
    func discard() {
        stop()
    }

    private func run() {
        state = .running
        session = CLBackgroundActivitySession()
        updates?.cancel()
        updates = Task { [weak self] in
            do {
                for try await update in CLLocationUpdate.liveUpdates(.automotiveNavigation) {
                    guard let self, !Task.isCancelled else { return }
                    if let location = update.location {
                        self.handle(location)
                    } else if self.manager.authorizationStatus == .denied || self.manager.authorizationStatus == .restricted {
                        self.stop()
                        self.state = .denied
                        return
                    }
                }
            } catch {
                // Поток геопозиции закончился: км остаются, «Закончить» запишет поездку.
            }
        }
    }

    /// Точка из кэша iOS — старше начала поездки: она могла быть давно и далеко, путём её не считать.
    static func isFresh(_ timestamp: Date, tripStart: Date) -> Bool {
        timestamp >= tripStart.addingTimeInterval(-5)
    }

    private func handle(_ location: CLLocation) {
        guard location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 100 else { return }
        guard let start, Self.isFresh(location.timestamp, tripStart: start) else { return }
        let point = GeoPoint(location.coordinate)
        if startPoint == nil, location.horizontalAccuracy <= TripDistance.maxAccuracy {
            startPoint = point
            if let home = model?.data.tripSettings.home {
                startedAwayFromHome = TripPay.distance(point, home) > 1000
            }
        }
        distance.add(point, accuracy: location.horizontalAccuracy, at: location.timestamp)
        meters = distance.meters
        lastPoint = point
        if Date().timeIntervalSince(lastSaved) >= 20 {
            lastSaved = Date()
            store.save(ActiveTrip(start: start, meters: distance.meters, last: distance.last,
                                  lastTime: distance.lastTime, startPoint: startPoint))
            let state = TripText.activityState(meters: distance.meters, settings: tripSettings)
            Task { await TripActivityController.update(state) }
        }
    }

    private func stop() {
        updates?.cancel()
        updates = nil
        session?.invalidate()
        session = nil
        state = .idle
        start = nil
        meters = 0
        startedAwayFromHome = false
        store.save(nil)
        Task { await TripActivityController.end() }
    }
}
