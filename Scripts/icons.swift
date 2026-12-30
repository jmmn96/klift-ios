// Draws the app icons to choose from into Klift/Assets.xcassets: swift Scripts/icons.swift (from the root of the repo). The colours are also in Klift/AppIcons.swift.
import CoreGraphics
import Foundation
import ImageIO

let red = 0xd7261e, yellow = 0xf2c200, rubber = 0x15171b, white = 0xffffff, steel = 0xc4c8ce
let icons = [("IconChalk", 0xf6f6f3, red, yellow, rubber), ("IconRed", red, white, white, white), ("IconBlue", 0x2453c9, white, white, white),
             ("IconYellow", yellow, rubber, rubber, rubber), ("IconSteel", 0x2b2f36, steel, steel, steel)]

for (name, ground, first, second, k) in icons {
    // No alpha: the App Store refuses an icon with it
    let context = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    func fill(_ hex: Int, _ path: CGPath) {
        context.addPath(path)
        context.setFillColor(CGColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: 1))
        context.fillPath()
    }
    context.translateBy(x: 0, y: 1024)
    context.scaleBy(x: 2, y: -2)
    fill(ground, CGPath(rect: CGRect(x: 0, y: 0, width: 512, height: 512), transform: nil))
    fill(first, CGPath(roundedRect: CGRect(x: 109, y: 96, width: 60, height: 320), cornerWidth: 10, cornerHeight: 10, transform: nil))
    fill(second, CGPath(roundedRect: CGRect(x: 181, y: 136, width: 36, height: 240), cornerWidth: 9, cornerHeight: 9, transform: nil))
    let letter = CGMutablePath()
    letter.addLines(between: [(235, 256), (335, 136), (403, 136), (303, 256), (403, 376), (335, 376)].map { CGPoint(x: $0.0, y: $0.1) })
    fill(k, letter)
    let folder = URL(filePath: "Klift/Assets.xcassets/\(name).appiconset")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = CGImageDestinationCreateWithURL(folder.appending(path: "icon.png") as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(file, context.makeImage()!, nil)
    guard CGImageDestinationFinalize(file) else { fatalError("could not write \(name)") }
    try Data(#"{"images":[{"filename":"icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}"#.utf8).write(to: folder.appending(path: "Contents.json"))
}
