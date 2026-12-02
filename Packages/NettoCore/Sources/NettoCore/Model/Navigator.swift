import Foundation

/// Навигатор, в котором открыть дорогу: Waze (в Израиле ездят в основном им), Google Maps или Apple Карты.
/// Остановки — заправку и т. п. — добавляют уже в самом навигаторе; км от дома Netto считает сам.
public enum TripNavigator: String, Codable, CaseIterable, Sendable {
    case waze, googleMaps, appleMaps

    /// Дорога на машине до точки. Ссылки открывают приложение, если оно стоит, иначе сайт.
    public func directionsURL(to point: GeoPoint) -> URL {
        let ll = "\(point.latitude),\(point.longitude)"
        switch self {
        case .waze: return URL(string: "https://waze.com/ul?ll=\(ll)&navigate=yes")!
        case .googleMaps: return URL(string: "https://www.google.com/maps/dir/?api=1&destination=\(ll)&travelmode=driving")!
        case .appleMaps: return URL(string: "https://maps.apple.com/?daddr=\(ll)&dirflg=d")!
        }
    }

    /// Поиск по тексту — когда Netto сам место не нашёл.
    public func searchURL(_ query: String) -> URL {
        var components: URLComponents
        switch self {
        case .waze:
            components = URLComponents(string: "https://waze.com/ul")!
            components.queryItems = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "navigate", value: "yes")]
        case .googleMaps:
            components = URLComponents(string: "https://www.google.com/maps/search/")!
            components.queryItems = [URLQueryItem(name: "api", value: "1"), URLQueryItem(name: "query", value: query)]
        case .appleMaps:
            components = URLComponents(string: "https://maps.apple.com/")!
            components.queryItems = [URLQueryItem(name: "q", value: query)]
        }
        return components.url!
    }
}
