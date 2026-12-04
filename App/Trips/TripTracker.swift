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
    /// Последнюю поездку не записали: GPS не дал ни одной точки. Держится до новой поездки.
    private(set) var notRecorded = false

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

    /// Поездка шла, когда приложение закрылось, — продолжить с накопленными км. Прервалась давно (телефон
    /// выключался, приложение долго было закрыто) — не продолжать: иначе она «доехала» бы туда, где ты сейчас
    /// (например, домой за 0 ₪), а закончить там и тогда, где её записали в последний раз.
    func resumeIfNeeded(now: Date = Date()) {
        guard state != .running, let active = store.load() else { return }
        distance = TripDistance(active)
        meters = active.meters
        start = active.start
        startPoint = active.startPoint
        lastPoint = active.lastSeen ?? active.last
        if Self.isStale(active, now: now) {
            finish(now: active.savedAt ?? active.lastTime ?? active.start)
            return
        }
        run()
        TripActivityController.start(at: active.start,
                                     state: TripText.activityState(meters: shownMeters, settings: tripSettings))
    }

    /// Сколько поездка может простоять без записи, чтобы её ещё продолжать.
    static let staleAfter: TimeInterval = 3 * 3600

    /// Поездку записали в последний раз давно — не продолжать, а закончить там, где она прервалась.
    static func isStale(_ active: ActiveTrip, now: Date) -> Bool {
        now.timeIntervalSince(active.savedAt ?? active.lastTime ?? active.start) > staleAfter
    }

    private var tripSettings: TripSettings { model?.data.tripSettings ?? TripSettings() }

    func begin(now: Date = Date()) {
        guard state != .running else { return }
        notRecorded = false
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

    /// Закончить: поездка записывается (место — по последней точке), геопозиция выключается. Без единой точки GPS
    /// (геопозиция не успела или неточная) записывать нечего — nil.
    @discardableResult
    func finish(now: Date = Date()) -> Trip? {
        guard let start, let model else {
            stop()
            return nil
        }
        guard let trip = Self.finishedTrip(start: start, end: now, distance: distance, lastPoint: lastPoint,
                                           homeMeters: homeMeters, settings: model.data.tripSettings) else {
            notRecorded = true
            stop()
            return nil
        }
        model.addTrip(trip)
        stop()
        // Точные км от дома и город конца поездки — уже после записи (сеть может быть медленной); не вышло
        // (нет сети, приложение уснуло) — уточнятся при следующем открытии.
        if trip.needsRefine {
            Task { await refine(trip.id) }
        }
        return trip
    }

    /// Поездка для записи: место — по последней точке. Без единой точки GPS — nil: ни км, ни места в ней нет.
    static func finishedTrip(start: Date, end: Date, distance: TripDistance, lastPoint: GeoPoint?,
                             homeMeters: Double?, settings: TripSettings) -> Trip? {
        guard let lastPoint else { return nil }
        let toHome = TripPay.isHome(lastPoint, settings: settings)
        let place = toHome ? nil : TripPay.place(at: lastPoint, in: settings.places)
        // Км от дома сейчас — прикидка с дороги (маршрут до минуты старый): уточнятся маршрутом до самого конца;
        // город конца — по кругу, сверится по названию у Apple Карт.
        let pending: Bool? = toHome ? nil : true
        return Trip(start: start, end: max(end, start), meters: distance.meters,
                    homeMeters: toHome ? nil : homeMeters, placeID: place?.id,
                    placeName: place?.name, toHome: toHome, endPoint: lastPoint,
                    routePending: pending, cityPending: pending)
    }

    /// Сколько машина может не ехать, пока поездка ещё идёт: дольше — поездку забыли закончить.
    static let parkedLimit: TimeInterval = 3 * 3600

    /// Забытая поездка: машина не ехала дольше `parkedLimit` (ходьба вокруг — не езда) — конец тогда, когда она
    /// встала (последняя точка езды, без неё — начало). nil — поездка ещё идёт.
    static func forgottenEnd(_ distance: TripDistance, start: Date, now: Date) -> Date? {
        let stopped = max(distance.lastTime ?? start, start)
        return now.timeIntervalSince(stopped) > parkedLimit ? stopped : nil
    }

    /// Забыли закончить поездку (машина давно стоит) — закончить там и тогда, где машина встала: иначе GPS шёл бы
    /// весь день, а поездка «доехала» бы домой и записалась за 0.
    @discardableResult
    func finishIfForgotten(now: Date = Date()) -> Bool {
        guard state == .running, let start, let end = Self.forgottenEnd(distance, start: start, now: now) else {
            return false
        }
        lastPoint = distance.last ?? lastPoint
        finish(now: end)
        return true
    }

    /// Уточнить записанную поездку, когда есть сеть: км от дома — маршрутом до её конца; город конца — по названию
    /// у Apple Карт, а не по кругу (если место не выбрали руками: тогда `cityPending` уже снят).
    func refine(_ id: UUID) async {
        guard let model, let trip = model.data.trips.first(where: { $0.id == id }), !trip.toHome,
              let end = trip.endPoint else { return }
        let settings = model.data.tripSettings
        var routeMeters: Double?
        if trip.needsHomeRoute, let home = settings.home {
            routeMeters = try? await PlaceFinder.homeMeters(from: home, to: end)
        }
        let hasCities = settings.places.contains { $0.area == .city }
        var locality: String?
        if trip.cityPending == true, hasCities {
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
        if current.cityPending == true, !hasCities || locality != nil {
            if let locality {
                let place = TripPay.place(at: end, locality: locality, in: model.data.tripSettings.places)
                current.placeID = place?.id
                current.placeName = place?.name
            }
            current.cityPending = nil
            changed = true
        }
        if changed {
            model.updateTrip(current)
        }
    }

    /// Поездки, которые не уточнились (не было сети), — уточнить: при открытии приложения и экрана поездок.
    /// Сначала новые; за раз не больше пяти, чтобы не забрасывать Apple Карты запросами.
    func refinePending() async {
        guard let model else { return }
        let pending = model.data.trips.filter(\.needsRefine).sorted { $0.start > $1.start }.prefix(5)
        for trip in pending {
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
        notRecorded = false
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
                    // Машина давно стоит, а поездку не закончили — закончить там, где встала, и выключить GPS.
                    if self.finishIfForgotten() { return }
                    if let location = update.location {
                        self.handle(location)
                    } else if self.manager.authorizationStatus == .denied || self.manager.authorizationStatus == .restricted {
                        // Геопозицию выключили посреди поездки — записать то, что уже проехал.
                        self.finish()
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
                                  slowMeters: distance.slowMeters, slowLast: distance.slowLast, slowTime: distance.slowTime,
                                  lastSeen: point, savedAt: Date()))
            let state = TripText.activityState(meters: shownMeters, settings: tripSettings)
            Task { await TripActivityController.update(state) }
        }
    }

    /// Км от дома по дороге до этой точки — маршрутом, не чаще раза в минуту и только если сдвинулся на 500 м.
    private func refreshHomeDistance(at point: GeoPoint) {
        guard countsFromHome, let home = tripSettings.home, !routing else { return }
        if TripPay.isHome(point, settings: tripSettings) {
            // У дома км от дома нет; если маршрут потом не посчитается (нет сети), пусть будет путь по GPS, а не 0.
            homeMeters = nil
            return
        }
        let moved = lastRoutePoint.map { TripPay.distance($0, point) } ?? .infinity
        guard Date().timeIntervalSince(lastRouteAt) >= 60, moved >= 500 || homeMeters == nil else { return }
        routing = true
        lastRouteAt = Date()
        lastRoutePoint = point
        let tripStart = start
        Task {
            defer { routing = false }
            // Ответ пришёл, когда идёт уже другая поездка, — это не её км.
            if let meters = try? await PlaceFinder.homeMeters(from: home, to: point), state == .running, start == tripStart {
                homeMeters = meters
            }
        }
    }

    private func stop() {
        let ending = start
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
        // Только плашку этой поездки: новая могла уже начаться.
        Task { await TripActivityController.end(startedAt: ending) }
    }
}
