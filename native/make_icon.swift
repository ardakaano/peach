#!/usr/bin/env swift
// Renders the Peach app icon (1024×1024 PNG): a warm squircle with the 🍑 emoji as the logo.
import AppKit

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"
let S: CGFloat = 1024

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: S, height: S)
NSGraphicsContext.saveGraphicsState()
let gctx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = gctx
let cg = gctx.cgContext
cg.clear(CGRect(x: 0, y: 0, width: S, height: S))

func rgb(_ r: Int, _ g: Int, _ b: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: a)
}

// MARK: Background squircle

let inset: CGFloat = 100
let bgRect = CGRect(x: inset, y: inset, width: S - inset * 2, height: S - inset * 2)
let bgPath = NSBezierPath(roundedRect: bgRect, xRadius: 186, yRadius: 186)

// drop shadow
NSGraphicsContext.saveGraphicsState()
let bgShadow = NSShadow()
bgShadow.shadowColor = NSColor.black.withAlphaComponent(0.26)
bgShadow.shadowBlurRadius = 36
bgShadow.shadowOffset = NSSize(width: 0, height: -16)
bgShadow.set()
rgb(240, 120, 100).setFill()
bgPath.fill()
NSGraphicsContext.restoreGraphicsState()

// soft cream → peach gradient so the emoji pops
let bgGrad = NSGradient(colors: [
    rgb(255, 248, 240),
    rgb(255, 228, 210),
    rgb(255, 203, 184),
], atLocations: [0, 0.55, 1], colorSpace: .sRGB)!
bgGrad.draw(in: bgPath, angle: -90)

// highlights & glow
NSGraphicsContext.saveGraphicsState()
bgPath.addClip()
let glow = NSGradient(starting: NSColor.white.withAlphaComponent(0.65), ending: NSColor.white.withAlphaComponent(0))!
glow.draw(fromCenter: NSPoint(x: 300, y: 860), radius: 0, toCenter: NSPoint(x: 300, y: 860), radius: 560, options: [])
let glow2 = NSGradient(starting: rgb(255, 176, 140, 0.40), ending: rgb(255, 176, 140, 0))!
glow2.draw(fromCenter: NSPoint(x: 820, y: 200), radius: 0, toCenter: NSPoint(x: 820, y: 200), radius: 440, options: [])
NSGraphicsContext.restoreGraphicsState()

// inner rim
rgb(255, 255, 255, 0.65).setStroke()
bgPath.lineWidth = 3
bgPath.stroke()

// MARK: 🍑 emoji

let emoji = "🍑" as NSString
let emojiFont = NSFont(name: "AppleColorEmoji", size: 600) ?? NSFont(name: "Apple Color Emoji", size: 600) ?? NSFont.systemFont(ofSize: 600)

// Measure through CoreText so spacing/ascender are exact, then draw with AppKit.
let attr: [NSAttributedString.Key: Any] = [.font: emojiFont]
let bounds = emoji.size(withAttributes: attr)

// visually centre the glyph: emoji sits a little low inside its line box, nudge up slightly
let drawX = (S - bounds.width) / 2
let drawY = (S - bounds.height) / 2 + 18
let drawRect = NSRect(x: drawX, y: drawY, width: bounds.width, height: bounds.height)

NSGraphicsContext.saveGraphicsState()
let eShadow = NSShadow()
eShadow.shadowColor = NSColor(srgbRed: 180 / 255, green: 70 / 255, blue: 40 / 255, alpha: 0.28)
eShadow.shadowBlurRadius = 34
eShadow.shadowOffset = NSSize(width: 0, height: -16)
eShadow.set()
emoji.draw(in: drawRect, withAttributes: attr)
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.restoreGraphicsState()

guard let data = rep.representation(using: .png, properties: [:]) else {
    fatalError("PNG üretilemedi")
}
try data.write(to: URL(fileURLWithPath: outPath))
print("icon written: \(outPath)")
