import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

enum ImagePipeline {
    static func outputPaths(for source: URL, destinationFolder: URL? = nil, settings: ExportSettings = .defaults) throws -> OutputPaths {
        guard settings.isValid else { throw PipelineError.invalidSettings }
        let stem = source.deletingPathExtension().lastPathComponent.lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        guard !stem.isEmpty else { throw PipelineError.blankName }
        let folder = destinationFolder ?? source.deletingLastPathComponent()
        return OutputPaths(big: folder.appendingPathComponent("\(settings.bigPrefix)\(stem).jpg"),
                           small: folder.appendingPathComponent("\(settings.smallPrefix)\(stem).jpg"))
    }

    static func conflictingSources(_ sources: [URL], settings: ExportSettings) -> Set<URL> {
        var targets: [String: Set<URL>] = [:]
        var invalid = Set<URL>()
        for source in sources {
            guard let output = try? outputPaths(for: source, settings: settings) else {
                invalid.insert(source)
                continue
            }
            for path in [output.big, output.small] {
                targets[path.path.lowercased(), default: []].insert(source)
            }
        }
        return Set(targets.values.filter { $0.count > 1 }.flatMap { $0 }).union(invalid)
    }

    // Mirror source-relative parent directories inside the selected destination.
    static func destinationFolder(for source: URL, sourceRoot: URL, destinationRoot: URL) throws -> URL {
        let root = sourceRoot.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        let parent = source.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL.pathComponents
        guard parent.starts(with: root) else { throw PipelineError.outsideSource }
        let destination = destinationRoot.resolvingSymlinksInPath().standardizedFileURL
        var folder = destination
        for component in parent.dropFirst(root.count) {
            folder.appendPathComponent(component, isDirectory: true)
        }
        let resolved = folder.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        guard resolved.starts(with: destination.pathComponents) else { throw PipelineError.outsideDestination }
        return folder
    }

    static func scan(folder: URL, recursive: Bool) throws -> [URL] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey]
        var urls: [URL] = []
        if recursive {
            var scanError: Error?
            guard let enumerator = fm.enumerator(at: folder, includingPropertiesForKeys: keys,
                                                 options: [.skipsHiddenFiles, .skipsPackageDescendants],
                                                 errorHandler: { _, error in scanError = error; return false }) else {
                throw CocoaError(.fileReadNoSuchFile)
            }
            for case let url as URL in enumerator { urls.append(url) }
            if let scanError { throw scanError }
        } else {
            urls = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
        }
        return try urls.filter { url in
            guard url.pathExtension.lowercased() == "png" else { return false }
            let values = try url.resourceValues(forKeys: Set(keys))
            return values.isRegularFile == true && values.isSymbolicLink != true
        }.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    static func makeBig(from sourceURL: URL, maxWidth: Int = ExportSettings.defaults.bigWidth, backgroundColor: BackgroundColor = .white, aspectRatio: OutputAspectRatio = .widescreen, opacityThreshold: Int = ExportSettings.defaults.opacityThreshold) throws -> BigResult {
        guard aspectRatio.supports(pixelWidth: maxWidth), backgroundColor.isValid,
              ExportSettings.allowedOpacityThresholds.contains(opacityThreshold) else { throw PipelineError.invalidSettings }
        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
              let raw = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        else { throw PipelineError.unreadable }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let orientation = properties?[kCGImagePropertyOrientation] as? Int ?? 1
        let original: CGImage
        if orientation != 1 {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(raw.width, raw.height),
                kCGImageSourceShouldCacheImmediately: true
            ]
            guard let oriented = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                throw PipelineError.unreadable
            }
            original = oriented
        } else { original = raw }
        let (image, top, bottom) = try trimVertical(original, opacityThreshold: opacityThreshold)
        let ratio = aspectRatio.reduced
        let steps = max((image.width + ratio.width - 1) / ratio.width,
                        (image.height + ratio.height - 1) / ratio.height)
        let maxHeight = aspectRatio.height(for: maxWidth)
        let capped = steps * ratio.width > maxWidth || steps * ratio.height > maxHeight
        let cw = capped ? maxWidth : steps * ratio.width
        let ch = capped ? maxHeight : steps * ratio.height
        let scale = min(1, Double(cw) / Double(image.width), Double(ch) / Double(image.height))
        let tw = max(1, Int((Double(image.width) * scale).rounded()))
        let th = max(1, Int((Double(image.height) * scale).rounded()))
        let rendered = try composite(image, width: cw, height: ch, drawWidth: tw, drawHeight: th, backgroundColor: backgroundColor)
        return BigResult(jpeg: try jpeg(rendered), width: cw, height: ch,
                         originalWidth: original.width, originalHeight: original.height, topTrim: top, bottomTrim: bottom)
    }

    static func makeSmall(from bigJPEG: Data, width: Int = ExportSettings.defaults.smallWidth) throws -> Data {
        guard ExportSettings.allowedWidths.contains(width) else { throw PipelineError.invalidSettings }
        guard let source = CGImageSourceCreateWithData(bigJPEG as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw PipelineError.unreadable }
        let h = max(1, Int((Double(image.height) * Double(width) / Double(image.width)).rounded()))
        guard h <= ExportSettings.allowedWidths.upperBound else { throw PipelineError.invalidSettings }
        let rendered = try composite(image, width: width, height: h, drawWidth: width, drawHeight: h)
        return try jpeg(rendered)
    }

    static func export(source: URL, destinationFolder: URL? = nil, settings: ExportSettings = .defaults, overwrite: Bool) throws -> ExportResult {
        guard settings.isValid else { throw PipelineError.invalidSettings }
        let paths = try outputPaths(for: source, destinationFolder: destinationFolder, settings: settings)
        let fm = FileManager.default
        let writeBig = overwrite || !fm.fileExists(atPath: paths.big.path)
        let writeSmall = overwrite || !fm.fileExists(atPath: paths.small.path)
        guard writeBig || writeSmall else { return ExportResult(written: 0, skipped: 2) }
        let bigData = writeBig ? try makeBig(from: source, maxWidth: settings.bigWidth, backgroundColor: settings.backgroundColor, aspectRatio: settings.aspectRatio, opacityThreshold: settings.opacityThreshold).jpeg : try Data(contentsOf: paths.big)
        let smallData = writeSmall ? try makeSmall(from: bigData, width: settings.smallWidth) : nil
        // Encode both before modifying the filesystem; never modify the source.
        try fm.createDirectory(at: paths.big.deletingLastPathComponent(), withIntermediateDirectories: true)
        if writeBig { try write(bigData, to: paths.big, overwrite: overwrite) }
        if let smallData { try write(smallData, to: paths.small, overwrite: overwrite) }
        let count = (writeBig ? 1 : 0) + (writeSmall ? 1 : 0)
        return ExportResult(written: count, skipped: 2-count)
    }

    private static func write(_ data: Data, to url: URL, overwrite: Bool) throws {
        try data.write(to: url, options: overwrite ? [.atomic] : [.withoutOverwriting])
    }

    private static func trimVertical(_ image: CGImage, opacityThreshold: Int) throws -> (CGImage, Int, Int) {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return (image, 0, 0)
        default: break
        }
        let w = image.width, h = image.height, stride = image.width * 4
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: stride,
                                  space: space, bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue),
              let raw = ctx.data else { throw PipelineError.canvas }
        ctx.setBlendMode(.copy)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let bytes = raw.assumingMemoryBound(to: UInt8.self)
        // An integer percentage is converted to the highest alpha value to ignore.
        let ignoredAlpha = UInt8(opacityThreshold * 255 / 100)
        func visible(_ row: Int) -> Bool {
            let rowStart = bytes + row * stride
            for x in 0..<w where rowStart[x*4+3] > ignoredAlpha { return true }
            return false
        }
        var top = 0, bottom = h
        while top < h && !visible(top) { top += 1 }
        // If no pixel exceeds the threshold, retain the original bounds rather than discard the image.
        guard top < h else { return (image, 0, 0) }
        while bottom > top && !visible(bottom - 1) { bottom -= 1 }
        if top == 0 && bottom == h { return (image, 0, 0) }
        guard let normalized = ctx.makeImage(),
              let crop = normalized.cropping(to: CGRect(x: 0, y: top, width: w, height: bottom-top))
        else { throw PipelineError.crop }
        return (crop, top, h-bottom)
    }

    private static func composite(_ image: CGImage, width: Int, height: Int, drawWidth: Int, drawHeight: Int, backgroundColor: BackgroundColor = .white) throws -> CGImage {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw PipelineError.canvas }
        guard let fillColor = CGColor(colorSpace: space, components: [
            CGFloat(backgroundColor.red), CGFloat(backgroundColor.green), CGFloat(backgroundColor.blue), 1
        ]) else { throw PipelineError.canvas }
        ctx.setFillColor(fillColor)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: (width-drawWidth)/2, y: (height-drawHeight)/2, width: drawWidth, height: drawHeight))
        guard let result = ctx.makeImage() else { throw PipelineError.canvas }
        return result
    }

    private static func jpeg(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw PipelineError.encoding }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw PipelineError.encoding }
        guard let check = CGImageSourceCreateWithData(data, nil),
              CGImageSourceGetType(check) as String? == UTType.jpeg.identifier,
              let props = CGImageSourceCopyPropertiesAtIndex(check, 0, nil) as? [CFString: Any],
              props[kCGImagePropertyPixelWidth] as? Int == image.width,
              props[kCGImagePropertyPixelHeight] as? Int == image.height else { throw PipelineError.verification }
        return data as Data
    }
}
