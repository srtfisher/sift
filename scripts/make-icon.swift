// Draws app/Resources/AppIcon.icns. Run: scripts/make-icon.sh
import AppKit

@main
struct MakeIcon {
    static func main() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "Sift.iconset")
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for size in [16, 32, 128, 256, 512] {
            try draw(size).write(to: folder.appending(path: "icon_\(size)x\(size).png"))
            try draw(size * 2).write(to: folder.appending(path: "icon_\(size)x\(size)@2x.png"))
        }
        let tool = try Process.run(
            URL(filePath: "/usr/bin/iconutil"),
            arguments: ["-c", "icns", folder.path, "-o", CommandLine.arguments[1]])
        tool.waitUntilExit()
        exit(tool.terminationStatus)
    }

    static func draw(_ pixels: Int) -> Data {
        let image = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: image)!.cgContext
        let scale = CGFloat(pixels) / 1024
        context.translateBy(x: 0, y: CGFloat(pixels))
        context.scaleBy(x: scale, y: -scale)

        context.setFillColor(CGColor(srgbRed: 0.886, green: 0.251, blue: 0.169, alpha: 1))
        context.addPath(CGPath(
            roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186,
            cornerHeight: 186, transform: nil))
        context.fillPath()

        context.translateBy(x: 251, y: 251)
        context.scaleBy(x: 29, y: 29)
        context.setFillColor(.white)
        context.addPath(SiftMark.bubble(holes: pixels > 32))
        context.fillPath()
        context.setFillColor(CGColor(srgbRed: 1, green: 0.827, blue: 0.361, alpha: 1))
        context.addPath(SiftMark.drop)
        context.fillPath()
        context.flush()
        return image.representation(using: .png, properties: [:])!
    }
}
