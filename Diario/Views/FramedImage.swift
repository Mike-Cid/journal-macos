import SwiftUI

/// Pinta una imagen con su encuadre. El contenedor decide el tamaño.
struct FramedImage: View {
    let file: String
    var framing = Framing()
    let entryID: UUID
    var maxPixel = JournalStore.pagePixels

    var body: some View {
        GeometryReader { proxy in
            StoredImage(file: file, entryID: entryID, maxPixel: maxPixel) { image in
                if let image {
                    let layout = CoverLayout(image: image.size, frame: proxy.size, zoom: framing.zoom)
                    Image(nsImage: image)
                        .resizable()
                        .frame(width: layout.imageSize.width, height: layout.imageSize.height)
                        .offset(layout.translation(for: framing))
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                } else {
                    Rectangle().fill(.quaternary)
                }
            }
        }
    }
}

/// Hoja para elegir el encuadre exacto de una imagen: arrastrar y hacer zoom.
struct FramingEditor: View {
    @Environment(JournalStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Framing
    @State private var dragStart: CGPoint?
    let file: String
    let entryID: UUID
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    let onSave: (Framing) -> Void
    /// Marco con la proporción de la imagen, lo más grande que quepa en `maxFrame`.
    private let frameSize: CGSize

    private static let maxFrame = CGSize(width: 640, height: 480)

    init(
        file: String,
        framing: Framing,
        aspectRatio: CGFloat,
        entryID: UUID,
        title: LocalizedStringKey,
        message: LocalizedStringKey,
        onSave: @escaping (Framing) -> Void
    ) {
        _draft = State(initialValue: framing)
        self.file = file
        self.entryID = entryID
        self.title = title
        self.message = message
        self.onSave = onSave
        let width = min(Self.maxFrame.width, Self.maxFrame.height * aspectRatio)
        frameSize = CGSize(width: width, height: width / aspectRatio)
    }

    var body: some View {
        VStack(spacing: 18) {
            Text(title)
                .font(.title2.bold())
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)

            FramedImage(file: file, framing: draft, entryID: entryID)
                .frame(width: frameSize.width, height: frameSize.height)
                .clipShape(.rect(cornerRadius: 16))
                .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.separator) }
                .contentShape(.rect)
                .gesture(dragGesture)
                .gesture(MagnifyGesture().onChanged { value in
                    draft.zoom = clampedZoom(draft.zoom * (1 + (value.magnification - 1) * 0.08))
                })
                .onHover { inside in
                    if inside { NSCursor.openHand.push() } else { NSCursor.pop() }
                }

            HStack(spacing: 10) {
                Image(systemName: "minus.magnifyingglass")
                Slider(value: $draft.zoom, in: Framing.zoomRange)
                Image(systemName: "plus.magnifyingglass")
                Button("Centrar") { draft = Framing() }
            }
            .frame(width: Self.maxFrame.width)

            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Listo") {
                    onSave(draft)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.glassProminent)
            }
            .frame(width: Self.maxFrame.width)
        }
        .padding(28)
    }

    private var dragGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                guard let image = store.image(file, in: entryID) else { return }
                let start = dragStart ?? CGPoint(x: draft.offsetX, y: draft.offsetY)
                dragStart = start
                let layout = CoverLayout(image: image.size, frame: frameSize, zoom: draft.zoom)
                let offset = layout.offset(from: start, drag: value.translation)
                draft.offsetX = offset.x
                draft.offsetY = offset.y
            }
            .onEnded { _ in dragStart = nil }
    }

    private func clampedZoom(_ zoom: Double) -> Double {
        min(Framing.zoomRange.upperBound, max(Framing.zoomRange.lowerBound, zoom))
    }
}

/// Pinta una imagen del diario decodificándola en segundo plano; mientras llega, `content` recibe `nil`.
struct StoredImage<Content: View>: View {
    @Environment(JournalStore.self) private var store
    let file: String
    let entryID: UUID
    var maxPixel = JournalStore.pagePixels
    @ViewBuilder let content: (NSImage?) -> Content
    @State private var image: NSImage?

    var body: some View {
        content(image ?? store.cachedImage(file, in: entryID, maxPixel: maxPixel))
            .task(id: file) { image = await store.loadImage(file, in: entryID, maxPixel: maxPixel) }
    }
}

extension View {
    /// Con `isEnabled`, un doble clic copia la imagen original (sin recortar) al portapapeles.
    func copyOnDoubleClick(file: String, entryID: UUID, isEnabled: Bool) -> some View {
        modifier(CopyOnDoubleClick(file: file, entryID: entryID, isEnabled: isEnabled))
    }
}

private struct CopyOnDoubleClick: ViewModifier {
    @Environment(JournalStore.self) private var store
    let file: String
    let entryID: UUID
    let isEnabled: Bool
    @State private var didCopy = false

    func body(content: Content) -> some View {
        content
            .gesture(TapGesture(count: 2).onEnded(copy), isEnabled: isEnabled)
            .overlay {
                if didCopy {
                    Label("Imagen copiada", systemImage: "checkmark")
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .glassEffect()
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: didCopy)
            .task(id: didCopy) {
                guard didCopy else { return }
                try? await Task.sleep(for: .seconds(1.2))
                didCopy = false
            }
    }

    private func copy() {
        guard let image = NSImage(contentsOf: store.folder(for: entryID).appending(path: file)) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
        didCopy = true
    }
}
