import AppKit
import CoreGraphics

let light = CommandLine.arguments.dropFirst(2).first == "light"
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: 1)
}

for n in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let dim = n*scale
        let image = CGContext(data: nil, width: dim, height: dim, bitsPerComponent: 8, bytesPerRow: dim*4,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let factor = CGFloat(dim)/1024
        image.scaleBy(x: factor, y: factor)
        let outline = CGPath(roundedRect: .init(x: 86, y: 86, width: 852, height: 852), cornerWidth: 198, cornerHeight: 198, transform: nil)
        image.saveGState()
        image.setShadow(offset: .init(width: 0, height: -12*factor), blur: 20*factor, color: CGColor(gray: 0, alpha: 0.27))
        image.addPath(outline)
        image.fillPath()
        image.restoreGState()
        image.addPath(outline)
        image.clip()
        let field = CGGradient(colorsSpace: nil, colors: (light ? [rgb(1,1,1), rgb(0.89,0.92,0.90)] : [rgb(0.20,0.24,0.23), rgb(0.035,0.045,0.045)]) as CFArray, locations: [0,1])!
        image.drawLinearGradient(field, start: .init(x: 370, y: 946), end: .init(x: 645,y: 175),options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        image.addPath(outline)
        image.setStrokeColor(CGColor(gray: light ? 0 : 1,alpha: 0.15))
        image.setLineWidth(10)
        image.strokePath()
        for (i,h) in [166, 305, 490, 353, 205, 377, 280, 145].enumerated() {
            let b = CGRect(x: 209+78*i, y: 512-h/2, width: 60, height: h)
            image.addPath(CGPath(roundedRect: b, cornerWidth: 30, cornerHeight: 30, transform: nil))
        }
        image.clip()
        let wave = CGGradient(colorsSpace: nil, colors: (light ? [rgb(0.14,0.78,0.61), rgb(0.04,0.60,0.45), rgb(0.01,0.39,0.32)] : [rgb(0.72,1,0.77), rgb(0.12,0.86,0.38), rgb(0.02,0.62,0.38)]) as CFArray, locations: [0,0.6,1])!
        image.drawLinearGradient(wave, start: .init(x: 340, y: 756), end: .init(x: 644,y: 260), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        let data = NSBitmapImageRep(cgImage: image.makeImage()!).representation(using: .png, properties: [:])!
        try data.write(to: output.appendingPathComponent("icon_\(n)x\(n)\(scale == 2 ? "@2x" : "").png"))
    }
}
