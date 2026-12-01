import AppKit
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
        entry.blocks = [
            Block(.text(TextContent(style: .quote, text: text))),
            Block(.images(ImageRow(items: [ImageItem(file: "a.png", naturalSize: CGSize(width: 400, height: 200), maxWidth: 300)]))),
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
        XCTAssertEqual(layout.translation(for: Cover(file: "", offsetX: -1, offsetY: 1)), CGSize(width: -120, height: 0))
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
}
