import MapKit
import NettoCore
import Observation

extension TripNavigator {
    /// Название в списке: бренды как есть, «Apple Карты» — на языке приложения.
    var appTitle: String {
        switch self {
        case .waze: return "Waze"
        case .googleMaps: return "Google Maps"
        case .appleMaps: return L("Apple Карты")
        }
    }
}

/// Подсказки «Куда?» из поиска Apple Карт: адреса и места (заправки, магазины, склады) по мере ввода.
@MainActor
@Observable
final class PlaceSearch: NSObject, MKLocalSearchCompleterDelegate {
    private(set) var results: [MKLocalSearchCompletion] = []
    @ObservationIgnored private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    func update(_ text: String) {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.count < 2 {
            completer.cancel()
            results = []
        } else {
            completer.queryFragment = query
        }
    }

    func clear() {
        completer.cancel()
        results = []
    }

    /// Точка выбранной подсказки. Части названия на иврите и латинице — каждая в своём направлении.
    func resolve(_ completion: MKLocalSearchCompletion) async throws -> FoundPlace {
        do {
            let response = try await MKLocalSearch(request: MKLocalSearch.Request(completion: completion)).start()
            guard let item = response.mapItems.first else { throw PlaceFinderError.notFound }
            let title = [completion.title, completion.subtitle]
                .filter { !$0.isEmpty }
                .map { "\u{2068}\($0)\u{2069}" }
                .joined(separator: ", ")
            return FoundPlace(point: GeoPoint(item.placemark.coordinate), radiusMeters: nil, title: title)
        } catch let error as PlaceFinderError {
            throw error
        } catch {
            throw (error as NSError).domain == NSURLErrorDomain ? PlaceFinderError.offline : PlaceFinderError.notFound
        }
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        MainActor.assumeIsolated { self.results = completer.results }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        MainActor.assumeIsolated { self.results = [] }
    }
}
