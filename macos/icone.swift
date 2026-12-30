// Desenha o ícone escolhido pelo dono: três ondas brancas sobre azul, uma por agente, uma na frente.
// Uso: swift icone.swift saida.png
import AppKit
func c(_ h: UInt32) -> NSColor { NSColor(srgbRed: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255, alpha: 1) }
func onda(_ dy: CGFloat, _ esc: CGFloat) -> CGPath {
    let p = CGMutablePath()
    func q(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: 512 + (x - 512) * esc, y: y + dy) }
    p.move(to: q(232, 512))
    p.addCurve(to: q(372, 512), control1: q(276, 612), control2: q(328, 612))
    p.addCurve(to: q(512, 512), control1: q(416, 412), control2: q(468, 412))
    p.addCurve(to: q(652, 512), control1: q(556, 612), control2: q(608, 612))
    p.addCurve(to: q(792, 512), control1: q(696, 412), control2: q(748, 412))
    return p
}
let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
let x = NSGraphicsContext.current!.cgContext
x.addPath(CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil))
x.clip()
x.drawLinearGradient(CGGradient(colorsSpace: nil, colors: [c(0x2A8BFF).cgColor, c(0x0047D6).cgColor] as CFArray, locations: nil)!, start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 100), options: [])
x.setLineCap(.round)
x.setLineJoin(.round)
for (dy, esc, largura, alfa) in [(190.0, 0.62, 58.0, 0.45), (-190.0, 0.62, 58.0, 0.45), (0.0, 1.0, 92.0, 1.0)] {
    x.addPath(onda(dy, esc))
    x.setLineWidth(largura)
    x.setStrokeColor(NSColor.white.withAlphaComponent(alfa).cgColor)
    x.strokePath()
}
try! r.representation(using: .png, properties: [:])!.write(to: URL(filePath: CommandLine.arguments[1]))
