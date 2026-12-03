import AppKit
import SwiftUI

/// Una entrada maquetada como PDF de páginas A4: la portada a sangre, una cabecera editorial,
/// el texto en serif partido por líneas entre páginas y las imágenes y tablas sin cortar.
@MainActor
final class EntryPDF {
    static let pageSize = CGSize(width: 595.28, height: 841.89)
    private static let margin = CGSize(width: 66, height: 70)
    private static let contentWidth = pageSize.width - 2 * margin.width
    private static let contentHeight = pageSize.height - 2 * margin.height
    /// Las medidas del editor (las imágenes) pasan a la página con esta escala.
    private static let scale = contentWidth / Page.width
    private static let blockSpacing: CGFloat = 12
    private static let imageRadius: CGFloat = 6

    private enum Ink {
        static let text = NSColor(srgbRed: 0.14, green: 0.13, blue: 0.11, alpha: 1)
        static let muted = NSColor(srgbRed: 0.55, green: 0.51, blue: 0.47, alpha: 1)
        static let accent = NSColor(srgbRed: 0.75, green: 0.54, blue: 0.42, alpha: 1)
        static let rule = NSColor(srgbRed: 0.89, green: 0.85, blue: 0.80, alpha: 1)
        static let fill = NSColor(srgbRed: 0.96, green: 0.94, blue: 0.91, alpha: 1)
    }

    private let entry: Entry
    private let store: JournalStore
    private let context: CGContext
    private var pageNumber = 0
    /// Altura ya ocupada en la página actual, medida desde arriba.
    private var y: CGFloat = 0
    private var pageBottom: CGFloat { Self.pageSize.height - Self.margin.height }
    private var x: CGFloat { Self.margin.width }

    /// El PDF de la entrada, listo para guardar o compartir.
    static func data(for entry: Entry, store: JournalStore) -> Data {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: pageSize)
        let info = [kCGPDFContextTitle: entry.displayTitle, kCGPDFContextCreator: "Diario"] as CFDictionary
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &box, info)
        else { return Data() }
        // Colores fijos de papel aunque la app esté en modo oscuro.
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
            EntryPDF(entry: entry, store: store, context: context).draw()
        }
        context.closePDF()
        return data as Data
    }

    /// Nombre de fichero para el PDF, sin caracteres que el sistema no admite.
    static func fileName(for entry: Entry) -> String {
        let name = entry.displayTitle.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-")
        return "\(name).pdf"
    }

    private init(entry: Entry, store: JournalStore, context: CGContext) {
        self.entry = entry
        self.store = store
        self.context = context
    }

    private func draw() {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        startPage()
        if let cover = entry.cover {
            let height = Self.pageSize.width / Cover.aspectRatio
            drawImage(cover.file, framing: cover.framing, in: CGRect(x: 0, y: 0, width: Self.pageSize.width, height: height), radius: 0)
            y = height + 44
        }
        drawHeader()
        for (index, block) in entry.blocks.enumerated() {
            switch block.content {
            case .text(let text): drawText(text, before: entry.blocks.dropFirst(index + 1).first?.content)
            case .images(let row): drawImages(row)
            case .table(let table): drawTable(table)
            }
        }
        finishPage(isLast: true)
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: - Páginas

    private func startPage() {
        context.beginPDFPage(nil)
        context.translateBy(x: 0, y: Self.pageSize.height)
        context.scaleBy(x: 1, y: -1)
        pageNumber += 1
        y = Self.margin.height
        guard pageNumber > 1 else { return }
        // Cabecera discreta con el título en las páginas siguientes.
        let running = Self.attributed(entry.displayTitle.uppercased(), font: .systemFont(ofSize: 7.5, weight: .medium), color: Ink.muted, kern: 1.4, alignment: .center)
        running.draw(with: CGRect(x: x, y: Self.margin.height - 34, width: Self.contentWidth, height: 12), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    private func finishPage(isLast: Bool = false) {
        if !(isLast && pageNumber == 1) {
            let number = Self.attributed("\(pageNumber)", font: .systemFont(ofSize: 8, weight: .medium), color: Ink.muted, alignment: .center)
            number.draw(with: CGRect(x: x, y: Self.pageSize.height - 42, width: Self.contentWidth, height: 12), options: .usesLineFragmentOrigin)
        }
        context.endPDFPage()
    }

    private func newPage() {
        finishPage()
        startPage()
    }

    /// Pasa a la página siguiente si no caben `height` puntos (salvo en una página recién empezada).
    private func ensureRoom(_ height: CGFloat) {
        if y + height > pageBottom, y > Self.margin.height { newPage() }
    }

    // MARK: - Cabecera

    private func drawHeader() {
        let date = entry.date.formatted(date: .complete, time: .omitted).uppercased()
        y += drawBox(Self.attributed(date, font: .systemFont(ofSize: 8.5, weight: .semibold), color: Ink.accent, kern: 1.6)) + 10
        y += drawBox(Self.attributed(entry.displayTitle, font: Self.serif(31, weight: .semibold), color: Ink.text, lineHeight: 1.08)) + 10
        if !entry.places.isEmpty {
            let places = entry.places.map(\.name).formatted(.list(type: .and))
            y += drawBox(Self.attributed(places, font: Self.serif(12.5, italic: true), color: Ink.muted)) + 4
        }
        context.setFillColor(Ink.accent.cgColor)
        context.fill(CGRect(x: x, y: y + 14, width: 30, height: 1.2))
        y += 44
    }

    /// Pinta un texto corto que no se parte entre páginas y devuelve su altura.
    private func drawBox(_ text: NSAttributedString) -> CGFloat {
        let height = Self.height(of: text, width: Self.contentWidth)
        text.draw(with: CGRect(x: x, y: y, width: Self.contentWidth, height: height), options: .usesLineFragmentOrigin)
        return height
    }

    // MARK: - Texto

    /// `next` es el bloque que viene después: si es una imagen pegada al texto, sin línea en blanco
    /// de por medio, el último párrafo pasa de página con ella, porque suele hablar de esa foto.
    private func drawText(_ content: TextContent, before next: Block.Content?) {
        guard !content.text.characters.isEmpty || content.sideImage != nil else { return }
        let style = Self.printStyle(content.style)
        if content.style == .heading || content.style == .title { y += 8 }
        let string = NSMutableAttributedString(attributedString: RichTextCoding.nsAttributedString(from: content.text, baseFont: style.font))
        let whole = NSRange(location: 0, length: string.length)
        string.addAttributes([.foregroundColor: style.color, .paragraphStyle: Self.paragraph(lineHeight: style.lineHeight, spacing: 6)], range: whole)

        let indent: CGFloat = content.style == .quote ? 18 : 0
        let width = Self.contentWidth - indent
        var side: (rect: CGRect, exclusion: CGRect)?
        if let sideImage = content.sideImage {
            let size = CGSize(width: sideImage.item.width * Self.scale, height: sideImage.item.height * Self.scale)
            let gap = SideImage.gap * Self.scale
            ensureRoom(min(size.height, Self.contentHeight))
            let isLeading = sideImage.side == .leading
            let rect = CGRect(x: isLeading ? 0 : width - size.width, y: 0, width: size.width, height: size.height)
            let exclusion = CGRect(x: isLeading ? 0 : rect.minX - gap, y: 0, width: size.width + gap, height: size.height + gap / 2)
            side = (rect, exclusion)
            drawImage(sideImage.item.file, framing: sideImage.item.framing ?? Framing(), in: rect.offsetBy(dx: x + indent, dy: y), radius: Self.imageRadius)
        } else {
            ensureRoom(style.font.pointSize * style.lineHeight * 2)
        }

        let layout = NSLayoutManager()
        let storage = NSTextStorage(attributedString: string)
        storage.addLayoutManager(layout)
        var attached: AttachedImage?
        if case .images(let row)? = next, let tallest = row.items.map(\.height).max(),
           let last = content.text.characters.last, last != "\n" {
            let text = string.string as NSString
            let paragraph = text.paragraphRange(for: NSRange(location: text.length - 1, length: 0))
            attached = AttachedImage(
                height: min(tallest * Self.scale, Self.contentHeight),
                paragraph: paragraph.location,
                paragraphHeight: Self.height(of: string.attributedSubstring(from: paragraph), width: width)
            )
        }
        var isFirst = true
        while true {
            let container = NSTextContainer(size: CGSize(width: width, height: max(0, pageBottom - y)))
            container.lineFragmentPadding = 0
            if isFirst, let side { container.exclusionPaths = [NSBezierPath(rect: side.exclusion)] }
            layout.addTextContainer(container)
            if let image = attached, let cut = keepCut(for: image, layout, container, keepingAbove: isFirst ? side?.exclusion.height ?? 0 : 0) {
                attached = nil
                guard cut > 0 else {
                    // No se queda nada en esta página: con un contenedor sin alto, TextKit pondría igualmente la primera línea.
                    layout.removeTextContainer(at: layout.textContainers.count - 1)
                    newPage()
                    continue
                }
                // Un poco por debajo del corte para que la línea de encima no salte también por redondeo.
                container.size.height = cut + 0.5
            }
            let glyphs = layout.glyphRange(for: container)
            let used = layout.usedRect(for: container).height
            if glyphs.length > 0 {
                layout.drawGlyphs(forGlyphRange: glyphs, at: CGPoint(x: x + indent, y: y))
                if indent > 0 {
                    context.setFillColor(Ink.rule.cgColor)
                    context.fill(CGRect(x: x, y: y + 2, width: 2, height: max(0, used - 4)))
                }
            }
            let height = isFirst ? max(used, side?.rect.height ?? 0) : used
            let isDone = NSMaxRange(glyphs) >= layout.numberOfGlyphs
            // En una página vacía en la que no cabe nada, se deja de intentar.
            if isDone || (glyphs.length == 0 && y <= Self.margin.height) {
                y += height + Self.blockSpacing
                return
            }
            newPage()
            isFirst = false
        }
    }

    /// La fila de imágenes que sigue al texto sin línea en blanco de por medio.
    private struct AttachedImage {
        let height: CGFloat
        /// Dónde empieza el último párrafo del texto, que va con la imagen, y lo que ocupa.
        let paragraph: Int
        let paragraphHeight: CGFloat
    }

    /// Altura a la que cortar `container` para que el final del texto pase de página con la imagen de debajo:
    /// el último párrafo entero si con ella cabe en una página y, si no, las líneas del final que quepan.
    /// `nil` si no hay que mover nada. Las líneas junto a una imagen lateral (por encima de `floor`) no se mueven.
    private func keepCut(for image: AttachedImage, _ layout: NSLayoutManager, _ container: NSTextContainer, keepingAbove floor: CGFloat) -> CGFloat? {
        let glyphs = layout.glyphRange(for: container)
        let available = pageBottom - y
        let paragraphGlyph = layout.glyphIndexForCharacter(at: image.paragraph)
        let together = image.paragraphHeight + Self.blockSpacing + image.height
        if NSLocationInRange(paragraphGlyph, glyphs), together <= Self.contentHeight {
            let top = layout.lineFragmentRect(forGlyphAt: paragraphGlyph, effectiveRange: nil).minY
            if top >= floor { return top + together > available ? top : nil }
        }
        // Párrafo más largo que lo que deja la imagen: pasan con ella las últimas líneas que quepan.
        guard NSMaxRange(glyphs) >= layout.numberOfGlyphs else { return nil }
        let used = max(layout.usedRect(for: container).height, floor)
        guard used + Self.blockSpacing + image.height > available else { return nil }
        let room = Self.contentHeight - Self.blockSpacing - image.height
        var cut: CGFloat?
        var end = NSMaxRange(glyphs)
        while end > glyphs.location {
            var line = NSRange()
            let rect = layout.lineFragmentRect(forGlyphAt: end - 1, effectiveRange: &line)
            guard used - rect.minY <= room, rect.minY >= floor else { break }
            cut = rect.minY
            end = line.location
        }
        return cut
    }

    private struct PrintStyle {
        let font: NSFont
        let color: NSColor
        let lineHeight: CGFloat
    }

    private static func printStyle(_ style: TextStyle) -> PrintStyle {
        switch style {
        case .title: PrintStyle(font: serif(20, weight: .semibold), color: Ink.text, lineHeight: 1.15)
        case .heading: PrintStyle(font: .systemFont(ofSize: 13.5, weight: .semibold), color: Ink.text, lineHeight: 1.2)
        case .body: PrintStyle(font: serif(11.5), color: Ink.text, lineHeight: 1.42)
        case .quote: PrintStyle(font: serif(12.5, italic: true), color: Ink.muted, lineHeight: 1.4)
        }
    }

    // MARK: - Imágenes

    private func drawImages(_ row: ImageRow) {
        guard !row.items.isEmpty else { return }
        let tallest = row.items.map(\.height).max() ?? 0
        // Una fila más alta que la página se reduce para que quepa entera.
        let factor = min(Self.scale, Self.contentHeight / max(tallest, 1))
        let spacing = Page.imageSpacing * factor
        let total = row.items.map { $0.width * factor }.reduce(0, +) + spacing * CGFloat(row.items.count - 1)
        let free = Self.contentWidth - total
        ensureRoom(tallest * factor)
        let inset: CGFloat = switch row.alignment {
        case .leading: 0
        case .center: free / 2
        case .trailing: free
        }
        var left = x + inset
        for item in row.items {
            let rect = CGRect(x: left, y: y, width: item.width * factor, height: item.height * factor)
            drawImage(item.file, framing: item.framing ?? Framing(), in: rect, radius: Self.imageRadius)
            left += rect.width + spacing
        }
        y += tallest * factor + Self.blockSpacing + 4
    }

    /// Pinta la imagen encuadrada como en el editor; se guarda en JPEG para que el PDF no pese demasiado.
    private func drawImage(_ file: String, framing: Framing, in rect: CGRect, radius: CGFloat) {
        context.saveGState()
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.clip()
        if let image = store.image(file, in: entry.id).flatMap(Self.jpeg) {
            let layout = CoverLayout(image: CGSize(width: image.width, height: image.height), frame: rect.size, zoom: framing.zoom)
            let shift = layout.translation(for: framing)
            let drawn = CGRect(
                x: rect.midX - layout.imageSize.width / 2 + shift.width,
                y: rect.midY - layout.imageSize.height / 2 + shift.height,
                width: layout.imageSize.width,
                height: layout.imageSize.height
            )
            // La página está volteada; la imagen se vuelve a voltear para no salir del revés.
            context.translateBy(x: drawn.minX, y: drawn.maxY)
            context.scaleBy(x: 1, y: -1)
            context.draw(image, in: CGRect(origin: .zero, size: drawn.size))
        } else {
            context.setFillColor(Ink.fill.cgColor)
            context.fill(rect)
        }
        context.restoreGState()
    }

    private static func jpeg(_ image: NSImage) -> CGImage? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let data = NSBitmapImageRep(cgImage: cgImage).representation(using: .jpeg, properties: [.compressionFactor: 0.86]),
              let provider = CGDataProvider(data: data as CFData)
        else { return nil }
        return CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    // MARK: - Tablas

    private func drawTable(_ table: TableContent) {
        guard table.columnCount > 0 else { return }
        let padding = CGSize(width: 8, height: 6)
        let columnWidth = Self.contentWidth / CGFloat(table.columnCount)
        let textWidth = columnWidth - 2 * padding.width
        for (index, row) in table.cells.enumerated() {
            let isHeader = table.hasHeader && index == 0
            let font: NSFont = .systemFont(ofSize: 9.5, weight: isHeader ? .semibold : .regular)
            let texts = row.map { Self.attributed($0, font: font, color: Ink.text, lineHeight: 1.25) }
            let height = texts.map { Self.height(of: $0, width: textWidth) }.max()
                .map { max($0, font.pointSize * 1.25) + 2 * padding.height } ?? 0
            ensureRoom(height)
            // Solo rayas horizontales finas; la cabecera, sobre un fondo suave.
            let band = CGRect(x: x, y: y, width: Self.contentWidth, height: height)
            context.setFillColor((isHeader ? Ink.fill : Ink.rule).cgColor)
            context.fill(isHeader ? band : CGRect(x: band.minX, y: band.maxY - 0.6, width: band.width, height: 0.6))
            for (column, text) in texts.enumerated() {
                let cell = CGRect(x: x + CGFloat(column) * columnWidth, y: y, width: columnWidth, height: height)
                text.draw(with: cell.insetBy(dx: padding.width, dy: padding.height), options: .usesLineFragmentOrigin)
            }
            y += height
        }
        y += Self.blockSpacing + 4
    }

    // MARK: - Estilos

    private static func serif(_ size: CGFloat, weight: NSFont.Weight = .regular, italic: Bool = false) -> NSFont {
        let sans = NSFont.systemFont(ofSize: size, weight: weight)
        let serif = sans.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: size) } ?? sans
        return italic ? NSFontManager.shared.convert(serif, toHaveTrait: .italicFontMask) : serif
    }

    /// Altura de un texto maquetado a `width` puntos de ancho.
    private static func height(of text: NSAttributedString, width: CGFloat) -> CGFloat {
        ceil(text.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin).height)
    }

    private static func paragraph(lineHeight: CGFloat, spacing: CGFloat = 0, alignment: NSTextAlignment = .natural) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineHeightMultiple = lineHeight
        style.paragraphSpacing = spacing
        style.alignment = alignment
        return style
    }

    private static func attributed(
        _ string: String,
        font: NSFont,
        color: NSColor,
        kern: CGFloat = 0,
        lineHeight: CGFloat = 1,
        alignment: NSTextAlignment = .natural
    ) -> NSAttributedString {
        NSAttributedString(string: string, attributes: [
            .font: font,
            .foregroundColor: color,
            .kern: kern,
            .paragraphStyle: paragraph(lineHeight: lineHeight, alignment: alignment),
        ])
    }
}

/// La entrada como PDF para compartir o guardar; se maqueta solo cuando hace falta.
struct EntryPDFExport: Transferable {
    let entry: Entry
    let store: JournalStore

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .pdf) { export in
            SentTransferredFile(try await export.writeTemporaryFile())
        }
    }

    @MainActor
    private func writeTemporaryFile() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: EntryPDF.fileName(for: entry))
        try EntryPDF.data(for: entry, store: store).write(to: url)
        return url
    }
}
