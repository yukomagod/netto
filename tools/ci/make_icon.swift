// Рисует значки Netto 1024×1024 для каждого цвета оформления: тёмный фон, кольцо (цвет акцента →
// янтарный → оранжевый) и ₪. Пишет и PNG, и Contents.json каждого набора, чтобы iOS могла
// сменить значок под цвет (setAlternateIconName).
// Запуск в CI: swift tools/ci/make_icon.swift App/Assets.xcassets
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

let catalog = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "App/Assets.xcassets"

/// Имя набора и цвет основной дуги. Синий — основной значок AppIcon.
let variants: [(String, UInt32)] = [
    ("AppIcon", 0x3B82F6),
    ("AppIcon-Green", 0x16A34A),
    ("AppIcon-Purple", 0x8B5CF6),
    ("AppIcon-Orange", 0xF97316),
    ("AppIcon-Pink", 0xEC4899),
    ("AppIcon-Teal", 0x14B8A6),
    ("AppIcon-Red", 0xEF4444),
    ("AppIcon-Graphite", 0x64748B)
]

func rgb(_ hex: UInt32) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

func drawIcon(accent: UInt32, to output: URL) {
    let size = 1024
    let space = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                              space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
        fatalError("no context")
    }
    ctx.setFillColor(rgb(0x0F172A))
    ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))

    let center = CGPoint(x: 512, y: 512)
    let radius: CGFloat = 330
    ctx.setLineWidth(104)
    ctx.setStrokeColor(rgb(0x1E293B))
    ctx.addArc(center: center, radius: radius, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
    ctx.strokePath()

    func arc(_ from: CGFloat, _ to: CGFloat, _ color: UInt32) {
        ctx.setStrokeColor(rgb(color))
        ctx.setLineCap(.butt)
        ctx.addArc(center: center, radius: radius, startAngle: .pi / 2 - from * 2 * .pi,
                   endAngle: .pi / 2 - to * 2 * .pi, clockwise: true)
        ctx.strokePath()
    }
    arc(0, 0.6, accent)
    arc(0.605, 0.85, 0xF59E0B)
    arc(0.855, 0.995, 0xEA580C)

    let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 360, nil)
    let attributes: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): rgb(0xFFFFFF)
    ]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: "₪", attributes: attributes))
    let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    ctx.textPosition = CGPoint(x: 512 - bounds.width / 2 - bounds.minX, y: 512 - bounds.height / 2 - bounds.minY)
    CTLineDraw(line, ctx)

    guard let image = ctx.makeImage(),
          let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        fatalError("no image")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("write failed") }
}

let contents = """
{
  "images" : [
    { "filename" : "AppIcon.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}

"""

for (name, accent) in variants {
    let folder = URL(fileURLWithPath: catalog).appendingPathComponent("\(name).appiconset", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try contents.write(to: folder.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
    drawIcon(accent: accent, to: folder.appendingPathComponent("AppIcon.png"))
    print("icon written: \(name)")
}
