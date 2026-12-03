import Foundation

public enum TripPriceKind: String, Equatable, Sendable {
    /// Цена своего места.
    case fixed
    /// По км: ставка и порог.
    case perKm
    /// Дорога домой — 0 ₪.
    case toHome
    /// Ставка за км не вписана — 0 ₪, пока не впишешь.
    case noRate
}

/// Сколько стоит поездка и почему. `formula` — только числа и знаки (кроме названия места
/// и «дорога домой»): приложение переводит её само.
public struct TripPrice: Equatable, Sendable {
    public var amount: Decimal
    /// Км к оплате (после «туда и обратно» и порога); nil — у цены места и дороги домой.
    public var paidKm: Decimal?
    public var formula: String
    public var kind: TripPriceKind
}

/// Цена поездки по своим местам и правилу по км, место конца поездки, расстояние.
public enum TripPay {
    /// Точный адрес узнаётся до 300 м.
    public static let addressRadius: Double = 300
    /// Город, если Apple Карты не вернули его круг.
    public static let cityRadius: Double = 5000
    /// Конец поездки ближе 300 м к дому — дорога домой.
    public static let homeRadius: Double = 300

    /// Цена дороги туда длиной `km`: место из списка — его цена; дорога домой — 0;
    /// иначе по км: «туда и обратно» ×2, потом порог и ставка.
    public static func price(km: Decimal, place: TripPlace?, toHome: Bool, settings: TripSettings) -> TripPrice {
        if toHome {
            return TripPrice(amount: 0, paidKm: nil, formula: "дорога домой", kind: .toHome)
        }
        // Цена 0 или меньше — места «по км»: так не выйдет бесплатной поездки из-за невписанной цены.
        if let place, let fixed = place.price, fixed > 0 {
            return TripPrice(amount: Money.round2(fixed), paidKm: nil, formula: place.name, kind: .fixed)
        }
        let legs: Decimal = settings.paidLegs == .roundTrip ? 2 : 1
        let total = round1(max(0, km)) * legs
        let rate = settings.ratePerKm
        guard rate > 0 else {
            return TripPrice(amount: 0, paidKm: total, formula: Format.number(total, maxFraction: 1), kind: .noRate)
        }
        let threshold = max(0, settings.thresholdKm)
        let km = Format.number(total, maxFraction: 1)
        let rateText = Format.number(rate, maxFraction: 4)
        switch settings.thresholdMode {
        case .aboveOnly:
            let paid = max(0, total - threshold)
            let formula = threshold > 0
                ? "(\(km) − \(Format.number(threshold, maxFraction: 1))) × \(rateText)"
                : "\(km) × \(rateText)"
            return TripPrice(amount: Money.round2(paid * rate), paidKm: paid, formula: formula, kind: .perKm)
        case .allOnceReached:
            guard total >= threshold else {
                return TripPrice(amount: 0, paidKm: 0, formula: "\(km) < \(Format.number(threshold, maxFraction: 1))", kind: .perKm)
            }
            return TripPrice(amount: Money.round2(total * rate), paidKm: total, formula: "\(km) × \(rateText)", kind: .perKm)
        }
    }

    /// Цена записанной поездки: км от дома по дороге или по GPS (как выбрано), место — по `placeID`
    /// (удалённое место — по км).
    public static func price(of trip: Trip, settings: TripSettings) -> TripPrice {
        let place = trip.placeID.flatMap { id in settings.places.first { $0.id == id } }
        return price(km: Decimal(trip.paidMeters(settings.distanceMode)) / 1000, place: place, toHome: trip.toHome,
                     settings: settings)
    }

    /// Минуты в дороге за поездки месяца (по дате начала), кроме времени внутри смен — оно уже оплачено.
    public static func travelMinutes(_ trips: [Trip], shifts: [Shift], in range: Range<Date>, now: Date) -> Int {
        let worked = shifts.map { ($0.start, $0.end ?? max(now, $0.start)) }
        return trips.filter { range.contains($0.start) }.reduce(0) { total, trip in
            let overlap = worked.reduce(0.0) { sum, shift in
                sum + max(0, min(trip.end, shift.1).timeIntervalSince(max(trip.start, shift.0)))
            }
            return total + max(0, Int((trip.seconds - overlap) / 60))
        }
    }

    /// Деньги за поездки месяца (по дате начала).
    public static func total(_ trips: [Trip], in range: Range<Date>, settings: TripSettings) -> (count: Int, amount: Decimal) {
        let inMonth = trips.filter { range.contains($0.start) }
        let amount = inMonth.reduce(Decimal(0)) { $0 + price(of: $1, settings: settings).amount }
        return (inMonth.count, Money.round2(amount))
    }

    /// Место, в котором кончилась поездка; из нескольких — с меньшим кругом (точный адрес раньше города).
    /// Точный адрес — точка в круге 300 м. Город целиком — по названию города у Apple Карт (`locality` конца
    /// поездки и места): круг города задевает соседние города. Нет названия у места или у конца — по кругу.
    public static func place(at point: GeoPoint, locality: String? = nil, in places: [TripPlace]) -> TripPlace? {
        places
            .compactMap { place -> (place: TripPlace, radius: Double)? in
                guard let center = place.point else { return nil }
                let radius = radius(of: place)
                if place.area == .city, let city = cityKey(place.locality), let here = cityKey(locality) {
                    return city == here ? (place, radius) : nil
                }
                return distance(point, center) <= radius ? (place, radius) : nil
            }
            .min { $0.radius < $1.radius }?
            .place
    }

    /// Название города для сравнения: без регистра и знаков над буквами; пустое — названия нет.
    static func cityKey(_ name: String?) -> String? {
        guard let name else { return nil }
        let key = name.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        return key.isEmpty ? nil : key
    }

    public static func radius(of place: TripPlace) -> Double {
        switch place.area {
        case .address: return addressRadius
        case .city: return max(place.radiusMeters ?? cityRadius, addressRadius)
        }
    }

    /// Точка у дома (до 300 м). Дом не найден — не дом.
    public static func isHome(_ point: GeoPoint, settings: TripSettings) -> Bool {
        guard let home = settings.home else { return false }
        return distance(point, home) <= homeRadius
    }

    /// Км от дома из вариантов дороги на машине — самый короткий. Первым Apple Карты дают самый быстрый
    /// с учётом пробок: в час пик — длинную объездную дорогу, утром — короткую, и одна и та же поездка
    /// стоила бы по-разному. nil — вариантов нет.
    public static func paidRouteMeters(_ routes: [Double]) -> Double? {
        routes.filter { $0.isFinite && $0 > 0 }.min()
    }

    /// На когда спрашивать дорогу для км от дома: ближайшие 3:00 ночи, а не «сейчас» — без пробок варианты
    /// дорог каждый раз одни и те же, когда бы поездку ни считали.
    public static func quietDeparture(after now: Date, calendar: Calendar) -> Date {
        calendar.nextDate(after: now, matching: DateComponents(hour: 3, minute: 0, second: 0), matchingPolicy: .nextTime)
            ?? now.addingTimeInterval(12 * 3600)
    }

    /// Расстояние по поверхности Земли, в метрах (гаверсинус).
    public static func distance(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let radius = 6_371_000.0
        let lat1 = a.latitude * .pi / 180
        let lat2 = b.latitude * .pi / 180
        let dLat = lat2 - lat1
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * radius * asin(min(1, sqrt(h)))
    }

    private static func round1(_ value: Decimal) -> Decimal {
        var input = value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &input, 1, .plain)
        return rounded
    }
}

/// Км по точкам GPS. Не считаются: неточные точки (хуже 50 м), «дрожание» на стоянке (шаг меньше 15 м
/// или меньше точности самой точки) и скачки (быстрее 70 м/с ≈ 250 км/ч).
/// Медленнее 9 км/ч — пробка или ходьба (заправка, магазин): такой участок копится отдельно и решается,
/// когда машина снова поехала. Машина сдвинулась хотя бы на 70 % его пути — это пробка, весь путь идёт в км;
/// ходил вокруг машины — в км только то, на сколько сдвинулась сама машина. Поездку закончили на медленном
/// участке (дошёл от машины до двери) — он в км не идёт.
public struct TripDistance: Equatable, Sendable {
    public private(set) var meters: Double
    public private(set) var last: GeoPoint?
    public private(set) var lastTime: Date?
    /// Медленный участок после `last`: путь по точкам, последняя точка и её время.
    public private(set) var slowMeters: Double
    public private(set) var slowLast: GeoPoint?
    public private(set) var slowTime: Date?

    public static let maxAccuracy: Double = 50
    public static let minStep: Double = 15
    public static let maxSpeed: Double = 70
    /// Медленнее — пробка или шагом: 2,5 м/с = 9 км/ч.
    public static let walkingSpeed: Double = 2.5
    /// Медленный участок — пробка, если машина сдвинулась хотя бы на эту долю его пути.
    public static let jamShare: Double = 0.7

    public init(meters: Double = 0, last: GeoPoint? = nil, lastTime: Date? = nil,
                slowMeters: Double = 0, slowLast: GeoPoint? = nil, slowTime: Date? = nil) {
        self.meters = meters
        self.last = last
        self.lastTime = lastTime
        self.slowMeters = slowMeters
        self.slowLast = slowLast
        self.slowTime = slowTime
    }

    public init(_ trip: ActiveTrip) {
        self.init(meters: trip.meters, last: trip.last, lastTime: trip.lastTime,
                  slowMeters: trip.slowMeters ?? 0, slowLast: trip.slowLast, slowTime: trip.slowTime)
    }

    /// `speed` — скорость от GPS в м/с (меньше 0 — неизвестна, тогда средняя скорость шага).
    public mutating func add(_ point: GeoPoint, accuracy: Double, at time: Date, speed: Double? = nil) {
        guard accuracy >= 0, accuracy <= Self.maxAccuracy else { return }
        guard let anchor = last, let anchorTime = lastTime else {
            last = point
            lastTime = time
            return
        }
        let previous = slowLast ?? anchor
        let step = TripPay.distance(previous, point)
        // Стоянка: опорная точка не двигается, иначе мелкие шаги «дрожания» сложились бы в километры.
        guard step >= max(Self.minStep, accuracy) else { return }
        let seconds = time.timeIntervalSince(slowTime ?? anchorTime)
        guard seconds > 0, step / seconds <= Self.maxSpeed else { return }
        let moving = speed.flatMap { $0 >= 0 ? $0 : nil } ?? step / seconds
        guard moving >= Self.walkingSpeed else {
            // Пробка или шагом — пока не ясно: копится отдельно и решается, когда машина поедет.
            slowMeters += step
            slowLast = point
            slowTime = time
            return
        }
        meters += settledSlow(from: anchor) + step
        last = point
        lastTime = time
        slowMeters = 0
        slowLast = nil
        slowTime = nil
    }

    /// Сколько из медленного участка идёт в км: пробка — весь путь, ходьба вокруг машины — только сдвиг машины.
    private func settledSlow(from anchor: GeoPoint) -> Double {
        guard let slowLast, slowMeters > 0 else { return 0 }
        let shift = TripPay.distance(anchor, slowLast)
        return shift >= slowMeters * Self.jamShare ? slowMeters : shift
    }
}
