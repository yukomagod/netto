import XCTest
import NettoCore
@testable import Netto

/// Поездки в приложении: проезд переходит на поездки, идущая поездка переживает перезапуск,
/// поправить и удалить поездку, сообщения Apple Карт, тексты сумм.
@MainActor
final class TripModelTests: XCTestCase {
    private var dir: URL!

    override func setUp() {
        super.setUp()
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("trips-\(UUID().uuidString)", isDirectory: true)
        L10n.language = .ru
        Fmt.apply(language: .ru)
        Fmt.currencyCode = "ILS"
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
        super.tearDown()
    }

    private func makeModel() -> AppModel {
        AppModel(store: JSONFileStore(directory: dir), clock: SystemClock(), preferredLanguages: ["ru-RU"])
    }

    /// Первая настройка поездок ставит проезд «по поездкам»; свой выбор проезда потом не трогается.
    func testTripSettingsSwitchTravelToTrips() {
        let model = makeModel()
        XCTAssertNotEqual(model.data.job.travel, .trips)
        var settings = TripSettings()
        settings.ratePerKm = Decimal(string: "0.34")!
        model.update(tripSettings: settings)
        XCTAssertEqual(model.data.job.travel, .trips, "поездки платятся вместо проезда за день")
        var job = model.data.job
        job.travel = .perWorkDay(20)
        model.update(job: job)
        settings.thresholdKm = 75
        model.update(tripSettings: settings)
        XCTAssertEqual(model.data.job.travel, .perWorkDay(20))
    }

    /// iOS закрыла приложение посреди поездки — при новом запуске км на месте. Идущая поездка хранится
    /// отдельно от файла данных: частые записи не крутят его резервные копии.
    func testActiveTripSurvivesReload() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "trips-\(UUID().uuidString)"))
        let active = ActiveTrip(start: Date(timeIntervalSince1970: 1_000_000), meters: 12_345,
                                last: GeoPoint(latitude: 32, longitude: 34.8), lastTime: Date(timeIntervalSince1970: 1_000_600),
                                startPoint: GeoPoint(latitude: 31.9, longitude: 34.8))
        ActiveTripStore(defaults: defaults).save(active)
        XCTAssertEqual(ActiveTripStore(defaults: defaults).load(), active)
        ActiveTripStore(defaults: defaults).save(nil)
        XCTAssertNil(ActiveTripStore(defaults: defaults).load())
    }

    func testAddUpdateDeleteTrip() {
        let model = makeModel()
        var trip = Trip(start: Date(timeIntervalSince1970: 2_000_000), end: Date(timeIntervalSince1970: 2_003_600), meters: 50_000)
        model.addTrip(trip)
        trip.toHome = true
        model.updateTrip(trip)
        XCTAssertEqual(model.data.trips, [trip])
        model.deleteTrip(trip.id)
        XCTAssertTrue(model.data.trips.isEmpty)
    }

    func testMissedTripDraftIsTheLastHourAndSavesAsAnyTrip() {
        let now = Date(timeIntervalSince1970: 2_000_000)
        let draft = Trip.missed(now: now)
        XCTAssertEqual(draft.end, now)
        XCTAssertEqual(draft.seconds, 3600)
        let model = makeModel()
        model.addTrip(draft)
        XCTAssertEqual(model.data.trips, [draft])
    }

    /// Нет интернета или адрес не нашёлся — понятный текст, а не число.
    func testFinderMessages() {
        XCTAssertTrue(PlaceFinder.message(for: PlaceFinderError.offline).contains("интернета"))
        XCTAssertTrue(PlaceFinder.message(for: PlaceFinderError.notFound).contains("Адрес"))
        XCTAssertTrue(PlaceFinder.message(for: PlaceFinderError.denied).contains("геопозиции"))
        XCTAssertTrue(PlaceFinder.message(for: URLError(.notConnectedToInternet)).contains("маршрут"))
    }

    func testTripTextExplainsEachKind() {
        let settings = TripSettings(ratePerKm: Decimal(string: "0.34")!, thresholdKm: 75, paidLegs: .roundTrip)
        let byKm = TripPay.price(km: 60, place: nil, toHome: false, settings: settings)
        XCTAssertEqual(TripText.formula(byKm), "(120 − 75) × 0,34 = \(Fmt.money(Decimal(string: "15.3")!))")
        let homeTrip = Trip(start: Date(), end: Date(), meters: 60_000, toHome: true)
        XCTAssertEqual(TripText.title(homeTrip, price: TripPay.price(of: homeTrip, settings: settings)), "Дорога домой")
        let named = Trip(start: Date(), end: Date(), meters: 60_000, placeName: "Ашдод, склад")
        XCTAssertEqual(TripText.title(named, price: TripPay.price(of: named, settings: settings)), "Ашдод, склад")
        XCTAssertEqual(Fmt.km(12_350), "12,4 км")
    }

    /// Строка месяца называется «Поездки» на любом языке.
    func testTripsLineTitleIsTranslated() throws {
        let c = IsraelCalendar.shared
        var data = AppData(job: JobRules(hourlyRate: 40))
        data.job.travel = .trips
        data.tripSettings = TripSettings(ratePerKm: Decimal(string: "0.34")!, thresholdKm: 75)
        data.trips = [Trip(start: c.date(2026, 12, 3, 7, 0), end: c.date(2026, 12, 3, 8, 0), meters: 100_000),
                      Trip(start: c.date(2026, 12, 4, 7, 0), end: c.date(2026, 12, 4, 8, 0), meters: 100_000)]
        let result = MonthCalculator.calculate(month: YearMonth(year: 2026, month: 12), data: data,
                                               now: c.date(2026, 12, 20, 12, 0))
        let line = try XCTUnwrap(result.lines.first { $0.id == "trips" })
        XCTAssertEqual(line.localizedTitle, "Поездки")
        L10n.language = .en
        defer { L10n.language = .ru }
        XCTAssertEqual(line.localizedTitle, "Trips")
        XCTAssertEqual(line.localizedFormula, "trips: 2")
    }

    /// Точка из кэша iOS старше начала поездки — не путь; свежая (и до 5 секунд раньше) — путь.
    func testStaleCachedFixIsIgnored() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertFalse(TripTracker.isFresh(start.addingTimeInterval(-600), tripStart: start))
        XCTAssertTrue(TripTracker.isFresh(start.addingTimeInterval(-3), tripStart: start))
        XCTAssertTrue(TripTracker.isFresh(start.addingTimeInterval(30), tripStart: start))
    }

    /// Плашка поездки: км, деньги по км и подсказка — до порога или формула.
    func testTripActivityStateShowsKmMoneyAndHint() {
        let settings = TripSettings(ratePerKm: Decimal(string: "0.34")!, thresholdKm: 75)
        let early = TripText.activityState(meters: 19_000, settings: settings)
        XCTAssertEqual(early.kmText, Fmt.km(19_000))
        XCTAssertEqual(early.moneyText, Fmt.money(0))
        XCTAssertTrue(early.hint.contains(Fmt.km(56_000)), early.hint)
        let far = TripText.activityState(meters: 100_000, settings: settings)
        XCTAssertEqual(far.moneyText, Fmt.money(Decimal(string: "8.5")!))
        XCTAssertTrue(far.hint.contains("(100 − 75) × 0,34"), far.hint)
        let noRate = TripText.activityState(meters: 5_000, settings: TripSettings())
        XCTAssertTrue(noRate.hint.contains("ставку"), noRate.hint)
    }

    /// Поездку записали давно (телефон выключался) — её не продолжать, а закончить там, где она прервалась.
    @MainActor
    func testStaleActiveTripIsNotResumed() {
        let saved = Date(timeIntervalSince1970: 1_000_000)
        let active = ActiveTrip(start: saved.addingTimeInterval(-1800), meters: 20_000, savedAt: saved)
        XCTAssertFalse(TripTracker.isStale(active, now: saved.addingTimeInterval(2 * 3600)))
        XCTAssertTrue(TripTracker.isStale(active, now: saved.addingTimeInterval(4 * 3600)))
    }

    /// Число в поле: запятая и точка, пробелы между разрядами; пусто или мусор — нет числа.
    @MainActor
    func testNumberFieldParsing() {
        XCTAssertEqual(NumberField.parse("0,34"), Decimal(string: "0.34"))
        XCTAssertEqual(NumberField.parse("0.34"), Decimal(string: "0.34"))
        XCTAssertEqual(NumberField.parse("1 234,5"), Decimal(string: "1234.5"))
        XCTAssertEqual(NumberField.parse("75"), 75)
        XCTAssertNil(NumberField.parse(""))
        XCTAssertNil(NumberField.parse(","))
        XCTAssertNil(NumberField.parse("1,2,3"))
        XCTAssertEqual(NumberField.rounded(Decimal(string: "54.3217")!, places: 1), Decimal(string: "54.3"))
    }

    /// Забыл закончить поездку: машина стоит больше 3 часов — поездка заканчивается сама, тогда, когда машина встала.
    @MainActor
    func testForgottenTripEndsWhenTheCarStopped() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        var distance = TripDistance()
        distance.add(GeoPoint(latitude: 31.0, longitude: 34.8), accuracy: 10, at: start.addingTimeInterval(60), speed: 20)
        distance.add(GeoPoint(latitude: 31.1, longitude: 34.8), accuracy: 10, at: start.addingTimeInterval(660), speed: 20)
        let stopped = start.addingTimeInterval(660)
        XCTAssertNil(TripTracker.forgottenEnd(distance, start: start, now: stopped.addingTimeInterval(2 * 3600)))
        XCTAssertEqual(TripTracker.forgottenEnd(distance, start: start, now: stopped.addingTimeInterval(3 * 3600 + 60)), stopped)
        XCTAssertEqual(TripTracker.forgottenEnd(TripDistance(), start: start, now: start.addingTimeInterval(4 * 3600)), start)
    }

    /// Поездка без единой точки GPS (геопозиция не успела или неточная) не записывается: в ней нет ни км, ни места.
    @MainActor
    func testTripWithoutAnyPointIsNotRecorded() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        let end = start.addingTimeInterval(600)
        XCTAssertNil(TripTracker.finishedTrip(start: start, end: end, distance: TripDistance(), lastPoint: nil,
                                              homeMeters: nil, settings: TripSettings()))
        let trip = TripTracker.finishedTrip(start: start, end: end, distance: TripDistance(),
                                            lastPoint: GeoPoint(latitude: 31.0, longitude: 34.8),
                                            homeMeters: nil, settings: TripSettings())
        XCTAssertEqual(trip?.end, end)
    }

    /// Прерванная давно поездка без единой точки закрывается сама — и Netto говорит, что записывать было нечего.
    @MainActor
    func testStaleTripWithoutPointsSaysItWasNotRecorded() throws {
        let tracker = TripTracker.shared
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "trips-\(UUID().uuidString)"))
        let previous = tracker.store
        tracker.store = ActiveTripStore(defaults: defaults)
        defer { tracker.store = previous }
        let saved = Date().addingTimeInterval(-5 * 3600)
        tracker.store.save(ActiveTrip(start: saved, savedAt: saved))
        tracker.resumeIfNeeded()
        XCTAssertTrue(tracker.notRecorded)
        XCTAssertNil(tracker.store.load())
    }
}
