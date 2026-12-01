import MapKit
import SwiftUI

/// Sugerencias de lugares de Mapas mientras se escribe.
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

    func search(_ query: String) {
        if query.isEmpty {
            results = []
        } else {
            completer.queryFragment = query
        }
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        MainActor.assumeIsolated { results = completer.results }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        MainActor.assumeIsolated { results = [] }
    }
}

/// Popover para añadir un lugar: sugerencias de Mapas de todo el mundo mientras se escribe.
/// Al elegir una, Mapas le pone coordenadas para que salga en el mapa del diario.
struct PlacePicker: View {
    /// Texto con el que empieza la búsqueda: el nombre del lugar que se está editando.
    var initialQuery = ""
    let onAdd: (Place) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var search = PlaceSearch()
    @State private var isResolving = false
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Lugar", text: $query, prompt: Text("Ciudad, dirección o sitio"))
                    .textFieldStyle(.plain)
                    .focused($isSearchFocused)
                    .onSubmit { addBestMatch() }
                if isResolving { ProgressView().controlSize(.small) }
            }
            .font(.title3)
            .padding(14)
            Divider()
            if trimmedQuery.isEmpty {
                ContentUnavailableView(
                    "Busca un lugar",
                    systemImage: "mappin.and.ellipse",
                    description: Text("Escribe una ciudad, una dirección o el nombre de un sitio de cualquier parte del mundo.")
                )
            } else {
                suggestions
            }
        }
        // Tamaño fijo: un popover no crece cuando llegan las sugerencias.
        .frame(width: 380, height: 400)
        .disabled(isResolving)
        .onAppear {
            query = initialQuery
            isSearchFocused = true
        }
        .onChange(of: query) { search.search(trimmedQuery) }
    }

    private var suggestions: some View {
        List {
            ForEach(search.results, id: \.self) { result in
                Button {
                    add(result)
                } label: {
                    row(
                        symbol: "mappin.circle.fill",
                        title: Self.highlighted(result.title, ranges: result.titleHighlightRanges),
                        subtitle: result.subtitle
                    )
                }
            }
            Button {
                addTypedPlace()
            } label: {
                row(
                    symbol: "character.cursor.ibeam",
                    title: AttributedString(localized: "Usar «\(trimmedQuery)» tal cual"),
                    subtitle: String(localized: "Mapas intentará situarlo; si no puede, no saldrá en el mapa.")
                )
            }
        }
        .buttonStyle(.plain)
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private func row(symbol: String, title: AttributedString, subtitle: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).lineLimit(1)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
        .contentShape(.rect)
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Pone en negrita la parte del título que coincide con lo escrito.
    private static func highlighted(_ title: String, ranges: [NSValue]) -> AttributedString {
        var text = AttributedString(title)
        for value in ranges {
            guard let range = Range(value.rangeValue, in: title),
                  let lower = AttributedString.Index(range.lowerBound, within: text),
                  let upper = AttributedString.Index(range.upperBound, within: text)
            else { continue }
            text[lower..<upper].font = .body.bold()
        }
        return text
    }

    /// Intro elige la primera sugerencia; si no hay ninguna, el texto escrito.
    private func addBestMatch() {
        if let first = search.results.first {
            add(first)
        } else {
            addTypedPlace()
        }
    }

    private func addTypedPlace() {
        guard !trimmedQuery.isEmpty else { return }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = trimmedQuery
        add(name: trimmedQuery, request: request)
    }

    private func add(_ result: MKLocalSearchCompletion) {
        let name = result.subtitle.isEmpty ? result.title : "\(result.title), \(result.subtitle)"
        add(name: name, request: MKLocalSearch.Request(completion: result))
    }

    /// Añade el lugar con las coordenadas que encuentre Mapas; sin ellas si no hay conexión o no existe.
    private func add(name: String, request: MKLocalSearch.Request) {
        isResolving = true
        Task {
            let coordinate = try? await MKLocalSearch(request: request).start().mapItems.first?.location.coordinate
            onAdd(Place(name: name, latitude: coordinate?.latitude, longitude: coordinate?.longitude))
            dismiss()
        }
    }
}
