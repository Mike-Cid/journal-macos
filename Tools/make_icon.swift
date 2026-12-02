// Dibuja el icono de Diario y genera el AppIcon: una «D» hecha de una cinta de marcapáginas
// y un sol, dos piezas de cristal de color que se mezclan donde se cruzan.
// Uso: swift Tools/make_icon.swift Diario/Assets.xcassets/AppIcon.appiconset
import AppKit

let canvas: CGFloat = 1024
/// Las sombras se miden en píxeles reales, así que hay que escalarlas con el tamaño del icono.
var pixelScale: CGFloat = 1

func shadow(_ context: CGContext, x: CGFloat = 0, y: CGFloat, blur: CGFloat, _ shade: CGColor) {
    context.setShadow(offset: CGSize(width: x * pixelScale, height: y * pixelScale), blur: blur * pixelScale, color: shade)
}

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func gradient(_ stops: [(UInt32, CGFloat)]) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: stops.map { color($0.0) } as CFArray, locations: stops.map(\.1))!
}

let top: CGFloat = 774
let bottom: CGFloat = 250
let ribbonLeft: CGFloat = 336
let ribbonRight: CGFloat = 486

/// La uve de la punta de la cinta, que también recorta el sol.
let notch: CGPath = {
    let path = CGMutablePath()
    path.addLines(between: [
        CGPoint(x: ribbonLeft, y: bottom),
        CGPoint(x: (ribbonLeft + ribbonRight) / 2, y: bottom + 74),
        CGPoint(x: ribbonRight, y: bottom),
    ])
    path.closeSubpath()
    return path
}()

/// El palo de la «D»: una cinta de marcapáginas con la punta en uve.
let ribbon: CGPath = {
    let radius: CGFloat = 52
    let path = CGMutablePath()
    path.move(to: CGPoint(x: ribbonLeft, y: bottom))
    path.addArc(tangent1End: CGPoint(x: ribbonLeft, y: top), tangent2End: CGPoint(x: ribbonRight, y: top), radius: radius)
    path.addArc(tangent1End: CGPoint(x: ribbonRight, y: top), tangent2End: CGPoint(x: ribbonRight, y: bottom), radius: radius)
    path.addLine(to: CGPoint(x: ribbonRight, y: bottom))
    path.addLine(to: CGPoint(x: (ribbonLeft + ribbonRight) / 2, y: bottom + 74))
    path.closeSubpath()
    return path
}()

/// La curva de la panza de la «D»: medio sol que sale del marcapáginas.
let sunArc: CGPath = {
    let path = CGMutablePath()
    path.addArc(center: CGPoint(x: 426, y: (top + bottom) / 2), radius: (top - bottom) / 2, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: false)
    return path
}()

let sun: CGPath = {
    let path = sunArc.mutableCopy()!
    path.closeSubpath()
    return path
}()

/// Recorta lo que se pinte después para que no entre en la uve de la cinta.
func clipOutNotch(_ context: CGContext) {
    context.addRect(CGRect(x: 0, y: 0, width: canvas, height: canvas))
    context.addPath(notch)
    context.clip(using: .evenOdd)
}

/// Rellena `path` con un degradado vertical, de arriba abajo.
func fill(_ path: CGPath, _ shading: CGGradient, in context: CGContext) {
    context.saveGState()
    context.addPath(path)
    context.clip()
    context.drawLinearGradient(shading, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: bottom), options: [])
    context.restoreGState()
}

/// Brillo fino por dentro del borde `edge` de `shape`, como el canto de una pieza de cristal.
func rim(_ shape: CGPath, edge: CGPath? = nil, in context: CGContext) {
    context.saveGState()
    context.addPath(shape)
    context.clip()
    context.addPath(edge ?? shape)
    context.setLineWidth(9)
    context.setStrokeColor(color(0xFFFFFF, 0.32))
    context.strokePath()
    context.restoreGState()
}

func draw(in context: CGContext) {
    // Fondo: la forma estándar de los iconos de macOS, en tinta oscura.
    let plate = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    context.saveGState()
    shadow(context, y: -8, blur: 18, color(0x000000, 0.3))
    context.addPath(plate)
    context.setFillColor(color(0x1C1B30))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(plate)
    context.clip()
    context.drawLinearGradient(gradient([(0x2E2B4D, 0), (0x141324, 1)]), start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 100), options: [])

    // Resplandor de color bajo cada pieza.
    for (path, glow) in [(ribbon, 0x6A5BFF), (sun, 0xFF6A7E)] as [(CGPath, UInt32)] {
        context.saveGState()
        clipOutNotch(context)
        shadow(context, y: -6, blur: 70, color(glow, 0.55))
        context.addPath(path)
        context.setFillColor(color(glow, 0.9))
        context.fillPath()
        context.restoreGState()
    }

    fill(ribbon, gradient([(0xA88BFF, 0), (0x6D5CFF, 0.55), (0x3F63F5, 1)]), in: context)
    context.saveGState()
    clipOutNotch(context)
    fill(sun, gradient([(0xFFC58F, 0), (0xFF8A7A, 0.5), (0xFF4F7B, 1)]), in: context)
    context.restoreGState()

    // Donde el sol pasa por encima de la cinta, los dos colores se mezclan.
    context.saveGState()
    context.addPath(ribbon)
    context.clip()
    fill(sun, gradient([(0xF07BFF, 0), (0xC64BFF, 0.5), (0x8A3CF0, 1)]), in: context)
    context.restoreGState()

    rim(ribbon, in: context)
    rim(sun, edge: sunArc, in: context)
    context.restoreGState()
}

func render(size: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    let context = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    pixelScale = CGFloat(size) / canvas
    context.scaleBy(x: pixelScale, y: pixelScale)
    draw(in: context)
    return rep.representation(using: .png, properties: [:])!
}

let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? ".")
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
var images: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try render(size: points * scale).write(to: output.appending(path: name))
        images.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": name])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys]).write(to: output.appending(path: "Contents.json"))
print("Icono generado en \(output.path)")
