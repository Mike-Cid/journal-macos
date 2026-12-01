import CoreLocation
import MapKit

/// La ubicación actual del Mac convertida en un lugar del diario.
enum CurrentLocation {
    /// Margen para que el usuario responda al permiso y llegue la primera posición.
    private static let timeout: Duration = .seconds(30)

    /// `nil` si no hay permiso, no hay señal o se agota el tiempo.
    static func place() async -> Place? {
        guard let location = await location() else { return nil }
        let item = try? await MKReverseGeocodingRequest(location: location)?.mapItems.first
        let name = item?.addressRepresentations?.cityWithContext ?? item?.name ?? String(localized: "Ubicación actual")
        return Place(name: name, latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
    }

    private static func location() async -> CLLocation? {
        await withTaskGroup(of: CLLocation?.self) { group in
            group.addTask {
                // Pide el permiso de ubicación la primera vez; después no hace nada.
                let manager = CLLocationManager()
                manager.requestWhenInUseAuthorization()
                // El gestor tiene que seguir vivo mientras el aviso de permiso esté en pantalla.
                defer { withExtendedLifetime(manager) {} }
                do {
                    for try await update in CLLocationUpdate.liveUpdates() {
                        if let location = update.location { return location }
                        if update.authorizationDenied || update.authorizationDeniedGlobally { return nil }
                    }
                } catch {}
                return nil
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
}
