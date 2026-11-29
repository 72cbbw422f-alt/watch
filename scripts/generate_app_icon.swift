import AppKit
import CoreGraphics

let size = 1024
let colorSpace = CGColorSpaceCreateDeviceRGB()
guard let context = CGContext(
    data: nil,
    width: size,
    height: size,
    bitsPerComponent: 8,
    bytesPerRow: size * 4,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else { fatalError("Could not create icon context") }

let bounds = CGRect(x: 0, y: 0, width: size, height: size)
context.setFillColor(CGColor(red: 0.035, green: 0.039, blue: 0.047, alpha: 1))
context.fill(bounds)

let center = CGPoint(x: 512, y: 512)
let colors = [
    CGColor(red: 0.15, green: 0.13, blue: 0.11, alpha: 1),
    CGColor(red: 0.035, green: 0.039, blue: 0.047, alpha: 1)
] as CFArray
let locations: [CGFloat] = [0, 1]
let backgroundGradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: locations)!
context.drawRadialGradient(backgroundGradient, startCenter: center, startRadius: 30, endCenter: center, endRadius: 720, options: [.drawsAfterEndLocation])

// A substantial, rounded film frame with an open center.
let outer = CGPath(roundedRect: CGRect(x: 178, y: 205, width: 668, height: 614), cornerWidth: 112, cornerHeight: 112, transform: nil)
let inner = CGPath(roundedRect: CGRect(x: 314, y: 294, width: 396, height: 436), cornerWidth: 76, cornerHeight: 76, transform: nil)
let frame = CGMutablePath()
frame.addPath(outer)
frame.addPath(inner)
for y: CGFloat in [286, 421, 556, 691] {
    frame.addPath(CGPath(roundedRect: CGRect(x: 212, y: y, width: 60, height: 58), cornerWidth: 18, cornerHeight: 18, transform: nil))
    frame.addPath(CGPath(roundedRect: CGRect(x: 752, y: y, width: 60, height: 58), cornerWidth: 18, cornerHeight: 18, transform: nil))
}
context.saveGState()
context.addPath(frame)
context.setFillColor(CGColor(red: 0.82, green: 0.59, blue: 0.39, alpha: 1))
context.setStrokeColor(CGColor(red: 1, green: 0.83, blue: 0.65, alpha: 0.75))
context.setLineWidth(3)
context.drawPath(using: .eoFillStroke)
context.restoreGState()

// Warm metallic play mark.
let play = CGMutablePath()
play.move(to: CGPoint(x: 428, y: 369))
play.addLine(to: CGPoint(x: 428, y: 655))
play.addQuadCurve(to: CGPoint(x: 653, y: 512), control: CGPoint(x: 672, y: 512))
play.addQuadCurve(to: CGPoint(x: 428, y: 369), control: CGPoint(x: 672, y: 512))
play.closeSubpath()
context.saveGState()
context.addPath(play)
context.clip()
let playColors = [
    CGColor(red: 1, green: 0.76, blue: 0.49, alpha: 1),
    CGColor(red: 0.82, green: 0.43, blue: 0.18, alpha: 1)
] as CFArray
let playGradient = CGGradient(colorsSpace: colorSpace, colors: playColors, locations: [0, 1])!
context.drawLinearGradient(playGradient, start: CGPoint(x: 0, y: 760), end: CGPoint(x: 0, y: 300), options: [])
context.restoreGState()

guard let image = context.makeImage() else { fatalError("Could not render icon") }
let bitmap = NSBitmapImageRep(cgImage: image)
guard let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("Could not encode icon") }
let output = URL(fileURLWithPath: "App/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
try png.write(to: output)
print("Generated Watchlist AppIcon.png")
