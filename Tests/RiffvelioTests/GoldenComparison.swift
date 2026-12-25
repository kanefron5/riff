import AppKit
import XCTest

enum GoldenComparison {
    static func resized(_ png: Data, width: Int, height: Int) throws -> Data {
        let image = try XCTUnwrap(NSBitmapImageRep(data: png)?.cgImage)
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let result = try XCTUnwrap(context.makeImage())
        return try XCTUnwrap(NSBitmapImageRep(cgImage: result).representation(using: .png, properties: [:]))
    }

    static func check(_ png: Data, name: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("WindowGoldens")
        let feature = ProcessInfo.processInfo.environment["RIFFVELIO_GOLDEN_FEATURE"]
        let references: URL
        if let feature {
            references = directory.appendingPathComponent("Features").appendingPathComponent(feature)
        } else if ProcessInfo.processInfo.environment["RIFFVELIO_GOLDEN_THEME"] == "light" {
            references = directory.appendingPathComponent("Light")
        } else {
            references = directory
        }
        let reference = references.appendingPathComponent(name)
        if ProcessInfo.processInfo.environment["RIFFVELIO_UPDATE_GOLDENS"] == "1" {
            try FileManager.default.createDirectory(at: references, withIntermediateDirectories: true)
            try png.write(to: reference)
            return
        }
        let expected = try Data(contentsOf: reference)
        func pixels(_ data: Data) throws -> (Int, Int, [UInt8]) {
            let image = try XCTUnwrap(NSBitmapImageRep(data: data))
            let width = image.pixelsWide
            let height = image.pixelsHigh
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            let ok = bytes.withUnsafeMutableBytes { buffer -> Bool in
                guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                    bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                    let cg = image.cgImage else { return false }
                context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
                return true
            }
            XCTAssertTrue(ok, file: file, line: line)
            return (width, height, bytes)
        }
        let (w, h, actual) = try pixels(png)
        let (ew, eh, baseline) = try pixels(expected)
        guard w == ew, h == eh else {
            XCTFail("Размер кадра отличается: \(name)", file: file, line: line)
            return
        }
        var changed = 0
        var diff = [UInt8](repeating: 0, count: actual.count)
        for i in stride(from: 0, to: actual.count, by: 4) {
            let different = (0..<3).contains { abs(Int(actual[i + $0]) - Int(baseline[i + $0])) > 12 }
            if different { changed += 1 }
            diff[i] = different ? 255 : 0
            diff[i + 3] = 255
        }
        if Double(changed) / Double(w * h) > 0.005 {
            let artifacts = FileManager.default.temporaryDirectory.appendingPathComponent("RiffvelioGoldens")
            try FileManager.default.createDirectory(at: artifacts, withIntermediateDirectories: true)
            try png.write(to: artifacts.appendingPathComponent(name))
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: w * 4, bitsPerPixel: 32)!
            diff.withUnsafeBytes { source in
                if let destination = rep.bitmapData { destination.update(from: source.bindMemory(to: UInt8.self).baseAddress!, count: diff.count) }
            }
            try rep.representation(using: .png, properties: [:])?.write(to: artifacts.appendingPathComponent("diff-" + name))
            XCTFail("Изменено \(changed) пикселей: \(name). Кадры: \(artifacts.path)", file: file, line: line)
        }
    }
}
