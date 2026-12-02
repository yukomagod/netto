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

    /// Как назвать точку (для «Я сейчас дома»).
    static func name(of point: GeoPoint) async throws -> String {
        do {
            let marks = try await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: point.latitude, longitude: point.longitude))
            guard let mark = marks.first, let title = title(of: mark) else { throw PlaceFinderError.notFound }
            return title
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

    /// Где я сейчас (одна точка не хуже 100 м, ждать до 20 секунд).
    static func currentLocation() async throws -> GeoPoint {
        switch locationManager.authorizationStatus {
        case .denied, .restricted: throw PlaceFinderError.denied
        case .notDetermined: locationManager.requestWhenInUseAuthorization()
        default: break
        }
        let deadline = Date().addingTimeInterval(20)
        for try await update in CLLocationUpdate.liveUpdates() {
            if let location = update.location, location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 100 {
                return GeoPoint(location.coordinate)
            }
            let status = locationManager.authorizationStatus
            if update.location == nil, status == .denied || status == .restricted { throw PlaceFinderError.denied }
            if Date() > deadline { break }
        }
        throw PlaceFinderError.noLocation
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
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    private static func mapped(_ error: Error, otherwise fallback: PlaceFinderError) -> PlaceFinderError {
        if let known = error as? PlaceFinderError { return known }
        if let location = error as? CLError, location.code == .network { return .offline }
        if (error as NSError).domain == NSURLErrorDomain { return .offline }
        if let map = error as? MKError, map.code == .serverFailure || map.code == .loadingThrottled { return .offline }
        return fallback
    }
}
