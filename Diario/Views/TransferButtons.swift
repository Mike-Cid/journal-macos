import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Acciones de importar y exportar, para el menú Archivo y la barra de herramientas.
struct TransferButtons: View {
    let store: JournalStore

    var body: some View {
        Button("Importar de Diario de Apple…", systemImage: "square.and.arrow.down.on.square") { importAppleJournal() }
        Divider()
        Button("Exportar copia de seguridad…", systemImage: "square.and.arrow.up") { exportBackup() }
        Button("Importar copia de seguridad…", systemImage: "square.and.arrow.down") { importBackup() }
    }

    private func importAppleJournal() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = String(localized: "Elige la carpeta exportada desde Diario de Apple (la que contiene «Entries» y «Resources»).")
        panel.prompt = String(localized: "Importar")
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        run("No se ha podido importar el diario de Apple") {
            try store.importAppleJournal(from: folder)
        }
    }

    private func importBackup() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.zip]
        panel.message = String(localized: "Elige una copia de seguridad de Diario (.zip).")
        panel.prompt = String(localized: "Importar")
        guard panel.runModal() == .OK, let file = panel.url else { return }
        run("No se ha podido importar la copia de seguridad") {
            try await store.importBackup(from: file)
        }
    }

    private func exportBackup() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.zip]
        panel.nameFieldStringValue = "Diario \(Date.now.formatted(.iso8601.year().month().day())).zip"
        panel.message = String(localized: "La copia incluye todas las entradas con sus imágenes.")
        guard panel.runModal() == .OK, let file = panel.url else { return }
        Task {
            do {
                try await store.whileBusy { try await store.exportBackup(to: file) }
                NSWorkspace.shared.activateFileViewerSelecting([file])
            } catch {
                store.report("No se ha podido exportar la copia de seguridad", error)
            }
        }
    }

    private func run(_ failure: LocalizedStringResource, _ work: @escaping () async throws -> ImportSummary) {
        Task {
            do {
                let summary = try await store.whileBusy(work)
                store.notice = Notice(title: String(localized: "Importación terminada"), text: summary.text)
            } catch {
                store.report(failure, error)
            }
        }
    }
}
