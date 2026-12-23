// Run from the project root: /usr/bin/swift -module-cache-path .build/IconModuleCache Tools/icon.swift
import AppKit

private let files = FileManager.default
private let build = URL(fileURLWithPath: files.currentDirectoryPath).appendingPathComponent(".build")
private let icons = build.appendingPathComponent("BuTTY-\(UUID().uuidString).iconset")
private let target = build.appendingPathComponent("BuTTY.icns")
private let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

private func color(_ n: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: sRGB, components: [
        CGFloat(n >> 16 & 255) / 255, CGFloat(n >> 8 & 255) / 255, CGFloat(n & 255) / 255, alpha
    ])!
}
private func gradient(_ colors: [CGColor]) -> CGGradient {
    CGGradient(colorsSpace: sRGB, colors: colors as CFArray, locations: nil)!
}
private func card(_ inset: CGFloat = 0) -> CGPath {
    let size = 824 - 2 * inset
    let radius = 186 - inset
    return CGPath(roundedRect: CGRect(x: 100 + inset, y: 100 + inset, width: size, height: size),
                  cornerWidth: radius, cornerHeight: radius, transform: nil)
}

private func draw(size: Int, points: Int) throws -> Data {
    let scale = CGFloat(size) / 1024
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: scale, y: scale)
    func circle(x: CGFloat, y: CGFloat, radius: CGFloat) -> CGRect {
        CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius)
    }
    func glow(center: CGPoint, radius: CGFloat, tint: Int, opacity: CGFloat) {
        ctx.drawRadialGradient(gradient([color(tint,opacity), color(tint,0)]),
                               startCenter: center, startRadius: 0, endCenter: center,
                               endRadius: radius, options: [])
    }
    func shadow(y: CGFloat, blur: CGFloat, tint: Int, opacity: CGFloat) {
        ctx.setShadow(offset: CGSize(width: 0, height: y * scale), blur: blur * scale,
                      color: color(tint, opacity))
    }
    ctx.saveGState()
    shadow(y: -20, blur: 28, tint: 0x021525, opacity: 0.32)
    ctx.setFillColor(color(0x031326))
    ctx.addPath(card())
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(card())
    ctx.clip()
    ctx.drawLinearGradient(gradient([color(0x163F59), color(0x0D263F), color(0x071327)]),
                           start: CGPoint(x: 310, y: 924), end: CGPoint(x: 714, y: 100),
                           options: [.drawsBeforeStartLocation,.drawsAfterEndLocation])
    glow(center: CGPoint(x: 140, y: 900), radius: 590, tint: 0x1986A5, opacity: 0.36)
    glow(center: CGPoint(x: 827, y: 111), radius: 540, tint: 0x008A98, opacity: 0.19)
    ctx.setLineWidth(size < 64 ? 12 : 5)
    ctx.addPath(card(2))
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    ctx.drawLinearGradient(gradient([color(0xB5F6FF,0.63), color(0x39D4EF,0.24), color(0x082C48,0.26)]),
                           start: CGPoint(x: 200,y: 922), end: CGPoint(x: 526,y: 120),
                           options: [.drawsBeforeStartLocation,.drawsAfterEndLocation])
    ctx.restoreGState()

    // Oversize the glyph a little at Finder's small list sizes.
    let small: CGFloat = size <= 32 ? 1.08 : 1
    ctx.translateBy(x: 512, y: 512)
    ctx.scaleBy(x: small, y: small)
    ctx.translateBy(x: -512, y: -512)
    let chevron = CGMutablePath()
    chevron.move(to: CGPoint(x: 294, y: 676))
    chevron.addLine(to: CGPoint(x: 463, y: 513))
    chevron.addLine(to: CGPoint(x: 294, y: 350))
    let width: CGFloat = size <= 32 ? 93 : 85
    let cutout = chevron.copy(strokingWithWidth: width, lineCap: .round,
                               lineJoin: .round, miterLimit: 1)
    ctx.saveGState()
    shadow(y: -9, blur: 16, tint: 0x000818, opacity: 0.40)
    ctx.setFillColor(color(0xD7F9FC)); ctx.addPath(cutout); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(cutout); ctx.clip()
    ctx.drawLinearGradient(gradient([color(0xFFFFFF), color(0xE5FCFF), color(0xB8EFEF)]),
                           start: CGPoint(x: 320,y: 718), end: CGPoint(x: 320,y: 310), options: [])
    ctx.restoreGState()

    let tip = CGPoint(x: 718, y: 350)
    glow(center: tip, radius: 165, tint: 0x04F3DA, opacity: 0.24)
    ctx.saveGState()
    shadow(y: -7, blur: 11, tint: 0x00101C, opacity: 0.46)
    ctx.setLineCap(.round)
    ctx.setLineWidth(size <= 32 ? 68 : 59)
    ctx.setStrokeColor(color(0x79F8E0))
    ctx.move(to: CGPoint(x: 513, y: tip.y)); ctx.addLine(to: tip); ctx.strokePath()
    ctx.restoreGState()
    let dot = circle(x: tip.x, y: tip.y, radius: size <= 32 ? 73 : 68)
    ctx.saveGState()
    ctx.addEllipse(in: dot); ctx.clip()
    ctx.drawLinearGradient(gradient([color(0xA4FFEA), color(0x34F5CF), color(0x09D6BC)]),
                           start: CGPoint(x: 706,y: 421), end: CGPoint(x: 725,y: 278),
                           options: [.drawsBeforeStartLocation,.drawsAfterEndLocation])
    ctx.restoreGState()
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    rep.size = NSSize(width: points, height: points)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    return png
}

try files.createDirectory(at: icons, withIntermediateDirectories: true)
defer { try? files.removeItem(at: icons) }
for points in [16, 32, 128, 256, 512] {
    for density in [1, 2] {
        let suffix = density == 1 ? "" : "@2x"
        let name = "icon_\(points)x\(points)\(suffix).png"
        try draw(size: points * density, points: points).write(to: icons.appendingPathComponent(name))
    }
}
let convert = Process()
convert.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
convert.arguments = ["-c", "icns", "-o", target.path, icons.path]
try convert.run()
convert.waitUntilExit()
if convert.terminationStatus != 0 {
    // Some restricted build environments can't launch iconutil's image services.
    // A modern ICNS is also directly representable as a set of tagged PNG blocks.
    func block(_ type: String, _ payload: Data) -> Data {
        var count = UInt32(8 + payload.count).bigEndian
        return Data(type.utf8) + withUnsafeBytes(of: &count) { Data($0) } + payload
    }
    var images = Data()
    for (points, regular, retina) in [(16, "icp4", "ic11"), (32, "icp5", "ic12"),
                                     (128, "ic07", "ic13"), (256, "ic08", "ic14"),
                                     (512, "ic09", "ic10")] {
        for (tag, suffix) in [(regular, ""), (retina, "@2x")] {
            let name = "icon_\(points)x\(points)\(suffix).png"
            let png = try Data(contentsOf: icons.appendingPathComponent(name))
            images += block(tag, png)
        }
    }
    try block("icns", images).write(to: target, options: .atomic)
}
print(target.path)
