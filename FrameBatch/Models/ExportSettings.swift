import Foundation

struct ExportSettings: Sendable, Equatable {
    var bigWidth = 2133
    var smallWidth = 708
    var bigPrefix = "big_"
    var smallPrefix = "small_"
    var backgroundColor = BackgroundColor.white
    var aspectRatio = OutputAspectRatio.widescreen
    var opacityThreshold = 2

    static let defaults = ExportSettings()
    static let allowedWidths = 16...16384
    static let allowedOpacityThresholds = 0...20

    static func validPrefix(_ value: String) -> Bool {
        value.utf8.count <= 64 && value.utf8.allSatisfy {
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
        }
    }

    var isValid: Bool {
        Self.allowedWidths.contains(bigWidth) &&
        Self.allowedWidths.contains(smallWidth) &&
        Self.allowedOpacityThresholds.contains(opacityThreshold) &&
        Self.validPrefix(bigPrefix) && Self.validPrefix(smallPrefix) &&
        bigPrefix.lowercased() != smallPrefix.lowercased() && backgroundColor.isValid &&
        aspectRatio.supports(pixelWidth: bigWidth) && aspectRatio.supports(pixelWidth: smallWidth)
    }

    static func load(from defaults: UserDefaults = .standard) -> ExportSettings {
        let savedThreshold = defaults.object(forKey: "frameBatch.opacityThreshold") as? Int ?? Self.defaults.opacityThreshold
        // Preserve the remaining preferences when migrating from the former 0–99% range.
        let threshold = min(max(savedThreshold, allowedOpacityThresholds.lowerBound), allowedOpacityThresholds.upperBound)
        let settings = ExportSettings(
            bigWidth: defaults.object(forKey: "frameBatch.bigWidth") as? Int ?? Self.defaults.bigWidth,
            smallWidth: defaults.object(forKey: "frameBatch.smallWidth") as? Int ?? Self.defaults.smallWidth,
            bigPrefix: defaults.string(forKey: "frameBatch.bigPrefix") ?? Self.defaults.bigPrefix,
            smallPrefix: defaults.string(forKey: "frameBatch.smallPrefix") ?? Self.defaults.smallPrefix,
            backgroundColor: BackgroundColor.load(from: defaults),
            aspectRatio: OutputAspectRatio.load(from: defaults),
            opacityThreshold: threshold)
        return settings.isValid ? settings : Self.defaults
    }

    func save(to defaults: UserDefaults = .standard) {
        guard isValid else { return }
        defaults.set(bigWidth, forKey: "frameBatch.bigWidth")
        defaults.set(smallWidth, forKey: "frameBatch.smallWidth")
        defaults.set(bigPrefix, forKey: "frameBatch.bigPrefix")
        defaults.set(smallPrefix, forKey: "frameBatch.smallPrefix")
        backgroundColor.save(to: defaults)
        aspectRatio.save(to: defaults)
        defaults.set(opacityThreshold, forKey: "frameBatch.opacityThreshold")
    }
}
