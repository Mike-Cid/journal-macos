import Foundation

/// Resultado de una importación, para contárselo al usuario.
struct ImportSummary: Equatable {
    var imported = 0
    /// Entradas que ya estaban en el diario.
    var skipped = 0
    /// Entradas que no se han podido leer.
    var failed = 0
    var missingImages = 0

    var text: String {
        var lines = [String(localized: "Entradas importadas: \(imported).")]
        if skipped > 0 { lines.append(String(localized: "Ya estaban en el diario: \(skipped).")) }
        if failed > 0 { lines.append(String(localized: "No se han podido leer: \(failed).")) }
        if missingImages > 0 { lines.append(String(localized: "Imágenes que faltaban: \(missingImages).")) }
        return lines.joined(separator: "\n")
    }
}

enum TransferError: LocalizedError {
    case notAppleJournalExport
    case emptyBackup
    case nothingToExport
    case archive(String)

    var errorDescription: String? {
        switch self {
        case .notAppleJournalExport: String(localized: "La carpeta no contiene una exportación de Diario de Apple (falta «Entries»).")
        case .nothingToExport: String(localized: "Todavía no hay entradas que exportar.")
        case .emptyBackup: String(localized: "El archivo no contiene ninguna entrada de Diario.")
        case .archive(let detail): String(localized: "No se ha podido procesar el archivo .zip. \(detail)")
        }
    }
}

// MARK: - Copia de seguridad

extension JournalStore {
    /// Guarda todo el diario (entradas e imágenes) en un único .zip.
    func exportBackup(to url: URL) async throws {
        guard !entries.isEmpty else { throw TransferError.nothingToExport }
        flush()
        try? FileManager.default.removeItem(at: url)
        try await Self.ditto(["-c", "-k", root.path, url.path])
    }

    /// Añade las entradas de una copia de seguridad que todavía no estén en el diario.
    func importBackup(from url: URL) async throws -> ImportSummary {
        let manager = FileManager.default
        let unpacked = manager.temporaryDirectory.appending(path: "DiarioImport-\(UUID().uuidString)")
        defer { try? manager.removeItem(at: unpacked) }
        try await Self.ditto(["-x", "-k", url.path, unpacked.path])

        let files = (manager.enumerator(at: unpacked, includingPropertiesForKeys: nil)?.allObjects ?? []).compactMap { $0 as? URL }
        let entryFiles = files.filter { $0.lastPathComponent == Self.entryFile }
        guard !entryFiles.isEmpty else { throw TransferError.emptyBackup }

        let decoder = Self.makeDecoder()
        var summary = ImportSummary()
        var restored: [Entry] = []
        var known = Set(entries.map(\.id))
        for file in entryFiles {
            guard let entry = try? decoder.decode(Entry.self, from: Data(contentsOf: file)) else {
                summary.failed += 1
                continue
            }
            guard known.insert(entry.id).inserted else {
                summary.skipped += 1
                continue
            }
            let destination = folder(for: entry.id)
            try? manager.removeItem(at: destination)
            try manager.copyItem(at: file.deletingLastPathComponent(), to: destination)
            restored.append(entry)
        }
        adopt(restored)
        if let journalsFile = files.first(where: { $0.lastPathComponent == Self.journalsFile }) {
            do {
                mergeJournals(try JSONDecoder().decode([Journal].self, from: Data(contentsOf: journalsFile)))
            } catch {
                report("No se han podido leer los diarios de la copia", error)
            }
        }
        summary.imported = restored.count
        return summary
    }

    private static func ditto(_ arguments: [String]) async throws {
        let process = Process()
        let errors = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = arguments
        process.standardError = errors
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            process.terminationHandler = { process in
                if process.terminationStatus == 0 {
                    continuation.resume()
                } else {
                    let detail = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                    continuation.resume(throwing: TransferError.archive(detail))
                }
            }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                continuation.resume(throwing: error)
            }
        }
    }
}

// MARK: - Diario de Apple

extension JournalStore {
    /// Importa la carpeta que exporta Diario de Apple: textos, fotos y lugares de los mapas.
    func importAppleJournal(from folder: URL) throws -> ImportSummary {
        let manager = FileManager.default
        let resources = folder.appending(path: "Resources")
        let files = ((try? manager.contentsOfDirectory(at: folder.appending(path: "Entries"), includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension.lowercased() == "html" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard !files.isEmpty else { throw TransferError.notAppleJournalExport }

        var summary = ImportSummary()
        for file in files {
            guard let html = try? String(contentsOf: file, encoding: .utf8),
                  let parsed = AppleJournalParser.parse(html: html, fileName: file.lastPathComponent)
            else {
                summary.failed += 1
                continue
            }
            let isDuplicate = entries.contains {
                $0.title == parsed.title && Calendar.current.isDate($0.date, inSameDayAs: parsed.date)
            }
            if isDuplicate {
                summary.skipped += 1
                continue
            }
            add(entry(from: parsed, resources: resources, summary: &summary))
            summary.imported += 1
        }
        return summary
    }

    private func entry(from parsed: AppleJournalParser.ParsedEntry, resources: URL, summary: inout ImportSummary) -> Entry {
        var entry = Entry()
        entry.date = parsed.date
        entry.title = parsed.title

        /// Copia una imagen de `Resources` a la entrada; cuenta las que falten.
        func importResource(_ name: String) -> String? {
            let url = resources.appending(path: name)
            guard FileManager.default.fileExists(atPath: url.path), let file = importImage(from: url, into: entry.id) else {
                summary.missingImages += 1
                return nil
            }
            return file
        }

        // La primera foto hace de portada; si hay varias, van todas al principio de la entrada.
        let photos = parsed.photos.compactMap(importResource)
        entry.cover = photos.first.map { Cover(file: $0) }
        entry.blocks = photos.count > 1 ? imageBlocks(for: photos, in: entry.id) : []

        for piece in parsed.body {
            switch piece {
            case .text(let text):
                entry.blocks.append(Block(.text(TextContent(text: AttributedString(text)))))
            case .image(let name, let alignment, let widthFraction, let aspectRatio):
                guard let file = importResource(name) else { continue }
                let natural = imageSize(file, in: entry.id) ?? CGSize(width: 4, height: 3)
                var item = ImageItem(file: file, naturalSize: natural, maxWidth: Page.width * widthFraction)
                if let aspectRatio { item.height = item.width / aspectRatio }
                entry.blocks.append(Block(.images(ImageRow(items: [item], alignment: alignment))))
            }
        }
        if entry.blocks.isEmpty { entry.blocks = [Block(.text(TextContent()))] }

        let decoder = JSONDecoder()
        entry.places = parsed.maps.flatMap { map -> [Place] in
            let json = resources.appending(path: map).deletingPathExtension().appendingPathExtension("json")
            guard let data = try? Data(contentsOf: json),
                  let resource = try? decoder.decode(AppleJournalParser.MapResource.self, from: data)
            else { return [] }
            return resource.visits.map(\.place)
        }
        return entry
    }
}
