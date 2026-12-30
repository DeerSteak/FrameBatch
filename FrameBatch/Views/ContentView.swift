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
            HStack(spacing: 10) {
                Text("Aspect ratio").font(.callout.weight(.medium))
                TextField("16", text: $model.aspectWidthText)
                    .textFieldStyle(.roundedBorder).frame(width: 60)
                    .accessibilityLabel("Aspect ratio width")
                Text(":").foregroundStyle(.secondary)
                TextField("9", text: $model.aspectHeightText)
                    .textFieldStyle(.roundedBorder).frame(width: 60)
                    .accessibilityLabel("Aspect ratio height")
                if model.aspectRatio != .widescreen {
                    Button("Reset to 16:9") { model.resetAspectRatio() }
                        .buttonStyle(.borderless).font(.callout)
                }
                Spacer()
                ColorPicker("Background color", selection: backgroundColorBinding, supportsOpacity: false)
                    .fixedSize()
                if model.backgroundColor != .white {
                    Button("Reset to White") { model.resetBackgroundColor() }
                        .buttonStyle(.borderless)
                        .font(.callout)
                }
            }.disabled(model.running)
            HStack(alignment: .top, spacing: 24) {
                outputSettings("Big", width: $model.bigWidthText, prefix: $model.bigPrefix, defaultWidth: "2133", defaultPrefix: "big_")
                Divider().frame(height: 30)
                outputSettings("Small", width: $model.smallWidthText, prefix: $model.smallPrefix, defaultWidth: "708", defaultPrefix: "small_")
                Spacer()
            }.disabled(model.running)
            if let error = model.settingsError {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(.caption).foregroundStyle(.red)
            }
        }
    }

    private var backgroundColorBinding: Binding<Color> {
        Binding(
            get: {
                let color = model.backgroundColor
                return Color(.sRGB, red: color.red, green: color.green, blue: color.blue)
            },
            set: { model.chooseBackgroundColor(NSColor($0)) }
        )
    }

    private func outputSettings(_ title: String, width: Binding<String>, prefix: Binding<String>, defaultWidth: String, defaultPrefix: String) -> some View {
        HStack(spacing: 7) {
            Text(title).font(.callout.weight(.semibold))
            Text("Width")
            TextField(defaultWidth, text: width)
                .textFieldStyle(.roundedBorder).frame(width: 65)
                .accessibilityLabel("\(title) width in pixels")
            Text("px").foregroundStyle(.secondary)
            Text("Prefix")
            TextField(defaultPrefix, text: prefix)
                .textFieldStyle(.roundedBorder).frame(width: 105)
                .accessibilityLabel("\(title) filename prefix")
        }
        .font(.callout)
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
