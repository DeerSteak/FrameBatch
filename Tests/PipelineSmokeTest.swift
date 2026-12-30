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
        let dest = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        require(CGImageDestinationFinalize(dest), "PNG fixture failed")
        let original = try Data(contentsOf: file)
        require(try! ImagePipeline.scan(folder: folder, recursive: false).isEmpty, "Top-level scan")
        let found = try ImagePipeline.scan(folder: folder, recursive: true)
        require(found.map { $0.resolvingSymlinksInPath().path } == [file.resolvingSymlinksInPath().path], "Recursive scan: \(found)")
        let big = try ImagePipeline.makeBig(from: file)
        require(big.topTrim == 900 && big.bottomTrim == 1100, "Unexpected alpha bounds: \(big.topTrim), \(big.bottomTrim)")
        require(big.width == 2133 && big.height == 1200, "Big dimensions")
        require(dimensions(big.jpeg) == (2133, 1200), "Big JPEG dimensions")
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
        let custom = ExportSettings(bigWidth: 1600, smallWidth: 640, bigPrefix: "large-", smallPrefix: "thumb_")
        let customBig = try ImagePipeline.makeBig(from: file, maxWidth: custom.bigWidth)
        require(dimensions(customBig.jpeg) == (1600, 900), "Custom big dimensions")
        let customSmall = try ImagePipeline.makeSmall(from: customBig.jpeg, width: custom.smallWidth)
        require(dimensions(customSmall) == (640, 360), "Custom small dimensions")
        let customPaths = try ImagePipeline.outputPaths(for: file, destinationFolder: destFolder, settings: custom)
        require(customPaths.big.lastPathComponent == "large-example-product-photo.jpg", "Custom big filename")
        require(customPaths.small.lastPathComponent == "thumb_example-product-photo.jpg", "Custom small filename")
        let customResult = try ImagePipeline.export(source: file, destinationFolder: destFolder, settings: custom, overwrite: false)
        require(customResult.written == 2, "Custom export")
        require(dimensions(try Data(contentsOf: customPaths.big)) == (1600, 900), "Custom big export")
        require(dimensions(try Data(contentsOf: customPaths.small)) == (640, 360), "Custom small export")
        let invalid = ExportSettings(bigWidth: 1600, smallWidth: 640, bigPrefix: "Same", smallPrefix: "same")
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
        invalid.save(to: preferences)
        require(ExportSettings.load(from: preferences) == custom, "Invalid settings replaced persisted values")
        print("PASS: scan, destination mapping, trim, default and custom sizes and names, preview parity, export, collision safety, settings persistence, and source preservation")
    }
}
