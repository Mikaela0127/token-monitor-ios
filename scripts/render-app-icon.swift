// Renders App/Assets.xcassets/AppIcon.appiconset/AppIcon.png (1024 px), the iOS take on the
// Android launcher icon: run `swift scripts/render-app-icon.swift <output.png>` from ios/.

import AppKit
import CoreText

let size = 1024
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
func rgb(_ hex: UInt32) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}
// Background: deep blue at the top to cyan at the bottom (CG origin is bottom-left).
let bg = CGGradient(colorsSpace: cs, colors: [rgb(0x0A8CFF), rgb(0x2BC4FF)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: CGFloat(size)), end: .zero, options: [])

// Sigma glyph outline, scaled to a fixed height and centred.
let base = NSFont.systemFont(ofSize: 100, weight: .semibold)
let font = NSFont(descriptor: base.fontDescriptor.withDesign(.rounded)!, size: 100)! as CTFont
var chars: [UniChar] = Array("Σ".utf16)
var glyphs = [CGGlyph](repeating: 0, count: chars.count)
CTFontGetGlyphsForCharacters(font, &chars, &glyphs, chars.count)
let raw = CTFontCreatePathForGlyph(font, glyphs[0], nil)!
let box = raw.boundingBoxOfPath
let scale = 540 / box.height
var t = CGAffineTransform(translationX: (CGFloat(size) - box.width * scale) / 2 - box.minX * scale,
                          y: (CGFloat(size) - box.height * scale) / 2 - box.minY * scale)
    .scaledBy(x: scale, y: scale)
let sigma = raw.copy(using: &t)!

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 36, color: CGColor(srgbRed: 0, green: 0.2, blue: 0.55, alpha: 0.35))
ctx.addPath(sigma)
ctx.setFillColor(rgb(0xFFFFFF))
ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(sigma)
ctx.clip()
let fg = CGGradient(colorsSpace: cs, colors: [rgb(0xFFFFFF), rgb(0xDCEEFF)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(fg, start: CGPoint(x: 0, y: sigma.boundingBoxOfPath.maxY), end: CGPoint(x: 0, y: sigma.boundingBoxOfPath.minY), options: [])
ctx.restoreGState()

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
print("font:", CTFontCopyPostScriptName(font))
