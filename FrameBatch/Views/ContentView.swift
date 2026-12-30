import AppKit
import SwiftUI

struct ContentView: View {
    @StateObject private var model = BatchViewModel()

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
        .onChange(of: model.bigWidthText) { _, _ in model.updatePreview() }
        .onChange(of: model.backgroundColor) { _, _ in model.updatePreview() }
        .onChange(of: model.aspectRatio) { _, _ in model.updatePreview() }
        .onChange(of: model.opacityThreshold) { _, _ in model.updatePreview() }
        .onChange(of: model.confirmOverwrite) { _, presented in
            if !presented && !model.running { model.cancelExportDestination() }
        }
        .confirmationDialog("Replace existing JPEGs?", isPresented: $model.confirmOverwrite, titleVisibility: .visible) {
            Button("Replace and Export", role: .destructive) { model.export() }
            Button("Cancel", role: .cancel) { model.cancelExportDestination() }
        } message: {
            Text("Existing output JPEGs in \(model.pendingDestination?.path ?? "the selected destination") will be replaced. Original PNGs will not be changed.")
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("FrameBatch").font(.system(size: 25, weight: .semibold))
                Spacer()
                Text("PNG → JPEG").font(.callout).foregroundStyle(.secondary)
            }
            sourceSettings
            HStack(alignment: .top, spacing: 12) {
                imageProcessingSettings
                jpegOutputSettings
            }
            if let error = model.settingsError {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(.caption).foregroundStyle(.red)
            }
        }
    }

    private var sourceSettings: some View {
        GroupBox("Source folder") {
            HStack(spacing: 12) {
                Button(action: model.chooseFolder) {
                    Label("Choose Folder…", systemImage: "folder")
                }.disabled(model.running)
                Text(model.folder?.path ?? "No folder selected")
                    .font(.callout).foregroundStyle(model.folder == nil ? .secondary : .primary)
                    .lineLimit(1).truncationMode(.middle)
                    .help(model.folder?.path ?? "")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Toggle("Include subfolders", isOn: $model.recursive)
                    .fixedSize()
                    .disabled(model.running)
                Button { model.scan() } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                    .disabled(model.folder == nil || model.scanning || model.running)
            }
            .padding(.vertical, 3)
        }
    }

    private var imageProcessingSettings: some View {
        GroupBox("Image processing") {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    Text("Opacity threshold")
                    HStack(spacing: 6) {
                        Slider(value: Binding(
                            get: { Double(model.opacityThreshold) },
                            set: { model.opacityThreshold = Int($0.rounded()) }
                        ), in: Double(ExportSettings.allowedOpacityThresholds.lowerBound)...Double(ExportSettings.allowedOpacityThresholds.upperBound), step: 1)
                            .frame(minWidth: 90, idealWidth: 125, maxWidth: 160)
                            .accessibilityLabel("Opacity threshold")
                            .accessibilityValue("\(model.opacityThreshold) percent")
                        Text("\(model.opacityThreshold)%")
                            .monospacedDigit()
                            .frame(width: 34, alignment: .trailing)
                            .foregroundStyle(.secondary)
                    }
                    .help("Ignore pixels at or below this opacity when finding the top and bottom edges. Use 0% to preserve all nontransparent pixels.")
                }
                GridRow {
                    Text("Aspect ratio")
                    HStack(spacing: 6) {
                        aspectComponent("width", text: $model.aspectWidthText, defaultValue: OutputAspectRatio.widescreen.width)
                        Text(":").foregroundStyle(.secondary)
                        aspectComponent("height", text: $model.aspectHeightText, defaultValue: OutputAspectRatio.widescreen.height)
                        if model.aspectRatio != .widescreen {
                            Button("Reset to 16:9") { model.resetAspectRatio() }
                                .buttonStyle(.borderless)
                                .fixedSize()
                        }
                    }
                }
                GridRow {
                    Text("Background color")
                    HStack(spacing: 8) {
                        CenteredColorWell(color: model.backgroundColor, onChange: model.chooseBackgroundColor)
                            .frame(width: 48, height: 24)
                            .accessibilityLabel("Background color")
                        if model.backgroundColor != .white {
                            Button("Reset to White") { model.resetBackgroundColor() }
                                .buttonStyle(.borderless)
                                .fixedSize()
                        }
                    }
                }
            }
            .font(.callout)
            .padding(.vertical, 3)
            .frame(maxWidth: .infinity, minHeight: 100, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .disabled(model.running)
    }

    private var jpegOutputSettings: some View {
        GroupBox("JPEG output") {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    Text("Size")
                    Text("Width (px)")
                    Text("Filename prefix")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                outputSettings("Big", width: $model.bigWidthText, prefix: $model.bigPrefix, defaultWidth: "2133", defaultPrefix: "big_")
                outputSettings("Small", width: $model.smallWidthText, prefix: $model.smallPrefix, defaultWidth: "708", defaultPrefix: "small_")
                Toggle("Replace existing JPEGs", isOn: $model.overwrite)
                    .gridCellColumns(3)
            }
            .font(.callout)
            .padding(.vertical, 3)
            .frame(maxWidth: .infinity, minHeight: 100, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .disabled(model.running)
    }

    private func aspectComponent(_ name: String, text: Binding<String>, defaultValue: Int) -> some View {
        let range = OutputAspectRatio.allowedComponents
        let value = Binding<Int>(
            get: {
                guard let value = Int(text.wrappedValue), range.contains(value) else { return defaultValue }
                return value
            },
            set: { text.wrappedValue = String($0) }
        )
        return HStack(spacing: 2) {
            TextField(String(defaultValue), text: text)
                .textFieldStyle(.roundedBorder)
                .frame(width: 52)
                .accessibilityLabel("Aspect ratio \(name)")
            Stepper("Adjust aspect ratio \(name)", value: value, in: range)
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel("Adjust aspect ratio \(name)")
        }
    }

    private func outputSettings(_ title: String, width: Binding<String>, prefix: Binding<String>, defaultWidth: String, defaultPrefix: String) -> some View {
        GridRow {
            Text(title).font(.callout.weight(.medium))
            TextField(defaultWidth, text: width)
                .textFieldStyle(.roundedBorder)
                .frame(width: 78)
                .accessibilityLabel("\(title) width in pixels")
            TextField(defaultPrefix, text: prefix)
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 105, idealWidth: 130, maxWidth: 180)
                .accessibilityLabel("\(title) filename prefix")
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
                        if let url = model.selected, let settings = model.settings, let paths = try? ImagePipeline.outputPaths(for: url, settings: settings) {
                            Text(paths.big.lastPathComponent).font(.callout.weight(.medium)).lineLimit(2).textSelection(.enabled)
                        }
                        Text("Source: \(preview.originalWidth) × \(preview.originalHeight) px  ·  Vertical trim: \(preview.topTrim + preview.bottomTrim) px")
                            .font(.caption).foregroundStyle(.secondary)
                        Text("Background: selected color · JPEG 95% · Small copy: \(model.smallWidthText) px wide")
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
                    if let settings = model.settings {
                        Text("\(settings.aspectRatio.width):\(settings.aspectRatio.height) canvas · Big: up to \(settings.bigWidth) × \(settings.aspectRatio.height(for: settings.bigWidth)) · Small: \(settings.smallWidth) px wide")
                            .font(.caption).foregroundStyle(.secondary)
                    }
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
