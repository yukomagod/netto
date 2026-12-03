import XCTest
@testable import NettoCore

/// Деньги за поездки: своё место, км со ставкой и порогом, туда или туда-обратно; км по GPS; строка месяца.
final class TripPayTests: XCTestCase {
    private let calendar = IsraelCalendar.shared
    private let telAviv = GeoPoint(latitude: 32.0853, longitude: 34.7818)
    private let jerusalem = GeoPoint(latitude: 31.7683, longitude: 35.2137)

    private func rule(rate: String = "0.34", threshold: Decimal = 75, mode: ThresholdMode = .aboveOnly,
                      legs: TripPaidLegs = .oneWay, places: [TripPlace] = []) -> TripSettings {
        TripSettings(places: places, ratePerKm: Decimal(string: rate)!, thresholdKm: threshold,
                     thresholdMode: mode, paidLegs: legs)
    }

    // MARK: - Цена

    /// Пример пользователя: 60 км туда, туда-обратно 120 км → (120 − 75) × 0,34 = 15,30 ₪.
    func testAboveThresholdRoundTrip() {
        let price = TripPay.price(km: 60, place: nil, toHome: false, settings: rule(legs: .roundTrip))
        XCTAssertEqual(price.amount, Decimal(string: "15.3"))
        XCTAssertEqual(price.paidKm, 45)
        XCTAssertEqual(price.formula, "(120 − 75) × 0,34")
        XCTAssertEqual(price.kind, .perKm)
    }

    func testOneWayBelowThresholdPaysNothing() {
        let price = TripPay.price(km: 60, place: nil, toHome: false, settings: rule())
        XCTAssertEqual(price.amount, 0)
        XCTAssertEqual(price.formula, "(60 − 75) × 0,34")
    }

    func testAllKmOnceReached() {
        let settings = rule(mode: .allOnceReached)
        XCTAssertEqual(TripPay.price(km: 100, place: nil, toHome: false, settings: settings).amount, 34)
        let short = TripPay.price(km: 70, place: nil, toHome: false, settings: settings)
        XCTAssertEqual(short.amount, 0)
        XCTAssertEqual(short.formula, "70 < 75")
    }

    func testNoThresholdPaysEveryKm() {
        let price = TripPay.price(km: Decimal(string: "12.34")!, place: nil, toHome: false, settings: rule(threshold: 0))
        XCTAssertEqual(price.formula, "12,3 × 0,34")
        XCTAssertEqual(price.amount, Decimal(string: "4.18"))
    }

    /// Цена своего места — как вписана: без ×2 и без км.
    func testFixedPlaceIgnoresKmAndLegs() {
        let place = TripPlace(name: "Тель-Авив", price: 70)
        let price = TripPay.price(km: 95, place: place, toHome: false, settings: rule(legs: .roundTrip, places: [place]))
        XCTAssertEqual(price.amount, 70)
        XCTAssertNil(price.paidKm)
        XCTAssertEqual(price.formula, "Тель-Авив")
        XCTAssertEqual(price.kind, .fixed)
    }

    func testTripHomeIsFree() {
        let price = TripPay.price(km: 90, place: nil, toHome: true, settings: rule(legs: .roundTrip))
        XCTAssertEqual(price.amount, 0)
        XCTAssertEqual(price.kind, .toHome)
    }

    func testNoRateIsZero() {
        let price = TripPay.price(km: 120, place: nil, toHome: false, settings: rule(rate: "0"))
        XCTAssertEqual(price.amount, 0)
        XCTAssertEqual(price.kind, .noRate)
    }

    /// Место удалили — поездка считается по км, а не падает.
    func testDeletedPlaceFallsBackToKm() {
        let trip = Trip(start: Date(), end: Date(), meters: 100_000, placeID: UUID())
        XCTAssertEqual(TripPay.price(of: trip, settings: rule()).amount, Decimal(string: "8.5"))
    }

    // MARK: - Место и расстояние

    func testSmallestCircleWins() {
        let city = TripPlace(name: "Тель-Авив", area: .city, point: telAviv, radiusMeters: 8000, price: 70)
        let office = TripPlace(name: "Офис", area: .address, point: GeoPoint(latitude: 32.0860, longitude: 34.7820), price: 50)
        let found = TripPay.place(at: GeoPoint(latitude: 32.0858, longitude: 34.7819), in: [city, office])
        XCTAssertEqual(found?.name, "Офис")
        let elsewhere = TripPay.place(at: GeoPoint(latitude: 32.1100, longitude: 34.8000), in: [city, office])
        XCTAssertEqual(elsewhere?.name, "Тель-Авив")
    }

    func testOutsideAllPlacesIsNil() {
        let city = TripPlace(name: "Тель-Авив", area: .city, point: telAviv, price: 70)
        XCTAssertNil(TripPay.place(at: jerusalem, in: [city]))
        XCTAssertNil(TripPay.place(at: telAviv, in: [TripPlace(name: "Без адреса", price: 10)]))
    }

    func testHomeWithin300Meters() {
        let settings = TripSettings(home: telAviv)
        XCTAssertTrue(TripPay.isHome(GeoPoint(latitude: 32.0870, longitude: 34.7818), settings: settings))
        XCTAssertFalse(TripPay.isHome(GeoPoint(latitude: 32.0950, longitude: 34.7818), settings: settings))
        XCTAssertFalse(TripPay.isHome(telAviv, settings: TripSettings()))
    }

    func testDistanceTelAvivJerusalem() {
        XCTAssertEqual(TripPay.distance(telAviv, jerusalem) / 1000, 54, accuracy: 2)
    }

    // MARK: - Км по GPS

    func testPathSumsSteps() {
        var distance = TripDistance()
        let start = Date(timeIntervalSince1970: 0)
        for step in 0...10 {
            // 0,001° широты ≈ 111 м, раз в 10 секунд (≈ 40 км/ч).
            distance.add(GeoPoint(latitude: 32 + Double(step) * 0.001, longitude: 34.8), accuracy: 10,
                         at: start.addingTimeInterval(Double(step) * 10))
        }
        XCTAssertEqual(distance.meters, 1112, accuracy: 15)
    }

    /// Стоянка: точки «дрожат» в пределах 5 м десять минут — км не растут.
    func testParkedJitterAddsNothing() {
        var distance = TripDistance()
        let start = Date(timeIntervalSince1970: 0)
        for step in 0..<60 {
            let wobble = (step % 2 == 0 ? 1.0 : -1.0) * 0.00004
            distance.add(GeoPoint(latitude: 32 + wobble, longitude: 34.8 - wobble), accuracy: 8,
                         at: start.addingTimeInterval(Double(step) * 10))
        }
        XCTAssertEqual(distance.meters, 0)
    }

    func testJumpAndInaccuratePointsAreIgnored() {
        var distance = TripDistance()
        let start = Date(timeIntervalSince1970: 0)
        distance.add(GeoPoint(latitude: 32, longitude: 34.8), accuracy: 10, at: start)
        distance.add(GeoPoint(latitude: 32.1, longitude: 34.8), accuracy: 10, at: start.addingTimeInterval(5))
        distance.add(GeoPoint(latitude: 32.001, longitude: 34.8), accuracy: 120, at: start.addingTimeInterval(10))
        XCTAssertEqual(distance.meters, 0)
        distance.add(GeoPoint(latitude: 32.001, longitude: 34.8), accuracy: 10, at: start.addingTimeInterval(15))
        XCTAssertEqual(distance.meters, 111, accuracy: 2)
    }

    // MARK: - Месяц и данные

    private func month(trips: [Trip], settings: TripSettings) -> MonthResult {
        var job = JobRules(hourlyRate: 50)
        job.travel = .trips
        let shift = Shift(start: calendar.date(2026, 12, 2, 8, 0), end: calendar.date(2026, 12, 2, 16, 0))
        let data = AppData(job: job, shifts: [shift], tripSettings: settings, trips: trips)
        return MonthCalculator.calculate(month: YearMonth(year: 2026, month: 12), data: data,
                                         now: calendar.date(2026, 12, 20, 12, 0))
    }

    /// Поездки платят вместо проезда за день: строка «Поездки», дневного проезда нет, в пенсию не идёт.
    func testMonthUsesTripsInsteadOfDailyTravel() {
        let trip = Trip(start: calendar.date(2026, 12, 2, 7, 0), end: calendar.date(2026, 12, 2, 7, 50), meters: 60_000)
        let result = month(trips: [trip], settings: rule(legs: .roundTrip))
        let line = result.lines.first { $0.id == "trips" }
        XCTAssertEqual(line?.amount, Decimal(string: "15.3"))
        XCTAssertEqual(line?.formula, "поездок: 1")
        XCTAssertNil(result.lines.first { $0.id == PayCategory.travel.rawValue })
        XCTAssertEqual(result.pensionBase, 400, "8 ч × 50 ₪ — поездки в пенсию не идут")
        XCTAssertEqual(result.gross, 400 + Decimal(string: "15.3")!)
    }

    /// Поездка через полночь в конце месяца идёт в месяц начала.
    func testTripCountsInMonthOfStart() {
        let trip = Trip(start: calendar.date(2026, 11, 30, 23, 30), end: calendar.date(2026, 12, 1, 0, 40), meters: 100_000)
        let december = month(trips: [trip], settings: rule())
        XCTAssertNil(december.lines.first { $0.id == "trips" })
        let inDecember = Trip(start: calendar.date(2026, 12, 31, 23, 30), end: calendar.date(2027, 1, 1, 0, 40), meters: 100_000)
        XCTAssertEqual(month(trips: [inDecember], settings: rule()).lines.first { $0.id == "trips" }?.amount,
                       Decimal(string: "8.5"))
    }

    func testOldFilesHaveNoTrips() throws {
        var object = try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(AppData(job: JobRules(hourlyRate: 40)))) as! [String: Any]
        object.removeValue(forKey: "tripSettings")
        object.removeValue(forKey: "trips")
        let decoded = try JSONDecoder().decode(AppData.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertTrue(decoded.trips.isEmpty)
        XCTAssertEqual(decoded.tripSettings, TripSettings())
    }

    func testTripsRoundTrip() throws {
        let place = TripPlace(name: "Димона", address: "Димона", area: .city, point: jerusalem, radiusMeters: 4000, price: 200)
        var data = AppData(job: JobRules(hourlyRate: 40))
        data.job.travel = .trips
        data.tripSettings = TripSettings(homeAddress: "дом", home: telAviv, places: [place], ratePerKm: Decimal(string: "0.34")!,
                                         thresholdKm: 75, thresholdMode: .allOnceReached, paidLegs: .roundTrip)
        data.trips = [Trip(start: Date(timeIntervalSince1970: 1000), end: Date(timeIntervalSince1970: 4600), meters: 81_234,
                           placeID: place.id, placeName: "Димона", endPoint: jerusalem)]
        let decoded = try JSONDecoder().decode(AppData.self, from: JSONEncoder().encode(data))
        XCTAssertEqual(decoded, data)
    }

    /// Место с ценой 0 (цену не вписали) считается по км, а не бесплатно.
    func testZeroPriceMeansByKm() {
        let place = TripPlace(name: "Склад", price: 0)
        let price = TripPay.price(km: 100, place: place, toHome: false, settings: rule())
        XCTAssertEqual(price.kind, .perKm)
        XCTAssertEqual(price.amount, Decimal(string: "8.5"))
    }

    /// Одна битая поездка в файле не уносит остальные.
    func testOneBadTripDoesNotDropTheRest() throws {
        var data = AppData(job: JobRules(hourlyRate: 40))
        data.trips = [Trip(start: Date(timeIntervalSince1970: 1000), end: Date(timeIntervalSince1970: 2000), meters: 10_000),
                      Trip(start: Date(timeIntervalSince1970: 3000), end: Date(timeIntervalSince1970: 4000), meters: 20_000)]
        data.tripSettings.places = [TripPlace(name: "А", price: 10), TripPlace(name: "Б", price: 20)]
        var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(data)) as! [String: Any]
        var trips = object["trips"] as! [[String: Any]]
        trips[0]["meters"] = "много"
        object["trips"] = trips
        var settings = object["tripSettings"] as! [String: Any]
        var places = settings["places"] as! [[String: Any]]
        places[1]["name"] = 5
        settings["places"] = places
        object["tripSettings"] = settings
        let decoded = try JSONDecoder().decode(AppData.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(decoded.trips.map(\.meters), [20_000])
        XCTAssertEqual(decoded.tripSettings.places.map(\.name), ["А"])
    }

    /// Поездку забыли выключить в помещении: точки с точностью 40 м «гуляют» на 20–30 м — км не растут.
    func testIndoorDriftWithinAccuracyAddsNothing() {
        var distance = TripDistance()
        let start = Date(timeIntervalSince1970: 0)
        for step in 0..<40 {
            let offset = (step % 2 == 0 ? 1.0 : -1.0) * 0.00012
            distance.add(GeoPoint(latitude: 32 + offset, longitude: 34.8), accuracy: 40,
                         at: start.addingTimeInterval(Double(step) * 30))
        }
        XCTAssertEqual(distance.meters, 0)
    }

    /// Км от дома по дороге — для денег; нет их (не посчитаны) — по GPS; режим «по пути GPS» — всегда GPS.
    func testFromHomeDistanceIsUsedForMoney() {
        var trip = Trip(start: Date(), end: Date(), meters: 100_000, homeMeters: 80_000)
        var settings = rule()
        XCTAssertEqual(settings.distanceMode, .fromHome)
        XCTAssertEqual(TripPay.price(of: trip, settings: settings).amount, Decimal(string: "1.7"))
        settings.distanceMode = .gpsPath
        XCTAssertEqual(TripPay.price(of: trip, settings: settings).amount, Decimal(string: "8.5"))
        trip.homeMeters = nil
        settings.distanceMode = .fromHome
        XCTAssertEqual(TripPay.price(of: trip, settings: settings).amount, Decimal(string: "8.5"))
    }

    /// «Поехать» открывает дорогу в Waze (по умолчанию), Google Maps или Apple Картах; поиск — по вписанному тексту.
    func testNavigatorLinks() {
        let point = GeoPoint(latitude: 31.8928, longitude: 34.7406)
        XCTAssertEqual(TripNavigator.waze.directionsURL(to: point).absoluteString,
                       "https://waze.com/ul?ll=31.8928,34.7406&navigate=yes")
        XCTAssertEqual(TripNavigator.googleMaps.directionsURL(to: point).absoluteString,
                       "https://www.google.com/maps/dir/?api=1&destination=31.8928,34.7406&travelmode=driving")
        XCTAssertEqual(TripNavigator.appleMaps.directionsURL(to: point).absoluteString,
                       "https://maps.apple.com/?daddr=31.8928,34.7406&dirflg=d")
        XCTAssertEqual(TripNavigator.waze.searchURL("Dalia Ravikovich 2 Yavne").absoluteString,
                       "https://waze.com/ul?q=Dalia%20Ravikovich%202%20Yavne&navigate=yes")
        XCTAssertEqual(TripSettings().navigator, .waze)
    }

    /// По заправке ходил к магазину и обратно — путь пешком в км не идёт; поехал дальше — км снова идут.
    func testWalkingAtGasStationAddsNothing() {
        var distance = TripDistance()
        let start = Date(timeIntervalSince1970: 0)
        distance.add(GeoPoint(latitude: 32, longitude: 34.8), accuracy: 8, at: start)
        // Шагом ≈ 20 м за 15 секунд: от машины к магазину (120 м) и обратно к машине.
        for (index, k) in [1, 2, 3, 4, 5, 6, 5, 4, 3, 2, 1, 0].enumerated() {
            distance.add(GeoPoint(latitude: 32 + Double(k) * 0.00018, longitude: 34.8), accuracy: 8,
                         at: start.addingTimeInterval(Double(index + 1) * 15), speed: 1.3)
        }
        XCTAssertEqual(distance.meters, 0)
        distance.add(GeoPoint(latitude: 32 - 0.0015, longitude: 34.8), accuracy: 8,
                     at: start.addingTimeInterval(200), speed: 14)
        XCTAssertEqual(distance.meters, 167, accuracy: 3, "машина поехала — в км только её путь, не прогулка")
    }

    /// Пробка: машина ползёт медленнее 9 км/ч — эти км тоже проехал, они идут в км, когда она поехала.
    func testTrafficJamCrawlCounts() {
        var distance = TripDistance()
        let start = Date(timeIntervalSince1970: 0)
        distance.add(GeoPoint(latitude: 32, longitude: 34.8), accuracy: 8, at: start)
        // 1 км пробки: по 20 м за 12 секунд (≈ 6 км/ч).
        for step in 1...50 {
            distance.add(GeoPoint(latitude: 32 + Double(step) * 0.00018, longitude: 34.8), accuracy: 8,
                         at: start.addingTimeInterval(Double(step) * 12), speed: 1.7)
        }
        XCTAssertEqual(distance.meters, 0, "пока ползём — ещё не ясно, пробка это или прогулка")
        distance.add(GeoPoint(latitude: 32 + 51 * 0.00018, longitude: 34.8), accuracy: 8,
                     at: start.addingTimeInterval(612), speed: 12)
        XCTAssertEqual(distance.meters, 1021, accuracy: 5, "пробка кончилась — весь путь в км")
    }

    /// Медленно у светофора и сразу дальше — шаги на малой скорости не теряются.
    func testSlowingAtTrafficLightsLosesNothing() {
        var distance = TripDistance()
        let start = Date(timeIntervalSince1970: 0)
        let speeds: [Double] = [10, 10, 2, 1, 10, 10, 2, 1, 10, 10]
        for (index, speed) in speeds.enumerated() {
            distance.add(GeoPoint(latitude: 32 + Double(index) * 0.00018, longitude: 34.8), accuracy: 8,
                         at: start.addingTimeInterval(Double(index) * 8), speed: speed)
        }
        XCTAssertEqual(distance.meters, 180, accuracy: 3)
    }

    /// Приложение закрылось посреди пробки — медленный участок не теряется.
    func testSlowStretchSurvivesRestart() throws {
        var distance = TripDistance()
        let start = Date(timeIntervalSince1970: 0)
        distance.add(GeoPoint(latitude: 32, longitude: 34.8), accuracy: 8, at: start)
        for step in 1...10 {
            distance.add(GeoPoint(latitude: 32 + Double(step) * 0.00018, longitude: 34.8), accuracy: 8,
                         at: start.addingTimeInterval(Double(step) * 12), speed: 1.7)
        }
        let saved = ActiveTrip(start: start, meters: distance.meters, last: distance.last, lastTime: distance.lastTime,
                               slowMeters: distance.slowMeters, slowLast: distance.slowLast, slowTime: distance.slowTime)
        let reloaded = try JSONDecoder().decode(ActiveTrip.self, from: JSONEncoder().encode(saved))
        var resumed = TripDistance(reloaded)
        XCTAssertEqual(resumed, distance)
        resumed.add(GeoPoint(latitude: 32 + 11 * 0.00018, longitude: 34.8), accuracy: 8,
                    at: start.addingTimeInterval(132), speed: 12)
        XCTAssertEqual(resumed.meters, 220, accuracy: 3)
    }

    /// Город целиком — по названию города у Apple Карт: соседний город внутри круга им не становится.
    func testCityByNameNotByCircle() {
        let city = TripPlace(name: "Тель-Авив", area: .city, point: telAviv, radiusMeters: 9000, price: 70,
                             locality: "Tel Aviv-Yafo")
        let bneiBrak = GeoPoint(latitude: 32.0807, longitude: 34.8338)
        XCTAssertEqual(TripPay.place(at: bneiBrak, in: [city])?.id, city.id, "названия конца нет — по кругу")
        XCTAssertNil(TripPay.place(at: bneiBrak, locality: "Bnei Brak", in: [city]), "Бней-Брак — не Тель-Авив")
        XCTAssertEqual(TripPay.place(at: GeoPoint(latitude: 32.05, longitude: 34.76), locality: "tel aviv-yafo",
                                     in: [city])?.id, city.id, "Яффо — это Тель-Авив; регистр не важен")
        XCTAssertEqual(TripPay.place(at: bneiBrak, locality: "", in: [city])?.id, city.id, "конец на трассе — по кругу")
        var region = city
        region.locality = ""
        XCTAssertEqual(TripPay.place(at: bneiBrak, locality: "Bnei Brak", in: [region])?.id, region.id,
                       "место — не один город (район) — по кругу")
        let office = TripPlace(name: "Офис", area: .address, point: GeoPoint(latitude: 32.0860, longitude: 34.7820), price: 50)
        XCTAssertEqual(TripPay.place(at: GeoPoint(latitude: 32.0858, longitude: 34.7819), locality: "Tel Aviv-Yafo",
                                     in: [city, office])?.name, "Офис", "точный адрес раньше города")
    }

    /// Км от дома, прикинутые в дороге, уточняются маршрутом, пока их не уточнили или не поправили руками.
    func testRoughHomeKmNeedRoute() {
        var trip = Trip(start: Date(), end: Date(), meters: 50_000, homeMeters: 48_000,
                        endPoint: GeoPoint(latitude: 32.08, longitude: 34.78), routePending: true)
        XCTAssertTrue(trip.needsHomeRoute)
        trip.routePending = nil
        XCTAssertFalse(trip.needsHomeRoute)
        trip.homeMeters = nil
        XCTAssertTrue(trip.needsHomeRoute, "км от дома ещё нет — посчитать")
        trip.toHome = true
        XCTAssertFalse(trip.needsHomeRoute, "дорога домой — 0 ₪, маршрут не нужен")
    }

    /// Скорость от GPS неизвестна (меньше 0) — решает средняя скорость шага.
    func testUnknownSpeedFallsBackToStepSpeed() {
        var distance = TripDistance()
        let start = Date(timeIntervalSince1970: 0)
        distance.add(GeoPoint(latitude: 32, longitude: 34.8), accuracy: 8, at: start, speed: -1)
        distance.add(GeoPoint(latitude: 32.001, longitude: 34.8), accuracy: 8, at: start.addingTimeInterval(10), speed: -1)
        XCTAssertEqual(distance.meters, 111, accuracy: 2)
    }

    /// «Вернуть правила по закону», другая страна или штат не выключают поездки — они остаются вместо проезда.
    func testLawRulesKeepTrips() {
        var job = JobRules(hourlyRate: 50)
        job.travel = .trips
        XCTAssertEqual(job.adopting(.israel).travel, .trips)
        XCTAssertEqual(job.adopting(.usa, state: .texas).travel, .trips)
        job.travel = .perWorkDay(10)
        XCTAssertEqual(job.adopting(.israel).travel, Country.lawRules(.israel, state: nil, hourlyRate: 50).travel)
    }

    /// Город конца поездки сверяется по названию, когда будет сеть; выбрали место руками — уже не надо.
    func testCityPendingNeedsRefine() {
        var trip = Trip(start: Date(), end: Date(), meters: 50_000, homeMeters: 48_000,
                        endPoint: GeoPoint(latitude: 32.08, longitude: 34.78), cityPending: true)
        XCTAssertFalse(trip.needsHomeRoute)
        XCTAssertTrue(trip.needsRefine)
        trip.cityPending = nil
        XCTAssertFalse(trip.needsRefine)
    }

    /// «На руки за час» с поездками: деньги за поездки уже в «на руки», а время в дороге добавляется к часам.
    /// Поездка в рабочее время (между объектами) часов не добавляет — это время уже оплачено сменой.
    func testPerHourCountsTripTime() {
        let c = IsraelCalendar.shared
        var job = JobRules(hourlyRate: 50)
        job.travel = .trips
        var data = AppData(job: job)
        data.tripSettings = TripSettings(ratePerKm: Decimal(string: "0.34")!, thresholdKm: 75)
        data.shifts = [Shift.manual(start: c.date(2026, 11, 12, 8, 0), end: c.date(2026, 11, 12, 16, 0), breakMinutes: 0)]
        data.trips = [
            Trip(start: c.date(2026, 11, 12, 6, 0), end: c.date(2026, 11, 12, 8, 0), meters: 125_000),
            Trip(start: c.date(2026, 11, 12, 15, 0), end: c.date(2026, 11, 12, 17, 0), meters: 80_000)
        ]
        let month = MonthCalculator.calculate(month: YearMonth(year: 2026, month: 11), data: data,
                                              now: c.date(2026, 12, 1), calendar: c)
        XCTAssertEqual(month.tripMinutes, 120 + 60, "вторая поездка — час в смене, час после")
        XCTAssertEqual(month.netPerHour, Money.perHour(month.net, minutes: 480 + 180))
        let year = YearCalculator.calculate(year: 2026, data: data, now: c.date(2026, 12, 1), calendar: c)
        XCTAssertEqual(year.tripMinutes, 180)
    }

    /// Км от дома — самый короткий из вариантов дороги, а не тот, что Apple Карты дают первым: первым идёт
    /// самый быстрый с учётом пробок — в час пик длинная дорога (132,7 км), утром короткая (124,7 км),
    /// и одна и та же поездка стоила бы то 19,62 ₪, то 16,90 ₪.
    func testShortestRouteCounts() {
        XCTAssertEqual(TripPay.paidRouteMeters([132_700, 124_700, 140_100]), 124_700)
        XCTAssertEqual(TripPay.paidRouteMeters([124_700]), 124_700)
        XCTAssertNil(TripPay.paidRouteMeters([]))
        XCTAssertNil(TripPay.paidRouteMeters([0, -5, .nan]), "пустой или битый маршрут — не маршрут")
    }

    /// Дорогу для км от дома Netto спрашивает на ближайшие 3 часа ночи: без пробок варианты дорог каждый раз
    /// одни и те же, когда бы поездку ни считали.
    func testRouteAskedForQuietNight() {
        let c = IsraelCalendar.shared
        XCTAssertEqual(TripPay.quietDeparture(after: c.date(2026, 12, 2, 17, 21), calendar: c.calendar),
                       c.date(2026, 12, 3, 3), "вечером — на эту ночь")
        XCTAssertEqual(TripPay.quietDeparture(after: c.date(2026, 12, 3, 1), calendar: c.calendar),
                       c.date(2026, 12, 3, 3), "после полуночи — на ближайшие 3:00")
        XCTAssertEqual(TripPay.quietDeparture(after: c.date(2026, 12, 3, 3), calendar: c.calendar),
                       c.date(2026, 12, 4, 3), "ровно в 3:00 — на следующую ночь, не на «сейчас»")
    }
}
