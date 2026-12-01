import SwiftUI

/// Pinta una portada con su encuadre. El contenedor decide el tamaño.
struct CoverView: View {
    let cover: Cover
    let entryID: UUID
    var maxPixel = JournalStore.pagePixels

    var body: some View {
        GeometryReader { proxy in
            StoredImage(file: cover.file, entryID: entryID, maxPixel: maxPixel) { image in
                if let image {
                    let layout = CoverLayout(image: image.size, frame: proxy.size, zoom: cover.zoom)
                    Image(nsImage: image)
                        .resizable()
                        .frame(width: layout.imageSize.width, height: layout.imageSize.height)
                        .offset(layout.translation(for: cover))
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                } else {
                    Rectangle().fill(.quaternary)
                }
            }
        }
    }
}

/// Hoja para elegir el encuadre exacto de la portada: arrastrar y hacer zoom.
struct CoverEditor: View {
    @Environment(JournalStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Cover
    @State private var dragStart: CGPoint?
    let entryID: UUID
    let onSave: (Cover) -> Void

    private static let frameSize = CGSize(width: 640, height: 640 / Cover.aspectRatio)

    init(cover: Cover, entryID: UUID, onSave: @escaping (Cover) -> Void) {
        _draft = State(initialValue: cover)
        self.entryID = entryID
        self.onSave = onSave
    }

    var body: some View {
        VStack(spacing: 18) {
            Text("Encuadra la portada")
                .font(.title2.bold())
            Text("Arrastra la imagen para moverla y usa el zoom. Así se verá en la página principal y en la entrada.")
                .font(.callout)
                .foregroundStyle(.secondary)

            CoverView(cover: draft, entryID: entryID)
                .frame(width: Self.frameSize.width, height: Self.frameSize.height)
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
                Slider(value: $draft.zoom, in: Cover.zoomRange)
                Image(systemName: "plus.magnifyingglass")
                Button("Centrar") {
                    draft.zoom = 1
                    draft.offsetX = 0
                    draft.offsetY = 0
                }
            }
            .frame(width: Self.frameSize.width)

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
            .frame(width: Self.frameSize.width)
        }
        .padding(28)
    }

    private var dragGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                guard let image = store.image(draft.file, in: entryID) else { return }
                let start = dragStart ?? CGPoint(x: draft.offsetX, y: draft.offsetY)
                dragStart = start
                let layout = CoverLayout(image: image.size, frame: Self.frameSize, zoom: draft.zoom)
                let offset = layout.offset(from: start, drag: value.translation)
                draft.offsetX = offset.x
                draft.offsetY = offset.y
            }
            .onEnded { _ in dragStart = nil }
    }

    private func clampedZoom(_ zoom: Double) -> Double {
        min(Cover.zoomRange.upperBound, max(Cover.zoomRange.lowerBound, zoom))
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
