// swift Scripts/render-icon.swift [output PNG]; macOS only, no external dependencies.
import AppKit
import ImageIO
import UniformTypeIdentifiers

let output = CommandLine.arguments.dropFirst().first ?? "Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
let size = 1024
let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
context.setFillColor(CGColor(red: 0.21, green: 0.48, blue: 0.36, alpha: 1))
context.fill(CGRect(x: 0, y: 0, width: size, height: size))
context.translateBy(x: 0, y: CGFloat(size)); context.scaleBy(x: 10.24, y: -10.24)
// The same original vector as BrandMark, with space around the silhouette.
context.translateBy(x: 8, y: 8); context.scaleBy(x: 0.84, y: 0.84)
let path = CGMutablePath()
path.move(to: CGPoint(x: 27, y: 72))
path.addCurve(to: CGPoint(x: 61, y: 24), control1: CGPoint(x: 19, y: 48), control2: CGPoint(x: 34, y: 25))
path.addCurve(to: CGPoint(x: 79, y: 20), control1: CGPoint(x: 69, y: 24), control2: CGPoint(x: 75, y: 24))
path.addCurve(to: CGPoint(x: 44, y: 76), control1: CGPoint(x: 79, y: 53), control2: CGPoint(x: 64, y: 74))
path.addCurve(to: CGPoint(x: 65, y: 35), control1: CGPoint(x: 48, y: 59), control2: CGPoint(x: 57, y: 44))
path.addCurve(to: CGPoint(x: 27, y: 72), control1: CGPoint(x: 46, y: 43), control2: CGPoint(x: 33, y: 57))
path.closeSubpath()
path.move(to: CGPoint(x: 24, y: 82))
path.addCurve(to: CGPoint(x: 55, y: 44), control1: CGPoint(x: 30, y: 65), control2: CGPoint(x: 41, y: 52))
path.addCurve(to: CGPoint(x: 29, y: 84), control1: CGPoint(x: 42, y: 59), control2: CGPoint(x: 34, y: 74))
path.closeSubpath()
context.addPath(path); context.setFillColor(CGColor(gray: 1, alpha: 1)); context.fillPath()
let destination = CGImageDestinationCreateWithURL(URL(fileURLWithPath: output) as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(destination, context.makeImage()!, nil)
precondition(CGImageDestinationFinalize(destination))
print("Rendered original green/white icon")
