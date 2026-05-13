#!/usr/bin/env swift
import AppKit
import CoreGraphics

func draw(ctx: CGContext, size: CGFloat) {
    // Black background
    ctx.setFillColor(CGColor(red: 0.05, green: 0.05, blue: 0.05, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))

    let center = CGPoint(x: size / 2, y: size / 2)
    let radius  = size * 0.35
    let lw      = size * 0.10

    // Dim track ring
    ctx.saveGState()
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.08))
    ctx.setLineWidth(lw)
    ctx.addArc(center: center, radius: radius,
               startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.strokePath()
    ctx.restoreGState()

    // Glow pass (wide blurred arc)
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: size * 0.07,
                  color: CGColor(red: 0, green: 0.9, blue: 0.3, alpha: 0.85))
    ctx.setStrokeColor(CGColor(red: 0, green: 0.9, blue: 0.3, alpha: 1))
    ctx.setLineWidth(lw)
    ctx.setLineCap(.round)
    let arcEnd = -.pi / 2 + 2 * .pi * 0.82   // ~82% complete
    ctx.addArc(center: center, radius: radius,
               startAngle: -.pi / 2, endAngle: arcEnd, clockwise: false)
    ctx.strokePath()
    ctx.restoreGState()

    // Crisp arc on top
    ctx.saveGState()
    ctx.setStrokeColor(CGColor(red: 0, green: 0.9, blue: 0.3, alpha: 1))
    ctx.setLineWidth(lw)
    ctx.setLineCap(.round)
    ctx.addArc(center: center, radius: radius,
               startAngle: -.pi / 2, endAngle: arcEnd, clockwise: false)
    ctx.strokePath()
    ctx.restoreGState()

    // Lightning bolt (white, centred, glow)
    let cx = size / 2, cy = size / 2
    let bw = size * 0.11, bh = size * 0.21
    let bolt = CGMutablePath()
    bolt.move(to:    CGPoint(x: cx + bw * 0.20, y: cy + bh))
    bolt.addLine(to: CGPoint(x: cx - bw * 0.60, y: cy + bh * 0.08))
    bolt.addLine(to: CGPoint(x: cx + bw * 0.05, y: cy + bh * 0.08))
    bolt.addLine(to: CGPoint(x: cx - bw * 0.20, y: cy - bh))
    bolt.addLine(to: CGPoint(x: cx + bw * 0.60, y: cy - bh * 0.08))
    bolt.addLine(to: CGPoint(x: cx - bw * 0.05, y: cy - bh * 0.08))
    bolt.closeSubpath()

    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: size * 0.04,
                  color: CGColor(red: 0, green: 0.9, blue: 0.3, alpha: 0.55))
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.addPath(bolt)
    ctx.fillPath()
    ctx.restoreGState()
}

func makeIcon(size: Int) -> Data {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(data: nil, width: size, height: size,
                        bitsPerComponent: 8, bytesPerRow: 0,
                        space: colorSpace,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    draw(ctx: ctx, size: CGFloat(size))
    let image = NSImage(cgImage: ctx.makeImage()!, size: NSSize(width: size, height: size))
    let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
    return rep.representation(using: .png, properties: [:])!
}

let outputDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."

let sizes = [16, 32, 64, 128, 256, 512, 1024]
for s in sizes {
    let data = makeIcon(size: s)
    let path = "\(outputDir)/AppIcon-\(s).png"
    try! data.write(to: URL(fileURLWithPath: path))
    print("✓ \(path)")
}
