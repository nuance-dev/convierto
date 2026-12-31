import SwiftUI
import QuickLookThumbnailing

@MainActor
struct ConversionRow: View {
    let item: ConversionItem
    let queue: ConversionQueue
    let locked: Bool
    let save: () -> Void
    let remove: () -> Void
    @State private var thumbnail: NSImage?
    @Environment(\.displayScale) private var scale

    private var name: String { item.source.lastPathComponent }

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: thumbnail ?? NSWorkspace.shared.icon(forFile: item.source.path))
                .resizable().scaledToFit()
                .frame(width: 40, height: 40)
                .accessibilityHidden(true)
                .task(id: item.id) { await loadThumbnail() }

            VStack(alignment: .leading, spacing: 4) {
                Text(name)
                    .font(.body.weight(.medium))
                    .lineLimit(1).truncationMode(.middle)
                    .help(name)
                status.font(.callout)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if item.canConvert {
                if case .failed = item.state, queue.pending.count > 1 {
                    Button("Retry") { queue.start(only: item.id, convert: NativeConversion.convert) }
                        .disabled(locked)
                        .accessibilityLabel("Retry \(name)")
                }
                Image(systemName: "arrow.right").foregroundStyle(.secondary).accessibilityHidden(true)
                Picker("Output for \(name)", selection: Binding(get: { item.format }, set: {
                    queue.select($0, for: item.id)
                })) {
                    ForEach(item.choices, id: \.self) { format in
                        Text(format.rawValue).tag(format)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 90)
                .disabled(locked)
            } else {
                Text(item.format.rawValue).font(.callout.weight(.medium))
                switch item.state {
                case .ready:
                    if queue.items.count > 1 {
                        Button("Save…", action: save).disabled(locked).accessibilityLabel("Save \(item.suggestedName)")
                    }
                case .saved(let destination):
                    Button("Show in Finder", systemImage: "magnifyingglass") {
                        NSWorkspace.shared.activateFileViewerSelecting([destination])
                    }
                    .labelStyle(.iconOnly)
                    .help("Show \(destination.lastPathComponent) in Finder")
                default: EmptyView()
                }
            }

            Button("Remove \(name)", systemImage: "xmark", action: remove)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .disabled(locked)
                .help("Remove from list")
        }
        .buttonStyle(.bordered)
        .padding(.vertical, 12)
        .contextMenu {
            Button("Copy Original Filename") { copy(name) }
            if case .saved(let destination) = item.state {
                Button("Copy Saved Filename") { copy(destination.lastPathComponent) }
            } else {
                Button("Copy Output Filename") { copy(item.suggestedName) }
            }
        }
    }

    @ViewBuilder private var status: some View {
        switch item.state {
        case .pending:
            let size = ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file)
            let ext = item.source.pathExtension.uppercased()
            let effect = item.kind.effect(of: item.format) ?? (ext == "GIF" ? "First frame" : nil)
            Text([ext, size, effect].compactMap { $0 }.joined(separator: "  ·  "))
                .foregroundStyle(.secondary)
        case .working(let fraction):
            HStack {
                if fraction > 0 && fraction < 1 {
                    ProgressView(value: fraction).accessibilityLabel("Converting \(name)")
                    Text(fraction, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                } else {
                    ProgressView().controlSize(.small)
                    Text(fraction == 1 ? "Finishing…" : "Converting…")
                }
            }
        case .failed(let reason):
            problem(reason)
        case .ready:
            if let message = item.saveError {
                problem("Couldn’t save. \(message)")
            } else {
                Label(item.suggestedName, systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Ready to save as \(item.suggestedName)")
                    .lineLimit(1).truncationMode(.middle)
            }
        case .saved(let destination):
            Label("Saved as \(destination.lastPathComponent)", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.middle)
        }
    }

    private func problem(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.triangle")
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func loadThumbnail() async {
        let scoped = item.source.startAccessingSecurityScopedResource()
        defer { if scoped { item.source.stopAccessingSecurityScopedResource() } }
        let request = QLThumbnailGenerator.Request(fileAt: item.source, size: CGSize(width: 40, height: 40),
                                                   scale: scale, representationTypes: .thumbnail)
        thumbnail = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
    }
}
