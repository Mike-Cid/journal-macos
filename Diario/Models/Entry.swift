import Foundation
import SwiftUI

/// Medidas de la página de una entrada, compartidas por el editor y el modelo.
enum Page {
    /// Ancho útil de la columna de contenido.
    static let width: CGFloat = 720
    /// Margen lateral donde viven los controles de cada bloque.
    static let gutter: CGFloat = 56
    static let imageSpacing: CGFloat = 8
    static let maxImagesPerRow = 3
}

struct Entry: Codable, Identifiable, Equatable {
    var id = UUID()
    var date = Date()
    var title = ""
    var places: [Place] = []
    var cover: Cover?
    var blocks: [Block] = [Block(.text(TextContent()))]

    var displayTitle: String { title.isEmpty ? String(localized: "Sin título") : title }

    /// Resumen de los lugares para la tarjeta: «Lisboa y 2 más».
    var placeSummary: String? {
        guard let first = places.first else { return nil }
        return places.count == 1 ? first.name : String(localized: "\(first.name) y \(places.count - 1) más")
    }

    /// Texto plano de toda la entrada, para la búsqueda.
    var searchableText: String {
        let body = blocks.map { block -> String in
            switch block.content {
            case .text(let text): String(text.text.characters)
            case .table(let table): table.cells.joined().joined(separator: " ")
            case .images: ""
            }
        }
        return ([title] + places.map(\.name) + body).joined(separator: "\n")
    }

    /// Ficheros de imagen que la entrada sigue usando.
    var referencedFiles: Set<String> {
        var files: Set<String> = []
        for block in blocks {
            if case .images(let row) = block.content { files.formUnion(row.items.map(\.file)) }
        }
        if let cover { files.insert(cover.file) }
        return files
    }
}

extension Entry {
    private enum LegacyKeys: String, CodingKey {
        case place
    }

    /// Decodifica también las entradas antiguas, que guardaban un único lugar como texto.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        date = try container.decode(Date.self, forKey: .date)
        title = try container.decode(String.self, forKey: .title)
        cover = try container.decodeIfPresent(Cover.self, forKey: .cover)
        blocks = try container.decode([Block].self, forKey: .blocks)
        if let places = try container.decodeIfPresent([Place].self, forKey: .places) {
            self.places = places
        } else if let name = try decoder.container(keyedBy: LegacyKeys.self).decodeIfPresent(String.self, forKey: .place),
                  !name.isEmpty {
            places = [Place(name: name)]
        }
    }
}

/// Un lugar de la entrada. Solo los que tienen coordenadas salen en el mapa.
struct Place: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var latitude: Double?
    var longitude: Double?

    var hasCoordinate: Bool { latitude != nil && longitude != nil }
}

/// Portada: una imagen más el encuadre exacto elegido por el usuario.
struct Cover: Codable, Equatable {
    /// Proporción (ancho / alto) con la que se muestra siempre la portada.
    static let aspectRatio: CGFloat = 16 / 10
    static let zoomRange: ClosedRange<Double> = 1...5

    var file: String
    var zoom: Double = 1
    /// Desplazamiento normalizado: -1 y 1 son los bordes de la imagen.
    var offsetX: Double = 0
    var offsetY: Double = 0
}

struct Block: Codable, Identifiable, Equatable {
    enum Content: Codable, Equatable {
        case text(TextContent)
        case images(ImageRow)
        case table(TableContent)
    }

    var id = UUID()
    var content: Content

    init(_ content: Content) {
        self.content = content
    }

    /// Copia con identificadores nuevos (los ficheros de imagen se comparten).
    func duplicated() -> Block {
        guard case .images(var row) = content else { return Block(content) }
        for index in row.items.indices { row.items[index].id = UUID() }
        return Block(.images(row))
    }
}

enum TextStyle: String, Codable, CaseIterable, Identifiable {
    case title, heading, body, quote

    var id: Self { self }

    var label: String {
        switch self {
        case .title: String(localized: "Título")
        case .heading: String(localized: "Encabezado")
        case .body: String(localized: "Texto")
        case .quote: String(localized: "Cita")
        }
    }

    /// Fuente base del bloque; la negrita y la cursiva del usuario se aplican sobre ella.
    var nsFont: NSFont {
        switch self {
        case .title: return .systemFont(ofSize: 28, weight: .bold)
        case .heading: return .systemFont(ofSize: 20, weight: .semibold)
        case .body: return .systemFont(ofSize: 15)
        case .quote:
            let sans = NSFont.systemFont(ofSize: 16)
            let serif = sans.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: 16) } ?? sans
            return NSFontManager.shared.convert(serif, toHaveTrait: .italicFontMask)
        }
    }

    var font: Font { Font(nsFont) }
}

struct TextContent: Codable, Equatable {
    var style: TextStyle = .body
    @CodableConfiguration(from: \.swiftUI) var text = AttributedString()
}

enum RowAlignment: String, Codable, CaseIterable, Identifiable {
    case leading, center, trailing

    var id: Self { self }

    var label: String {
        switch self {
        case .leading: String(localized: "Izquierda")
        case .center: String(localized: "Centro")
        case .trailing: String(localized: "Derecha")
        }
    }

    var symbol: String {
        switch self {
        case .leading: "align.horizontal.left"
        case .center: "align.horizontal.center"
        case .trailing: "align.horizontal.right"
        }
    }

    var alignment: Alignment {
        switch self {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
}

struct ImageItem: Codable, Identifiable, Equatable {
    static let minSide: Double = 48
    static let maxHeight: Double = 1600

    var id = UUID()
    var file: String
    var width: Double
    var height: Double

    /// Imagen que conserva su proporción y no supera `maxWidth`.
    init(file: String, naturalSize: CGSize, maxWidth: Double) {
        self.file = file
        width = max(Self.minSide, min(naturalSize.width, maxWidth))
        height = naturalSize.width > 0 ? width * naturalSize.height / naturalSize.width : width
    }

    /// Cambia el tamaño al arrastrar un tirador desde el tamaño `start`.
    /// Los lados recortan la imagen; la esquina la escala sin deformar el marco.
    mutating func resize(_ handle: ResizeHandle, from start: CGSize, by translation: CGSize, maxWidth: Double) {
        switch handle {
        case .right:
            width = min(max(start.width + translation.width, Self.minSide), maxWidth)
        case .bottom:
            height = min(max(start.height + translation.height, Self.minSide), Self.maxHeight)
        case .corner:
            let wanted = max((start.width + translation.width) / start.width,
                             (start.height + translation.height) / start.height)
            let smallest = Self.minSide / min(start.width, start.height)
            let largest = min(maxWidth / start.width, Self.maxHeight / start.height)
            let scale = min(max(wanted, smallest), largest)
            width = start.width * scale
            height = start.height * scale
        }
    }
}

enum ResizeHandle {
    case right, bottom, corner
}

/// Una fila de imágenes colocadas una al lado de otra.
struct ImageRow: Codable, Equatable {
    var items: [ImageItem] = []
    var alignment: RowAlignment = .center

    private var spacing: Double { Double(items.count - 1) * Page.imageSpacing }

    /// Ancho máximo que puede ocupar una imagen sin que la fila se salga de la página.
    func maxWidth(for id: ImageItem.ID, pageWidth: Double = Page.width) -> Double {
        let others = items.lazy.filter { $0.id != id }.map(\.width).reduce(0, +)
        return max(ImageItem.minSide, pageWidth - others - spacing)
    }

    /// Encoge todas las imágenes en la misma proporción si la fila no cabe.
    mutating func fit(to pageWidth: Double = Page.width) {
        let available = pageWidth - spacing
        let total = items.map(\.width).reduce(0, +)
        guard total > available, total > 0 else { return }
        let factor = available / total
        for index in items.indices {
            items[index].width *= factor
            items[index].height *= factor
        }
    }
}

struct TableContent: Codable, Equatable {
    static let minSize = 1

    var cells: [[String]] = Array(repeating: Array(repeating: "", count: 3), count: 3)
    var hasHeader = true

    var rowCount: Int { cells.count }
    var columnCount: Int { cells.first?.count ?? 0 }

    mutating func insertRow(at index: Int) {
        cells.insert(Array(repeating: "", count: columnCount), at: index)
    }

    mutating func insertColumn(at index: Int) {
        for row in cells.indices { cells[row].insert("", at: index) }
    }

    mutating func removeRow(at index: Int) {
        guard rowCount > Self.minSize else { return }
        cells.remove(at: index)
    }

    mutating func removeColumn(at index: Int) {
        guard columnCount > Self.minSize else { return }
        for row in cells.indices { cells[row].remove(at: index) }
    }
}
