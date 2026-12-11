import AppKit
import PDFKit
import SwiftUI
import XCTest
@testable import Diario

@MainActor
final class DiarioTests: XCTestCase {
    private var root: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appending(path: "DiarioTests-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func sampleImage(width: Int = 400, height: Int = 200) throws -> Data {
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { rect in
            NSColor.systemTeal.setFill()
            rect.fill()
            return true
        }
        let tiff = try XCTUnwrap(image.tiffRepresentation)
        return try XCTUnwrap(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
    }

    // MARK: - Guardado

    func testEntrySurvivesReloadIncludingRichText() throws {
        let store = JournalStore(root: root)
        var entry = store.createEntry()
        var text = AttributedString("hola mundo")
        text[try XCTUnwrap(text.range(of: "hola"))].font = .body.bold()
        entry.title = "Lisboa"
        entry.places = [Place(name: "Lisboa, Portugal", latitude: 38.72, longitude: -9.14), Place(name: "Sin coordenadas")]
        entry.cover = Cover(file: "portada.jpg", zoom: 2, offsetX: 0.5, offsetY: -1)
        var framed = ImageItem(file: "a.png", naturalSize: CGSize(width: 400, height: 200), maxWidth: 300)
        framed.framing = Framing(zoom: 2, offsetX: -0.5, offsetY: 1)
        entry.blocks = [
            Block(.text(TextContent(style: .quote, text: text, sideImage: SideImage(item: framed, side: .trailing)))),
            Block(.images(ImageRow(items: [framed]))),
            Block(.table(TableContent())),
        ]
        store.update(entry)
        store.flush()

        let reloaded = JournalStore(root: root)
        // Las fechas se guardan con precisión de segundos.
        var expected = entry
        expected.date = try XCTUnwrap(reloaded.entry(entry.id)).date
        XCTAssertEqual(reloaded.entry(entry.id), expected)
        XCTAssertEqual(expected.date.timeIntervalSince(entry.date), 0, accuracy: 1)
    }

    func testEntriesAreSortedNewestFirst() {
        let store = JournalStore(root: root)
        var old = store.createEntry()
        let recent = store.createEntry()
        old.date = .distantPast
        store.update(old)
        XCTAssertEqual(store.entries.map(\.id), [recent.id, old.id])
    }

    func testImportedImageLoadsAndUnusedImagesAreCleanedOnLoad() throws {
        let store = JournalStore(root: root)
        var entry = store.createEntry()
        let data = try sampleImage()
        let used = try XCTUnwrap(store.importImage(data: data, fileExtension: "png", into: entry.id))
        let unused = try XCTUnwrap(store.importImage(data: data, fileExtension: "png", into: entry.id))
        XCTAssertEqual(store.image(used, in: entry.id)?.size, CGSize(width: 400, height: 200))

        entry.blocks = store.imageBlocks(for: [used], in: entry.id)
        store.update(entry)
        store.flush()

        let reloaded = JournalStore(root: root)
        XCTAssertNotNil(reloaded.image(used, in: entry.id))
        XCTAssertNil(reloaded.image(unused, in: entry.id))
    }

    func testDeleteRemovesEntry() {
        let store = JournalStore(root: root)
        let entry = store.createEntry()
        store.delete(entry.id)
        XCTAssertTrue(store.entries.isEmpty)
        XCTAssertTrue(JournalStore(root: root).entries.isEmpty)
        XCTAssertNil(store.notice)
    }

    // MARK: - Texto

    func testRichTextRoundTripsThroughAppKit() throws {
        var text = AttributedString("normal negrita cursiva subrayado antigua")
        text[try XCTUnwrap(text.range(of: "negrita"))].inlinePresentationIntent = .stronglyEmphasized
        text[try XCTUnwrap(text.range(of: "cursiva"))].inlinePresentationIntent = .emphasized
        text[try XCTUnwrap(text.range(of: "subrayado"))].underlineStyle = .single
        // Las entradas escritas con la primera versión guardaban la negrita como fuente de SwiftUI.
        text[try XCTUnwrap(text.range(of: "antigua"))].font = .system(size: 15).bold()

        for style in TextStyle.allCases {
            let rich = RichTextCoding.nsAttributedString(from: text, baseFont: style.nsFont)
            XCTAssertEqual(rich.string, "normal negrita cursiva subrayado antigua")
            let back = RichTextCoding.attributedString(from: rich, baseFont: style.nsFont)
            func intent(_ word: String) throws -> InlinePresentationIntent? {
                back[try XCTUnwrap(back.range(of: word))].inlinePresentationIntent
            }
            XCTAssertNil(try intent("normal"), style.rawValue)
            XCTAssertNotNil(back[try XCTUnwrap(back.range(of: "subrayado"))].underlineStyle, style.rawValue)
            XCTAssertNil(back.runs.first { $0.font != nil }, "ya no se guardan fuentes de SwiftUI")
            // En los estilos que ya son negrita o cursiva de base no hay nada que distinguir.
            let traits = NSFontManager.shared.traits(of: style.nsFont)
            if !traits.contains(.boldFontMask) {
                XCTAssertEqual(try intent("negrita"), .stronglyEmphasized, style.rawValue)
                XCTAssertEqual(try intent("antigua"), .stronglyEmphasized, style.rawValue)
            }
            if !traits.contains(.italicFontMask) {
                XCTAssertEqual(try intent("cursiva"), .emphasized, style.rawValue)
            }
            XCTAssertEqual(RichTextCoding.attributedString(from: RichTextCoding.nsAttributedString(from: back, baseFont: style.nsFont), baseFont: style.nsFont), back)
        }
    }

    // MARK: - Portada

    func testCoverLayoutFillsFrameAndClampsOffsets() {
        let frame = CGSize(width: 160, height: 100)
        let layout = CoverLayout(image: CGSize(width: 400, height: 100), frame: frame, zoom: 1)
        XCTAssertEqual(layout.imageSize, CGSize(width: 400, height: 100))
        XCTAssertEqual(layout.overflow, CGSize(width: 120, height: 0))
        XCTAssertEqual(layout.translation(for: Framing(offsetX: -1, offsetY: 1)), CGSize(width: -120, height: 0))
        XCTAssertEqual(layout.offset(from: .zero, drag: CGSize(width: 60, height: 50)), CGPoint(x: 0.5, y: 0))
        XCTAssertEqual(layout.offset(from: .zero, drag: CGSize(width: 999, height: 0)).x, 1)

        let zoomed = CoverLayout(image: CGSize(width: 400, height: 100), frame: frame, zoom: 2)
        XCTAssertEqual(zoomed.overflow, CGSize(width: 320, height: 50))
    }

    // MARK: - Imágenes

    func testImageItemKeepsAspectAndResizes() {
        var item = ImageItem(file: "a", naturalSize: CGSize(width: 1000, height: 500), maxWidth: 400)
        XCTAssertEqual(CGSize(width: item.width, height: item.height), CGSize(width: 400, height: 200))
        let start = CGSize(width: 400, height: 200)

        item.resize(.corner, from: start, by: CGSize(width: -200, height: 0), maxWidth: 720)
        XCTAssertEqual(CGSize(width: item.width, height: item.height), CGSize(width: 400, height: 200), "la esquina sigue al eje que más crece")
        item.resize(.corner, from: start, by: CGSize(width: -200, height: -100), maxWidth: 720)
        XCTAssertEqual(CGSize(width: item.width, height: item.height), CGSize(width: 200, height: 100))
        item.resize(.corner, from: start, by: CGSize(width: 5000, height: 0), maxWidth: 720)
        XCTAssertEqual(CGSize(width: item.width, height: item.height), CGSize(width: 720, height: 360))

        item.resize(.right, from: start, by: CGSize(width: -1000, height: 0), maxWidth: 720)
        XCTAssertEqual(item.width, ImageItem.minSide)
        item.resize(.bottom, from: start, by: CGSize(width: 0, height: 150), maxWidth: 720)
        XCTAssertEqual(item.height, 350)
    }

    func testImageRowFitsPageAndLimitsWidths() {
        let size = CGSize(width: 600, height: 300)
        var row = ImageRow(items: [
            ImageItem(file: "a", naturalSize: size, maxWidth: 600),
            ImageItem(file: "b", naturalSize: size, maxWidth: 600),
        ])
        row.fit(to: 720)
        XCTAssertEqual(row.items.map(\.width), [356, 356])
        XCTAssertEqual(row.items.map(\.height), [178, 178])
        XCTAssertEqual(row.maxWidth(for: row.items[0].id, pageWidth: 720), 356)
    }

    func testImageBlocksSplitIntoRows() {
        let store = JournalStore(root: root)
        let blocks = store.imageBlocks(for: ["a", "b", "c", "d"], in: UUID())
        let counts = blocks.map { block -> Int in
            if case .images(let row) = block.content { return row.items.count }
            return 0
        }
        XCTAssertEqual(counts, [3, 1])
    }

    // MARK: - Mover imágenes

    private func photo(_ file: String, width: Double = 200, height: Double = 100) -> ImageItem {
        ImageItem(file: file, naturalSize: CGSize(width: width, height: height), maxWidth: width)
    }

    private func rowFiles(_ block: Block) -> [String] {
        if case .images(let row) = block.content { return row.items.map(\.file) }
        return []
    }

    func testImageRowInsertionPointsFollowAlignment() {
        // Alineada a la izquierda: «a» ocupa 0…200 y «b» 208…408.
        var row = ImageRow(items: [photo("a"), photo("b")], alignment: .leading)
        XCTAssertEqual(row.insertionIndex(at: 50), 0)
        XCTAssertEqual(row.insertionIndex(at: 150), 1)
        XCTAssertEqual(row.insertionIndex(at: 350), 2)
        XCTAssertEqual(row.insertionX(at: 1), 204)
        // Alineada a la derecha: «a» empieza en 312.
        row.alignment = .trailing
        XCTAssertEqual(row.insertionIndex(at: 150), 0)
        XCTAssertEqual(row.insertionX(at: 0), 308)
    }

    func testImageDropTargetDependsOnPointer() {
        let image = photo("a")
        let text = Block(.text(TextContent()))
        let row = Block(.images(ImageRow(items: [image, photo("b")], alignment: .leading)))
        var entry = Entry()
        entry.blocks = [text, row]
        let rowWidth = Page.width + 2 * Page.gutter
        let frames = [
            text.id: CGRect(x: 0, y: 0, width: rowWidth, height: 100),
            row.id: CGRect(x: 0, y: 120, width: rowWidth, height: 100),
        ]
        // `x` se mide desde el borde izquierdo de la columna de contenido.
        func target(_ x: CGFloat, _ y: CGFloat) -> ImageDropTarget {
            entry.imageDropTarget(for: image.id, at: CGPoint(x: Page.gutter + x, y: y), frames: frames)
        }
        XCTAssertEqual(target(20, 50), .beside(text.id, .leading))
        XCTAssertEqual(target(700, 50), .beside(text.id, .trailing))
        XCTAssertEqual(target(360, 30), .gap(0))
        XCTAssertEqual(target(360, 80), .gap(1))
        XCTAssertEqual(target(350, 170), .row(row.id, index: 2))
        XCTAssertEqual(target(350, 125), .gap(1), "el borde de arriba de una fila suelta entre bloques")
        XCTAssertEqual(target(350, 260), .gap(2))

        entry.blocks[0].content = .text(TextContent(sideImage: SideImage(item: photo("c"), side: .leading)))
        XCTAssertEqual(target(20, 80), .gap(1), "un párrafo que ya tiene imagen no admite otra")
    }

    func testMovingImagesBetweenRowsGapsAndText() throws {
        let a = photo("a"), b = photo("b"), c = photo("c", width: 600, height: 300)
        let text = Block(.text(TextContent()))
        let row = Block(.images(ImageRow(items: [a, b])))
        let single = Block(.images(ImageRow(items: [c])))
        var entry = Entry()
        entry.blocks = [text, row, single]

        // La única imagen de una fila pasa al lado del texto: encoge y su fila desaparece.
        entry.moveImage(c.id, to: .beside(text.id, .trailing))
        XCTAssertEqual(entry.blocks.map(\.id), [text.id, row.id])
        guard case .text(let wrapped) = entry.blocks[0].content else { return XCTFail("debería ser texto") }
        let side = try XCTUnwrap(wrapped.sideImage)
        XCTAssertEqual(side.side, .trailing)
        XCTAssertEqual(CGSize(width: side.item.width, height: side.item.height), CGSize(width: SideImage.maxWidth, height: SideImage.maxWidth / 2))
        XCTAssertEqual(entry.referencedFiles, ["a", "b", "c"], "la imagen junto al texto no se borra al abrir la app")

        entry.moveImage(a.id, to: .row(row.id, index: 2))
        XCTAssertEqual(rowFiles(entry.blocks[1]), ["b", "a"], "reordenar dentro de la misma fila")

        entry.moveImage(c.id, to: .row(row.id, index: 0))
        XCTAssertEqual(rowFiles(entry.blocks[1]), ["c", "b", "a"])
        XCTAssertEqual(entry.blocks[0].content, .text(TextContent()), "el texto se queda sin imagen")

        entry.moveImage(b.id, to: .gap(0))
        XCTAssertEqual(entry.blocks.map(rowFiles), [["b"], [], ["c", "a"]])
    }

    // MARK: - Deshacer

    func testHistoryUndoesAndRedoesGroupedChanges() {
        let history = EntryHistory()
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var entry = Entry()
        // Como el editor: cada cambio de la entrada, también los de deshacer, pasa por `record`.
        func change(at seconds: TimeInterval, _ edit: (inout Entry) -> Void) {
            let old = entry
            edit(&entry)
            history.record(old, becoming: entry, at: start + seconds)
        }
        func title(_ title: String, at seconds: TimeInterval) {
            change(at: seconds) { $0.title = title }
        }
        title("H", at: 0)
        title("Ho", at: 0.3)
        title("Hola", at: 0.6)
        title("Hola mundo", at: 3)
        XCTAssertFalse(history.canRedo)

        change(at: 10) { history.undo(&$0) }
        XCTAssertEqual(entry.title, "Hola", "lo escrito seguido se deshace de una vez")
        change(at: 11) { history.undo(&$0) }
        XCTAssertEqual(entry.title, "")
        XCTAssertFalse(history.canUndo)

        change(at: 12) { history.redo(&$0) }
        XCTAssertEqual(entry.title, "Hola")
        XCTAssertTrue(history.canRedo)
        title("Adiós", at: 12.2)
        XCTAssertFalse(history.canRedo, "un cambio nuevo borra lo que se podía rehacer")
        change(at: 13) { history.undo(&$0) }
        XCTAssertEqual(entry.title, "Hola")
    }

    // MARK: - Tabla

    func testTableInsertAndRemove() {
        var table = TableContent()
        table.insertRow(at: 3)
        table.insertColumn(at: 0)
        XCTAssertEqual([table.rowCount, table.columnCount], [4, 4])
        table.removeRow(at: 0)
        table.removeColumn(at: 3)
        XCTAssertEqual([table.rowCount, table.columnCount], [3, 3])
        var single = TableContent(cells: [[""]])
        single.removeRow(at: 0)
        single.removeColumn(at: 0)
        XCTAssertEqual([single.rowCount, single.columnCount], [1, 1])
    }

    func testSearchableTextCoversTitlePlaceTextAndTables() {
        var entry = Entry()
        entry.title = "Viaje"
        entry.places = [Place(name: "Oporto")]
        entry.blocks = [
            Block(.text(TextContent(text: AttributedString("francesinha")))),
            Block(.table(TableContent(cells: [["tranvía"]]))),
        ]
        for word in ["viaje", "oporto", "francesinha", "tranvia"] {
            XCTAssertTrue(entry.searchableText.localizedStandardContains(word), word)
        }
    }

    // MARK: - PDF

    func testEntryPDFPaginatesTextImagesAndTables() throws {
        let store = JournalStore(root: root)
        var entry = Entry()
        entry.title = "Un fin de semana en Oporto"
        entry.places = [Place(name: "Oporto"), Place(name: "Vila Nova de Gaia")]
        let photoSize = CGSize(width: 1600, height: 1000)
        let landscape = NSImage(size: photoSize, flipped: false) { rect in
            NSGradient(colors: [.systemIndigo, .systemPink, .systemOrange])?.draw(in: rect, angle: -90)
            NSColor.white.withAlphaComponent(0.85).setFill()
            NSBezierPath(ovalIn: CGRect(x: 650, y: 380, width: 300, height: 300)).fill()
            return true
        }
        let png = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(landscape.tiffRepresentation))?.representation(using: .png, properties: [:]))
        let photo = try XCTUnwrap(store.importImage(data: png, fileExtension: "png", into: entry.id))
        entry.cover = Cover(file: photo)
        let walk = String(repeating: "Caminamos junto al río hasta que se hizo de noche y las luces de la otra orilla se encendieron una a una. ", count: 6)
        let side = ImageItem(file: photo, naturalSize: photoSize, maxWidth: 300)
        let half = ImageItem(file: photo, naturalSize: photoSize, maxWidth: 356)
        entry.blocks = [
            Block(.text(TextContent(style: .heading, text: AttributedString("El primer día")))),
            Block(.text(TextContent(text: AttributedString(walk), sideImage: SideImage(item: side, side: .trailing)))),
            Block(.images(ImageRow(items: [half, half]))),
            Block(.text(TextContent(style: .quote, text: AttributedString("La ciudad se ve mejor desde el puente.")))),
            Block(.table(TableContent(cells: [["Día", "Plan"], ["Sábado", "Ribeira y puente"], ["Domingo", "Serralves"]]))),
        ] + Array(repeating: Block(.text(TextContent(text: AttributedString(walk)))), count: 5)

        let data = EntryPDF.data(for: entry, store: store)
        let document = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertGreaterThan(document.pageCount, 1)
        let text = try XCTUnwrap(document.string)
        for expected in ["Un fin de semana en Oporto", "El primer día", "Serralves", "desde el puente"] {
            XCTAssertTrue(text.contains(expected), expected)
        }

        // Con TEST_RUNNER_PDF_PREVIEW=<carpeta> se guardan el PDF y cada página en PNG para revisarlos.
        guard let folder = ProcessInfo.processInfo.environment["PDF_PREVIEW"].map(URL.init(fileURLWithPath:)) else { return }
        try data.write(to: folder.appending(path: "entry.pdf"))
        for index in 0..<document.pageCount {
            let page = try XCTUnwrap(document.page(at: index))
            let image = page.thumbnail(of: NSSize(width: 1190, height: 1684), for: .mediaBox)
            let rep = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(image.tiffRepresentation)))
            try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: folder.appending(path: "page\(index + 1).png"))
        }
    }

    /// El párrafo pegado a la foto de debajo nunca se separa de ella ni se parte entre páginas,
    /// esté donde esté de la página; con una línea en blanco de por medio, el texto se queda donde está.
    func testEntryPDFKeepsTextWithTheImageBelowIt() throws {
        let store = JournalStore(root: root)
        let photoSize = CGSize(width: 500, height: 800)
        let png = try sampleImage(width: 500, height: 800)
        let caption = "Debajo, el puente al atardecer, cuando ya casi no quedaba nadie en la orilla y las barcas volvían despacio al puerto con las luces encendidas."

        /// Páginas (desde 0) en las que salen el principio y el final del pie y la foto.
        func pages(walk: Int, ownBlock: Bool, ending: String = "") throws -> (first: Int?, last: Int?, image: Int?) {
            var entry = Entry()
            entry.title = "Una tarde en el puente"
            let photo = try XCTUnwrap(store.importImage(data: png, fileExtension: "png", into: entry.id))
            let filler = String(repeating: "Caminamos junto al río hasta que se hizo de noche. ", count: walk) + "\n"
            let texts = ownBlock ? [filler, caption + ending] : [filler + caption + ending]
            entry.blocks = texts.map { Block(.text(TextContent(text: AttributedString($0)))) }
                + [Block(.images(ImageRow(items: [ImageItem(file: photo, naturalSize: photoSize, maxWidth: 500)])))]
            let data = EntryPDF.data(for: entry, store: store)
            let document = try XCTUnwrap(PDFDocument(data: data))
            let pageTexts = (0..<document.pageCount).compactMap { document.page(at: $0)?.string }
            // La foto es la única imagen de la entrada: sale en la página que tiene XObjects.
            let pdf = try XCTUnwrap(CGDataProvider(data: data as CFData).flatMap(CGPDFDocument.init))
            let image = (1...pdf.numberOfPages).first { number in
                var resources: CGPDFDictionaryRef?
                var objects: CGPDFDictionaryRef?
                guard let page = pdf.page(at: number)?.dictionary,
                      CGPDFDictionaryGetDictionary(page, "Resources", &resources), let resources,
                      CGPDFDictionaryGetDictionary(resources, "XObject", &objects), let objects
                else { return false }
                return CGPDFDictionaryGetCount(objects) > 0
            }
            return (pageTexts.firstIndex { $0.contains("Debajo") }, pageTexts.firstIndex { $0.contains("encendidas") }, image.map { $0 - 1 })
        }

        // El relleno va moviendo el pie por toda la primera página, también justo donde se cortaría.
        for walk in 0..<60 {
            for ownBlock in [false, true] {
                let found = try pages(walk: walk, ownBlock: ownBlock)
                XCTAssertNotNil(found.image)
                XCTAssertEqual(found.first, found.image, "walk \(walk), ownBlock \(ownBlock)")
                XCTAssertEqual(found.last, found.image, "walk \(walk), ownBlock \(ownBlock)")
            }
        }
        let separate = try pages(walk: 24, ownBlock: false, ending: "\n")
        XCTAssertEqual(separate.first, 0)
        XCTAssertEqual(separate.image, 1)
    }

    // MARK: - Diarios y estadísticas

    func testJournalsKeepTheirEntriesAndDeletingOneMovesThemToTheMainJournal() throws {
        let store = JournalStore(root: root)
        let main = store.createEntry()
        let trips = store.createJournal(named: "Viajes")
        let trip = store.createEntry(in: trips.id)
        XCTAssertEqual(store.entries(in: nil).map(\.id), [main.id])
        XCTAssertEqual(store.entries(in: trips.id).map(\.id), [trip.id])

        store.move(main.id, to: trips.id)
        store.flush()
        let reloaded = JournalStore(root: root)
        XCTAssertEqual(reloaded.journals, [trips])
        XCTAssertEqual(Set(reloaded.entries(in: trips.id).map(\.id)), [main.id, trip.id])

        reloaded.deleteJournal(trips.id)
        reloaded.flush()
        XCTAssertEqual(JournalStore(root: root).entries(in: nil).count, 2)
    }

    func testImageFilesFollowThePageOrderStartingWithTheCover() {
        let size = CGSize(width: 400, height: 200)
        func item(_ file: String) -> ImageItem { ImageItem(file: file, naturalSize: size, maxWidth: 300) }
        var entry = Entry()
        entry.cover = Cover(file: "portada.jpg")
        entry.blocks = [
            Block(.images(ImageRow(items: [item("a.png"), item("b.png")]))),
            Block(.text(TextContent(text: "Al lado", sideImage: SideImage(item: item("c.png"), side: .leading)))),
            Block(.images(ImageRow(items: [item("d.png")]))),
        ]
        XCTAssertEqual(entry.imageFiles, ["portada.jpg", "a.png", "b.png", "c.png", "d.png"])
        XCTAssertEqual(entry.referencedFiles, Set(entry.imageFiles))
    }

    func testStatsCountThisYearsEntriesDaysWordsAndDistinctPlaces() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 10) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
        }
        func entry(_ date: Date, _ text: String, places: [String] = []) -> Entry {
            var entry = Entry()
            entry.date = date
            entry.title = "Paseo"
            entry.blocks = [Block(.text(TextContent(text: AttributedString(text))))]
            entry.places = places.map { Place(name: $0) }
            return entry
        }
        let entries = [
            entry(day(2026, 3, 2), "Un día de sol — muy bonito.", places: ["Lisboa", "Sintra"]),
            entry(day(2026, 3, 2, hour: 20), "Cena en casa.", places: ["lisboa"]),
            entry(day(2026, 11, 14), "Frío.", places: ["Oporto"]),
            entry(day(2025, 8, 1), "El año pasado.", places: ["Lisboa"]),
        ]
        let stats = JournalStats(entries: entries, now: day(2026, 11, 20), calendar: calendar)
        XCTAssertEqual(stats.entriesThisYear, 3)
        XCTAssertEqual(stats.entriesPerMonth, [0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 1, 0])
        XCTAssertEqual(stats.daysThisYear, 2)
        XCTAssertEqual(stats.daysThisMonth, 1)
        XCTAssertEqual(stats.writtenDays, [day(2026, 3, 2, hour: 0), day(2026, 11, 14, hour: 0), day(2025, 8, 1, hour: 0)])
        // «Paseo» en cada título; la raya suelta no cuenta como palabra.
        XCTAssertEqual(stats.wordsThisYear, 7 + 4 + 2)
        XCTAssertEqual(stats.words, 7 + 4 + 2 + 4)
        XCTAssertEqual(stats.places.map(\.name), ["Lisboa", "Oporto", "Sintra"])
        XCTAssertEqual(stats.places.first?.entries, 3)
    }
}
