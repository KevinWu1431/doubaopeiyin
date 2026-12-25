// Build-time macOS icon layout. The editor uses the original artwork directly.
import AppKit
import QuartzCore

guard CommandLine.arguments.count == 3,
      let image = NSImage(contentsOfFile: CommandLine.arguments[1]),
      let artwork = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
      let canvas = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024,
                                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                    isPlanar: false, colorSpaceName: .deviceRGB,
                                    bytesPerRow: 0, bitsPerPixel: 0),
      let graphics = NSGraphicsContext(bitmapImageRep: canvas) else {
    fatalError("Cannot load the icon artwork or create its canvas")
}

// Keep the standard 100 px transparent margin so macOS recognizes the tile
// and does not shrink it onto a second, gray background.
let tile = CALayer()
tile.bounds = CGRect(x: 0, y: 0, width: 824, height: 824)
tile.cornerCurve = .continuous
tile.cornerRadius = 185
tile.backgroundColor = NSColor.white.cgColor
tile.masksToBounds = true
// Center the blue disc, allowing for the extra space to the right of the mic.
let portrait = CALayer()
portrait.frame = CGRect(x: 10, y: -8, width: 840, height: 840)
portrait.contents = artwork
tile.addSublayer(portrait)
let context = graphics.cgContext
context.clear(CGRect(x: 0, y: 0, width: 1024, height: 1024))
context.translateBy(x: 100, y: 100)
tile.render(in: context)

guard let data = canvas.representation(using: .png, properties: [:]) else {
    fatalError("Cannot encode the application icon")
}
try data.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
