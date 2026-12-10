// Draws the app icon: the web's mic (web/js/ui/icons.js) in white on --accent. Run: swift scripts/icon.swift
import CoreGraphics
import Foundation
import ImageIO

let side = 1024
func colour(_ hex: Int) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}
// noneSkipLast: iOS icons must have no transparency.
let draw = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                     space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
draw.setFillColor(colour(0x5B5BD6))
draw.fill(CGRect(x: 0, y: 0, width: side, height: side))
draw.setFillColor(CGColor(gray: 1, alpha: 0.14))
draw.fillEllipse(in: CGRect(x: 132, y: 132, width: 760, height: 760))

// The 24-unit icon grid, y downwards, centred on the mic.
draw.translateBy(x: 512, y: 512)
draw.scaleBy(x: 30, y: -30)
draw.translateBy(x: -12, y: -12)
draw.setStrokeColor(CGColor(gray: 1, alpha: 1))
draw.setFillColor(CGColor(gray: 1, alpha: 1))
draw.setLineWidth(2.2)
draw.setLineCap(.round)
draw.addPath(CGPath(roundedRect: CGRect(x: 9, y: 3, width: 6, height: 11), cornerWidth: 3, cornerHeight: 3, transform: nil))
draw.fillPath()
draw.move(to: CGPoint(x: 5, y: 11))
draw.addArc(center: CGPoint(x: 12, y: 11), radius: 7, startAngle: .pi, endAngle: 0, clockwise: true)
draw.move(to: CGPoint(x: 12, y: 18))
draw.addLine(to: CGPoint(x: 12, y: 21))
draw.strokePath()

let file = URL(fileURLWithPath: "App/Sources/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
let out = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(out, draw.makeImage()!, nil)
guard CGImageDestinationFinalize(out) else { fatalError("icon not written") }
