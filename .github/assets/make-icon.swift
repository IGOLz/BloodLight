#!/usr/bin/env swift
// Usage: swift .github/assets/make-icon.swift .github/assets/icon.png
import CoreText
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let out = URL(fileURLWithPath: CommandLine.arguments[1])
let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
func rgb(_ h: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: srgb, components: [CGFloat((h >> 16) & 0xFF)/255, CGFloat((h >> 8) & 0xFF)/255, CGFloat(h & 0xFF)/255, a])!
}
func grad(_ s: [(CGFloat, CGColor)]) -> CGGradient {
    CGGradient(colorsSpace: srgb, colors: s.map { $0.1 } as CFArray, locations: s.map { $0.0 })!
}
func continuousRect(_ r: CGRect, radius: CGFloat, n: CGFloat = 3.3) -> CGPath {
    let s = min(radius * 1.528, min(r.width, r.height) / 2)
    let p = CGMutablePath(); var first = true
    let corners: [(CGPoint, CGFloat)] = [
        (CGPoint(x: r.maxX - s, y: r.minY + s), -.pi/2), (CGPoint(x: r.maxX - s, y: r.maxY - s), 0),
        (CGPoint(x: r.minX + s, y: r.maxY - s), .pi/2), (CGPoint(x: r.minX + s, y: r.minY + s), .pi)]
    for (c, start) in corners {
        for i in 0...96 {
            let t = start + (.pi/2) * CGFloat(i)/96, ct = cos(t), st = sin(t)
            let pt = CGPoint(x: c.x + s * copysign(pow(abs(ct), 2/n), ct), y: c.y + s * copysign(pow(abs(st), 2/n), st))
            if first { p.move(to: pt); first = false } else { p.addLine(to: pt) }
        }
    }
    p.closeSubpath(); return p
}
func bitmap(_ px: Int) -> CGContext {
    CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: srgb,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

// Cut a four-point glint through the drop.
func glyphLayer(px: Int) -> CGImage {
    let ctx = bitmap(px)
    let scale = CGFloat(px) / 1024
    ctx.scaleBy(x: scale, y: scale)
    let drop = CGMutablePath()
    drop.move(to: CGPoint(x: 512, y: 792))
    drop.addCurve(to: CGPoint(x: 710, y: 440), control1: CGPoint(x: 534, y: 792), control2: CGPoint(x: 710, y: 582))
    drop.addArc(center: CGPoint(x: 512, y: 440), radius: 198, startAngle: 0, endAngle: -.pi, clockwise: true)
    drop.addCurve(to: CGPoint(x: 512, y: 792), control1: CGPoint(x: 314, y: 582), control2: CGPoint(x: 490, y: 792))
    drop.closeSubpath()

    var turn = CGAffineTransform(translationX: 512, y: 454)
    drop.move(to: CGPoint(x: 0, y: 135).applying(turn))
    for _ in 0..<4 {
        drop.addCurve(to: CGPoint(x: 135, y: 0).applying(turn),
                      control1: CGPoint(x: 20, y: 31).applying(turn),
                      control2: CGPoint(x: 31, y: 20).applying(turn))
        turn = turn.rotated(by: -.pi/2)
    }
    drop.closeSubpath()
    ctx.addPath(drop)
    ctx.clip(using: .evenOdd)
    ctx.drawLinearGradient(grad([(0, rgb(0xFFFFFF)), (0.65, rgb(0xFFF9F7)), (1, rgb(0xFFD8DF))]),
                           start: CGPoint(x: 512, y: 792), end: CGPoint(x: 512, y: 242), options: [])
    return ctx.makeImage()!
}

func render(_ px: Int) -> CGImage {
    let ctx = bitmap(px); let k = CGFloat(px)/1024
    ctx.interpolationQuality = .high; ctx.scaleBy(x: k, y: k)
    let bodyRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let body = continuousRect(bodyRect, radius: 185)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12*k), blur: 28*k, color: rgb(0, 0.32))
    ctx.addPath(body); ctx.setFillColor(rgb(0x58051D)); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState(); ctx.addPath(body); ctx.clip()
    ctx.drawLinearGradient(grad([(0, rgb(0xFF834B)), (0.5, rgb(0xEF173F)), (1, rgb(0x87002B))]),
                           start: CGPoint(x: 230, y: 924), end: CGPoint(x: 800, y: 100), options: [])
    ctx.drawRadialGradient(grad([(0, rgb(0xFFDD72, 0.55)), (1, rgb(0xFFDD72, 0))]),
                           startCenter: CGPoint(x: 200, y: 900), startRadius: 0,
                           endCenter: CGPoint(x: 200, y: 900), endRadius: 480, options: [])
    ctx.drawRadialGradient(grad([(0, rgb(0xCB0068, 0.45)), (1, rgb(0xCB0068, 0))]),
                           startCenter: CGPoint(x: 880, y: 140), startRadius: 0,
                           endCenter: CGPoint(x: 880, y: 140), endRadius: 500, options: [])
    ctx.drawLinearGradient(grad([(0, rgb(0xFFFFFF, 0.16)), (1, rgb(0xFFFFFF, 0))]),
                           start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 560), options: [])
    ctx.restoreGState()

    let glyph = glyphLayer(px: px)
    let full = CGRect(x: 0, y: 0, width: 1024, height: 1024)
    // soft glow + contact shadow
    ctx.saveGState(); ctx.addPath(body); ctx.clip()
    ctx.setShadow(offset: CGSize(width: 0, height: -16*k), blur: 40*k, color: rgb(0x710520, 0.45))
    ctx.draw(glyph, in: full)
    ctx.restoreGState()
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 46*k, color: rgb(0xFFE6F4, 0.55))
    ctx.draw(glyph, in: full)
    ctx.restoreGState()

    // glass rim on the body
    ctx.saveGState(); ctx.addPath(body); ctx.clip()
    ctx.addPath(body); ctx.setLineWidth(8); ctx.replacePathWithStrokedPath(); ctx.clip()
    ctx.drawLinearGradient(grad([(0, rgb(0xFFFFFF, 0.7)), (0.35, rgb(0xFFFFFF, 0.1)), (0.8, rgb(0xFFFFFF, 0.12)), (1, rgb(0xFFFFFF, 0.35))]),
                           start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    ctx.restoreGState()
    return ctx.makeImage()!
}

let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, render(1024), nil)
precondition(CGImageDestinationFinalize(dest))
print(out.path)

// An optional output catalog gives the release and local app distinct icons.
if CommandLine.arguments.count > 2 {
    let catalog = URL(fileURLWithPath: CommandLine.arguments[2])
    for name in ["AppIcon", "DevIcon"] {
        let folder = catalog.appendingPathComponent("\(name).appiconset")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var images = [[String: String]]()
        for size in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let px = size * scale
                let file = "icon_\(size)@\(scale)x.png"
                let target = folder.appendingPathComponent(file)
                let ctx = bitmap(px)
                ctx.draw(render(px), in: CGRect(x: 0, y: 0, width: px, height: px))
                if name == "DevIcon" {
                    let k = CGFloat(px) / 1024
                    ctx.scaleBy(x: k, y: k)
                    ctx.setFillColor(rgb(0x181818))
                    ctx.addPath(continuousRect(CGRect(x: 295,y: 60,width: 434,height: 196),radius: 64))
                    ctx.fillPath()
                    let font = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, 138, nil)
                    let label = NSAttributedString(string: "DEV", attributes: [
                        NSAttributedString.Key(kCTFontAttributeName as String): font,
                        NSAttributedString.Key(kCTForegroundColorAttributeName as String): rgb(0xffffff)])
                    ctx.textPosition = CGPoint(x: 369, y: 109)
                    CTLineDraw(CTLineCreateWithAttributedString(label), ctx)
                }
                let png = CGImageDestinationCreateWithURL(target as CFURL, UTType.png.identifier as CFString, 1, nil)!
                CGImageDestinationAddImage(png, ctx.makeImage()!, nil)
                precondition(CGImageDestinationFinalize(png))
                images.append(["size": "\(size)x\(size)", "idiom": "mac", "scale": "\(scale)x", "filename": file])
            }
        }
        let info: [String: Any] = ["version": 1, "author": "BloodLight"]
        try JSONSerialization.data(withJSONObject: ["images": images, "info": info])
            .write(to: folder.appendingPathComponent("Contents.json"))
    }
}
