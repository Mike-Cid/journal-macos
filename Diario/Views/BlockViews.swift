import SwiftUI

// MARK: - Texto

struct TextBlockView: View {
    @Environment(\.isEditingEntry) private var isEditing
    @Binding var content: TextContent
    let id: UUID
    let entryID: UUID
    @Binding var focusRequest: UUID?
    let onAction: (BlockAction) -> Void
    let onImageDrag: (ImageItem, CGPoint?) -> Void

    private var isQuote: Bool { content.style == .quote }

    /// Lo que la imagen del lado izquierdo le quita al texto.
    private var leadingInset: CGFloat {
        guard let side = content.sideImage, side.side == .leading else { return 0 }
        return side.item.width + SideImage.gap
    }

    var body: some View {
        RichTextEditor(
            text: $content.text,
            baseFont: content.style.nsFont,
            focusRequest: $focusRequest,
            id: id,
            isEditable: isEditing,
            sideImage: content.sideImage
        )
            .overlay(alignment: .topLeading) {
                if content.text.characters.isEmpty, isEditing {
                    Text("Escribe aquí…")
                        .font(content.style.font)
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 5 + leadingInset)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: content.sideImage?.side == .trailing ? .topTrailing : .topLeading) {
                if let side = content.sideImage { sideImage(side) }
            }
            .padding(.leading, isQuote ? 14 : 0)
            .overlay(alignment: .leading) {
                if isQuote {
                    RoundedRectangle(cornerRadius: 2).fill(.tint).frame(width: 3)
                }
            }
    }

    private func sideImage(_ side: SideImage) -> some View {
        ResizableImage(
            item: Binding(get: { content.sideImage?.item ?? side.item }, set: { content.sideImage?.item = $0 }),
            entryID: entryID,
            maxWidth: SideImage.maxWidth,
            horizontalFactor: 1,
            onMove: { onImageDrag(side.item, $0) }
        ) {
            Button("Usar como portada", systemImage: "photo.artframe") { onAction(.useAsCover(side.item.file)) }
            Button("Quitar imagen", systemImage: "trash", role: .destructive) { content.sideImage = nil }
        }
    }
}

// MARK: - Imágenes

struct ImageRowView: View {
    @Environment(JournalStore.self) private var store
    @Binding var row: ImageRow
    let entryID: UUID
    let onAction: (BlockAction) -> Void
    let onImageDrag: (ImageItem, CGPoint?) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: Page.imageSpacing) {
            ForEach(row.items) { item in
                ResizableImage(
                    item: binding(for: item),
                    entryID: entryID,
                    maxWidth: row.maxWidth(for: item.id),
                    // En una fila centrada el borde solo se mueve la mitad de lo que crece la imagen.
                    horizontalFactor: row.alignment == .center ? 2 : 1,
                    onMove: { onImageDrag(item, $0) }
                ) {
                    menu(for: item)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: row.alignment.alignment)
    }

    @ViewBuilder
    private func menu(for item: ImageItem) -> some View {
        let index = row.items.firstIndex { $0.id == item.id } ?? 0
        Button("Proporción original", systemImage: "aspectratio") { restoreAspect(of: item, fullWidth: false) }
        Button("Ocupar todo el ancho", systemImage: "arrow.left.and.right") { restoreAspect(of: item, fullWidth: true) }
        Divider()
        Button("Mover a la izquierda", systemImage: "arrow.left") { row.items.swapAt(index, index - 1) }
            .disabled(index == 0)
        Button("Mover a la derecha", systemImage: "arrow.right") { row.items.swapAt(index, index + 1) }
            .disabled(index == row.items.count - 1)
        Button("Sacar a su propia fila", systemImage: "rectangle.split.1x2") { onAction(.detach(item.id)) }
            .disabled(row.items.count < 2)
        Divider()
        Button("Usar como portada", systemImage: "photo.artframe") { onAction(.useAsCover(item.file)) }
        Button("Quitar imagen", systemImage: "trash", role: .destructive) {
            if row.items.count == 1 {
                onAction(.delete)
            } else {
                row.items.remove(at: index)
            }
        }
    }

    private func binding(for item: ImageItem) -> Binding<ImageItem> {
        Binding(
            get: { row.items.first { $0.id == item.id } ?? item },
            set: { newValue in
                if let index = row.items.firstIndex(where: { $0.id == item.id }) { row.items[index] = newValue }
            }
        )
    }

    private func restoreAspect(of item: ImageItem, fullWidth: Bool) {
        guard let index = row.items.firstIndex(where: { $0.id == item.id }),
              let natural = store.imageSize(item.file, in: entryID)
        else { return }
        let limit = row.maxWidth(for: item.id)
        var restored = ImageItem(file: item.file, naturalSize: natural, maxWidth: fullWidth ? limit : min(item.width, limit))
        if fullWidth {
            restored.height *= limit / restored.width
            restored.width = limit
        }
        restored.id = item.id
        row.items[index] = restored
    }
}

/// Imagen con tiradores: los lados recortan y la esquina escala.
/// Un clic abre su encuadre y arrastrándola se lleva a otro sitio de la entrada.
/// Al leer, un doble clic la abre en grande.
struct ResizableImage<MenuItems: View>: View {
    @Environment(\.isEditingEntry) private var isEditing
    @Environment(\.showImage) private var showImage
    @Binding var item: ImageItem
    let entryID: UUID
    let maxWidth: Double
    let horizontalFactor: Double
    /// Posición del puntero (en el espacio `BlockRow.coordinateSpace`) al arrastrar la imagen; `nil` al soltarla.
    let onMove: (CGPoint?) -> Void
    /// Opciones propias de donde está la imagen, tras «Ajustar encuadre…» en su menú contextual.
    @ViewBuilder let menu: () -> MenuItems
    @State private var isHovering = false
    @State private var dragStart: CGSize?
    @State private var isMoving = false
    @State private var isFraming = false

    var body: some View {
        FramedImage(file: item.file, framing: item.framing ?? Framing(), entryID: entryID)
            .frame(width: item.width, height: item.height)
            .clipShape(.rect(cornerRadius: 10))
            .opacity(isMoving ? 0.35 : 1)
            .contentShape(.rect)
            .gesture(moveGesture, isEnabled: isEditing)
            .gesture(TapGesture().onEnded { isFraming = true }, isEnabled: isEditing)
            .opensOnDoubleClick(isEnabled: !isEditing) { showImage(item.file) }
            .help(isEditing ? LocalizedStringKey("Haz clic para ajustar el encuadre o arrástrala para moverla") : "")
            .overlay {
                if isEditing, isHovering || dragStart != nil {
                    RoundedRectangle(cornerRadius: 10).strokeBorder(.tint, lineWidth: 2)
                    handle(.right, alignment: .trailing, width: 6, height: 40)
                        .pointerStyle(.frameResize(position: .trailing))
                    handle(.bottom, alignment: .bottom, width: 40, height: 6)
                        .pointerStyle(.frameResize(position: .bottom))
                    handle(.corner, alignment: .bottomTrailing, width: 14, height: 14)
                        .pointerStyle(.frameResize(position: .bottomTrailing))
                }
            }
            .onHover { isHovering = $0 }
            .contextMenu {
                if isEditing {
                    Button("Ajustar encuadre…", systemImage: "crop") { isFraming = true }
                    menu()
                } else {
                    ImageActions(file: item.file, entryID: entryID)
                }
            }
            .sheet(isPresented: $isFraming) {
                FramingEditor(
                    file: item.file,
                    framing: item.framing ?? Framing(),
                    aspectRatio: item.width / item.height,
                    entryID: entryID,
                    title: "Encuadra la imagen",
                    message: "Arrastra la imagen para moverla y usa el zoom."
                ) { item.framing = $0 }
            }
    }

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(BlockRow.coordinateSpace))
            .onChanged { value in
                isMoving = true
                onMove(value.location)
            }
            .onEnded { _ in
                isMoving = false
                onMove(nil)
            }
    }

    private func handle(_ handle: ResizeHandle, alignment: Alignment, width: CGFloat, height: CGFloat) -> some View {
        Capsule()
            .fill(.white)
            .strokeBorder(.tint, lineWidth: 1.5)
            .frame(width: width, height: height)
            .shadow(radius: 2)
            .padding(8)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        let start = dragStart ?? CGSize(width: item.width, height: item.height)
                        dragStart = start
                        let translation = CGSize(
                            width: value.translation.width * horizontalFactor,
                            height: value.translation.height
                        )
                        item.resize(handle, from: start, by: translation, maxWidth: maxWidth)
                    }
                    .onEnded { _ in dragStart = nil }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
            .offset(x: alignment == .bottom ? 0 : 4, y: alignment == .trailing ? 0 : 4)
    }
}

// MARK: - Tabla

struct TableBlockView: View {
    @Environment(\.isEditingEntry) private var isEditing
    @Binding var table: TableContent

    var body: some View {
        Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            ForEach(0..<table.rowCount, id: \.self) { row in
                GridRow {
                    ForEach(0..<table.columnCount, id: \.self) { column in
                        cell(row: row, column: column)
                    }
                }
            }
        }
        .clipShape(.rect(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.separator) }
    }

    private func cell(row: Int, column: Int) -> some View {
        let isHeader = table.hasHeader && row == 0
        let text = binding(row: row, column: column)
        return Group {
            if isEditing {
                TextField("", text: text, axis: .vertical)
                    .textFieldStyle(.plain)
            } else {
                Text(text.wrappedValue)
                    .textSelection(.enabled)
            }
        }
        .font(isHeader ? .body.weight(.semibold) : .body)
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(isHeader ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear))
        .border(.separator, width: 0.5)
        .contextMenu {
            if isEditing {
                Button("Insertar fila encima") { table.insertRow(at: row) }
                Button("Insertar fila debajo") { table.insertRow(at: row + 1) }
                Button("Insertar columna a la izquierda") { table.insertColumn(at: column) }
                Button("Insertar columna a la derecha") { table.insertColumn(at: column + 1) }
                Divider()
                Button("Eliminar fila", role: .destructive) { table.removeRow(at: row) }
                    .disabled(table.rowCount <= TableContent.minSize)
                Button("Eliminar columna", role: .destructive) { table.removeColumn(at: column) }
                    .disabled(table.columnCount <= TableContent.minSize)
            }
        }
    }

    private func binding(row: Int, column: Int) -> Binding<String> {
        var isValid: Bool { table.cells.indices.contains(row) && table.cells[row].indices.contains(column) }
        return Binding(
            get: { isValid ? table.cells[row][column] : "" },
            set: { if isValid { table.cells[row][column] = $0 } }
        )
    }
}
