import AppKit
import Combine
import Foundation

@MainActor
final class BatchViewModel: ObservableObject {
    @Published var confirmOverwrite = false
    @Published private(set) var pendingDestination: URL?
    @Published private(set) var lastDestination: URL?
    @Published var folder: URL?
    @Published var recursive = true
    @Published var overwrite = false
    @Published var bigWidthText: String { didSet { settingsChanged() } }
    @Published var smallWidthText: String { didSet { settingsChanged() } }
    @Published var bigPrefix: String { didSet { settingsChanged() } }
    @Published var smallPrefix: String { didSet { settingsChanged() } }
    @Published var aspectWidthText: String { didSet { settingsChanged() } }
    @Published var aspectHeightText: String { didSet { settingsChanged() } }
    @Published var opacityThreshold: Int { didSet { settingsChanged() } }
    @Published private(set) var backgroundColor: BackgroundColor { didSet { backgroundColor.save() } }
    @Published var rows: [PhotoRow] = []
    @Published var selected: URL?
    @Published var preview: BigResult?
    @Published var previewError: String?
    @Published var previewLoading = false
    @Published var scanning = false
    @Published var running = false
    @Published var stopping = false
    @Published var completed = 0
    @Published var written = 0
    @Published var skipped = 0
    @Published var failed = 0
    @Published var message = "Choose a folder containing PNG images."
    private var sourceAccess: UserSelectedFolder?
    private var pendingDestinationAccess: UserSelectedFolder?
    private var scanID = UUID()
    private var previewTask: Task<Void, Never>?

    init() {
        let saved = ExportSettings.load()
        bigWidthText = String(saved.bigWidth)
        smallWidthText = String(saved.smallWidth)
        bigPrefix = saved.bigPrefix
        smallPrefix = saved.smallPrefix
        backgroundColor = saved.backgroundColor
        aspectWidthText = String(saved.aspectRatio.width)
        aspectHeightText = String(saved.aspectRatio.height)
        opacityThreshold = saved.opacityThreshold
    }

    var aspectRatio: OutputAspectRatio? {
        guard let width = Int(aspectWidthText), let height = Int(aspectHeightText) else { return nil }
        let ratio = OutputAspectRatio(width: width, height: height)
        return ratio.isValid ? ratio : nil
    }

    var settings: ExportSettings? {
        guard let bigWidth = Int(bigWidthText), let smallWidth = Int(smallWidthText), let aspectRatio else { return nil }
        let settings = ExportSettings(bigWidth: bigWidth, smallWidth: smallWidth, bigPrefix: bigPrefix, smallPrefix: smallPrefix, backgroundColor: backgroundColor, aspectRatio: aspectRatio, opacityThreshold: opacityThreshold)
        return settings.isValid ? settings : nil
    }

    var settingsError: String? {
        guard let big = Int(bigWidthText), let small = Int(smallWidthText),
              ExportSettings.allowedWidths.contains(big), ExportSettings.allowedWidths.contains(small) else {
            return "Widths must be whole numbers from 16 to 16,384 px."
        }
        guard ExportSettings.allowedOpacityThresholds.contains(opacityThreshold) else { return "Opacity threshold must be between 0 and 20%." }
        guard let aspectRatio else { return "Aspect ratio must contain two positive whole numbers, up to 16,384." }
        guard aspectRatio.supports(pixelWidth: big), aspectRatio.supports(pixelWidth: small) else {
            return "The selected widths and ratio must produce output heights between 1 and 16,384 px."
        }
        guard ExportSettings.validPrefix(bigPrefix), ExportSettings.validPrefix(smallPrefix) else {
            return "Prefixes may contain up to 64 letters, numbers, hyphens, or underscores."
        }
        guard bigPrefix.lowercased() != smallPrefix.lowercased() else { return "Big and small prefixes must differ." }
        return nil
    }

    var canExport: Bool { sourceAccess != nil && settings != nil && !running && !scanning && rows.contains { $0.status != "Name conflict" } }

    private func settingsChanged() {
        settings?.save()
        refreshNameConflicts()
    }

    private func refreshNameConflicts() {
        guard !running else { return }
        guard let settings else {
            for i in rows.indices { rows[i].status = "Ready" }
            return
        }
        let conflicts = ImagePipeline.conflictingSources(rows.map(\.url), settings: settings)
        for i in rows.indices { rows[i].status = conflicts.contains(rows[i].url) ? "Name conflict" : "Ready" }
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose PNG Folder"
        panel.prompt = "Choose Folder"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = folder
        guard panel.runModal() == .OK, let url = panel.url else { return }
        sourceAccess = UserSelectedFolder(openPanelURL: url)
        folder = url
        scan()
    }

    func scan() {
        guard let sourceAccess, !running else { return }
        let folder = sourceAccess.url
        let deep = recursive
        let id = UUID()
        scanID = id
        scanning = true
        selected = nil
        previewTask?.cancel()
        preview = nil
        previewError = nil
        previewLoading = false
        rows = []
        completed = 0
        message = "Scanning folder…"
        Task {
            do {
                let records = try await Task.detached(priority: .userInitiated) {
                    try sourceAccess.withAccess { try ImagePipeline.scan(folder: $0, recursive: deep) }
                }.value
                guard scanID == id else { return }
                let prefix = folder.path.hasSuffix("/") ? folder.path : folder.path + "/"
                rows = records.map { item in
                    let relative = item.path.hasPrefix(prefix) ? String(item.path.dropFirst(prefix.count)) : item.lastPathComponent
                    return PhotoRow(url: item, relativePath: relative)
                }
                refreshNameConflicts()
                message = records.isEmpty ? "No PNG files found." : "\(records.count) PNG file\(records.count == 1 ? "" : "s") found."
                if rows.contains(where: { $0.status == "Name conflict" }) { message += " Conflicting output names will be skipped." }
            } catch {
                guard scanID == id else { return }
                message = "Scan failed: \(error.localizedDescription)"
            }
            scanning = false
        }
    }

    func chooseBackgroundColor(_ color: NSColor) {
        guard !running, let rgb = color.usingColorSpace(.sRGB) else { return }
        let selectedColor = BackgroundColor(
            red: min(1, max(0, Double(rgb.redComponent))),
            green: min(1, max(0, Double(rgb.greenComponent))),
            blue: min(1, max(0, Double(rgb.blueComponent)))
        )
        if selectedColor.isValid { backgroundColor = selectedColor }
    }

    func resetBackgroundColor() {
        guard !running else { return }
        backgroundColor = .white
    }

    func resetAspectRatio() {
        guard !running else { return }
        aspectWidthText = String(OutputAspectRatio.widescreen.width)
        aspectHeightText = String(OutputAspectRatio.widescreen.height)
    }

    func updatePreview() {
        previewTask?.cancel()
        preview = nil
        previewError = nil
        guard let url = selected, let sourceAccess else { previewLoading = false; return }
        guard let maxWidth = Int(bigWidthText), let ratio = aspectRatio, ratio.supports(pixelWidth: maxWidth),
              ExportSettings.allowedOpacityThresholds.contains(opacityThreshold) else {
            previewLoading = false
            previewError = "Enter a valid big width, aspect ratio, and opacity threshold to preview."
            return
        }
        previewLoading = true
        let color = backgroundColor
        let threshold = opacityThreshold
        previewTask = Task {
            // Debounce selection changes, so navigating the file list avoids extra work.
            do {
                try await Task.sleep(for: .milliseconds(180))
                let result = try await Task.detached(priority: .userInitiated) {
                    try sourceAccess.withAccess { _ in
                        try autoreleasepool { try ImagePipeline.makeBig(from: url, maxWidth: maxWidth, backgroundColor: color, aspectRatio: ratio, opacityThreshold: threshold) }
                    }
                }.value
                guard !Task.isCancelled, selected == url else { return }
                preview = result
                previewLoading = false
            } catch {
                guard !Task.isCancelled, selected == url else { return }
                previewError = error.localizedDescription
                previewLoading = false
            }
        }
    }

    func chooseExportDestination() {
        guard canExport, let folder else { return }
        let panel = NSOpenPanel()
        panel.title = "Choose Export Destination"
        panel.message = "Big and small JPGs will be saved here. Source subfolders will be preserved."
        panel.prompt = "Export Here"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = lastDestination ?? folder
        guard panel.runModal() == .OK, let url = panel.url else { return }
        pendingDestinationAccess = UserSelectedFolder(openPanelURL: url)
        pendingDestination = url
        if overwrite { confirmOverwrite = true } else { export() }
    }

    func cancelExportDestination() {
        pendingDestinationAccess = nil
        pendingDestination = nil
    }

    func export() {
        guard canExport, let sourceAccess, let destinationAccess = pendingDestinationAccess, let settings else {
            cancelExportDestination()
            return
        }
        lastDestination = destinationAccess.url
        // The async batch owns the selected destination until it finishes.
        pendingDestinationAccess = nil
        pendingDestination = nil
        running = true
        stopping = false
        completed = 0
        written = 0
        skipped = 0
        failed = 0
        let replace = overwrite
        for i in rows.indices where rows[i].status != "Name conflict" { rows[i].status = "Queued" }
        Task {
            for i in rows.indices {
                if stopping { break }
                let url = rows[i].url
                if rows[i].status == "Name conflict" {
                    failed += 1
                    completed += 1
                    continue
                }
                rows[i].status = "Processing"
                message = "Processing \(completed + 1) of \(rows.count)…"
                do {
                    let result = try await Task.detached(priority: .utility) {
                        try sourceAccess.withAccess { sourceRoot in
                            try destinationAccess.withAccess { destinationRoot in
                                try autoreleasepool {
                                    let destinationFolder = try ImagePipeline.destinationFolder(for: url, sourceRoot: sourceRoot, destinationRoot: destinationRoot)
                                    return try ImagePipeline.export(source: url, destinationFolder: destinationFolder, settings: settings, overwrite: replace)
                                }
                            }
                        }
                    }.value
                    written += result.written
                    skipped += result.skipped
                    rows[i].status = result.written == 0 ? "Already exists" :
                        result.skipped > 0 ? "Exported \(result.written) · skipped \(result.skipped)" : "Exported"
                } catch {
                    failed += 1
                    rows[i].status = "Error: \(error.localizedDescription)"
                }
                completed += 1
            }
            let cancelled = stopping
            if cancelled {
                for i in rows.indices where rows[i].status == "Queued" { rows[i].status = "Not processed" }
            }
            running = false
            stopping = false
            message = "\(cancelled ? "Stopped" : "Finished"): \(written) JPEGs created, \(skipped) skipped, \(failed) source errors."
        }
    }
}
