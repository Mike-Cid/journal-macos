import CoreGraphics
import Foundation

/// Dónde puede caer una imagen que se arrastra por la entrada.
enum ImageDropTarget: Equatable {
    /// En una fila nueva, justo antes del bloque en esa posición.
    case gap(Int)
    /// Dentro de una fila de imágenes, en el hueco `index`.
    case row(Block.ID, index: Int)
    /// A un lado de un párrafo, con el texto fluyendo a su lado.
    case beside(Block.ID, ImageSide)
}

extension Entry {
    /// Dónde caería la imagen `id` soltada en `point`. `frames` son los marcos de los bloques,
    /// márgenes de controles incluidos, en el mismo espacio de coordenadas que `point`.
    func imageDropTarget(for id: ImageItem.ID, at point: CGPoint, frames: [Block.ID: CGRect]) -> ImageDropTarget {
        if let block = blocks.first(where: { frames[$0.id]?.contains(point) == true }), let frame = frames[block.id] {
            // Posición dentro de la columna de contenido y altura relativa dentro del bloque.
            let x = point.x - frame.minX - Page.gutter
            let y = (point.y - frame.minY) / frame.height
            switch block.content {
            // Los bordes de arriba y abajo de una fila de imágenes dejan soltar entre bloques.
            case .images(let row) where (0.25...0.75).contains(y):
                return .row(block.id, index: row.insertionIndex(at: x))
            case .text(let text) where text.sideImage == nil || text.sideImage?.item.id == id:
                if x < Page.width / 3 { return .beside(block.id, .leading) }
                if x > Page.width * 2 / 3 { return .beside(block.id, .trailing) }
            default:
                break
            }
        }
        return .gap(blocks.count { (frames[$0.id]?.midY ?? .infinity) < point.y })
    }

    /// Saca la imagen `id` de donde esté (una fila o el lado de un párrafo) y la deja en `target`.
    mutating func moveImage(_ id: ImageItem.ID, to target: ImageDropTarget) {
        var target = target
        // Dentro de su misma fila, los huecos a su derecha se corren uno al sacarla.
        if case .row(let blockID, let index) = target,
           case .images(let row)? = blocks.first(where: { $0.id == blockID })?.content,
           let current = row.items.firstIndex(where: { $0.id == id }), current < index {
            target = .row(blockID, index: index - 1)
        }
        guard let item = takeImage(id) else { return }
        if !place(item, at: target) {
            blocks.append(Block(.images(ImageRow(items: [item]))))
        }
        // Las filas vacías se quitan al final para que los huecos no se muevan antes de tiempo.
        blocks.removeAll { block in
            if case .images(let row) = block.content { return row.items.isEmpty }
            return false
        }
    }

    private mutating func takeImage(_ id: ImageItem.ID) -> ImageItem? {
        for index in blocks.indices {
            switch blocks[index].content {
            case .images(var row):
                guard let position = row.items.firstIndex(where: { $0.id == id }) else { continue }
                let item = row.items.remove(at: position)
                blocks[index].content = .images(row)
                return item
            case .text(var text):
                guard let side = text.sideImage, side.item.id == id else { continue }
                text.sideImage = nil
                blocks[index].content = .text(text)
                return side.item
            case .table:
                continue
            }
        }
        return nil
    }

    /// Deja la imagen en `target`; `false` si ese sitio ya no existe o está ocupado.
    private mutating func place(_ item: ImageItem, at target: ImageDropTarget) -> Bool {
        switch target {
        case .gap(let index):
            blocks.insert(Block(.images(ImageRow(items: [item]))), at: min(index, blocks.count))
            return true
        case .row(let blockID, let index):
            guard let position = blocks.firstIndex(where: { $0.id == blockID }),
                  case .images(var row) = blocks[position].content
            else { return false }
            row.items.insert(item, at: min(index, row.items.count))
            row.fit()
            blocks[position].content = .images(row)
            return true
        case .beside(let blockID, let side):
            guard let position = blocks.firstIndex(where: { $0.id == blockID }),
                  case .text(var text) = blocks[position].content, text.sideImage == nil
            else { return false }
            var item = item
            item.shrink(toFit: SideImage.maxWidth)
            text.sideImage = SideImage(item: item, side: side)
            blocks[position].content = .text(text)
            return true
        }
    }
}
