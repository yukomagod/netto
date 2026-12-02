import Foundation

/// Точка на карте. Своя, без CoreLocation: расчёты поездок живут и тестируются в NettoCore.
public struct GeoPoint: Codable, Equatable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// Место — целый город или точный адрес.
public enum PlaceArea: String, Codable, CaseIterable, Sendable {
    case city, address
}

/// Своё место поездок: название, адрес, цена. Цены нет — поездка туда считается по км.
public struct TripPlace: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    /// Адрес, как его вписал пользователь.
    public var address: String
    public var area: PlaceArea
    /// Где это место по Apple Картам; nil — ещё не найдено.
    public var point: GeoPoint?
    /// Круг города от Apple Карт (у точного адреса не используется).
    public var radiusMeters: Double?
    /// Фиксированная цена за поездку; nil — по км.
    public var price: Decimal?
    /// Город целиком: его название у Apple Карт (по-английски). По нему узнаётся конец поездки: круг города
    /// задевает соседние города. nil — ещё не узнали; "" — это не один город (район, регион) — тогда по кругу.
    public var locality: String?

    public init(id: UUID = UUID(), name: String, address: String = "", area: PlaceArea = .city,
                point: GeoPoint? = nil, radiusMeters: Double? = nil, price: Decimal? = nil, locality: String? = nil) {
        self.id = id
        self.name = name
        self.address = address
        self.area = area
        self.point = point
        self.radiusMeters = radiusMeters
        self.price = price
        self.locality = locality
    }
}

public enum ThresholdMode: String, Codable, CaseIterable, Sendable {
    /// Платят только км сверх порога: (120 − 75) × 0,34.
    case aboveOnly
    /// Порог набран — платят за все км, не набран — ничего.
    case allOnceReached
}

/// Какие км считать: по дороге от дома до места (как маршрут Apple Карт) или сколько проехал по GPS.
public enum TripDistanceMode: String, Codable, CaseIterable, Sendable {
    /// Маршрут на машине от дома до конца поездки: объезды, заезды и место старта не важны.
    case fromHome
    /// Путь по GPS от «Старт» до «Закончить».
    case gpsPath
}

/// За какую дорогу платят: только туда или туда и обратно (обратная — той же длины).
public enum TripPaidLegs: String, Codable, CaseIterable, Sendable {
    case oneWay, roundTrip
}

/// Настройки поездок: дом, свои места с ценами и правило по км.
public struct TripSettings: Codable, Equatable, Sendable {
    public var homeAddress: String
    public var home: GeoPoint?
    public var places: [TripPlace]
    /// Ставка за км; 0 — не вписана, поездки по км стоят 0.
    public var ratePerKm: Decimal
    /// Порог в км; 0 — без порога.
    public var thresholdKm: Decimal
    public var thresholdMode: ThresholdMode
    public var paidLegs: TripPaidLegs
    /// Км от дома по дороге (по умолчанию) или по пути GPS.
    public var distanceMode: TripDistanceMode
    /// Где открыть дорогу по кнопке «Поехать»; в Израиле по умолчанию Waze.
    public var navigator: TripNavigator

    public init(homeAddress: String = "", home: GeoPoint? = nil, places: [TripPlace] = [], ratePerKm: Decimal = 0,
                thresholdKm: Decimal = 0, thresholdMode: ThresholdMode = .aboveOnly, paidLegs: TripPaidLegs = .oneWay,
                distanceMode: TripDistanceMode = .fromHome, navigator: TripNavigator = .waze) {
        self.homeAddress = homeAddress
        self.home = home
        self.places = places
        self.ratePerKm = ratePerKm
        self.thresholdKm = thresholdKm
        self.thresholdMode = thresholdMode
        self.paidLegs = paidLegs
        self.distanceMode = distanceMode
        self.navigator = navigator
    }

    private enum CodingKeys: String, CodingKey {
        case homeAddress, home, places, ratePerKm, thresholdKm, thresholdMode, paidLegs, distanceMode, navigator
    }

    /// Чего нет в файле — по умолчанию: так файлы следующих версий тоже читаются.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        homeAddress = (try? c.decodeIfPresent(String.self, forKey: .homeAddress)) ?? ""
        home = try? c.decodeIfPresent(GeoPoint.self, forKey: .home)
        places = c.lossyArray(TripPlace.self, forKey: .places)
        ratePerKm = (try? c.decodeIfPresent(Decimal.self, forKey: .ratePerKm)) ?? 0
        thresholdKm = (try? c.decodeIfPresent(Decimal.self, forKey: .thresholdKm)) ?? 0
        thresholdMode = (try? c.decodeIfPresent(ThresholdMode.self, forKey: .thresholdMode)) ?? .aboveOnly
        paidLegs = (try? c.decodeIfPresent(TripPaidLegs.self, forKey: .paidLegs)) ?? .oneWay
        distanceMode = (try? c.decodeIfPresent(TripDistanceMode.self, forKey: .distanceMode)) ?? .fromHome
        navigator = (try? c.decodeIfPresent(TripNavigator.self, forKey: .navigator)) ?? .waze
    }

    /// Поездки настроены: есть ставка или хоть одно место.
    public var isConfigured: Bool {
        ratePerKm > 0 || !places.isEmpty
    }
}

/// Записанная поездка: дорога туда по GPS.
public struct Trip: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var start: Date
    public var end: Date
    /// Км по GPS, в метрах.
    public var meters: Double
    /// Км по дороге от дома до конца поездки (маршрут Apple Карт), в метрах; nil — ещё не посчитан.
    public var homeMeters: Double?
    /// Место из списка; nil — по км.
    public var placeID: UUID?
    /// Как назвать поездку: место из списка или найденный адрес конца.
    public var placeName: String?
    /// Кончилась у дома — дорога домой, 0 ₪.
    public var toHome: Bool
    public var endPoint: GeoPoint?
    /// Км от дома — прикидка с дороги (маршрут бывает до минуты старым): уточнятся маршрутом до самого конца
    /// поездки, как только будет сеть. Поправили км руками — уже не прикидка.
    public var routePending: Bool?
    /// Место конца поездки выбрано по кругу, а город ещё не сверен по названию у Apple Карт (нужна сеть).
    /// Выбрали место руками — уже не надо.
    public var cityPending: Bool?

    public init(id: UUID = UUID(), start: Date, end: Date, meters: Double, homeMeters: Double? = nil, placeID: UUID? = nil,
                placeName: String? = nil, toHome: Bool = false, endPoint: GeoPoint? = nil, routePending: Bool? = nil,
                cityPending: Bool? = nil) {
        self.id = id
        self.start = start
        self.end = end
        self.meters = meters
        self.homeMeters = homeMeters
        self.placeID = placeID
        self.placeName = placeName
        self.toHome = toHome
        self.endPoint = endPoint
        self.routePending = routePending
        self.cityPending = cityPending
    }

    public var seconds: TimeInterval { max(0, end.timeIntervalSince(start)) }

    /// Км от дома надо посчитать или уточнить маршрутом: их ещё нет или они прикидочные. Дороге домой не надо.
    public var needsHomeRoute: Bool {
        !toHome && endPoint != nil && (homeMeters == nil || routePending == true)
    }

    /// Поездку ещё уточнять, когда будет сеть: км от дома или город конца поездки.
    public var needsRefine: Bool {
        needsHomeRoute || (!toHome && endPoint != nil && cityPending == true)
    }

    /// Км, за которые платят: от дома по дороге (если посчитаны) или по GPS.
    public func paidMeters(_ mode: TripDistanceMode) -> Double {
        mode == .fromHome ? (homeMeters ?? meters) : meters
    }
}

/// Поездка, которая идёт сейчас. Приложение хранит её отдельно от основных данных (пишется часто),
/// чтобы она пережила закрытие приложения.
public struct ActiveTrip: Codable, Equatable, Sendable {
    public var start: Date
    public var meters: Double
    public var last: GeoPoint?
    public var lastTime: Date?
    public var startPoint: GeoPoint?
    /// Медленный участок после `last` (пробка или ходьба), пока не ясно, идёт ли он в км.
    public var slowMeters: Double?
    public var slowLast: GeoPoint?
    public var slowTime: Date?
    /// Последняя точка GPS (а не опорная точка км) и когда поездку записали в последний раз.
    public var lastSeen: GeoPoint?
    public var savedAt: Date?

    public init(start: Date, meters: Double = 0, last: GeoPoint? = nil, lastTime: Date? = nil, startPoint: GeoPoint? = nil,
                slowMeters: Double? = nil, slowLast: GeoPoint? = nil, slowTime: Date? = nil,
                lastSeen: GeoPoint? = nil, savedAt: Date? = nil) {
        self.start = start
        self.meters = meters
        self.last = last
        self.lastTime = lastTime
        self.startPoint = startPoint
        self.slowMeters = slowMeters
        self.slowLast = slowLast
        self.slowTime = slowTime
        self.lastSeen = lastSeen
        self.savedAt = savedAt
    }
}

/// Элемент списка, который не прочитался, пропускается, а не роняет весь список.
struct LossyElement<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: Decoder) throws {
        value = try? Value(from: decoder)
    }
}

extension KeyedDecodingContainer {
    /// Список, в котором битые элементы пропускаются; нет ключа или это не список — пусто.
    func lossyArray<Value: Decodable>(_ type: Value.Type, forKey key: Key) -> [Value] {
        (try? decodeIfPresent([LossyElement<Value>].self, forKey: key))?.compactMap(\.value) ?? []
    }
}
