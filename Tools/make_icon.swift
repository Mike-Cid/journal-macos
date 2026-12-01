// Dibuja el icono de Diario (un libro abierto con un lápiz) y genera el AppIcon.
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

/// Media página del libro: del lomo (x = 512) hacia fuera, con los bordes arqueados.
func page(mirrored: Bool, inset: CGFloat = 0, drop: CGFloat = 0) -> CGPath {
    let path = CGMutablePath()
    let outer: CGFloat = 214 - inset
    let top = inset - drop
    let bottom = -inset - drop
    path.move(to: CGPoint(x: 512, y: 664 + top))
    path.addCurve(to: CGPoint(x: outer, y: 690 + top), control1: CGPoint(x: 440, y: 716 + top), control2: CGPoint(x: 300, y: 712 + top))
    path.addLine(to: CGPoint(x: outer, y: 372 + bottom))
    path.addCurve(to: CGPoint(x: 512, y: 346 + bottom), control1: CGPoint(x: 300, y: 394 + bottom), control2: CGPoint(x: 440, y: 398 + bottom))
    path.closeSubpath()
    guard mirrored else { return path }
    var flip = CGAffineTransform(translationX: canvas, y: 0).scaledBy(x: -1, y: 1)
    return path.copy(using: &flip)!
}

func draw(in context: CGContext) {
    // Fondo: la forma estándar de los iconos de macOS con un degradado añil.
    let plate = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    context.saveGState()
    shadow(context, y: -8, blur: 18, color(0x000000, 0.28))
    context.addPath(plate)
    context.setFillColor(color(0x3A2BB5))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(plate)
    context.clip()
    context.drawLinearGradient(gradient([(0x8E7BFF, 0), (0x5B44E8, 0.45), (0x2A1B8F, 1)]), start: CGPoint(x: 240, y: 924), end: CGPoint(x: 780, y: 100), options: [])
    context.drawRadialGradient(
        CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [color(0xFFFFFF, 0.32), color(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!,
        startCenter: CGPoint(x: 330, y: 860), startRadius: 0, endCenter: CGPoint(x: 330, y: 860), endRadius: 560, options: []
    )

    // Tapas del libro, asomando por debajo de las páginas.
    context.saveGState()
    shadow(context, y: -22, blur: 46, color(0x120A4A, 0.55))
    for mirrored in [false, true] {
        context.addPath(page(mirrored: mirrored, inset: 20, drop: 16))
    }
    context.setFillColor(color(0x1B1464))
    context.fillPath()
    context.restoreGState()

    // Páginas, más oscuras hacia el lomo.
    for mirrored in [false, true] {
        context.saveGState()
        context.addPath(page(mirrored: mirrored))
        context.clip()
        let outerX: CGFloat = mirrored ? 810 : 214
        context.drawLinearGradient(gradient([(0xFFFDF7, 0), (0xFBF3E4, 0.72), (0xDCCBB0, 1)]), start: CGPoint(x: outerX, y: 0), end: CGPoint(x: 512, y: 0), options: [])
        context.restoreGState()
    }

    // Renglones escritos; la página derecha queda a medias, donde escribe el lápiz.
    context.setLineCap(.round)
    context.setLineWidth(15)
    context.setStrokeColor(color(0xB9A78C, 0.85))
    let left: [(CGFloat, CGFloat)] = [(620, 212), (572, 196), (524, 208), (476, 150), (428, 200)]
    for (y, length) in left {
        context.move(to: CGPoint(x: 262, y: y))
        context.addLine(to: CGPoint(x: 262 + length, y: y + 6))
    }
    let right: [(CGFloat, CGFloat)] = [(626, 206), (578, 118)]
    for (y, length) in right {
        context.move(to: CGPoint(x: 552, y: y))
        context.addLine(to: CGPoint(x: 552 + length, y: y - 6))
    }
    context.strokePath()

    // Marcapáginas.
    let ribbon = CGMutablePath()
    ribbon.addLines(between: [CGPoint(x: 494, y: 372), CGPoint(x: 530, y: 372), CGPoint(x: 530, y: 248), CGPoint(x: 512, y: 270), CGPoint(x: 494, y: 248)])
    ribbon.closeSubpath()
    context.addPath(ribbon)
    context.setFillColor(color(0xFF5D73))
    context.fillPath()

    drawPencil(in: context)
    context.restoreGState()
}

/// El lápiz se dibuja tumbado, con la punta en el origen, y se gira hasta su sitio.
func drawPencil(in context: CGContext) {
    let half: CGFloat = 35
    let tipLength: CGFloat = 92
    let bodyEnd: CGFloat = 346
    let ferruleEnd: CGFloat = 386
    let eraserEnd: CGFloat = 434

    context.saveGState()
    context.translateBy(x: 566, y: 470)
    context.rotate(by: 46 * .pi / 180)
    shadow(context, x: 10, y: -16, blur: 22, color(0x1A1030, 0.45))
    context.beginTransparencyLayer(auxiliaryInfo: nil)

    // Madera afilada y mina.
    let wood = CGMutablePath()
    wood.addLines(between: [CGPoint(x: 0, y: 0), CGPoint(x: tipLength, y: half), CGPoint(x: tipLength, y: -half)])
    wood.closeSubpath()
    context.addPath(wood)
    context.setFillColor(color(0xF6D9AE))
    context.fillPath()
    let lead = CGMutablePath()
    let leadLength: CGFloat = 30
    let leadHalf = half * leadLength / tipLength
    lead.addLines(between: [CGPoint(x: 0, y: 0), CGPoint(x: leadLength, y: leadHalf), CGPoint(x: leadLength, y: -leadHalf)])
    lead.closeSubpath()
    context.addPath(lead)
    context.setFillColor(color(0x2B2540))
    context.fillPath()

    // Cuerpo con tres caras.
    let faces: [(CGFloat, CGFloat, UInt32)] = [(half / 3, half, 0xFFD45C), (-half / 3, half / 3, 0xFFBE2E), (-half, -half / 3, 0xF59E0B)]
    for (bottom, top, hex) in faces {
        context.setFillColor(color(hex))
        context.fill(CGRect(x: tipLength, y: bottom, width: bodyEnd - tipLength, height: top - bottom))
    }

    // Virola y goma.
    context.setFillColor(color(0xD5DAE6))
    context.fill(CGRect(x: bodyEnd, y: -half, width: ferruleEnd - bodyEnd, height: half * 2))
    context.setFillColor(color(0xAEB5C7))
    for x in [bodyEnd + 10, bodyEnd + 24] {
        context.fill(CGRect(x: x, y: -half, width: 5, height: half * 2))
    }
    let eraser = CGMutablePath()
    eraser.move(to: CGPoint(x: ferruleEnd, y: -half))
    eraser.addLine(to: CGPoint(x: eraserEnd - 20, y: -half))
    eraser.addArc(tangent1End: CGPoint(x: eraserEnd, y: -half), tangent2End: CGPoint(x: eraserEnd, y: 0), radius: 20)
    eraser.addArc(tangent1End: CGPoint(x: eraserEnd, y: half), tangent2End: CGPoint(x: eraserEnd - 20, y: half), radius: 20)
    eraser.addLine(to: CGPoint(x: ferruleEnd, y: half))
    eraser.closeSubpath()
    context.addPath(eraser)
    context.setFillColor(color(0xFF7C93))
    context.fillPath()

    context.endTransparencyLayer()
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
