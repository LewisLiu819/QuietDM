// Draws the QuietDM app icon (1024×1024 PNG): a soft chat bubble with a
// crescent moon, on a calm indigo gradient.  Usage: swift make_icon.swift out.png
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"

func color(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: a)
}

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
let full = NSRect(x: 0, y: 0, width: size, height: size)

// Background: deep indigo at the bottom → soft periwinkle at the top.
NSGradient(colors: [color(0x221F5C), color(0x3B3A8F), color(0x7C8CF0)],
           atLocations: [0, 0.55, 1], colorSpace: .sRGB)!.draw(in: full, angle: 75)
// Gentle glow behind the bubble.
NSGradient(colors: [color(0xB9C4FF, 0.45), color(0xB9C4FF, 0)])!
    .draw(fromCenter: NSPoint(x: 560, y: 600), radius: 0, toCenter: NSPoint(x: 560, y: 600), radius: 520, options: [])

// A few faint stars.
for (x, y, r, a) in [(190.0, 840.0, 9.0, 0.75), (300, 905, 5, 0.55), (850, 860, 7, 0.6),
                     (900, 300, 5, 0.45), (140, 380, 6, 0.4), (780, 945, 4, 0.5)] {
    color(0xFFFFFF, a).setFill()
    NSBezierPath(ovalIn: NSRect(x: x - r, y: y - r, width: r * 2, height: r * 2)).fill()
}

// Speech bubble: big rounded shape with a soft tail at the bottom-left.
let bubbleRect = NSRect(x: 182, y: 300, width: 660, height: 480)
let bubble = NSBezierPath(roundedRect: bubbleRect, xRadius: 240, yRadius: 240)
let tail = NSBezierPath()
tail.move(to: NSPoint(x: 300, y: 360))
tail.curve(to: NSPoint(x: 210, y: 205), controlPoint1: NSPoint(x: 300, y: 300), controlPoint2: NSPoint(x: 270, y: 230))
tail.curve(to: NSPoint(x: 430, y: 320), controlPoint1: NSPoint(x: 300, y: 215), controlPoint2: NSPoint(x: 380, y: 260))
tail.close()
bubble.append(tail)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -22), blur: 60, color: color(0x0E0C33, 0.45).cgColor)
color(0xFFFFFF).setFill()
bubble.fill()
ctx.restoreGState()
// Subtle top-to-bottom sheen on the bubble.
NSGradient(colors: [color(0xFFFFFF), color(0xE9ECFF)])!.draw(in: bubble, angle: -90)

// Crescent moon inside the bubble: an indigo disc with an offset bite taken out.
let moonCenter = NSPoint(x: 512, y: 548), moonR: CGFloat = 150
let moonDisc = NSBezierPath(ovalIn: NSRect(x: moonCenter.x - moonR, y: moonCenter.y - moonR, width: moonR * 2, height: moonR * 2))
let biteR: CGFloat = 128
let bite = NSBezierPath(ovalIn: NSRect(x: moonCenter.x - biteR + 82, y: moonCenter.y - biteR + 58, width: biteR * 2, height: biteR * 2))
ctx.saveGState()
// Clip to disc minus bite (even-odd), then paint a gradient.
let crescent = NSBezierPath()
crescent.append(moonDisc)
crescent.append(bite.reversed)
crescent.windingRule = .evenOdd
let clip = NSBezierPath(); clip.append(moonDisc); clip.append(bite); clip.windingRule = .evenOdd
moonDisc.addClip()
let inverse = NSBezierPath(rect: full); inverse.append(bite); inverse.windingRule = .evenOdd
inverse.addClip()
NSGradient(colors: [color(0x6E7BEA), color(0x3B3A8F)])!.draw(in: moonDisc.bounds, angle: -60)
ctx.restoreGState()

// Small sparkle next to the moon.
func sparkle(_ c: NSPoint, _ r: CGFloat) {
    let p = NSBezierPath()
    p.move(to: NSPoint(x: c.x, y: c.y + r))
    p.curve(to: NSPoint(x: c.x + r, y: c.y), controlPoint1: NSPoint(x: c.x + r * 0.12, y: c.y + r * 0.12), controlPoint2: NSPoint(x: c.x + r * 0.12, y: c.y + r * 0.12))
    p.curve(to: NSPoint(x: c.x, y: c.y - r), controlPoint1: NSPoint(x: c.x + r * 0.12, y: c.y - r * 0.12), controlPoint2: NSPoint(x: c.x + r * 0.12, y: c.y - r * 0.12))
    p.curve(to: NSPoint(x: c.x - r, y: c.y), controlPoint1: NSPoint(x: c.x - r * 0.12, y: c.y - r * 0.12), controlPoint2: NSPoint(x: c.x - r * 0.12, y: c.y - r * 0.12))
    p.curve(to: NSPoint(x: c.x, y: c.y + r), controlPoint1: NSPoint(x: c.x - r * 0.12, y: c.y + r * 0.12), controlPoint2: NSPoint(x: c.x - r * 0.12, y: c.y + r * 0.12))
    p.fill()
}
color(0x7C8CF0).setFill()
sparkle(NSPoint(x: 668, y: 642), 40)
color(0x7C8CF0, 0.7).setFill()
sparkle(NSPoint(x: 712, y: 548), 20)

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
