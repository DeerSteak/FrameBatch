import AppKit
import Combine
import SwiftUI

struct PhotoRow: Identifiable {
    let url: URL
    let relativePath: String
    var status: String = "Ready"
    var id: URL { url }
}

@MainActor
final class BatchModel: ObservableObject {
    @Published var confirmOverwrite = false
    @Published private(set) var pendingDestination: URL?
    @Published private(set) var lastDestination: URL?
    @Published var folder: URL?
    @Published var recursive = true
    @Published var overwrite = false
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
    private var scanID = UUID()
    private var previewTask: Task<Void, Never>?

    var canExport: Bool { !running && !scanning && rows.contains { $0.status != "Name conflict" } }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose PNG Folder"
        panel.prompt = "Choose Folder"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = folder
        guard panel.runModal() == .OK, let url = panel.url else { return }
        folder = url
        scan()
    }

    func scan() {
        guard let folder, !running else { return }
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
                    try ImagePipeline.scan(folder: folder, recursive: deep)
                }.value
                guard scanID == id else { return }
                let prefix = folder.path.hasSuffix("/") ? folder.path : folder.path + "/"
                var targets: [String: [URL]] = [:]
                for item in records {
                    if let output = try? ImagePipeline.outputPaths(for: item) {
                        targets[output.big.path.lowercased(), default: []].append(item)
                    }
                }
                let conflicts = Set(targets.values.filter { $0.count > 1 }.flatMap { $0 })
                rows = records.map { item in
                    let relative = item.path.hasPrefix(prefix) ? String(item.path.dropFirst(prefix.count)) : item.lastPathComponent
                    let status = conflicts.contains(item) || (try? ImagePipeline.outputPaths(for: item)) == nil ? "Name conflict" : "Ready"
                    return PhotoRow(url: item, relativePath: relative, status: status)
                }
                message = records.isEmpty ? "No PNG files found." : "\(records.count) PNG file\(records.count == 1 ? "" : "s") found."
                if !conflicts.isEmpty { message += " Conflicting output names will be skipped." }
            } catch {
                guard scanID == id else { return }
                message = "Scan failed: \(error.localizedDescription)"
            }
            scanning = false
        }
    }

    func updatePreview() {
        previewTask?.cancel()
        preview = nil
        previewError = nil
        guard let url = selected else { previewLoading = false; return }
        previewLoading = true
        previewTask = Task {
            // Debounce selection changes, so navigating the file list avoids extra work.
            do {
                try await Task.sleep(for: .milliseconds(180))
                let result = try await Task.detached(priority: .userInitiated) {
                    try autoreleasepool { try ImagePipeline.makeBig(from: url) }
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
        pendingDestination = url
        if overwrite { confirmOverwrite = true } else { export() }
    }

    func cancelExportDestination() {
        pendingDestination = nil
    }

    func export() {
        guard canExport, let sourceRoot = folder, let destinationRoot = pendingDestination else { return }
        lastDestination = destinationRoot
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
                        try autoreleasepool {
                            let destinationFolder = try ImagePipeline.destinationFolder(for: url, sourceRoot: sourceRoot, destinationRoot: destinationRoot)
                            return try ImagePipeline.export(source: url, destinationFolder: destinationFolder, overwrite: replace)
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

struct ContentView: View {
    @StateObject private var model = BatchModel()

    var body: some View {
        VStack(spacing: 0) {
            controls.padding(20)
            Divider()
            HSplitView {
                fileList
                    .frame(minWidth: 380, idealWidth: 450)
                previewPane
                    .frame(minWidth: 370)
            }
            Divider()
            footer.padding(.horizontal, 20).padding(.vertical, 14)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onChange(of: model.recursive) { _, _ in model.scan() }
        .onChange(of: model.selected) { _, _ in model.updatePreview() }
        .confirmationDialog("Replace existing JPEGs?", isPresented: $model.confirmOverwrite, titleVisibility: .visible) {
            Button("Replace and Export", role: .destructive) { model.export() }
            Button("Cancel", role: .cancel) { model.cancelExportDestination() }
        } message: {
            Text("Existing big_ and small_ JPEGs in \(model.pendingDestination?.path ?? "the selected destination") will be replaced. Original PNGs will not be changed.")
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .firstTextBaseline) {
                Text("FrameBatch").font(.system(size: 25, weight: .semibold))
                Spacer()
                Text("PNG → JPEG").font(.callout).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Button(action: model.chooseFolder) {
                    Label("Choose Folder…", systemImage: "folder")
                }.disabled(model.running)
                Text(model.folder?.path ?? "No folder selected")
                    .font(.callout).foregroundStyle(model.folder == nil ? .secondary : .primary)
                    .lineLimit(1).truncationMode(.middle)
                    .help(model.folder?.path ?? "")
                Spacer()
                Button { model.scan() } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                    .disabled(model.folder == nil || model.scanning || model.running)
            }
            HStack(spacing: 22) {
                Toggle("Include subfolders", isOn: $model.recursive)
                Toggle("Replace existing JPEGs", isOn: $model.overwrite)
                Spacer()
            }.disabled(model.running)
        }
    }

    private var fileList: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Source files").font(.headline)
                Spacer()
                Text("\(model.rows.count) PNGs").foregroundStyle(.secondary).font(.callout)
            }.padding(14)
            Divider()
            if model.rows.isEmpty {
                VStack(spacing: 10) {
                    if model.scanning { ProgressView().controlSize(.small) }
                    else { Image(systemName: "photo.on.rectangle.angled").font(.system(size: 31)).foregroundStyle(.secondary) }
                    Text(model.scanning ? "Scanning…" : model.folder == nil ? "Choose a folder to begin" : "No PNG files").foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Table(model.rows, selection: $model.selected) {
                    TableColumn("PNG") { row in
                        Text(row.relativePath).lineLimit(2).help(row.url.path)
                    }.width(min: 160, ideal: 285)
                    TableColumn("Status") { row in
                        Text(row.status)
                            .font(.callout)
                            .foregroundStyle(row.status.hasPrefix("Error") || row.status == "Name conflict" ? Color.red : Color.secondary)
                            .help(row.status)
                    }.width(min: 95, ideal: 130)
                }.tableStyle(.inset(alternatesRowBackgrounds: true))
            }
        }
    }

    private var previewPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Big JPEG preview").font(.headline)
                Spacer()
                if let preview = model.preview { Text("\(preview.width) × \(preview.height) px").font(.callout).foregroundStyle(.secondary) }
            }.padding(14)
            Divider()
            if let preview = model.preview, let image = NSImage(data: preview.jpeg) {
                VStack(alignment: .leading, spacing: 12) {
                    GeometryReader { geometry in
                        Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                            .frame(maxWidth: geometry.size.width, maxHeight: geometry.size.height)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .padding(10)
                    .background(Color(nsColor: .underPageBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                    VStack(alignment: .leading, spacing: 4) {
                        if let url = model.selected, let paths = try? ImagePipeline.outputPaths(for: url) {
                            Text(paths.big.lastPathComponent).font(.callout.weight(.medium)).lineLimit(2).textSelection(.enabled)
                        }
                        Text("Source: \(preview.originalWidth) × \(preview.originalHeight) px  ·  Vertical trim: \(preview.topTrim + preview.bottomTrim) px")
                            .font(.caption).foregroundStyle(.secondary)
                        Text("White background · JPEG 95% · Small copy: 708 px wide")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(14)
            } else {
                VStack(spacing: 10) {
                    if model.previewLoading {
                        ProgressView().controlSize(.small)
                        Text("Preparing preview…").foregroundStyle(.secondary)
                    } else if let error = model.previewError {
                        Image(systemName: "exclamationmark.triangle").font(.system(size: 28)).foregroundStyle(.secondary)
                        Text(error).foregroundStyle(.secondary)
                    } else {
                        Image(systemName: "photo").font(.system(size: 34)).foregroundStyle(.secondary)
                        Text("Select a PNG to preview its output").foregroundStyle(.secondary)
                    }
                }.padding().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text(model.message).font(.callout).lineLimit(2)
                if let destination = model.lastDestination {
                    Text("Destination: \(destination.path)").font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(destination.path)
                }
                if model.running {
                    ProgressView(value: Double(model.completed), total: Double(max(1, model.rows.count)))
                        .progressViewStyle(.linear).frame(maxWidth: 300)
                } else {
                    Text("White 16:9 · Big: up to 2133 × 1200 · Small: 708 × 398")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if model.running {
                Button(model.stopping ? "Stopping…" : "Stop") { model.stopping = true }.disabled(model.stopping)
            }
            Button {
                model.chooseExportDestination()
            } label: {
                Label("Export JPGs", systemImage: "square.and.arrow.down")
                    .padding(.horizontal, 7).padding(.vertical, 4)
            }.buttonStyle(.borderedProminent).controlSize(.large).disabled(!model.canExport)
        }
    }
}
