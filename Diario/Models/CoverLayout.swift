import CoreGraphics

/// Geometría de una imagen encuadrada (la portada o una de la página): cómo de grande
/// se pinta dentro del marco y cuánto se puede desplazar en cada eje sin dejar huecos.
struct CoverLayout {
    let imageSize: CGSize
    let overflow: CGSize

    init(image: CGSize, frame: CGSize, zoom: Double) {
        guard image.width > 0, image.height > 0 else {
            imageSize = frame
            overflow = .zero
            return
        }
        let scale = max(frame.width / image.width, frame.height / image.height) * zoom
        imageSize = CGSize(width: image.width * scale, height: image.height * scale)
        overflow = CGSize(
            width: max(0, (imageSize.width - frame.width) / 2),
            height: max(0, (imageSize.height - frame.height) / 2)
        )
    }

    func translation(for framing: Framing) -> CGSize {
        CGSize(width: framing.offsetX * overflow.width, height: framing.offsetY * overflow.height)
    }

    /// Desplazamiento normalizado resultante de arrastrar la imagen `drag` puntos.
    func offset(from start: CGPoint, drag: CGSize) -> CGPoint {
        CGPoint(
            x: Self.normalized(start.x, delta: drag.width, overflow: overflow.width),
            y: Self.normalized(start.y, delta: drag.height, overflow: overflow.height)
        )
    }

    private static func normalized(_ start: Double, delta: Double, overflow: Double) -> Double {
        guard overflow > 0 else { return 0 }
        return min(1, max(-1, start + delta / overflow))
    }
}
