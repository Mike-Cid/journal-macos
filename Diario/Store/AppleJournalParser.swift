import Foundation

/// Lee las entradas HTML que exporta la app Diario de Apple (carpeta con `Entries` y `Resources`).
enum AppleJournalParser {
    struct ParsedEntry: Equatable {
        var date: Date
        var title = ""
        /// Fotos de la cuadrícula superior, como nombres de fichero dentro de `Resources`.
        var photos: [String] = []
        /// Mapas de la cuadrícula: su JSON en `Resources` trae los lugares visitados.
        var maps: [String] = []
        var body: [Piece] = []
    }

    enum Piece: Equatable {
        case text(String)
        /// Imagen intercalada en el texto, con el tamaño que tenía en la página (0...1 del ancho).
        case image(file: String, alignment: RowAlignment, widthFraction: Double, aspectRatio: Double?)
    }

    /// Lugares de un mapa: `Resources/<id>.json`.
    struct MapResource: Decodable {
        struct Visit: Decodable {
            var placeName: String?
            var city: String?
            var latitude: Double
            var longitude: Double

            var place: Place {
                let parts = [placeName, city].compactMap { $0 }.filter { !$0.isEmpty }
                let name = parts.count == 2 && parts[0].localizedStandardContains(parts[1]) ? parts[0] : parts.joined(separator: ", ")
                return Place(name: name.isEmpty ? String(localized: "Lugar") : name, latitude: latitude, longitude: longitude)
            }
        }

        var visits: [Visit]
    }

    /// `fileName` empieza por la fecha de la entrada: `2026-03-02_Título.html`.
    static func parse(html: String, fileName: String) -> ParsedEntry? {
        guard let date = date(fromFileName: fileName), let bodyStart = html.range(of: "<body") else { return nil }
        let page = html[bodyStart.lowerBound...]
        let textStart = page.range(of: "<div class='bodyText'>")
        let head = page[..<(textStart?.lowerBound ?? page.endIndex)]

        var entry = ParsedEntry(date: date)
        if let title = head.firstMatch(of: #/<div class='title'>(.*?)</div>/#.dotMatchesNewlines()) {
            entry.title = plainText(title.1).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        for asset in head.matches(of: #/assetType_(\w+)[^>]*>\s*<img src="\.\./Resources/([^"]+)"/#) {
            if asset.1 == "multiPinMap" {
                entry.maps.append(String(asset.2))
            } else {
                entry.photos.append(String(asset.2))
            }
        }
        if let textStart {
            entry.body = pieces(in: page[textStart.upperBound...])
        }
        return entry
    }

    // MARK: - Texto

    private static func pieces(in body: Substring) -> [Piece] {
        var pieces: [Piece] = []
        var lines: [String] = []
        var lastImage: String?

        func flushText() {
            let text = lines.joined(separator: "\n")
                .replacing(#/\n{3,}/#, with: "\n\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            lines = []
            guard !text.isEmpty else { return }
            pieces.append(.text(text))
            lastImage = nil
        }

        let attachments = #/<div class="anchoredAttachment (\w+)"([^>]*)>.*?<img src="\.\./Resources/([^"]+)"/#.dotMatchesNewlines()
        for paragraph in body.matches(of: #/<p[^>]*>(.*?)</p>/#.dotMatchesNewlines()) {
            for attachment in paragraph.1.matches(of: attachments) {
                let file = String(attachment.3)
                // La exportación repite la misma imagen en párrafos seguidos.
                guard file != lastImage else { continue }
                flushText()
                let style = attachment.2
                let width = style.firstMatch(of: #/width:([\d.]+)%/#).flatMap { Double($0.1) } ?? 100
                let ratio = style.firstMatch(of: #/aspect-ratio:([\d.]+)/([\d.]+)/#).flatMap { match -> Double? in
                    guard let numerator = Double(match.1), let denominator = Double(match.2), denominator > 0 else { return nil }
                    return numerator / denominator
                }
                pieces.append(.image(
                    file: file,
                    alignment: RowAlignment(rawValue: String(attachment.1)) ?? .center,
                    widthFraction: min(max(width / 100, 0.1), 1),
                    aspectRatio: ratio
                ))
                lastImage = file
            }
            lines.append(plainText(paragraph.1))
        }
        flushText()
        return pieces
    }

    /// Quita las etiquetas y traduce las entidades HTML.
    static func plainText(_ html: Substring) -> String {
        var text = html.replacing(#/<[^>]+>/#, with: "")
        for (entity, character) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&nbsp;", " ")] {
            text = text.replacing(entity, with: character)
        }
        text = text.replacing(#/&#(x?)([0-9a-fA-F]+);/#) { match in
            UInt32(match.2, radix: match.1.isEmpty ? 10 : 16).flatMap(Unicode.Scalar.init).map { String($0) } ?? ""
        }
        // U+FFFC marca dónde iba un adjunto; U+00A0 es el espacio duro del exportador.
        return text.replacing("&amp;", with: "&")
            .replacing("\u{FFFC}", with: "")
            .replacing("\u{00A0}", with: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    private static func date(fromFileName fileName: String) -> Date? {
        guard let match = fileName.firstMatch(of: #/^(\d{4})-(\d{2})-(\d{2})/#) else { return nil }
        // A mediodía, para que la entrada caiga en su día en cualquier zona horaria cercana.
        let components = DateComponents(year: Int(match.1), month: Int(match.2), day: Int(match.3), hour: 12)
        return Calendar.current.date(from: components)
    }
}
