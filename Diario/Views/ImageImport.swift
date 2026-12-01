import PhotosUI
import SwiftUI

/// Qué selector de imágenes hay que mostrar. Los botones del menú solo cambian
/// este estado; el selector lo presenta `imageImporter`.
struct ImageImportRequest {
    var showFiles = false
    var showPhotos = false
}

/// Los dos orígenes de imagen, para meter dentro de cualquier `Menu`.
struct ImageSourceButtons: View {
    @Binding var request: ImageImportRequest

    var body: some View {
        Button("Desde Fotos…", systemImage: "photo.on.rectangle") { request.showPhotos = true }
        Button("Desde un archivo…", systemImage: "folder") { request.showFiles = true }
    }
}

extension View {
    /// Presenta el selector pedido, copia las imágenes a la entrada y devuelve sus nombres de fichero.
    func imageImporter(
        _ request: Binding<ImageImportRequest>,
        entryID: UUID,
        allowsMultiple: Bool = true,
        onImport: @escaping ([String]) -> Void
    ) -> some View {
        modifier(ImageImporter(request: request, entryID: entryID, allowsMultiple: allowsMultiple, onImport: onImport))
    }
}

private struct ImageImporter: ViewModifier {
    @Environment(JournalStore.self) private var store
    @Binding var request: ImageImportRequest
    @State private var photos: [PhotosPickerItem] = []
    let entryID: UUID
    let allowsMultiple: Bool
    let onImport: ([String]) -> Void

    func body(content: Content) -> some View {
        content
            .fileImporter(
                isPresented: $request.showFiles,
                allowedContentTypes: [.image],
                allowsMultipleSelection: allowsMultiple
            ) { result in
                switch result {
                case .success(let urls): deliver(urls.compactMap { store.importImage(from: $0, into: entryID) })
                case .failure(let error): store.notice = Notice(text: error.localizedDescription)
                }
            }
            .photosPicker(
                isPresented: $request.showPhotos,
                selection: $photos,
                maxSelectionCount: allowsMultiple ? nil : 1,
                matching: .images
            )
            .onChange(of: photos) {
                guard !photos.isEmpty else { return }
                let items = photos
                photos = []
                Task { await importPhotos(items) }
            }
    }

    private func importPhotos(_ items: [PhotosPickerItem]) async {
        var files: [String] = []
        for item in items {
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else { continue }
                let fileExtension = item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
                if let file = store.importImage(data: data, fileExtension: fileExtension, into: entryID) {
                    files.append(file)
                }
            } catch {
                store.report("No se ha podido cargar una foto", error)
            }
        }
        deliver(files)
    }

    private func deliver(_ files: [String]) {
        if !files.isEmpty { onImport(files) }
    }
}
