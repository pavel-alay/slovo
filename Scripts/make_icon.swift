// Draws the 1024×1024 app icon master: amber "Sł" on a graphite squircle (icon concept 1, chosen 2026-12-02).
//   swift Scripts/make_icon.swift Assets/AppIcon.png
import AppKit
import CoreText

let output = CommandLine.arguments.dropFirst().first ?? "Assets/AppIcon.png"
let size = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { fatalError("no context") }

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func verticalGradient(_ top: UInt32, _ bottom: UInt32, from minY: CGFloat, to maxY: CGFloat) {
    let gradient = CGGradient(colorsSpace: space, colors: [color(top), color(bottom)] as CFArray, locations: [0, 1])!
    context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: maxY), end: CGPoint(x: 0, y: minY), options: [])
}

// The macOS icon grid: an 824-point body inset 100 points, corner radius 185.
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let squircle = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -14), blur: 32, color: color(0x000000, 0.35))
context.addPath(squircle)
context.setFillColor(color(0x2E2A27))
context.fillPath()
context.restoreGState()

context.saveGState()
context.addPath(squircle)
context.clip()
verticalGradient(0x3B3734, 0x211E1C, from: body.minY, to: body.maxY)
context.restoreGState()

// "Sł" in SF Pro Rounded Heavy, filled with the amber gradient through a glyph clip.
let base = NSFont.systemFont(ofSize: 430, weight: .heavy)
let font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 430) } ?? base
let text = NSAttributedString(string: "Sł", attributes: [.font: font, .kern: -12])
let line = CTLineCreateWithAttributedString(text)
let width = CTLineGetTypographicBounds(line, nil, nil, nil)
let baseline: CGFloat = 1024 - 650
context.saveGState()
context.textPosition = CGPoint(x: (CGFloat(size) - CGFloat(width)) / 2, y: baseline)
context.setTextDrawingMode(.clip)
CTLineDraw(line, context)
verticalGradient(0xF7BB5C, 0xE08F2A, from: baseline - 20, to: baseline + 330)
context.restoreGState()

let url = URL(fileURLWithPath: output)
try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
guard let image = context.makeImage(),
      let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { fatalError("no image") }
CGImageDestinationAddImage(destination, image, nil)
guard CGImageDestinationFinalize(destination) else { fatalError("could not write \(output)") }
print("ICON_MASTER: \(output)")
