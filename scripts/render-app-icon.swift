import AppKit
import Foundation

let source = URL(fileURLWithPath: "Brand/AppIcon/Watchlist-AppIcon-Source.svg")
let destination = URL(fileURLWithPath: "App/Assets.xcassets/AppIcon.appiconset/AppIcon.png")

guard let image = NSImage(contentsOf: source) else {
    fatalError("Could not load Watchlist app icon SVG at \(source.path)")
}

var proposedRect = CGRect(origin: .zero, size: NSSize(width: 1024, height: 1024))
guard let cgImage = image.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil) else {
    fatalError("Could not rasterize Watchlist app icon SVG")
}

let bitmap = NSBitmapImageRep(
    cgImage: cgImage,
    pixelsWide: 1024,
    pixelsHigh: 1024
)
bitmap.size = NSSize(width: 1024, height: 1024)

guard let png = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("Could not encode Watchlist app icon PNG")
}

try FileManager.default.createDirectory(
    at: destination.deletingLastPathComponent(),
    withIntermediateDirectories: true
)
try png.write(to: destination, options: .atomic)
print("Generated 1024x1024 Watchlist app icon at \(destination.path)")
