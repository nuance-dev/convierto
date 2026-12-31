import AVFoundation
import ImageIO
import UniformTypeIdentifiers

extension InputKind {
    init?(type: UTType) {
        if type.conforms(to: .image) { self = .image }
        else if type.conforms(to: .audio) { self = .audio }
        else if type.conforms(to: .movie) { self = .movie }
        else if type.conforms(to: .pdf) { self = .pdf }
        else { return nil }
    }
}

extension OutputFormat {
    var type: UTType {
        switch self {
        case .jpeg: return .jpeg
        case .png: return .png
        case .heic: return .heic
        case .tiff: return .tiff
        case .gif: return .gif
        case .bmp: return .bmp
        case .webP: return .webP
        case .pdf: return .pdf
        case .mp4: return .mpeg4Movie
        case .mov: return .quickTimeMovie
        case .m4a: return .mpeg4Audio
        case .wav: return .wav
        case .mp3: return .mp3
        }
    }

    static let available: Set<OutputFormat> = {
        let encoders = Set(CGImageDestinationCopyTypeIdentifiers() as? [String] ?? [])
        return Set(allCases.filter { format in
            if format == .mp3 || format == .wav { return AudioProcessor.canWrite(format.type) }
            return !format.type.conforms(to: .image) || encoders.contains(format.type.identifier)
        })
    }()
}

enum NativeConversion {
    static func inspect(_ url: URL) async throws -> ConversionItem {
        guard url.isFileURL else { throw ConversionError.invalidInput }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let info = try url.resourceValues(forKeys: [.contentTypeKey, .fileSizeKey, .isRegularFileKey])
        guard info.isRegularFile == true, let size = info.fileSize, size > 0 else {
            throw ConversionError.conversionNotPossible(reason: "Choose a nonempty file.")
        }
        guard let type = info.contentType, let kind = InputKind(type: type) else {
            throw ConversionError.conversionNotPossible(reason: "Choose an image, PDF, video or audio file.")
        }

        var available = OutputFormat.available
        if kind == .movie {
            let asset = AVURLAsset(url: url)
            if let tracks = try? await asset.loadTracks(withMediaType: .audio), tracks.isEmpty {
                available.subtract([.m4a, .mp3, .wav])
            }
            let session = AVAssetExportSession(asset: asset, presetName: ConversionSettings().videoQuality)
            if session?.supportedFileTypes.contains(.mov) != true { available.remove(.mov) }
            if session?.supportedFileTypes.contains(.mp4) != true { available.remove(.mp4) }
        }
        guard let item = ConversionItem(source: url, size: Int64(size), kind: kind, available: available) else {
            throw ConversionError.unsupportedFormat(format: type)
        }
        return item
    }

    @MainActor
    static func convert(_ item: ConversionItem, report: @escaping @MainActor (Double) -> Void) async throws -> URL {
        let scoped = item.source.startAccessingSecurityScopedResource()
        defer { if scoped { item.source.stopAccessingSecurityScopedResource() } }
        let processor = FileProcessor()
        let observer = processor.progress.observe(\.fractionCompleted, options: [.new]) { _, change in
            guard let value = change.newValue else { return }
            Task { @MainActor in report(value) }
        }
        defer { observer.invalidate() }
        let output = try await processor.processFile(item.source, outputFormat: item.format.type)
        guard output.fileType == item.format.type, output.outputURL.standardizedFileURL != item.source.standardizedFileURL,
              FileManager.default.fileExists(atPath: output.outputURL.path) else {
            throw ConversionError.exportFailed(reason: "No usable output. Try another format.")
        }
        return output.outputURL
    }
}

extension AVAssetExportSession {
    func exportCancellably() async throws {
        try Task.checkCancellation()
        await withTaskCancellationHandler {
            await export()
        } onCancel: {
            self.cancelExport()
        }
        if status == .cancelled { throw CancellationError() }
    }
}
