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
// Same vector and even-odd fill as BrandMark: an open memo frame, with writing inside.
let path = CGMutablePath()
func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat) {
    path.addRoundedRect(in: CGRect(x: x, y: y, width: width, height: height), cornerWidth: radius, cornerHeight: radius)
}
box(21, 20, 58, 60, 14)
box(27, 26, 46, 48, 8)
box(36, 40, 28, 6, 3)
box(36, 54, 20, 6, 3)
context.addPath(path); context.setFillColor(CGColor(gray: 1, alpha: 1)); context.drawPath(using: .eoFill)
let destination = CGImageDestinationCreateWithURL(URL(fileURLWithPath: output) as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(destination, context.makeImage()!, nil)
precondition(CGImageDestinationFinalize(destination))
print("Rendered green/white rounded memo frame icon")
