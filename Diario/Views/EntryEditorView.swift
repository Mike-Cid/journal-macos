import SwiftUI

struct EntryEditorView: View {
    @Environment(JournalStore.self) private var store
    @Environment(Session.self) private var session
    @State private var entry: Entry
    @State private var editingCover = false
    /// Las entradas se abren bloqueadas; solo se pueden cambiar con «Editar» activado.
    @State private var isEditing = false
    @State private var editingDate = false
    @State private var placeEdit: PlaceEdit?
    @State private var pendingDelete: Entry?
    @State private var coverImport = ImageImportRequest()
    @State private var insertImport = ImageImportRequest()
    @State private var choosingImageSource = false
    @State private var showingCoverOptions = false
    @State private var frames: [UUID: CGRect] = [:]
    @State private var draggedBlock: UUID?
    @State private var dropIndex: Int?
    @State private var imageDrag: ImageDrag?
    @State private var focusRequest: UUID?
    @State private var history = EntryHistory()

    private static let blockSpacing: CGFloat = 14

    init(entry: Entry) {
        _entry = State(initialValue: entry)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 18) {
                    coverSection
                    header
                }
                .padding(.horizontal, Page.gutter)
                blocks
            }
            .frame(width: Page.width + 2 * Page.gutter)
            .padding(.top, 28)
            .padding(.bottom, 90)
            .frame(maxWidth: .infinity)
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard isEditing else { return false }
            let files = urls.compactMap { store.importImage(from: $0, into: entry.id) }
            entry.blocks += store.imageBlocks(for: files, in: entry.id)
            return !files.isEmpty
        }
        .safeAreaInset(edge: .bottom) {
            if isEditing { insertBar }
        }
        .environment(\.isEditingEntry, isEditing)
        .environment(\.showImage) { showImage($0) }
        .navigationTitle(entry.displayTitle)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Toggle(isEditing ? "Terminar edición" : "Editar", systemImage: isEditing ? "checkmark" : "pencil", isOn: $isEditing)
                    .help(isEditing ? "Bloquear la entrada" : "Editar la entrada")
            }
            ToolbarItem(placement: .primaryAction) {
                Menu("Compartir", systemImage: "square.and.arrow.up") {
                    ShareLink(item: pdf, preview: SharePreview(entry.displayTitle)) {
                        Label("Enviar como PDF…", systemImage: "paperplane")
                    }
                    Button("Guardar como PDF…", systemImage: "arrow.down.document") { savePDF() }
                }
                .menuIndicator(.hidden)
                .help("Compartir la entrada como PDF")
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Borrar entrada", systemImage: "trash") { pendingDelete = entry }
            }
        }
        .sheet(isPresented: $editingCover) {
            if let cover = entry.cover {
                FramingEditor(
                    file: cover.file,
                    framing: cover.framing,
                    aspectRatio: Cover.aspectRatio,
                    entryID: entry.id,
                    title: "Encuadra la portada",
                    message: "Arrastra la imagen para moverla y usa el zoom. Así se verá en la página principal y en la entrada."
                ) { entry.cover?.framing = $0 }
            }
        }
        .deleteConfirmation(for: $pendingDelete) { if !session.path.isEmpty { session.path.removeLast() } }
        .onChange(of: entry) { old, new in
            history.record(old, becoming: new)
            store.update(new)
        }
        .focusedSceneValue(\.entryUndo, EntryUndo(
            canUndo: isEditing && history.canUndo,
            canRedo: isEditing && history.canRedo,
            undo: { history.undo(&entry) },
            redo: { history.redo(&entry) }
        ))
        .onDisappear { store.flush() }
        .onChange(of: isEditing) { store.flush() }
        .task {
            // Una entrada nueva nace con la ubicación actual, salvo que ya se le haya puesto un lugar.
            guard session.claimNewEntry(entry.id) else { return }
            isEditing = true
            guard let place = await CurrentLocation.place() else { return }
            if entry.places.isEmpty { entry.places = [place] }
        }
    }

    private var pdf: EntryPDFExport {
        EntryPDFExport(entry: entry, store: store)
    }

    /// El mismo panel de guardar que la copia de seguridad: el de SwiftUI no guardaba el PDF.
    private func savePDF() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = EntryPDF.fileName(for: entry)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try EntryPDF.data(for: entry, store: store).write(to: url, options: .atomic)
        } catch {
            store.report("No se ha podido guardar el PDF", error)
        }
    }

    /// Abre la imagen en el visor, con las demás de la entrada para pasar de una a otra.
    private func showImage(_ file: String) {
        let files = entry.imageFiles
        session.viewingImage = ImageViewing(entryID: entry.id, files: files, index: files.firstIndex(of: file) ?? 0)
    }

    // MARK: - Portada y cabecera

    private var coverSection: some View {
        Group {
            if let cover = entry.cover {
                FramedImage(file: cover.file, framing: cover.framing, entryID: entry.id)
                    .aspectRatio(Cover.aspectRatio, contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 20))
                    .opensOnDoubleClick(isEnabled: !isEditing) { showImage(cover.file) }
                    .contextMenu {
                        if !isEditing { ImageActions(file: cover.file, entryID: entry.id) }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if isEditing {
                            coverButton("Portada", systemImage: "crop") {
                                Button("Ajustar encuadre…", systemImage: "crop") { closePopovers { editingCover = true } }
                                Text("Cambiar imagen")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                imageSourceOptions($coverImport)
                                Divider()
                                Button("Quitar portada", systemImage: "trash", role: .destructive) {
                                    closePopovers { entry.cover = nil }
                                }
                            }
                            .padding(12)
                        }
                    }
            } else if isEditing {
                coverButton("Añadir portada", systemImage: "photo.badge.plus") {
                    imageSourceOptions($coverImport)
                }
            }
        }
        .imageImporter($coverImport, entryID: entry.id, allowsMultiple: false) { files in
            guard let file = files.first else { return }
            entry.cover = Cover(file: file)
            editingCover = true
        }
    }

    /// Un botón normal (no un `Menu`) que abre sus opciones en un popover, para que tenga
    /// el mismo cristal que los de la barra inferior y se lea bien sobre la portada.
    private func coverButton(
        _ title: LocalizedStringKey,
        systemImage: String,
        @ViewBuilder options: () -> some View
    ) -> some View {
        let options = options()
        return Button(title, systemImage: systemImage) { showingCoverOptions = true }
            .buttonStyle(.glass)
            .labelStyle(.titleAndIcon)
            .controlSize(.large)
            .fixedSize()
            .popover(isPresented: $showingCoverOptions, arrowEdge: .top) { popoverOptions { options } }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Group {
                if isEditing {
                    TextField("Título", text: $entry.title, axis: .vertical)
                        .textFieldStyle(.plain)
                } else {
                    Text(entry.displayTitle)
                        .textSelection(.enabled)
                }
            }
            .font(.system(size: 34, weight: .bold))
            Button(entry.date.formatted(date: .complete, time: .omitted).capitalizedFirst) {
                editingDate = true
            }
            .buttonStyle(.plain)
            .font(.title3.weight(.medium))
            .foregroundStyle(.secondary)
            .help("Cambiar la fecha")
            .allowsHitTesting(isEditing)
            .popover(isPresented: $editingDate, arrowEdge: .bottom) {
                DatePicker("Fecha", selection: $entry.date, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .padding(14)
            }
            places
        }
    }

    /// Sin lugar solo se ofrece añadirlo; con lugar, al pulsarlo se puede editar o quitar.
    private var places: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 14) {
                if entry.places.isEmpty, isEditing {
                    Button("Añadir lugar", systemImage: "mappin.and.ellipse") { placeEdit = .add }
                        .buttonStyle(.borderless)
                }
                ForEach(entry.places) { place in
                    Menu(place.name, systemImage: place.hasCoordinate ? "mappin.and.ellipse" : "mappin.slash") {
                        Button("Editar…", systemImage: "pencil") { placeEdit = .replace(place) }
                        Button("Quitar", systemImage: "trash", role: .destructive) {
                            entry.places.removeAll { $0.id == place.id }
                        }
                        Divider()
                        Button("Añadir otro lugar…", systemImage: "plus") { placeEdit = .add }
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help(place.hasCoordinate ? place.name : String(localized: "Sin coordenadas: no aparece en el mapa"))
                }
            }
        }
        .scrollIndicators(.hidden)
        .foregroundStyle(.secondary)
        .allowsHitTesting(isEditing)
        .popover(item: $placeEdit, arrowEdge: .bottom) { edit in
            PlacePicker(initialQuery: edit.replaced?.name ?? "") { place in
                if let index = entry.places.firstIndex(where: { $0.id == edit.replaced?.id }) {
                    entry.places[index] = place
                } else {
                    entry.places.append(place)
                }
            }
        }
    }

    // MARK: - Bloques

    private var blocks: some View {
        VStack(alignment: .leading, spacing: Self.blockSpacing) {
            ForEach(Array(entry.blocks.enumerated()), id: \.element.id) { index, block in
                BlockRow(
                    block: binding(for: block),
                    entryID: entry.id,
                    canMergeAbove: index > 0 && entry.blocks[index - 1].content.isImages,
                    focusRequest: $focusRequest,
                    onAction: { perform($0, on: block.id) },
                    onDrag: { drag(block.id, to: $0) },
                    onImageDrag: { dragImage($0, to: $1) }
                )
                .opacity(draggedBlock == block.id ? 0.35 : 1)
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .named(BlockRow.coordinateSpace))
                } action: { frame in
                    frames[block.id] = frame
                }
                .overlay(alignment: .top) {
                    if dropIndex == index { dropIndicator.offset(y: -Self.blockSpacing / 2) }
                }
                .overlay(alignment: .bottom) {
                    if index == entry.blocks.count - 1, dropIndex == entry.blocks.count {
                        dropIndicator.offset(y: Self.blockSpacing / 2)
                    }
                }
            }
        }
        .overlay { imageDragOverlay }
        .coordinateSpace(.named(BlockRow.coordinateSpace))
    }

    private var dropIndicator: some View {
        Capsule()
            .fill(.tint)
            .frame(width: Page.width, height: 3)
    }

    /// Miniatura que sigue al puntero y marca de dónde caerá la imagen que se arrastra.
    /// Los huecos entre bloques usan `dropIndicator`.
    @ViewBuilder
    private var imageDragOverlay: some View {
        if let imageDrag {
            let item = imageDrag.item
            ZStack {
                switch imageDrag.target {
                case .gap:
                    EmptyView()
                case .row(let blockID, let index):
                    if let frame = frames[blockID],
                       case .images(let row)? = entry.blocks.first(where: { $0.id == blockID })?.content {
                        Capsule()
                            .fill(.tint)
                            .frame(width: 3, height: frame.height)
                            .position(x: frame.minX + Page.gutter + row.insertionX(at: index), y: frame.midY)
                    }
                case .beside(let blockID, let side):
                    if let frame = frames[blockID] {
                        let width = min(item.width, SideImage.maxWidth)
                        let height = item.height * width / item.width
                        RoundedRectangle(cornerRadius: 10)
                            .fill(.tint.opacity(0.15))
                            .strokeBorder(.tint, lineWidth: 2)
                            .frame(width: width, height: height)
                            .position(
                                x: frame.minX + Page.gutter + (side == .leading ? width / 2 : Page.width - width / 2),
                                y: frame.minY + height / 2
                            )
                    }
                }
                let scale = min(1, 160 / item.width)
                FramedImage(file: item.file, framing: item.framing ?? Framing(), entryID: entry.id)
                    .frame(width: item.width * scale, height: item.height * scale)
                    .clipShape(.rect(cornerRadius: 8))
                    .shadow(radius: 8, y: 4)
                    .position(imageDrag.location)
            }
            .allowsHitTesting(false)
        }
    }

    private var insertBar: some View {
        GlassEffectContainer {
            HStack(spacing: 8) {
                Button("Texto", systemImage: "text.alignleft") { append([Block(.text(TextContent()))]) }
                // Un botón normal (no un `Menu`) para que tenga el mismo cristal que los otros dos.
                Button("Imagen", systemImage: "photo") { choosingImageSource = true }
                    .popover(isPresented: $choosingImageSource, arrowEdge: .top) {
                        popoverOptions { imageSourceOptions($insertImport) }
                    }
                Button("Tabla", systemImage: "tablecells") { append([Block(.table(TableContent()))]) }
            }
            .buttonStyle(.glass)
            .labelStyle(.titleAndIcon)
            .controlSize(.large)
        }
        .padding(.bottom, 14)
        .imageImporter($insertImport, entryID: entry.id) { files in
            append(store.imageBlocks(for: files, in: entry.id))
        }
    }

    private func popoverOptions(@ViewBuilder _ options: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10, content: options)
            .buttonStyle(.plain)
            .labelStyle(.titleAndIcon)
            .padding(14)
    }

    /// Los dos orígenes de imagen; al elegir uno se abre su selector en `request`.
    private func imageSourceOptions(_ request: Binding<ImageImportRequest>) -> some View {
        Group {
            Button("Desde Fotos…", systemImage: "photo.on.rectangle") { closePopovers { request.wrappedValue.showPhotos = true } }
            Button("Desde un archivo…", systemImage: "folder") { closePopovers { request.wrappedValue.showFiles = true } }
        }
    }

    /// Cierra los popovers y, ya cerrados, hace `action` (abrir un selector o una hoja).
    private func closePopovers(then action: @escaping () -> Void) {
        choosingImageSource = false
        showingCoverOptions = false
        DispatchQueue.main.async(execute: action)
    }

    private func binding(for block: Block) -> Binding<Block> {
        Binding(
            get: { entry.blocks.first { $0.id == block.id } ?? block },
            set: { newValue in
                if let index = entry.blocks.firstIndex(where: { $0.id == block.id }) { entry.blocks[index] = newValue }
            }
        )
    }

    private func append(_ blocks: [Block]) {
        insert(blocks, at: entry.blocks.count)
    }

    private func insert(_ blocks: [Block], at index: Int) {
        entry.blocks.insert(contentsOf: blocks, at: index)
        if let first = blocks.first, case .text = first.content { focusRequest = first.id }
    }

    private func perform(_ action: BlockAction, on id: UUID) {
        guard let index = entry.blocks.firstIndex(where: { $0.id == id }) else { return }
        switch action {
        case .moveUp:
            if index > 0 { entry.blocks.swapAt(index, index - 1) }
        case .moveDown:
            if index < entry.blocks.count - 1 { entry.blocks.swapAt(index, index + 1) }
        case .duplicate:
            entry.blocks.insert(entry.blocks[index].duplicated(), at: index + 1)
        case .delete:
            entry.blocks.remove(at: index)
        case .insertBelow(let blocks):
            insert(blocks, at: index + 1)
        case .mergeAbove:
            guard index > 0,
                  case .images(var above) = entry.blocks[index - 1].content,
                  case .images(let row) = entry.blocks[index].content
            else { return }
            above.items += row.items
            above.fit()
            entry.blocks[index - 1].content = .images(above)
            entry.blocks.remove(at: index)
        case .detach(let itemID):
            guard case .images(var row) = entry.blocks[index].content,
                  let itemIndex = row.items.firstIndex(where: { $0.id == itemID })
            else { return }
            let item = row.items.remove(at: itemIndex)
            entry.blocks[index].content = .images(row)
            entry.blocks.insert(Block(.images(ImageRow(items: [item], alignment: row.alignment))), at: index + 1)
        case .useAsCover(let file):
            entry.cover = Cover(file: file)
            editingCover = true
        }
    }

    /// Mueve el bloque arrastrado al hueco más cercano a `y`; `nil` significa que se ha soltado.
    private func drag(_ id: UUID, to y: CGFloat?) {
        guard let y else {
            if let dropIndex, let from = entry.blocks.firstIndex(where: { $0.id == id }) {
                entry.blocks.move(fromOffsets: [from], toOffset: dropIndex)
            }
            draggedBlock = nil
            dropIndex = nil
            return
        }
        draggedBlock = id
        dropIndex = entry.blocks.count { (frames[$0.id]?.midY ?? .infinity) < y }
    }

    /// Sigue a la imagen arrastrada hasta `location`; `nil` significa que se ha soltado.
    private func dragImage(_ item: ImageItem, to location: CGPoint?) {
        guard let location else {
            if let imageDrag { entry.moveImage(imageDrag.item.id, to: imageDrag.target) }
            imageDrag = nil
            dropIndex = nil
            return
        }
        let target = entry.imageDropTarget(for: item.id, at: location, frames: frames)
        imageDrag = ImageDrag(item: item, location: location, target: target)
        if case .gap(let index) = target { dropIndex = index } else { dropIndex = nil }
    }
}

/// Imagen que se está arrastrando por la entrada.
private struct ImageDrag {
    let item: ImageItem
    var location: CGPoint
    var target: ImageDropTarget
}

extension EnvironmentValues {
    /// `false` mientras la entrada está bloqueada: los bloques se pueden leer pero no cambiar.
    @Entry var isEditingEntry = true
    /// Abre en grande una imagen de la entrada, por su nombre de fichero.
    @Entry var showImage: (String) -> Void = { _ in }
}

/// Lo que necesitan «Deshacer» y «Rehacer» del menú Edición de la entrada abierta.
struct EntryUndo {
    let canUndo: Bool
    let canRedo: Bool
    let undo: () -> Void
    let redo: () -> Void
}

extension FocusedValues {
    @Entry var entryUndo: EntryUndo?
}

/// Qué se está haciendo en el selector de lugares.
private enum PlaceEdit: Identifiable {
    case add
    case replace(Place)

    var replaced: Place? {
        if case .replace(let place) = self { return place }
        return nil
    }

    var id: UUID? { replaced?.id }
}

private extension Block.Content {
    var isImages: Bool {
        if case .images = self { return true }
        return false
    }
}
