import SwiftUI

/// Una imagen de la entrada en grande sobre toda la ventana. Se amplía pellizcando, con doble clic
/// (en el punto pulsado) o con los botones, y ampliada se mueve arrastrando o con dos dedos en el trackpad.
/// Las flechas pasan de imagen; Esc, la ✕ o un clic fuera de la imagen la cierran.
struct ImageViewer: View {
    @Environment(Session.self) private var session
    let viewing: ImageViewing
    @State private var scale: CGFloat = 1
    @State private var offset: CGSize = .zero
    /// Escala y desplazamiento al empezar el pellizco o el arrastre en curso.
    @State private var start: (scale: CGFloat, offset: CGSize)?

    /// Arriba, lo justo para los botones de la ventana; abajo, la barra del zoom; a los lados, las flechas.
    private static let margins = EdgeInsets(top: 28, leading: 56, bottom: 56, trailing: 56)
    private static let zoomRange: ClosedRange<CGFloat> = 1...8
    private static let zoomStep: CGFloat = 1.5
    /// Más resolución que en la página para que al ampliar no se vea borrosa.
    private static let maxPixel = 4096

    /// Dónde se pinta la imagen: el hueco disponible y su tamaño sin ampliar, encajada en él.
    private struct Stage {
        let area: CGSize
        let fitted: CGSize
    }

    private var file: String { viewing.files[viewing.index] }

    var body: some View {
        GeometryReader { proxy in
            let area = CGSize(
                width: max(proxy.size.width - Self.margins.leading - Self.margins.trailing, 1),
                height: max(proxy.size.height - Self.margins.top - Self.margins.bottom, 1)
            )
            StoredImage(file: file, entryID: viewing.entryID, maxPixel: Self.maxPixel) { image in
                let stage = image.map { image in
                    let ratio = min(area.width / image.size.width, area.height / image.size.height)
                    return Stage(area: area, fitted: CGSize(width: image.size.width * ratio, height: image.size.height * ratio))
                }
                ZStack {
                    Color.black.opacity(0.88)
                        .onTapGesture { close() }
                    if let image, let stage {
                        picture(image, on: stage)
                            .padding(Self.margins)
                    } else {
                        ProgressView()
                    }
                    controls(stage)
                }
            }
            // Al cambiar de imagen no se queda la anterior mientras carga la nueva.
            .id(file)
        }
        .background(WindowChromeHider())
        .ignoresSafeArea()
        // Fuera de lo que ignora los márgenes: así queda bajo la franja del título, que se queda
        // los clics para mover la ventana aunque no tenga barra.
        .overlay(alignment: .topTrailing) {
            Button("Cerrar", systemImage: "xmark") { close() }
                .keyboardShortcut(.cancelAction)
                .viewerButtonStyle()
        }
        .environment(\.colorScheme, .dark)
    }

    private func picture(_ image: NSImage, on stage: Stage) -> some View {
        Image(nsImage: image)
            .resizable()
            // Ampliada con el marco y no con `scaleEffect` para que las esquinas no se redondeen más al ampliar.
            .frame(width: stage.fitted.width * scale, height: stage.fitted.height * scale)
            .clipShape(.rect(cornerRadius: 12))
            .offset(offset)
            .frame(width: stage.area.width, height: stage.area.height)
            .contentShape(.rect)
            .gesture(taps(on: stage))
            .gesture(pan(on: stage), isEnabled: scale > 1)
            .simultaneousGesture(pinch(on: stage))
            .pointerStyle(scale > 1 ? .grabIdle : nil)
            .background(ScrollWheelReader { scroll(by: $0, on: stage) })
            .contextMenu { ImageActions(file: file, entryID: viewing.entryID) }
    }

    private func controls(_ stage: Stage?) -> some View {
        ZStack {
            // En la primera y en la última falta la flecha de ese lado: no se salta de una punta a la otra.
            HStack {
                if viewing.index > 0 {
                    Button("Imagen anterior", systemImage: "chevron.left") { go(by: -1) }
                        .keyboardShortcut(.leftArrow, modifiers: [])
                }
                Spacer()
                if viewing.index < viewing.files.count - 1 {
                    Button("Imagen siguiente", systemImage: "chevron.right") { go(by: 1) }
                        .keyboardShortcut(.rightArrow, modifiers: [])
                }
            }
            HStack(spacing: 12) {
                Button("Reducir", systemImage: "minus") { if let stage { zoom(by: 1 / Self.zoomStep, on: stage) } }
                    .keyboardShortcut("-", modifiers: .command)
                    .disabled(stage == nil || scale <= Self.zoomRange.lowerBound)
                Text(scale, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
                    .frame(minWidth: 48)
                Button("Ampliar", systemImage: "plus") { if let stage { zoom(by: Self.zoomStep, on: stage) } }
                    .keyboardShortcut("+", modifiers: .command)
                    .disabled(stage == nil || scale >= Self.zoomRange.upperBound)
                if viewing.files.count > 1 {
                    Text("\(viewing.index + 1) de \(viewing.files.count)")
                        .foregroundStyle(.secondary)
                        .padding(.leading, 6)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .glassEffect(.regular, in: .capsule)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .viewerButtonStyle()
    }

    private func taps(on stage: Stage) -> some Gesture {
        SpatialTapGesture(count: 2)
            .onEnded { value in
                withAnimation(.easeOut(duration: 0.25)) {
                    zoom(to: scale > 1 ? 1 : 2.5, at: value.location, on: stage, from: (scale, offset))
                }
            }
            .exclusively(before: SpatialTapGesture().onEnded { value in
                let center = CGPoint(x: stage.area.width / 2 + offset.width, y: stage.area.height / 2 + offset.height)
                let size = CGSize(width: stage.fitted.width * scale, height: stage.fitted.height * scale)
                let frame = CGRect(origin: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2), size: size)
                if !frame.contains(value.location) { close() }
            })
    }

    private func pinch(on stage: Stage) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let origin = start ?? (scale, offset)
                start = origin
                zoom(to: origin.scale * value.magnification, at: value.startLocation, on: stage, from: origin)
            }
            .onEnded { _ in start = nil }
    }

    private func pan(on stage: Stage) -> some Gesture {
        DragGesture()
            .onChanged { value in
                let origin = start ?? (scale, offset)
                start = origin
                offset = clamped(
                    CGSize(width: origin.offset.width + value.translation.width, height: origin.offset.height + value.translation.height),
                    on: stage
                )
            }
            .onEnded { _ in start = nil }
    }

    /// Amplía o reduce desde el centro, con los botones.
    private func zoom(by factor: CGFloat, on stage: Stage) {
        withAnimation(.easeOut(duration: 0.2)) {
            let center = CGPoint(x: stage.area.width / 2, y: stage.area.height / 2)
            zoom(to: scale * factor, at: center, on: stage, from: (scale, offset))
        }
    }

    /// Cambia la escala dejando quieto bajo el puntero el punto de la imagen que había en `location`.
    private func zoom(to newScale: CGFloat, at location: CGPoint, on stage: Stage, from origin: (scale: CGFloat, offset: CGSize)) {
        let pointer = CGSize(width: location.x - stage.area.width / 2, height: location.y - stage.area.height / 2)
        // El punto de la imagen sin ampliar, contado desde su centro.
        let point = CGSize(
            width: (pointer.width - origin.offset.width) / origin.scale,
            height: (pointer.height - origin.offset.height) / origin.scale
        )
        scale = min(max(newScale, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        offset = clamped(CGSize(width: pointer.width - point.width * scale, height: pointer.height - point.height * scale), on: stage)
    }

    /// Lo justo para que la imagen ampliada no se salga dejando hueco: sin ampliar, siempre centrada.
    private func clamped(_ offset: CGSize, on stage: Stage) -> CGSize {
        let limit = CGSize(
            width: max(0, (stage.fitted.width * scale - stage.area.width) / 2),
            height: max(0, (stage.fitted.height * scale - stage.area.height) / 2)
        )
        return CGSize(
            width: min(max(offset.width, -limit.width), limit.width),
            height: min(max(offset.height, -limit.height), limit.height)
        )
    }

    /// Ampliada, la imagen se mueve con los dedos en el trackpad (o con la rueda del ratón).
    private func scroll(by delta: CGSize, on stage: Stage) {
        guard scale > 1 else { return }
        offset = clamped(CGSize(width: offset.width + delta.width, height: offset.height + delta.height), on: stage)
    }

    private func go(by step: Int) {
        // Del estado vivo y no de `viewing`: el atajo de teclado de una flecha recién aparecida guarda uno viejo.
        guard let current = session.viewingImage else { return }
        session.viewingImage?.index = min(max(current.index + step, 0), current.files.count - 1)
        scale = 1
        offset = .zero
    }

    private func close() {
        session.viewingImage = nil
    }
}

/// Mientras el visor está en la ventana, esconde su barra de herramientas (barra lateral, volver, editar,
/// compartir, borrar…) y el título de la entrada; al cerrarlo los devuelve como estaban.
/// Con `.toolbar(.hidden, for: .windowToolbar)` de SwiftUI los botones seguían ahí.
private struct WindowChromeHider: NSViewRepresentable {
    func makeNSView(context: Context) -> HiderView { HiderView() }

    func updateNSView(_ view: HiderView, context: Context) {}

    final class HiderView: NSView {
        private weak var hiddenWindow: NSWindow?
        private var previousTitle = NSWindow.TitleVisibility.visible
        private var previousToolbar = true

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            hiddenWindow?.titleVisibility = previousTitle
            hiddenWindow?.toolbar?.isVisible = previousToolbar
            hiddenWindow = newWindow
            if let newWindow {
                previousTitle = newWindow.titleVisibility
                previousToolbar = newWindow.toolbar?.isVisible ?? true
                newWindow.titleVisibility = .hidden
                newWindow.toolbar?.isVisible = false
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// Recibe el desplazamiento con dos dedos o con la rueda en su ventana y se lo queda,
/// para que no se mueva la entrada que hay debajo del visor.
private struct ScrollWheelReader: NSViewRepresentable {
    let onScroll: (CGSize) -> Void

    func makeNSView(context: Context) -> MonitorView { MonitorView() }

    func updateNSView(_ view: MonitorView, context: Context) {
        view.onScroll = onScroll
    }

    static func dismantleNSView(_ view: MonitorView, coordinator: ()) {
        view.stop()
    }

    final class MonitorView: NSView {
        var onScroll: (CGSize) -> Void = { _ in }
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, event.window === window else { return event }
                // La rueda del ratón cuenta en líneas; el trackpad, en puntos.
                let factor: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 10
                onScroll(CGSize(width: event.scrollingDeltaX * factor, height: event.scrollingDeltaY * factor))
                return nil
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        /// Solo escucha: los clics y gestos siguen llegando a la imagen.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

private extension View {
    /// Botones redondos de cristal del visor, separados del borde.
    func viewerButtonStyle() -> some View {
        labelStyle(.iconOnly)
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .controlSize(.large)
            .padding(10)
    }
}

extension View {
    /// Al leer: un doble clic abre la imagen en grande y un solo clic recuerda cómo hacerlo.
    func opensOnDoubleClick(isEnabled: Bool, open: @escaping () -> Void) -> some View {
        modifier(DoubleClickToOpen(isEnabled: isEnabled, open: open))
    }
}

private struct DoubleClickToOpen: ViewModifier {
    let isEnabled: Bool
    let open: () -> Void
    @State private var showsHint = false

    func body(content: Content) -> some View {
        content
            // El clic simple espera a descartar el doble, así que el aviso no sale al abrir la imagen.
            .gesture(
                TapGesture(count: 2).onEnded { open() }
                    .exclusively(before: TapGesture().onEnded { withAnimation { showsHint = true } }),
                isEnabled: isEnabled
            )
            .overlay(alignment: .bottom) {
                if showsHint {
                    Text("Haz doble clic para verla en grande")
                        .font(.callout.weight(.medium))
                        .fixedSize()
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .glassEffect(.regular, in: .capsule)
                        .padding(10)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .task(id: showsHint) {
                guard showsHint else { return }
                try? await Task.sleep(for: .seconds(2))
                withAnimation { showsHint = false }
            }
    }
}
