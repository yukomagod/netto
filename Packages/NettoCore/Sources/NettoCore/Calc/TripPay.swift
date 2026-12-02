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

    /// Деньги за поездки месяца (по дате начала).
    public static func total(_ trips: [Trip], in range: Range<Date>, settings: TripSettings) -> (count: Int, amount: Decimal) {
        let inMonth = trips.filter { range.contains($0.start) }
        let amount = inMonth.reduce(Decimal(0)) { $0 + price(of: $1, settings: settings).amount }
        return (inMonth.count, Money.round2(amount))
    }

    /// Место, в котором кончилась поездка: точка внутри круга места; из нескольких — с меньшим кругом
    /// (точный адрес раньше города).
    public static func place(at point: GeoPoint, in places: [TripPlace]) -> TripPlace? {
        places
            .compactMap { place -> (place: TripPlace, radius: Double)? in
                guard let center = place.point else { return nil }
                let radius = radius(of: place)
                return distance(point, center) <= radius ? (place, radius) : nil
            }
            .min { $0.radius < $1.radius }?
            .place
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
/// или меньше точности самой точки), скачки (быстрее 70 м/с ≈ 250 км/ч) и ходьба — медленнее 9 км/ч
/// (заправка, магазин): тогда путь не идёт в км, а опорная точка просто сдвигается.
public struct TripDistance: Equatable, Sendable {
    public private(set) var meters: Double
    public private(set) var last: GeoPoint?
    public private(set) var lastTime: Date?

    public static let maxAccuracy: Double = 50
    public static let minStep: Double = 15
    public static let maxSpeed: Double = 70
    /// Медленнее — это шагом, а не на машине: 2,5 м/с = 9 км/ч.
    public static let walkingSpeed: Double = 2.5

    public init(meters: Double = 0, last: GeoPoint? = nil, lastTime: Date? = nil) {
        self.meters = meters
        self.last = last
        self.lastTime = lastTime
    }

    public init(_ trip: ActiveTrip) {
        self.init(meters: trip.meters, last: trip.last, lastTime: trip.lastTime)
    }

    /// `speed` — скорость от GPS в м/с (меньше 0 — неизвестна, тогда средняя скорость шага).
    public mutating func add(_ point: GeoPoint, accuracy: Double, at time: Date, speed: Double? = nil) {
        guard accuracy >= 0, accuracy <= Self.maxAccuracy else { return }
        guard let previous = last, let previousTime = lastTime else {
            last = point
            lastTime = time
            return
        }
        let step = TripPay.distance(previous, point)
        // Стоянка: опорная точка не двигается, иначе мелкие шаги «дрожания» сложились бы в километры.
        guard step >= max(Self.minStep, accuracy) else { return }
        let seconds = time.timeIntervalSince(previousTime)
        guard seconds > 0, step / seconds <= Self.maxSpeed else { return }
        let moving = speed.flatMap { $0 >= 0 ? $0 : nil } ?? step / seconds
        guard moving >= Self.walkingSpeed else {
            // Шагом по заправке: метры не идут в км, но и потом не всплывут — опорная точка уже здесь.
            last = point
            lastTime = time
            return
        }
        meters += step
        last = point
        lastTime = time
    }
}
