import AppKit
import XCTest
@testable import Diario

@MainActor
final class TransferTests: XCTestCase {
    private var root: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appending(path: "DiarioTransferTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func png(width: Int, height: Int) throws -> Data {
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { rect in
            NSColor.systemIndigo.setFill()
            rect.fill()
            return true
        }
        let tiff = try XCTUnwrap(image.tiffRepresentation)
        return try XCTUnwrap(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
    }

    /// HTML con la misma forma que genera Diario de Apple.
    private static let appleHTML = """
    <html><head><style>p.p1 {margin: 0}</style></head><body><p class="p1"><span class="s1">\
    <div class='pageContainer'><div class="pageHeader">miércoles, enero 15, 2020</div><div class="assetGrid">\
    <div id="A" class="gridItem assetType_photo " ><img src="../Resources/A.png" class="asset_image"/></div>\
    <div id="B" class="gridItem assetType_photo " ><img src="../Resources/B.png" class="asset_image"/></div>\
    <div id="M" class="gridItem assetType_multiPinMap " ><img src="../Resources/M.heic" class="asset_image"/>\
    <div class="gridItemOverlayFooter" style="padding:4pt;">Faro</div></div></div>\
    <div class='title'>Sal &amp; Pimienta</div><div class='bodyText'></span></p>\
    <p class="p2"><span class="s2">Primer párrafo &lt;3</span></p>\
    <p class="p3"><span class="s2"></span><br></p>\
    <p class="p2"><span class="s2">Segundo&#225;<span class="Apple-converted-space">\u{00A0}</span></span></p>\
    <p class="p1"><span class="s1"><div class="anchoredAttachment trailing" style="width:50%;aspect-ratio:100/40;">\
    <div id="C" class="gridItem assetType_photo " ><img src="../Resources/C.png" class="asset_image"/></div></div></span>\
    <span class="s3">\u{FFFC}</span></p>\
    <p class="p3"><span class="s4"><div class="anchoredAttachment trailing" style="width:50%;aspect-ratio:100/40;">\
    <div id="C" class="gridItem assetType_photo " ><img src="../Resources/C.png" class="asset_image"/></div></div></span></p>\
    <p class="p2"><span class="s2">Final</span></p>\
    <p class="p1"><span class="s1"></div></div></span></p></body></html>
    """

    private func makeAppleExport() throws -> URL {
        let export = root.appending(path: "Export")
        let manager = FileManager.default
        try manager.createDirectory(at: export.appending(path: "Entries"), withIntermediateDirectories: true)
        try manager.createDirectory(at: export.appending(path: "Resources"), withIntermediateDirectories: true)
        try Self.appleHTML.write(to: export.appending(path: "Entries/2020-01-15_Sal_&_Pimienta.html"), atomically: true, encoding: .utf8)
        try "sin fecha".write(to: export.appending(path: "Entries/roto.html"), atomically: true, encoding: .utf8)
        for name in ["A", "B", "C"] {
            try png(width: 400, height: 200).write(to: export.appending(path: "Resources/\(name).png"))
        }
        let map = #"{"visits":[{"placeName":"Mirador","city":"Faro","latitude":37.01,"longitude":-7.93},{"city":"Faro","placeName":"Faro centro","latitude":37.02,"longitude":-7.92}]}"#
        try map.write(to: export.appending(path: "Resources/M.json"), atomically: true, encoding: .utf8)
        return export
    }

    // MARK: - Diario de Apple

    func testParserExtractsTitleAssetsAndBody() throws {
        let parsed = try XCTUnwrap(AppleJournalParser.parse(html: Self.appleHTML, fileName: "2020-01-15_Sal_&_Pimienta.html"))
        XCTAssertEqual(Calendar.current.dateComponents([.year, .month, .day], from: parsed.date), DateComponents(year: 2020, month: 1, day: 15))
        XCTAssertEqual(parsed.title, "Sal & Pimienta")
        XCTAssertEqual(parsed.photos, ["A.png", "B.png"])
        XCTAssertEqual(parsed.maps, ["M.heic"])
        XCTAssertEqual(parsed.body, [
            .text("Primer párrafo <3\n\nSegundoá"),
            .image(file: "C.png", alignment: .trailing, widthFraction: 0.5, aspectRatio: 2.5),
            .text("Final"),
        ])
        XCTAssertNil(AppleJournalParser.parse(html: Self.appleHTML, fileName: "sin-fecha.html"))
    }

    func testAppleImportBuildsEntriesAndSkipsDuplicates() throws {
        let export = try makeAppleExport()
        let store = JournalStore(root: root.appending(path: "Store"))
        let summary = try store.importAppleJournal(from: export)
        XCTAssertEqual(summary, ImportSummary(imported: 1, failed: 1))

        let entry = try XCTUnwrap(store.entries.first)
        XCTAssertEqual(entry.title, "Sal & Pimienta")
        XCTAssertNotNil(entry.cover)
        XCTAssertEqual(entry.places.map(\.name), ["Mirador, Faro", "Faro centro"])
        XCTAssertEqual(entry.places.first?.latitude, 37.01)
        guard case .images(let grid) = entry.blocks[0].content,
              case .text(let text) = entry.blocks[1].content,
              case .images(let inline) = entry.blocks[2].content
        else { return XCTFail("bloques inesperados: \(entry.blocks)") }
        XCTAssertEqual(grid.items.count, 2)
        XCTAssertEqual(grid.items.first?.file, entry.cover?.file)
        XCTAssertEqual(String(text.text.characters), "Primer párrafo <3\n\nSegundoá")
        XCTAssertEqual(inline.alignment, .trailing)
        XCTAssertEqual(inline.items.map(\.width), [360])
        XCTAssertEqual(inline.items.map(\.height), [144])
        XCTAssertEqual(entry.blocks.count, 4)
        XCTAssertTrue(entry.referencedFiles.allSatisfy { store.image($0, in: entry.id) != nil })

        XCTAssertEqual(try store.importAppleJournal(from: export), ImportSummary(skipped: 1, failed: 1))
        XCTAssertEqual(store.entries.count, 1)
        XCTAssertThrowsError(try store.importAppleJournal(from: root.appending(path: "no-existe")))
    }

    // MARK: - Copia de seguridad

    func testBackupRoundTripKeepsEntriesAndImages() async throws {
        let store = JournalStore(root: root.appending(path: "Store"))
        var entry = store.createEntry()
        let file = try XCTUnwrap(store.importImage(data: png(width: 300, height: 100), fileExtension: "png", into: entry.id))
        entry.title = "Con foto"
        entry.places = [Place(name: "Faro", latitude: 37.01, longitude: -7.93)]
        entry.cover = Cover(file: file, zoom: 2)
        entry.blocks = store.imageBlocks(for: [file], in: entry.id)
        store.update(entry)
        store.createEntry()

        let zip = root.appending(path: "copia.zip")
        try await store.exportBackup(to: zip)

        let other = JournalStore(root: root.appending(path: "OtroMac"))
        let summary = try await other.importBackup(from: zip)
        XCTAssertEqual(summary, ImportSummary(imported: 2))
        var restored = try XCTUnwrap(other.entry(entry.id))
        restored.date = entry.date
        XCTAssertEqual(restored, entry)
        XCTAssertEqual(other.image(file, in: entry.id)?.size, CGSize(width: 300, height: 100))
        XCTAssertEqual(JournalStore(root: other.root).entries.count, 2, "lo importado queda guardado en disco")

        let again = try await other.importBackup(from: zip)
        XCTAssertEqual(again, ImportSummary(skipped: 2))
        XCTAssertEqual(other.entries.count, 2)
    }

    func testImportBackupRejectsArchiveWithoutEntries() async throws {
        let store = JournalStore(root: root.appending(path: "Store"))
        let zip = root.appending(path: "otra-cosa.zip")
        do {
            try await store.exportBackup(to: zip)
            XCTFail("un diario vacío no se exporta")
        } catch {
            XCTAssertEqual(error.localizedDescription, TransferError.nothingToExport.localizedDescription)
        }

        let notes = root.appending(path: "Notas")
        try FileManager.default.createDirectory(at: notes, withIntermediateDirectories: true)
        try "hola".write(to: notes.appending(path: "nota.txt"), atomically: true, encoding: .utf8)
        let ditto = try Process.run(URL(fileURLWithPath: "/usr/bin/ditto"), arguments: ["-c", "-k", notes.path, zip.path])
        ditto.waitUntilExit()
        do {
            _ = try await store.importBackup(from: zip)
            XCTFail("un .zip sin entradas no se importa")
        } catch {
            XCTAssertEqual(error.localizedDescription, TransferError.emptyBackup.localizedDescription)
        }
        XCTAssertTrue(store.entries.isEmpty)
    }

    // MARK: - Lugares

    func testLegacyPlaceStringIsMigrated() throws {
        let json = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","date":"2026-12-01T10:00:00Z","title":"Antigua","place":"Lisboa","blocks":[]}"#
        let entry = try JournalStore.makeDecoder().decode(Entry.self, from: Data(json.utf8))
        XCTAssertEqual(entry.places.map(\.name), ["Lisboa"])
        XCTAssertEqual(entry.placeSummary, "Lisboa")
        XCTAssertFalse(entry.places[0].hasCoordinate)
    }

    func testPinsGroupNearbyPlacesAndIgnoreMissingCoordinates() {
        var first = Entry()
        first.places = [Place(name: "Faro", latitude: 37.0101, longitude: -7.9301), Place(name: "Sin coordenadas")]
        var second = Entry()
        second.places = [Place(name: "Faro otra vez", latitude: 37.0102, longitude: -7.9302), Place(name: "Oporto", latitude: 41.15, longitude: -8.61)]
        let pins = PlacePin.pins(for: [first, second])
        XCTAssertEqual(pins.map(\.name), ["Faro", "Oporto"])
        XCTAssertEqual(pins.map { $0.entries.map(\.id) }, [[first.id, second.id], [second.id]])
        XCTAssertEqual(first.placeSummary, "Faro y 1 más")
    }
}
