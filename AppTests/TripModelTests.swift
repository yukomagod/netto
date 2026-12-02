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
    func testTripsLineTitleIsTranslated() {
        let line = PayLine(id: "trips", category: .travel, minutes: nil, rate: nil, percent: nil, amount: 10,
                           title: "Поездки", formula: "поездок: 2", shiftIDs: [], factID: nil)
        XCTAssertEqual(line.localizedTitle, "Поездки")
        L10n.language = .en
        defer { L10n.language = .ru }
        XCTAssertEqual(line.localizedTitle, "Trips")
        XCTAssertEqual(line.localizedFormula, "trips: 2")
    }
}
