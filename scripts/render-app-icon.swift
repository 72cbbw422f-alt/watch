import AppKit
import Foundation

// The approved, text-free 3D app icon is the source of truth.
// Keep it separate from the in-app logo/wordmark.
let source = URL(fileURLWithPath: "App/Assets.xcassets/AppIcon.appiconset/WatchlistAppIcon.PNG")
let destination = URL(fileURLWithPath: "App/Assets.xcassets/AppIcon.appiconset/AppIcon.png")

guard let image = NSImage(contentsOf: source) else {
    fatalError("Could not load approved Watchlist app icon at \(source.path)")
}

let targetSize = NSSize(width: 1024, height: 1024)
let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: 1024,
    pixelsHigh: 1024,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)

guard let bitmap else {
    fatalError("Could not allocate 1024x1024 bitmap")
}

NSGraphicsContext.saveGraphicsState()
guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
    NSGraphicsContext.restoreGraphicsState()
    fatalError("Could not create bitmap graphics context")
}
NSGraphicsContext.current = context
context.imageInterpolation = .high
image.draw(in: CGRect(origin: .zero, size: targetSize),
           from: .zero,
           operation: .copy,
           fraction: 1.0)
context.flushGraphics()
NSGraphicsContext.restoreGraphicsState()

guard let png = bitmap.representation(using: NSBitmapImageRep.FileType.png, properties: [:]) else {
    fatalError("Could not encode Watchlist app icon PNG")
}

try FileManager.default.createDirectory(
    at: destination.deletingLastPathComponent(),
    withIntermediateDirectories: true
)
try png.write(to: destination, options: NSData.WritingOptions.atomic)
print("Generated 1024x1024 text-free Watchlist app icon from the approved PNG at \(destination.path)")
