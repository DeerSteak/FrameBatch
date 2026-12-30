import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

@main
struct PipelineSmokeTest {
    static func require(_ condition: Bool, _ note: String) {
        guard condition else { fatalError(note) }
    }
    static func dimensions(_ data: Data) -> (Int, Int) {
        let source = CGImageSourceCreateWithData(data as CFData, nil)!
        let p = CGImageSourceCopyPropertiesAtIndex(source, 0, nil)! as NSDictionary
        return (p[kCGImagePropertyPixelWidth] as! Int, p[kCGImagePropertyPixelHeight] as! Int)
    }
    static func cornerRGB(_ data: Data) -> [Int] {
        let source = CGImageSourceCreateWithData(data as CFData, nil)!
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
        let pixel = image.cropping(to: CGRect(x: 0, y: 0, width: 1, height: 1))!
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: space, bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let bytes = ctx.data!.assumingMemoryBound(to: UInt8.self)
        return (0..<3).map { Int(bytes[$0]) }
    }

    static func matchesColor(_ data: Data, _ expected: [Int]) -> Bool {
        zip(cornerRGB(data), expected).allSatisfy { abs($0 - $1) <= 4 }
    }

    static func main() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("FrameBatch-test-\(UUID().uuidString)")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        let sub = folder.appendingPathComponent("nested")
        try fm.createDirectory(at: sub, withIntermediateDirectories: true)
        let file = sub.appendingPathComponent("Example_Product Photo.PNG")
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: 3200, height: 3200, bitsPerComponent: 8, bytesPerRow: 0,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 0.7, green: 0.1, blue: 0.1, alpha: 1))
        ctx.fill(CGRect(x: 200, y: 1100, width: 2800, height: 1200))
        // Faint specks at the outermost rows must not defeat the default crop.
        ctx.setFillColor(CGColor(red: 0.2, green: 0.2, blue: 0.2, alpha: 0.01))
        ctx.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        ctx.fill(CGRect(x: 0, y: 3199, width: 1, height: 1))
        let dest = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        require(CGImageDestinationFinalize(dest), "PNG fixture failed")
        let original = try Data(contentsOf: file)
        require(try! ImagePipeline.scan(folder: folder, recursive: false).isEmpty, "Top-level scan")
        let found = try ImagePipeline.scan(folder: folder, recursive: true)
        require(found.map { $0.resolvingSymlinksInPath().path } == [file.resolvingSymlinksInPath().path], "Recursive scan: \(found)")
        let big = try ImagePipeline.makeBig(from: file)
        require(big.topTrim == 900 && big.bottomTrim == 1100, "Unexpected alpha bounds: \(big.topTrim), \(big.bottomTrim)")
        let strict = try ImagePipeline.makeBig(from: file, opacityThreshold: 0)
        require(strict.topTrim == 0 && strict.bottomTrim == 0, "Zero threshold must retain faint pixels")
        let high = try ImagePipeline.makeBig(from: file, opacityThreshold: 20)
        require(high.topTrim == big.topTrim && high.bottomTrim == big.bottomTrim, "Opaque pixels must remain visible")
        require(big.width == 2133 && big.height == 1200, "Big dimensions")
        require(dimensions(big.jpeg) == (2133, 1200), "Big JPEG dimensions")
        require(matchesColor(big.jpeg, [255,255,255]), "Default background is white")
        let small = try ImagePipeline.makeSmall(from: big.jpeg)
        require(dimensions(small) == (708, 398), "Small dimensions")
        let destination = folder.appendingPathComponent("exports", isDirectory: true)
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let destFolder = try ImagePipeline.destinationFolder(for: file, sourceRoot: folder, destinationRoot: destination)
        require(destFolder.standardizedFileURL.path == destination.resolvingSymlinksInPath().appendingPathComponent("nested").standardizedFileURL.path, "Destination does not mirror nested folder")
        let topLevel = folder.appendingPathComponent("top.png")
        let topDestination = try ImagePipeline.destinationFolder(for: topLevel, sourceRoot: folder, destinationRoot: destination)
        require(topDestination.standardizedFileURL.path == destination.resolvingSymlinksInPath().standardizedFileURL.path, "Top-level destination")
        let paths = try ImagePipeline.outputPaths(for: file, destinationFolder: destFolder)
        require(paths.big.lastPathComponent == "big_example-product-photo.jpg", "Big name")
        require(paths.small.lastPathComponent == "small_example-product-photo.jpg", "Small name")
        let first = try ImagePipeline.export(source: file, destinationFolder: destFolder, overwrite: false)
        require(first.written == 2 && first.skipped == 0, "Export")
        let second = try ImagePipeline.export(source: file, destinationFolder: destFolder, overwrite: false)
        require(second.written == 0 && second.skipped == 2, "Skip existing")
        require(try! Data(contentsOf: file) == original, "Source altered")
        let sourcePaths = try ImagePipeline.outputPaths(for: file)
        require(!fm.fileExists(atPath: sourcePaths.big.path) && !fm.fileExists(atPath: sourcePaths.small.path), "Unexpected JPEG in source folder")
        require(try! Data(contentsOf: paths.big) == big.jpeg, "Preview and export differ")
        require(try! Data(contentsOf: paths.small) == small, "Small export differs")
        let color = BackgroundColor(red: 0.2, green: 0.55, blue: 0.8)
        let ratio = OutputAspectRatio(width: 4, height: 3)
        let custom = ExportSettings(bigWidth: 1600, smallWidth: 640, bigPrefix: "large-", smallPrefix: "thumb_", backgroundColor: color, aspectRatio: ratio, opacityThreshold: 5)
        let customBig = try ImagePipeline.makeBig(from: file, maxWidth: custom.bigWidth, backgroundColor: custom.backgroundColor, aspectRatio: custom.aspectRatio, opacityThreshold: custom.opacityThreshold)
        require(dimensions(customBig.jpeg) == (1600, 1200), "Custom big dimensions")
        require(matchesColor(customBig.jpeg, [51,140,204]), "Custom preview background: \(cornerRGB(customBig.jpeg))")
        let customSmall = try ImagePipeline.makeSmall(from: customBig.jpeg, width: custom.smallWidth)
        require(dimensions(customSmall) == (640, 480), "Custom small dimensions")
        require(matchesColor(customSmall, [51,140,204]), "Custom small background")
        let customPaths = try ImagePipeline.outputPaths(for: file, destinationFolder: destFolder, settings: custom)
        require(customPaths.big.lastPathComponent == "large-example-product-photo.jpg", "Custom big filename")
        require(customPaths.small.lastPathComponent == "thumb_example-product-photo.jpg", "Custom small filename")
        let customResult = try ImagePipeline.export(source: file, destinationFolder: destFolder, settings: custom, overwrite: false)
        require(customResult.written == 2, "Custom export")
        require(dimensions(try Data(contentsOf: customPaths.big)) == (1600, 1200), "Custom big export")
        require(dimensions(try Data(contentsOf: customPaths.small)) == (640, 480), "Custom small export")
        require(try Data(contentsOf: customPaths.big) == customBig.jpeg, "Custom background preview/export mismatch")
        require(try Data(contentsOf: customPaths.small) == customSmall, "Custom background small export mismatch")
        let square = try ImagePipeline.makeBig(from: file, maxWidth: 800, aspectRatio: OutputAspectRatio(width: 1, height: 1))
        require(dimensions(square.jpeg) == (800, 800), "Square ratio")
        let portrait = try ImagePipeline.makeBig(from: file, maxWidth: 720, aspectRatio: OutputAspectRatio(width: 9, height: 16))
        require(dimensions(portrait.jpeg) == (720, 1280), "Portrait ratio")
        require(dimensions(try ImagePipeline.makeSmall(from: portrait.jpeg, width: 360)) == (360, 640), "Portrait small ratio")
        require(OutputAspectRatio(width: 1920, height: 1080).reduced == .widescreen, "Ratio reduction")
        require(!OutputAspectRatio(width: 0, height: 1).isValid, "Zero ratio accepted")
        require(!OutputAspectRatio(width: 1, height: 100).supports(pixelWidth: 2133), "Excessive output height accepted")
        let invalid = ExportSettings(bigWidth: 1600, smallWidth: 640, bigPrefix: "Same", smallPrefix: "same")
        require(!ExportSettings(opacityThreshold: -1).isValid && !ExportSettings(opacityThreshold: 21).isValid, "Invalid threshold accepted")
        require(!invalid.isValid, "Duplicate prefixes should be invalid")
        require(!ExportSettings.validPrefix("../"), "Unsafe path prefix should be invalid")
        let overlap = ExportSettings(bigPrefix: "x_", smallPrefix: "x_y-")
        let a = sub.appendingPathComponent("z.png"), b = sub.appendingPathComponent("y-z.png")
        require(ImagePipeline.conflictingSources([a, b], settings: overlap) == Set([a,b]), "Cross-prefix collision")
        let suite = "FrameBatch.test.\(UUID().uuidString)"
        let preferences = UserDefaults(suiteName: suite)!
        defer { preferences.removePersistentDomain(forName: suite) }
        require(ExportSettings.load(from: preferences) == .defaults, "Default settings")
        custom.save(to: preferences)
        require(ExportSettings.load(from: preferences) == custom, "Persisted settings")
        require(ExportSettings.load(from: preferences).opacityThreshold == 5, "Persisted opacity threshold")
        preferences.set(75, forKey: "frameBatch.opacityThreshold")
        var migrated = custom
        migrated.opacityThreshold = 20
        require(ExportSettings.load(from: preferences) == migrated, "Legacy threshold must clamp without losing other preferences")
        custom.save(to: preferences)
        require(BackgroundColor.load(from: preferences) == color, "Persisted background color")
        require(OutputAspectRatio.load(from: preferences) == ratio, "Persisted aspect ratio")
        invalid.save(to: preferences)
        require(ExportSettings.load(from: preferences) == custom, "Invalid settings replaced persisted values")
        print("PASS: scan, destination mapping, trim and opacity thresholds, default and custom sizes and names, preview parity, export, collision safety, background colors, custom aspect ratios, settings persistence, and source preservation")
    }
}
