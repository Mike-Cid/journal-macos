import CoreLocation

/// Un punto del mapa: todas las entradas escritas en (prácticamente) el mismo sitio.
struct PlacePin: Identifiable {
    let id: String
    let name: String
    let coordinate: CLLocationCoordinate2D
    var entries: [Entry]

    /// Decimales con los que se agrupan coordenadas: 3 son unos 100 metros.
    private static let precision = 3

    /// Agrupa los lugares con coordenadas de `entries`, conservando el orden de las entradas.
    static func pins(for entries: [Entry]) -> [PlacePin] {
        var pins: [PlacePin] = []
        var indices: [String: Int] = [:]
        for entry in entries {
            for place in entry.places {
                guard let latitude = place.latitude, let longitude = place.longitude else { continue }
                let key = String(format: "%.\(precision)f,%.\(precision)f", latitude, longitude)
                if let index = indices[key] {
                    if pins[index].entries.last?.id != entry.id { pins[index].entries.append(entry) }
                } else {
                    indices[key] = pins.count
                    let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
                    pins.append(PlacePin(id: key, name: place.name, coordinate: coordinate, entries: [entry]))
                }
            }
        }
        return pins
    }
}
