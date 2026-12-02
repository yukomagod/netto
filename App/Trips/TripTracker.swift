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
    /// Км по дороге от дома до того места, где сейчас (маршрут Apple Карт, раз в минуту или 500 м).
    private(set) var homeMeters: Double?

    @ObservationIgnored var store = ActiveTripStore()
    @ObservationIgnored private var distance = TripDistance()
    @ObservationIgnored private var startPoint: GeoPoint?
    @ObservationIgnored private var session: CLBackgroundActivitySession?
    @ObservationIgnored private var updates: Task<Void, Never>?
    @ObservationIgnored private var lastSaved = Date.distantPast
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var lastRouteAt = Date.distantPast
    @ObservationIgnored private var lastRoutePoint: GeoPoint?
    @ObservationIgnored private var routing = false

    private var model: AppModel? { AppModel.shared }

    /// Считать км от дома: так выбрано и адрес дома найден.
    var countsFromHome: Bool {
        tripSettings.distanceMode == .fromHome && tripSettings.home != nil
    }

    /// Км на экране и для денег сейчас: от дома по дороге (пока маршрута нет — путь по GPS) или путь по GPS.
    var shownMeters: Double {
        countsFromHome ? (homeMeters ?? meters) : meters
    }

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
                                     state: TripText.activityState(meters: shownMeters, settings: tripSettings))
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
        // Км от дома сейчас — прикидка с дороги (маршрут до минуты старый): уточнятся маршрутом до самого конца.
        let trip = Trip(start: start, end: max(now, start), meters: distance.meters,
                        homeMeters: toHome ? nil : homeMeters, placeID: place?.id,
                        placeName: place?.name, toHome: toHome, endPoint: lastPoint,
                        routePending: toHome || lastPoint == nil ? nil : true)
        model.addTrip(trip)
        stop()
        // Точные км от дома и город конца поездки — уже после записи (сеть может быть медленной).
        if !toHome, trip.endPoint != nil {
            Task { await refine(trip.id, placeAtFinish: place?.id, matchCity: true) }
        }
        return trip
    }

    /// Уточнить записанную поездку: км от дома — маршрутом до её конца. Сразу после «Закончить» (`matchCity`) —
    /// ещё и место: город целиком узнаётся по названию города у Apple Карт, а не по кругу (если место
    /// не поменяли руками). Нет сети — км уточнятся потом (`fillMissingHomeDistances`).
    func refine(_ id: UUID, placeAtFinish: UUID? = nil, matchCity: Bool = false) async {
        guard let model, let trip = model.data.trips.first(where: { $0.id == id }), !trip.toHome,
              let end = trip.endPoint else { return }
        let settings = model.data.tripSettings
        var routeMeters: Double?
        if trip.needsHomeRoute, let home = settings.home {
            routeMeters = try? await PlaceFinder.route(from: home, to: end).meters
        }
        var locality: String?
        if matchCity, settings.places.contains(where: { $0.area == .city }) {
            locality = await PlaceFinder.locality(at: end)
        }
        // Пока ждали сеть, поездку могли поправить руками: правим свежую запись и только своё.
        guard var current = model.data.trips.first(where: { $0.id == id }) else { return }
        var changed = false
        if let routeMeters, current.needsHomeRoute {
            current.homeMeters = routeMeters
            current.routePending = nil
            changed = true
        }
        if let locality, current.placeID == placeAtFinish {
            let place = TripPay.place(at: end, locality: locality, in: model.data.tripSettings.places)
            if place?.id != current.placeID {
                current.placeID = place?.id
                current.placeName = place?.name
                changed = true
            }
        }
        if changed {
            model.updateTrip(current)
        }
    }

    /// Поездки без точных км от дома (не было сети) — досчитать: при открытии экрана поездок и приложения.
    func fillMissingHomeDistances() async {
        guard let model, model.data.tripSettings.home != nil else { return }
        for trip in model.data.trips.filter(\.needsHomeRoute).prefix(10) {
            await refine(trip.id)
        }
    }

    /// Города целиком, сохранённые до этой версии или без сети, — узнать их название у Apple Карт (один раз).
    func fillMissingCityNames() async {
        guard let model, !ProcessInfo.processInfo.arguments.contains("-demoScenario") else { return }
        let missing = model.data.tripSettings.places.filter { $0.area == .city && $0.locality == nil && $0.point != nil }
        for place in missing.prefix(5) {
            guard let locality = await PlaceFinder.cityLocality(for: place.address.isEmpty ? place.name : place.address)
            else { continue }
            var settings = model.data.tripSettings
            guard let index = settings.places.firstIndex(where: { $0.id == place.id }),
                  settings.places[index].locality == nil else { continue }
            settings.places[index].locality = locality
            model.update(tripSettings: settings)
        }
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
        distance.add(point, accuracy: location.horizontalAccuracy, at: location.timestamp, speed: location.speed)
        meters = distance.meters
        lastPoint = point
        refreshHomeDistance(at: point)
        if Date().timeIntervalSince(lastSaved) >= 20 {
            lastSaved = Date()
            store.save(ActiveTrip(start: start, meters: distance.meters, last: distance.last,
                                  lastTime: distance.lastTime, startPoint: startPoint,
                                  slowMeters: distance.slowMeters, slowLast: distance.slowLast, slowTime: distance.slowTime))
            let state = TripText.activityState(meters: shownMeters, settings: tripSettings)
            Task { await TripActivityController.update(state) }
        }
    }

    /// Км от дома по дороге до этой точки — маршрутом, не чаще раза в минуту и только если сдвинулся на 500 м.
    private func refreshHomeDistance(at point: GeoPoint) {
        guard countsFromHome, let home = tripSettings.home, !routing else { return }
        if TripPay.isHome(point, settings: tripSettings) {
            homeMeters = 0
            return
        }
        let moved = lastRoutePoint.map { TripPay.distance($0, point) } ?? .infinity
        guard Date().timeIntervalSince(lastRouteAt) >= 60, moved >= 500 || homeMeters == nil else { return }
        routing = true
        lastRouteAt = Date()
        lastRoutePoint = point
        Task {
            defer { routing = false }
            if let route = try? await PlaceFinder.route(from: home, to: point), state == .running {
                homeMeters = route.meters
            }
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
        homeMeters = nil
        lastRoutePoint = nil
        lastRouteAt = .distantPast
        store.save(nil)
        Task { await TripActivityController.end() }
    }
}
