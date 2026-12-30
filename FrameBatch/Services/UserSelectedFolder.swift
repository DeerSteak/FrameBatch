import Foundation

/// Owns the security scope granted by an NSOpenPanel until all users of the
/// selected folder (including detached tasks) have finished.
final class UserSelectedFolder: Sendable {
    let url: URL

    init(openPanelURL: URL) {
        // AppKit starts security-scoped access for URLs returned by an open
        // panel. Adopt that access rather than starting a second scope.
        self.url = openPanelURL
    }

    deinit {
        url.stopAccessingSecurityScopedResource()
    }

    /// Retain the panel grant for the duration of synchronous filesystem work.
    func withAccess<Result>(_ operation: (URL) throws -> Result) rethrows -> Result {
        try withExtendedLifetime(self) { try operation(url) }
    }
}
