import SwiftUI

/// Lo que un bloque puede pedirle al editor.
enum BlockAction {
    case moveUp, moveDown, duplicate, delete
    case insertBelow([Block])
    /// Junta esta fila de imágenes con la fila de imágenes de encima.
    case mergeAbove
    /// Saca una imagen de su fila a una fila nueva justo debajo.
    case detach(ImageItem.ID)
    case useAsCover(String)
}

extension JournalStore {
    /// Imágenes recién importadas, repartidas a partes iguales en `slots` huecos de la página.
    func imageItems(for files: [String], in entryID: UUID, slots: Int) -> [ImageItem] {
        let slotWidth = (Page.width - Double(slots - 1) * Page.imageSpacing) / Double(slots)
        return files.map { file in
            let natural = image(file, in: entryID)?.size ?? CGSize(width: slotWidth, height: slotWidth * 0.75)
            return ImageItem(file: file, naturalSize: natural, maxWidth: slotWidth)
        }
    }

    /// Bloques de imágenes para `files`, con un máximo de imágenes por fila.
    func imageBlocks(for files: [String], in entryID: UUID) -> [Block] {
        stride(from: 0, to: files.count, by: Page.maxImagesPerRow).map { start in
            let chunk = Array(files[start..<min(start + Page.maxImagesPerRow, files.count)])
            return Block(.images(ImageRow(items: imageItems(for: chunk, in: entryID, slots: chunk.count))))
        }
    }
}

/// Un bloque con su margen de controles: menú de opciones y tirador para moverlo.
struct BlockRow: View {
    @Environment(JournalStore.self) private var store
    @Environment(\.isEditingEntry) private var isEditing
    @Binding var block: Block
    let entryID: UUID
    let canMergeAbove: Bool
    /// Bloque de texto que debe recibir el foco (el recién añadido).
    @Binding var focusRequest: UUID?
    let onAction: (BlockAction) -> Void
    /// Posición vertical del arrastre en el espacio `blocks`; `nil` al soltar.
    let onDrag: (CGFloat?) -> Void
    /// Imagen que se arrastra y posición del puntero en el espacio `blocks`; `nil` al soltarla.
    let onImageDrag: (ImageItem, CGPoint?) -> Void

    @State private var isHovering = false
    @State private var addToRow = ImageImportRequest()
    @State private var insertBelow = ImageImportRequest()

    static let coordinateSpace = "blocks"

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            gutter
                .imageImporter($insertBelow, entryID: entryID) { files in
                    onAction(.insertBelow(store.imageBlocks(for: files, in: entryID)))
                }
            content
                .frame(width: Page.width, alignment: .leading)
                .imageImporter($addToRow, entryID: entryID) { files in
                    guard case .images(var row) = block.content else { return }
                    row.items += store.imageItems(for: files, in: entryID, slots: row.items.count + files.count)
                    row.fit()
                    block.content = .images(row)
                }
            Color.clear.frame(width: Page.gutter, height: 1)
        }
        .onHover { isHovering = $0 }
    }

    @ViewBuilder
    private var content: some View {
        switch block.content {
        case .text(let text):
            TextBlockView(
                content: Binding(get: { text }, set: { block.content = .text($0) }),
                id: block.id,
                entryID: entryID,
                focusRequest: $focusRequest,
                onAction: onAction,
                onImageDrag: onImageDrag
            )
        case .images(let row):
            ImageRowView(
                row: Binding(get: { row }, set: { block.content = .images($0) }),
                entryID: entryID,
                onAction: onAction,
                onImageDrag: onImageDrag
            )
        case .table(let table):
            TableBlockView(table: Binding(get: { table }, set: { block.content = .table($0) }))
        }
    }

    private var gutter: some View {
        HStack(spacing: 2) {
            Menu {
                menuItems
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Opciones del bloque")

            Image(systemName: "line.3.horizontal")
                .frame(width: 22, height: 22)
                .contentShape(.rect)
                .pointerStyle(.grabIdle)
                .gesture(
                    DragGesture(minimumDistance: 2, coordinateSpace: .named(Self.coordinateSpace))
                        .onChanged { onDrag($0.location.y) }
                        .onEnded { _ in onDrag(nil) }
                )
                .help("Arrastra para mover el bloque")
        }
        .foregroundStyle(.secondary)
        .frame(width: Page.gutter - 8, alignment: .trailing)
        .padding(.trailing, 8)
        .padding(.top, 2)
        .opacity(isHovering && isEditing ? 1 : 0)
        .allowsHitTesting(isEditing)
    }

    @ViewBuilder
    private var menuItems: some View {
        switch block.content {
        case .text(let text):
            Picker("Estilo", selection: Binding(get: { text }, set: { block.content = .text($0) }).style) {
                ForEach(TextStyle.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.inline)
        case .images(let row):
            Picker("Alineación", selection: Binding(get: { row }, set: { block.content = .images($0) }).alignment) {
                ForEach(RowAlignment.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
            }
            .pickerStyle(.inline)
            Menu("Añadir imagen al lado") { ImageSourceButtons(request: $addToRow) }
            if canMergeAbove {
                Button("Unir con la fila de arriba", systemImage: "arrow.up.to.line") { onAction(.mergeAbove) }
            }
        case .table(let table):
            let update = { (change: (inout TableContent) -> Void) in
                var table = table
                change(&table)
                block.content = .table(table)
            }
            Toggle("Primera fila como cabecera", isOn: Binding(get: { table.hasHeader }, set: { value in
                update { $0.hasHeader = value }
            }))
            Button("Añadir fila", systemImage: "plus") { update { $0.insertRow(at: $0.rowCount) } }
            Button("Añadir columna", systemImage: "plus") { update { $0.insertColumn(at: $0.columnCount) } }
            Button("Quitar última fila", systemImage: "minus") { update { $0.removeRow(at: $0.rowCount - 1) } }
                .disabled(table.rowCount <= TableContent.minSize)
            Button("Quitar última columna", systemImage: "minus") { update { $0.removeColumn(at: $0.columnCount - 1) } }
                .disabled(table.columnCount <= TableContent.minSize)
        }
        Divider()
        Menu("Insertar debajo") {
            Button("Texto", systemImage: "text.alignleft") { onAction(.insertBelow([Block(.text(TextContent()))])) }
            Button("Tabla", systemImage: "tablecells") { onAction(.insertBelow([Block(.table(TableContent()))])) }
            Menu("Imagen") { ImageSourceButtons(request: $insertBelow) }
        }
        Button("Subir", systemImage: "arrow.up") { onAction(.moveUp) }
        Button("Bajar", systemImage: "arrow.down") { onAction(.moveDown) }
        Button("Duplicar", systemImage: "plus.square.on.square") { onAction(.duplicate) }
        Divider()
        Button("Eliminar bloque", systemImage: "trash", role: .destructive) { onAction(.delete) }
    }
}
