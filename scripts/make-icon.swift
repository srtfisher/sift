// Draws app/Resources/AppIcon.icns. Run: swift scripts/make-icon.swift
import AppKit

let folder = FileManager.default.temporaryDirectory.appending(path: "Sift.iconset")
try? FileManager.default.removeItem(at: folder)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func draw(_ pixels: Int) -> Data {
    let image = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    let scale = CGFloat(pixels) / 1024
    func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> NSRect {
        NSRect(x: x * scale, y: y * scale, width: width * scale, height: height * scale)
    }
    NSColor(srgbRed: 0.13, green: 0.36, blue: 0.26, alpha: 1).setFill()
    NSBezierPath(roundedRect: rect(100, 100, 824, 824), xRadius: 186 * scale, yRadius: 186 * scale)
        .fill()
    for (index, width) in [CGFloat(480), 310, 140].enumerated() {
        NSColor(srgbRed: 0.95, green: 0.94, blue: 0.88, alpha: 1).setFill()
        let bar = rect(512 - width / 2, 624 - CGFloat(index) * 148, width, 72)
        NSBezierPath(roundedRect: bar, xRadius: 36 * scale, yRadius: 36 * scale).fill()
    }
    NSGraphicsContext.current?.flushGraphics()
    return image.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: folder.appending(path: "icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: folder.appending(path: "icon_\(size)x\(size)@2x.png"))
}
let icon = URL(filePath: #filePath).deletingLastPathComponent()
    .appending(path: "../app/Resources/AppIcon.icns").standardized
let tool = try Process.run(
    URL(filePath: "/usr/bin/iconutil"),
    arguments: ["-c", "icns", folder.path, "-o", icon.path])
tool.waitUntilExit()
exit(tool.terminationStatus)
