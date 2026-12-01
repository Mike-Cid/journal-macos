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
    @State private var frames: [UUID: CGRect] = [:]
    @State private var draggedBlock: UUID?
    @State private var dropIndex: Int?
    @State private var focusRequest: UUID?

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
        .navigationTitle(entry.displayTitle)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Toggle(isEditing ? "Terminar edición" : "Editar", systemImage: isEditing ? "checkmark" : "pencil", isOn: $isEditing)
                    .help(isEditing ? "Bloquear la entrada" : "Editar la entrada")
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Borrar entrada", systemImage: "trash") { pendingDelete = entry }
            }
        }
        .sheet(isPresented: $editingCover) {
            if let cover = entry.cover {
                CoverEditor(cover: cover, entryID: entry.id) { entry.cover = $0 }
            }
        }
        .deleteConfirmation(for: $pendingDelete) { session.path.removeAll() }
        .onChange(of: entry) { store.update(entry) }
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

    // MARK: - Portada y cabecera

    private var coverSection: some View {
        Group {
            if let cover = entry.cover {
                CoverView(cover: cover, entryID: entry.id)
                    .aspectRatio(Cover.aspectRatio, contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 20))
                    .overlay(alignment: .bottomTrailing) {
                        if isEditing {
                            Menu("Portada", systemImage: "crop") {
                                Button("Ajustar encuadre…", systemImage: "crop") { editingCover = true }
                                Menu("Cambiar imagen") { ImageSourceButtons(request: $coverImport) }
                                Button("Quitar portada", systemImage: "trash", role: .destructive) { entry.cover = nil }
                            }
                            .buttonStyle(.glass)
                            .fixedSize()
                            .padding(12)
                        }
                    }
            } else if isEditing {
                Menu("Añadir portada", systemImage: "photo.badge.plus") {
                    ImageSourceButtons(request: $coverImport)
                }
                .buttonStyle(.glass)
                .fixedSize()
            }
        }
        .imageImporter($coverImport, entryID: entry.id, allowsMultiple: false) { files in
            guard let file = files.first else { return }
            entry.cover = Cover(file: file)
            editingCover = true
        }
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
                    onDrag: { drag(block.id, to: $0) }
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
        .coordinateSpace(.named(BlockRow.coordinateSpace))
    }

    private var dropIndicator: some View {
        Capsule()
            .fill(.tint)
            .frame(width: Page.width, height: 3)
    }

    private var insertBar: some View {
        GlassEffectContainer {
            HStack(spacing: 8) {
                Button("Texto", systemImage: "text.alignleft") { append([Block(.text(TextContent()))]) }
                // Un botón normal (no un `Menu`) para que tenga el mismo cristal que los otros dos.
                Button("Imagen", systemImage: "photo") { choosingImageSource = true }
                    .popover(isPresented: $choosingImageSource, arrowEdge: .top) {
                        VStack(alignment: .leading, spacing: 10) {
                            Button("Desde Fotos…", systemImage: "photo.on.rectangle") { chooseImageSource(\.showPhotos) }
                            Button("Desde un archivo…", systemImage: "folder") { chooseImageSource(\.showFiles) }
                        }
                        .buttonStyle(.plain)
                        .labelStyle(.titleAndIcon)
                        .padding(14)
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

    /// Cierra el popover y, ya cerrado, abre el selector elegido.
    private func chooseImageSource(_ source: WritableKeyPath<ImageImportRequest, Bool>) {
        choosingImageSource = false
        DispatchQueue.main.async { insertImport[keyPath: source] = true }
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
}

extension EnvironmentValues {
    /// `false` mientras la entrada está bloqueada: los bloques se pueden leer pero no cambiar.
    @Entry var isEditingEntry = true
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
