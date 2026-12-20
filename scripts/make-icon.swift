// Draws the app icon: a pen writing a clear headline under a struck-out one.
//
//   swift scripts/make-icon.swift NewsRewrite/Assets.xcassets/AppIcon.appiconset/AppIcon.png
//
// The web page uses a small copy; after changing the icon, remake it with
//   sips -Z 192 NewsRewrite/Assets.xcassets/AppIcon.appiconset/AppIcon.png --out server/src/icon.png
//
// The picture is square with no transparency; iOS rounds the corners itself.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
// Work with the origin at the top left, y running down.
context.translateBy(x: 0, y: CGFloat(size))
context.scaleBy(x: 1, y: -1)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [
        CGFloat((hex >> 16) & 0xFF) / 255, CGFloat((hex >> 8) & 0xFF) / 255, CGFloat(hex & 0xFF) / 255, alpha,
    ])!
}

func gradient(_ top: UInt32, _ bottom: UInt32, from: CGPoint, to: CGPoint) {
    let colors = [color(top), color(bottom)] as CFArray
    let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1])!
    context.drawLinearGradient(gradient, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

func bar(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, _ fill: CGColor) {
    let rect = CGRect(x: x, y: y, width: width, height: height)
    context.addPath(CGPath(roundedRect: rect, cornerWidth: height / 2, cornerHeight: height / 2, transform: nil))
    context.setFillColor(fill)
    context.fillPath()
}

// Background: ink blue, darker toward the bottom.
gradient(0x22345C, 0x0A101D, from: .zero, to: CGPoint(x: 0, y: size))

// The published headline, faded and struck out.
let faded = color(0xFFFFFF, 0.30)
bar(x: 150, y: 215, width: 640, height: 66, faded)
bar(x: 150, y: 325, width: 440, height: 66, faded)
context.setStrokeColor(color(0xFF5A3C))
context.setLineWidth(20)
context.setLineCap(.round)
for (y, end) in [(248.0, 830.0), (358.0, 630.0)] {
    context.move(to: CGPoint(x: 110, y: y))
    context.addLine(to: CGPoint(x: end, y: y))
}
context.strokePath()

// The rewritten headline, bold, with the second line still being written.
let tip = CGPoint(x: 560, y: 668)
bar(x: 150, y: 500, width: 700, height: 92, color(0xFFFFFF))
bar(x: 150, y: 622, width: tip.x - 150, height: 92, color(0xFFFFFF))

// The pen: drawn pointing up from its tip, then turned to come in from the lower right.
context.saveGState()
context.translateBy(x: tip.x, y: tip.y)
context.rotate(by: -40 * .pi / 180)
context.setShadow(offset: CGSize(width: 0, height: -14), blur: 40, color: color(0x000000, 0.45))
context.beginTransparencyLayer(auxiliaryInfo: nil)

// Barrel.
let barrel = CGRect(x: -66, y: 300, width: 132, height: 700)
context.saveGState()
context.addPath(CGPath(roundedRect: barrel, cornerWidth: 26, cornerHeight: 26, transform: nil))
context.clip()
gradient(0xFF9A4D, 0xE85D1F, from: CGPoint(x: -66, y: 0), to: CGPoint(x: 66, y: 0))
context.restoreGState()

// Collar between nib and barrel.
context.setFillColor(color(0x1B2640))
context.fill(CGRect(x: -60, y: 262, width: 120, height: 52))

// Nib.
let nib = CGMutablePath()
nib.move(to: .zero)
nib.addCurve(to: CGPoint(x: -76, y: 176), control1: CGPoint(x: -18, y: 60), control2: CGPoint(x: -76, y: 110))
nib.addLine(to: CGPoint(x: -54, y: 266))
nib.addLine(to: CGPoint(x: 54, y: 266))
nib.addLine(to: CGPoint(x: 76, y: 176))
nib.addCurve(to: .zero, control1: CGPoint(x: 76, y: 110), control2: CGPoint(x: 18, y: 60))
nib.closeSubpath()
context.saveGState()
context.addPath(nib)
context.clip()
gradient(0xFFE39A, 0xF0A93A, from: CGPoint(x: -76, y: 0), to: CGPoint(x: 76, y: 0))
context.restoreGState()

// The nib's slit and breather hole.
context.setStrokeColor(color(0x1B2640))
context.setLineWidth(9)
context.setLineCap(.round)
context.move(to: CGPoint(x: 0, y: 34))
context.addLine(to: CGPoint(x: 0, y: 160))
context.strokePath()
context.setFillColor(color(0x1B2640))
context.fillEllipse(in: CGRect(x: -17, y: 152, width: 34, height: 34))

context.endTransparencyLayer()
context.restoreGState()

let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "AppIcon.png")
let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(destination, context.makeImage()!, nil)
guard CGImageDestinationFinalize(destination) else { fatalError("Could not write \(output.path)") }
print("Wrote \(output.path)")
