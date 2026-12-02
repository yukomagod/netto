import CoreLocation
import MapKit
import NettoCore

/// Найденное Apple Картами место: точка, круг города (если есть) и как его назвать.
struct FoundPlace: Equatable {
    var point: GeoPoint
    var radiusMeters: Double?
    var title: String
}

enum PlaceFinderError: Error, Equatable {
    case notFound, noRoute, offline, denied, noLocation
}

/// Адреса и маршруты через Apple Карты — бесплатно и без ключа. Уходит только вписанный адрес
/// (и точки «откуда-куда» для маршрута), точки поездки — никуда.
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
                              title: title(of: mark) ?? text)
        } catch {
            throw mapped(error, otherwise: .notFound)
        }
    }

    /// Маршрут на машине: метры и секунды.
    static func route(from: GeoPoint, to: GeoPoint) async throws -> (meters: Double, seconds: Double) {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: from.coordinate))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: to.coordinate))
        request.transportType = .automobile
        do {
            let response = try await MKDirections(request: request).calculate()
            guard let route = response.routes.first else { throw PlaceFinderError.noRoute }
            return (route.distance, route.expectedTravelTime)
        } catch {
            throw mapped(error, otherwise: .noRoute)
        }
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
