// Package PuTTY 0.85's unmodified Windows icon and its upstream SVG for macOS.
// Copyright and permission notice for the artwork: Licenses/PuTTY.txt.
import AppKit
import ImageIO

let base = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let output = base.appendingPathComponent(".build")
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
guard let ico = CGImageSourceCreateWithURL(base.appendingPathComponent("Resources/putty.ico") as CFURL, nil),
      let vector = NSImage(contentsOf: base.appendingPathComponent("Resources/putty.svg")) else {
    fatalError("PuTTY icon resources could not be opened.")
}
vector.cacheMode = .never

// Preserve the original small-size pixel artwork, using the SVG at larger sizes.
func png(size: Int) throws -> Data {
    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: size * 4, bitsPerPixel: 32),
          let graphics = NSGraphicsContext(bitmapImageRep: bitmap) else {throw CocoaError(.fileWriteUnknown)}
    let rect = NSRect(x: 0, y: 0, width: size, height: size)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = graphics
    graphics.cgContext.clear(rect)
    if size == 16 || size == 32 {
        // The official PuTTY Windows file has colour frames before monochrome.
        let frame = (0..<CGImageSourceGetCount(ico)).lazy
            .compactMap { CGImageSourceCreateImageAtIndex(ico, $0, nil) }
            .first { $0.width == size && $0.height == size }
        guard let frame else {fatalError("Missing PuTTY Windows icon frame.")}
        graphics.cgContext.interpolationQuality = .none
        graphics.cgContext.draw(frame, in: rect)
    } else {
        vector.draw(in: rect, from: .zero, operation: .copy, fraction: 1)
    }
    graphics.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()
    guard let data = bitmap.representation(using: .png, properties: [:]) else {throw CocoaError(.fileWriteUnknown)}
    return data
}

// Modern ICNS uses length-prefixed PNG records for both standard and Retina resolutions.
func record(_ type:String, _ data:Data) -> Data {
    var length = UInt32(data.count + 8).bigEndian
    return Data(type.utf8) + withUnsafeBytes(of: &length) { Data($0) } + data
}
var body = Data()
for (size, tags) in [(16,["icp4"]), (32,["icp5","ic11"]), (64,["ic12"]),
                     (128,["ic07"]), (256,["ic08","ic13"]), (512,["ic09","ic14"]), (1024,["ic10"])] {
    let image = try png(size:size)
    for tag in tags {body += record(tag, image)}
    if CommandLine.arguments.contains("--preview") {
        try image.write(to: output.appendingPathComponent("PuTTY-\(size).png"), options:.atomic)
    }
}
let icon = record("icns",body)
let target = output.appendingPathComponent("PuTTY.icns")
try icon.write(to:target,options:.atomic)
guard let decoded = NSImage(contentsOf:target),
      Set(decoded.representations.map { $0.pixelsWide }).isSuperset(of:[16,32,64,128,256,512,1024])
else { fatalError("The packaged macOS icon is incomplete.") }
print("PuTTY.icns verified (\(icon.count) bytes)")
