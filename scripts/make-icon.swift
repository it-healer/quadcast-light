// Generates the app icon: swift scripts/make-icon.swift <out.png>
// Draws a macOS-style rounded square with an RGB-lit microphone (1024×1024).
import AppKit
import CoreGraphics

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"

let cs = CGColorSpace(name: CGColorSpace.sRGB)!
guard let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8,
                          bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: cs, components: [r / 255, g / 255, b / 255, a])!
}
func gradient(_ colors: [CGColor], _ locs: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: locs)!
}

// MARK: background squircle (Apple icon grid: 824pt body, 100pt margin)
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = CGPath(roundedRect: body, cornerWidth: 186, cornerHeight: 186, transform: nil)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: rgb(0, 0, 0, 0.35))
ctx.addPath(bodyPath); ctx.setFillColor(rgb(20, 20, 30)); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(bodyPath); ctx.clip()
ctx.drawLinearGradient(gradient([rgb(44, 42, 62), rgb(14, 14, 22)], [0, 1]),
                       start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
// soft colored glow behind the mic
ctx.drawRadialGradient(gradient([rgb(150, 60, 255, 0.55), rgb(0, 160, 255, 0.18), rgb(0, 0, 0, 0)], [0, 0.55, 1]),
                       startCenter: CGPoint(x: 512, y: 600), startRadius: 0,
                       endCenter: CGPoint(x: 512, y: 600), endRadius: 430, options: [])
ctx.restoreGState()

// MARK: microphone
let capW: CGFloat = 236, capH: CGFloat = 420
let cap = CGRect(x: 512 - capW / 2, y: 410, width: capW, height: capH)
let capPath = CGPath(roundedRect: cap, cornerWidth: capW / 2, cornerHeight: capW / 2, transform: nil)

// outer RGB glow
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 60, color: rgb(170, 80, 255, 0.9))
ctx.addPath(capPath); ctx.setFillColor(rgb(120, 60, 220)); ctx.fillPath()
ctx.restoreGState()

// RGB body: vertical rainbow (lighting ring look)
ctx.saveGState()
ctx.addPath(capPath); ctx.clip()
ctx.drawLinearGradient(gradient([rgb(255, 40, 120), rgb(160, 60, 255), rgb(40, 120, 255), rgb(0, 220, 255)],
                                [0, 0.38, 0.7, 1]),
                       start: CGPoint(x: 512, y: cap.maxY), end: CGPoint(x: 512, y: cap.minY), options: [])
// grille: dark mesh lines
ctx.setStrokeColor(rgb(10, 10, 20, 0.45)); ctx.setLineWidth(9)
var y = cap.minY + 44
while y < cap.maxY - 30 { ctx.move(to: CGPoint(x: cap.minX, y: y)); ctx.addLine(to: CGPoint(x: cap.maxX, y: y)); y += 38 }
ctx.strokePath()
// glossy highlight on the left
ctx.drawLinearGradient(gradient([rgb(255, 255, 255, 0.38), rgb(255, 255, 255, 0)], [0, 1]),
                       start: CGPoint(x: cap.minX, y: 0), end: CGPoint(x: cap.minX + capW * 0.55, y: 0), options: [])
ctx.restoreGState()

// thin metal band across the middle of the capsule
ctx.saveGState()
ctx.addPath(capPath); ctx.clip()
let band = CGRect(x: cap.minX, y: cap.minY + capH * 0.40, width: capW, height: 30)
ctx.addRect(band); ctx.clip()
ctx.drawLinearGradient(gradient([rgb(235, 235, 245), rgb(120, 120, 140)], [0, 1]),
                       start: CGPoint(x: 0, y: band.maxY), end: CGPoint(x: 0, y: band.minY), options: [])
ctx.restoreGState()

// MARK: stand (U-arc, stem, base) in brushed metal
let metal = gradient([rgb(225, 225, 235), rgb(140, 140, 158)], [0, 1])
func strokeMetal(_ path: CGPath, width: CGFloat) {
    ctx.saveGState()
    let outline = path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 10)
    ctx.addPath(outline); ctx.clip()
    let b = outline.boundingBox
    ctx.drawLinearGradient(metal, start: CGPoint(x: b.minX, y: b.maxY), end: CGPoint(x: b.maxX, y: b.minY), options: [])
    ctx.restoreGState()
}
let arcR: CGFloat = 178
let arcCenter = CGPoint(x: 512, y: 560)
let arc = CGMutablePath()
arc.addArc(center: arcCenter, radius: arcR, startAngle: .pi * 0.98, endAngle: .pi * 2.02, clockwise: false)
strokeMetal(arc, width: 34)

let stem = CGMutablePath()
stem.move(to: CGPoint(x: 512, y: arcCenter.y - arcR)); stem.addLine(to: CGPoint(x: 512, y: 262))
strokeMetal(stem, width: 34)

let base = CGMutablePath()
base.move(to: CGPoint(x: 400, y: 248)); base.addLine(to: CGPoint(x: 624, y: 248))
strokeMetal(base, width: 40)

// MARK: subtle top sheen on the squircle
ctx.saveGState()
ctx.addPath(bodyPath); ctx.clip()
ctx.drawLinearGradient(gradient([rgb(255, 255, 255, 0.10), rgb(255, 255, 255, 0)], [0, 1]),
                       start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 640), options: [])
ctx.restoreGState()
ctx.addPath(bodyPath); ctx.setStrokeColor(rgb(255, 255, 255, 0.10)); ctx.setLineWidth(3); ctx.strokePath()

guard let img = ctx.makeImage() else { exit(1) }
let rep = NSBitmapImageRep(cgImage: img)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("Wrote \(out)")
