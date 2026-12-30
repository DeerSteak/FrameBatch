import Foundation

/// Width-to-height ratio of the composited JPEG canvas.
struct OutputAspectRatio: Equatable, Sendable {
    var width: Int
    var height: Int

    static let widescreen = OutputAspectRatio(width: 16, height: 9)
    static let allowedComponents = 1...16384

    var isValid: Bool {
        Self.allowedComponents.contains(width) && Self.allowedComponents.contains(height)
    }

    var reduced: OutputAspectRatio {
        guard isValid else { return .widescreen }
        var a = width
        var b = height
        while b != 0 { (a, b) = (b, a % b) }
        return OutputAspectRatio(width: width / a, height: height / a)
    }

    func height(for pixelWidth: Int) -> Int {
        guard isValid else { return 0 }
        return max(1, Int((Double(pixelWidth) * Double(height) / Double(width)).rounded()))
    }

    func supports(pixelWidth: Int) -> Bool {
        guard isValid, ExportSettings.allowedWidths.contains(pixelWidth) else { return false }
        let exactHeight = Double(pixelWidth) * Double(height) / Double(width)
        return exactHeight >= 0.5 && self.height(for: pixelWidth) <= ExportSettings.allowedWidths.upperBound
    }

    static func load(from defaults: UserDefaults = .standard) -> OutputAspectRatio {
        let ratio = OutputAspectRatio(
            width: defaults.object(forKey: "frameBatch.aspectWidth") as? Int ?? widescreen.width,
            height: defaults.object(forKey: "frameBatch.aspectHeight") as? Int ?? widescreen.height
        )
        return ratio.isValid ? ratio : .widescreen
    }

    func save(to defaults: UserDefaults = .standard) {
        guard isValid else { return }
        defaults.set(width, forKey: "frameBatch.aspectWidth")
        defaults.set(height, forKey: "frameBatch.aspectHeight")
    }
}
