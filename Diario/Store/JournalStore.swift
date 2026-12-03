import AppKit
import ImageIO
import Observation
import OSLog

/// Aviso para el usuario: un error o el resultado de una importación.
struct Notice: Equatable {
    var title = String(localized: "Algo ha fallado")
    var text: String
}

/// Guarda cada entrada en su propia carpeta: `entry.json` más sus imágenes.
@MainActor
@Observable
final class JournalStore {
    private(set) var entries: [Entry] = []
    /// Los diarios creados por el usuario, sin el principal.
    private(set) var journals: [Journal] = []
    /// Hay una importación o exportación en marcha.
    private(set) var isBusy = false
    /// Aviso pendiente de enseñar: errores (para no callarlos) y resultados de importar o exportar.
    var notice: Notice?

    @ObservationIgnored let root: URL
    @ObservationIgnored private var dirty: Set<UUID> = []
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private let imageCache = NSCache<NSString, NSImage>()
    @ObservationIgnored private let log = Logger(subsystem: "app.diario.Diario", category: "store")

    static let entryFile = "entry.json"
    static let journalsFile = "journals.json"
    /// Píxeles del lado mayor con que se pintan las imágenes en la página de una entrada.
    nonisolated static let pagePixels = 2400
    private static let saveDelay: Duration = .milliseconds(600)

    nonisolated static var defaultRoot: URL {
        URL.applicationSupportDirectory.appending(path: "Diario/Entries", directoryHint: .isDirectory)
    }

    init(root: URL = JournalStore.defaultRoot) {
        self.root = root
        load()
    }

    // MARK: - Entradas

    func entry(_ id: UUID) -> Entry? {
        entries.first { $0.id == id }
    }

    @discardableResult
    func createEntry(in journalID: UUID? = nil) -> Entry {
        let entry = Entry(journalID: journalID)
        entries.insert(entry, at: 0)
        write(entry)
        return entry
    }

    /// Añade una entrada ya construida (importada) y la guarda.
    func add(_ entry: Entry) {
        entries.append(entry)
        sortEntries()
        write(entry)
    }

    /// Incorpora entradas cuyas carpetas ya están copiadas dentro del diario.
    func adopt(_ restored: [Entry]) {
        entries += restored
        sortEntries()
    }

    /// Marca el diario como ocupado mientras dura `work`.
    func whileBusy<T>(_ work: () async throws -> T) async rethrows -> T {
        isBusy = true
        defer { isBusy = false }
        return try await work()
    }

    /// Actualiza la entrada en memoria y programa su guardado en disco.
    func update(_ entry: Entry) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }), entries[index] != entry else { return }
        let dateChanged = entries[index].date != entry.date
        entries[index] = entry
        if dateChanged { sortEntries() }
        dirty.insert(entry.id)
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: Self.saveDelay)
            if !Task.isCancelled { flush() }
        }
    }

    /// Escribe ya todo lo que esté pendiente.
    func flush() {
        saveTask?.cancel()
        for entry in entries where dirty.contains(entry.id) { write(entry) }
        dirty.removeAll()
    }

    /// Manda la entrada (con sus imágenes) a la Papelera.
    func delete(_ id: UUID) {
        dirty.remove(id)
        entries.removeAll { $0.id == id }
        do {
            try FileManager.default.trashItem(at: folder(for: id), resultingItemURL: nil)
        } catch {
            report("No se ha podido borrar la entrada", error)
        }
    }

    // MARK: - Diarios

    /// Todos los diarios, empezando por el principal (`nil`).
    var journalIDs: [UUID?] {
        [nil] + journals.map(\.id)
    }

    func name(of journalID: UUID?) -> String {
        journals.first { $0.id == journalID }?.name ?? String(localized: "Diario")
    }

    /// El diario de la entrada; el principal si no tiene o si el suyo ya no existe.
    func journalID(of entry: Entry) -> UUID? {
        journals.contains { $0.id == entry.journalID } ? entry.journalID : nil
    }

    func entries(in journalID: UUID?) -> [Entry] {
        entries.filter { self.journalID(of: $0) == journalID }
    }

    /// Las entradas de todos los diarios escritas en el sitio `name`, sin importar mayúsculas.
    func entries(at name: String) -> [Entry] {
        entries.filter { entry in entry.places.contains { $0.name.caseInsensitiveCompare(name) == .orderedSame } }
    }

    @discardableResult
    func createJournal(named name: String) -> Journal {
        let journal = Journal(name: name)
        journals.append(journal)
        writeJournals()
        return journal
    }

    func renameJournal(_ id: UUID, to name: String) {
        guard let index = journals.firstIndex(where: { $0.id == id }) else { return }
        journals[index].name = name
        writeJournals()
    }

    /// Borra un diario; sus entradas pasan al principal.
    func deleteJournal(_ id: UUID) {
        journals.removeAll { $0.id == id }
        writeJournals()
        for entry in entries where entry.journalID == id { move(entry.id, to: nil) }
    }

    func move(_ entryID: UUID, to journalID: UUID?) {
        guard var entry = entry(entryID) else { return }
        entry.journalID = journalID
        update(entry)
    }

    /// Añade los diarios de una copia de seguridad que todavía no estén.
    func mergeJournals(_ restored: [Journal]) {
        let new = restored.filter { journal in !journals.contains { $0.id == journal.id } }
        guard !new.isEmpty else { return }
        journals += new
        writeJournals()
    }

    private func writeJournals() {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(journals).write(to: root.appending(path: Self.journalsFile), options: .atomic)
        } catch {
            report("No se han podido guardar los diarios", error)
        }
    }

    // MARK: - Imágenes

    /// Copia una imagen a la carpeta de la entrada y devuelve su nombre de fichero.
    func importImage(from url: URL, into entryID: UUID) -> String? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            return try importImage(data: Data(contentsOf: url), fileExtension: url.pathExtension, into: entryID)
        } catch {
            report("No se ha podido importar \(url.lastPathComponent)", error)
            return nil
        }
    }

    func importImage(data: Data, fileExtension: String, into entryID: UUID) -> String? {
        let name = UUID().uuidString + "." + (fileExtension.isEmpty ? "jpg" : fileExtension.lowercased())
        let entryFolder = folder(for: entryID)
        do {
            try FileManager.default.createDirectory(at: entryFolder, withIntermediateDirectories: true)
            try data.write(to: entryFolder.appending(path: name), options: .atomic)
            return name
        } catch {
            report("No se ha podido guardar la imagen", error)
            return nil
        }
    }

    /// Tamaño en píxeles de una imagen, ya girada, sin decodificarla entera.
    func imageSize(_ file: String, in entryID: UUID) -> CGSize? {
        let url = folder(for: entryID).appending(path: file)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Double,
              let height = properties[kCGImagePropertyPixelHeight] as? Double
        else { return nil }
        // Las orientaciones EXIF 5 a 8 están giradas 90°.
        let isRotated = (properties[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        return isRotated ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }

    /// Imagen reducida a `maxPixel` en su lado mayor (con caché en memoria).
    /// Decodifica en el hilo principal: para pintar en pantalla es mejor `loadImage`.
    func image(_ file: String, in entryID: UUID, maxPixel: Int = JournalStore.pagePixels) -> NSImage? {
        if let cached = cachedImage(file, in: entryID, maxPixel: maxPixel) { return cached }
        let url = folder(for: entryID).appending(path: file)
        return Self.decode(url, maxPixel: maxPixel).map { cache($0, file, in: entryID, maxPixel: maxPixel) }
    }

    /// Como `image`, pero decodifica en segundo plano para no frenar la interfaz.
    func loadImage(_ file: String, in entryID: UUID, maxPixel: Int = JournalStore.pagePixels) async -> NSImage? {
        if let cached = cachedImage(file, in: entryID, maxPixel: maxPixel) { return cached }
        let url = folder(for: entryID).appending(path: file)
        let decoded = await Task.detached(priority: .userInitiated) { Self.decode(url, maxPixel: maxPixel) }.value
        return decoded.map { cache($0, file, in: entryID, maxPixel: maxPixel) }
    }

    /// La imagen solo si ya está decodificada.
    func cachedImage(_ file: String, in entryID: UUID, maxPixel: Int = JournalStore.pagePixels) -> NSImage? {
        imageCache.object(forKey: Self.cacheKey(file, entryID, maxPixel))
    }

    private func cache(_ cgImage: CGImage, _ file: String, in entryID: UUID, maxPixel: Int) -> NSImage {
        let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        imageCache.setObject(image, forKey: Self.cacheKey(file, entryID, maxPixel))
        return image
    }

    private static func cacheKey(_ file: String, _ entryID: UUID, _ maxPixel: Int) -> NSString {
        "\(entryID)/\(file)@\(maxPixel)" as NSString
    }

    nonisolated private static func decode(_ url: URL, maxPixel: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    // MARK: - Disco

    func folder(for id: UUID) -> URL {
        root.appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    private func load() {
        let manager = FileManager.default
        do {
            try manager.createDirectory(at: root, withIntermediateDirectories: true)
            let journalsURL = root.appending(path: Self.journalsFile)
            if manager.fileExists(atPath: journalsURL.path) {
                do {
                    journals = try JSONDecoder().decode([Journal].self, from: Data(contentsOf: journalsURL))
                } catch {
                    report("No se han podido leer los diarios", error)
                }
            }
            let folders = try manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            let decoder = Self.makeDecoder()
            entries = folders.compactMap { folder in
                let file = folder.appending(path: Self.entryFile)
                guard manager.fileExists(atPath: file.path) else { return nil }
                do {
                    let entry = try decoder.decode(Entry.self, from: Data(contentsOf: file))
                    removeUnusedImages(of: entry, in: folder)
                    return entry
                } catch {
                    report("No se ha podido leer la entrada \(folder.lastPathComponent)", error)
                    return nil
                }
            }
            sortEntries()
        } catch {
            report("No se ha podido abrir el diario", error)
        }
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    private func write(_ entry: Entry) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let entryFolder = folder(for: entry.id)
        do {
            try FileManager.default.createDirectory(at: entryFolder, withIntermediateDirectories: true)
            try encoder.encode(entry).write(to: entryFolder.appending(path: Self.entryFile), options: .atomic)
        } catch {
            report("No se ha podido guardar «\(entry.displayTitle)»", error)
        }
    }

    /// Las imágenes quitadas de una entrada se limpian al abrir la app, no al momento.
    private func removeUnusedImages(of entry: Entry, in folder: URL) {
        let keep = entry.referencedFiles.union([Self.entryFile])
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for file in files where !keep.contains(file) {
            try? FileManager.default.removeItem(at: folder.appending(path: file))
        }
    }

    private func sortEntries() {
        entries.sort { $0.date > $1.date }
    }

    func report(_ message: LocalizedStringResource, _ error: Error) {
        let message = String(localized: message)
        log.error("\(message): \(error.localizedDescription)")
        notice = Notice(text: "\(message).\n\(error.localizedDescription)")
    }
}
