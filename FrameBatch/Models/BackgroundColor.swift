import Foundation

/// Opaque sRGB components used to fill the output canvas.
struct BackgroundColor: Codable, Equatable, Sendable {
    var red: Double
    var green: Double
    var blue: Double

    static let white = BackgroundColor(red: 1, green: 1, blue: 1)
    private static let preferenceKey = "frameBatch.backgroundColor"

    var isValid: Bool {
        [red, green, blue].allSatisfy { $0.isFinite && (0...1).contains($0) }
    }

    static func load(from defaults: UserDefaults = .standard) -> BackgroundColor {
        guard let data = defaults.data(forKey: preferenceKey),
              let color = try? JSONDecoder().decode(BackgroundColor.self, from: data),
              color.isValid else { return .white }
        return color
    }

    func save(to defaults: UserDefaults = .standard) {
        guard isValid, let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.preferenceKey)
    }
}
