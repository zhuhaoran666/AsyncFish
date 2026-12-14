// 生成本地应用图标。用终端的 > 提示符勾出鱼尾。
import AppKit

let directory = URL(fileURLWithPath: CommandLine.arguments[1])
let navy = NSColor(srgbRed: 0.045, green: 0.095, blue: 0.18, alpha: 1)
let mint = NSColor(srgbRed: 0.38, green: 0.96, blue: 0.76, alpha: 1)
let ivory = NSColor(srgbRed: 1, green: 0.98, blue: 0.89, alpha: 1)

func drawIcon() {
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824),
                            xRadius: 184, yRadius: 184)
    let shadow = NSShadow()
    shadow.shadowBlurRadius = 24
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    shadow.shadowColor = navy.withAlphaComponent(0.28)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    navy.setFill()
    tile.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: NSColor(srgbRed: 0.12, green: 0.215, blue: 0.34, alpha: 1),
               ending: navy)!.draw(in: tile, angle: -90)

    let body = NSBezierPath()
    body.move(to: NSPoint(x: 374, y: 510))
    body.curve(to: NSPoint(x: 806, y: 510), controlPoint1: NSPoint(x: 505, y: 740),
               controlPoint2: NSPoint(x: 741, y: 687))
    body.curve(to: NSPoint(x: 374, y: 510), controlPoint1: NSPoint(x: 728, y: 326),
               controlPoint2: NSPoint(x: 527, y: 288))
    mint.setFill()
    body.fill()
    navy.setFill()
    NSBezierPath(ovalIn: NSRect(x: 643, y: 504, width: 61, height: 61)).fill()
    let prompt = NSBezierPath()
    prompt.lineWidth = 62
    prompt.lineJoinStyle = .round
    prompt.lineCapStyle = .round
    prompt.move(to: NSPoint(x: 246, y: 636))
    prompt.line(to: NSPoint(x: 374, y: 510))
    prompt.line(to: NSPoint(x: 246, y: 384))
    ivory.setStroke()
    prompt.stroke()
    ivory.setFill()
    for (x, y, size) in [(701, 719, 62), (778, 785, 36)] {
        NSBezierPath(ovalIn: NSRect(x: x, y: y, width: size, height: size)).fill()
    }
}

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.current = context
        let ratio = CGFloat(pixels) / 1024
        context.cgContext.scaleBy(x: ratio, y: ratio)
        drawIcon()
        let suffix = scale == 2 ? "@2x" : ""
        let file = directory.appendingPathComponent("icon_\(points)x\(points)\(suffix).png")
        try bitmap.representation(using: .png, properties: [:])!.write(to: file)
    }
}
