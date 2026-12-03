import CoreLocation
import MapKit
import NettoCore

/// Найденное Apple Картами место: точка, круг города (если есть) и как его назвать.
struct FoundPlace: Equatable {
    var point: GeoPoint
    var radiusMeters: Double?
    var title: String
    /// Нашёлся город целиком (не улица и не район).
    var isCity = false
}

enum PlaceFinderError: Error, Equatable {
    case notFound, noRoute, offline, denied, noLocation
}

/// Адреса и маршруты через Apple Карты — бесплатно и без ключа. Уходит только вписанный адрес
/// (точки «откуда-куда» для маршрута и конец поездки — узнать его город), путь поездки — никуда.
@MainActor
enum PlaceFinder {
    private static let locationManager = CLLocationManager()

    /// Найти адрес или город.
    static func find(_ address: String) async throws -> FoundPlace {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw PlaceFinderError.notFound }
        do {
            let marks = try await CLGeocoder().geocodeAddressString(text)
            guard let mark = marks.first, let location = mark.location else { throw PlaceFinderError.notFound }
            return FoundPlace(point: GeoPoint(location.coordinate),
                              radiusMeters: (mark.region as? CLCircularRegion)?.radius,
                              title: title(of: mark) ?? text,
                              isCity: mark.thoroughfare == nil && mark.locality != nil && mark.name == mark.locality)
        } catch {
            throw mapped(error, otherwise: .notFound)
        }
    }

    /// Город точки по-английски — чтобы сравнивать город места и конца поездки одинаково, на любом языке
    /// телефона. "" — точка не в городе (трасса); nil — не узнали (нет сети).
    static func locality(at point: GeoPoint) async -> String? {
        let location = CLLocation(latitude: point.latitude, longitude: point.longitude)
        guard let marks = try? await CLGeocoder().reverseGeocodeLocation(location, preferredLocale: Locale(identifier: "en_US")),
              let mark = marks.first else { return nil }
        return mark.locality ?? ""
    }

    /// Название города для места «город целиком»: "" — это не один город (район, регион), тогда по кругу;
    /// nil — не узнали (нет сети), спросим в другой раз.
    static func cityLocality(of found: FoundPlace) async -> String? {
        guard found.isCity else { return "" }
        return await locality(at: found.point)
    }

    static func cityLocality(for text: String) async -> String? {
        do {
            return try await cityLocality(of: find(text))
        } catch PlaceFinderError.notFound {
            return ""
        } catch {
            return nil
        }
    }

    /// Км по дороге от дома до точки — за них платят. Самый короткий из вариантов дороги на машине, спрошенных
    /// на ночь (`TripPay.quietDeparture`): первым Apple Карты дают самый быстрый с учётом пробок — в час пик
    /// длинную объездную дорогу, утром короткую, — и одна и та же поездка стоила бы по-разному.
    static func homeMeters(from: GeoPoint, to: GeoPoint) async throws -> Double {
        let request = carRequest(from: from, to: to)
        request.requestsAlternateRoutes = true
        request.departureDate = TripPay.quietDeparture(after: Date(), calendar: IsraelCalendar.shared.calendar)
        do {
            let response = try await MKDirections(request: request).calculate()
            guard let meters = TripPay.paidRouteMeters(response.routes.map(\.distance)) else {
                throw PlaceFinderError.noRoute
            }
            return meters
        } catch {
            throw mapped(error, otherwise: .noRoute)
        }
    }

    /// Прикидка заранее: км — те же, что заплатят за поездку (`homeMeters`); время в пути — сейчас, с пробками
    /// (не узнали — без времени).
    static func route(from: GeoPoint, to: GeoPoint) async throws -> (meters: Double, seconds: Double?) {
        async let seconds = travelSeconds(from: from, to: to)
        let meters = try await homeMeters(from: from, to: to)
        return (meters, await seconds)
    }

    /// Сколько ехать, если выехать сейчас; nil — не узнали.
    private static func travelSeconds(from: GeoPoint, to: GeoPoint) async -> Double? {
        try? await MKDirections(request: carRequest(from: from, to: to)).calculateETA().expectedTravelTime
    }

    private static func carRequest(from: GeoPoint, to: GeoPoint) -> MKDirections.Request {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: from.coordinate))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: to.coordinate))
        request.transportType = .automobile
        return request
    }

    /// Где я сейчас: одна точка не хуже 100 м. Через 20 секунд без точки — ошибка, даже если iOS молчит.
    static func currentLocation() async throws -> GeoPoint {
        switch locationManager.authorizationStatus {
        case .denied, .restricted: throw PlaceFinderError.denied
        case .notDetermined: locationManager.requestWhenInUseAuthorization()
        default: break
        }
        return try await withThrowingTaskGroup(of: GeoPoint.self) { group in
            group.addTask { try await firstFix() }
            group.addTask {
                try await Task.sleep(for: .seconds(20))
                let denied = await deniedNow()
                throw denied ? PlaceFinderError.denied : PlaceFinderError.noLocation
            }
            defer { group.cancelAll() }
            guard let point = try await group.next() else { throw PlaceFinderError.noLocation }
            return point
        }
    }

    private static func firstFix() async throws -> GeoPoint {
        for try await update in CLLocationUpdate.liveUpdates() {
            try Task.checkCancellation()
            if let location = update.location, location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 100 {
                return GeoPoint(location.coordinate)
            }
        }
        throw PlaceFinderError.noLocation
    }

    private static func deniedNow() -> Bool {
        let status = locationManager.authorizationStatus
        return status == .denied || status == .restricted
    }

    static func message(for error: Error) -> String {
        switch error as? PlaceFinderError {
        case .notFound: return L("Адрес не нашёлся. Напиши иначе: город, улица, дом.")
        case .offline: return L("Нет интернета: не получилось посчитать маршрут, попробуй ещё раз.")
        case .denied: return L("Нет доступа к геопозиции. Разреши её: Настройки iPhone → Netto → Геопозиция.")
        case .noLocation: return L("Не получилось определить, где ты. Попробуй на улице или впиши адрес.")
        case .noRoute, nil: return L("Не получилось посчитать маршрут, попробуй ещё раз.")
        }
    }

    private static func title(of mark: CLPlacemark) -> String? {
        var parts: [String] = []
        for part in [mark.name, mark.locality].compactMap({ $0 }) where !parts.contains(part) {
            parts.append(part)
        }
        // U+2068…U+2069 изолируют направление каждой части: «דליה רביקוביץ' 2, Yavne», а не «Yavne ,2 …».
        return parts.isEmpty ? nil : parts.map { "\u{2068}\($0)\u{2069}" }.joined(separator: ", ")
    }

    private static func mapped(_ error: Error, otherwise fallback: PlaceFinderError) -> PlaceFinderError {
        if let known = error as? PlaceFinderError { return known }
        if let location = error as? CLError, location.code == .network { return .offline }
        if (error as NSError).domain == NSURLErrorDomain { return .offline }
        if let map = error as? MKError, map.code == .serverFailure || map.code == .loadingThrottled { return .offline }
        return fallback
    }
}
