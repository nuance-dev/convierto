import Foundation
import UniformTypeIdentifiers
import AppKit
import os.log
import AVFoundation

private let logger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "Convierto",
    category: "FileProcessor"
)

struct ProcessingResult {
    let outputURL: URL
    
    let originalFileName: String
    let suggestedFileName: String
    let fileType: UTType
    let metadata: [String: Any]?
    
    init(outputURL: URL, originalFileName: String?, suggestedFileName: String?, fileType: UTType, metadata: [String: Any]?) {
        self.outputURL = outputURL
        self.originalFileName = originalFileName ?? "unknown"
        self.suggestedFileName = suggestedFileName ?? "converted_file"
        self.fileType = fileType
        self.metadata = metadata
    }
}

enum ConversionStage {
    case idle
    case analyzing
    case converting
    case optimizing
    case finalizing
    case completed
    case failed
    case preparing
    
    var description: String {
        switch self {
        case .idle: return "Ready"
        case .analyzing: return "Analyzing file..."
        case .converting: return "Converting..."
        case .optimizing: return "Optimizing..."
        case .finalizing: return "Finalizing..."
        case .completed: return "Completed"
        case .failed: return "Failed"
        case .preparing: return "Preparing..."
        }
    }
}

@MainActor
final class FileProcessor {
    let progress = Progress(totalUnitCount: 100)

    func processFile(_ url: URL, outputFormat: UTType) async throws -> ProcessingResult {
        try Task.checkCancellation()
        let metadata = try await createMetadata(for: url)
        let inputType = try await validateInput(url)
        try await validateCompatibility(input: inputType, output: outputFormat)
        try Task.checkCancellation()

        if inputType.conforms(to: .pdf) || outputFormat == .pdf {
            return try await DocumentProcessor().convert(url, to: outputFormat, metadata: metadata, progress: progress)
        }
        if inputType.conforms(to: .image) {
            return try await ImageProcessor().convert(url, to: outputFormat, metadata: metadata, progress: progress)
        }
        if inputType.conforms(to: .audio) || outputFormat == .wav || outputFormat == .mp3 {
            let processor = try AudioProcessor()
            if outputFormat.conforms(to: .image) {
                return try await processor.createWaveformImage(
                    from: AVURLAsset(url: url), to: outputFormat, metadata: metadata, progress: progress
                )
            }
            return try await processor.convert(url, to: outputFormat, metadata: metadata, progress: progress)
        }
        let processor = try VideoProcessor()
        if outputFormat.conforms(to: .image) {
            return try await processor.extractKeyFrame(from: AVURLAsset(url: url), format: outputFormat, metadata: metadata)
        }
        if outputFormat.conforms(to: .audio) {
            return try await processor.extractAudio(
                from: AVURLAsset(url: url), to: outputFormat, metadata: metadata, progress: progress
            )
        }
        return try await processor.convert(url, to: outputFormat, metadata: metadata, progress: progress)
    }

    private func validateInput(_ url: URL) async throws -> UTType {
        let resourceValues = try url.resourceValues(forKeys: [.contentTypeKey])
        guard let contentType = resourceValues.contentType else {
            throw ConversionError.invalidInputType
        }
        
        // Check if file is readable
        guard FileManager.default.isReadableFile(atPath: url.path) else {
            throw ConversionError.fileAccessDenied(path: url.path)
        }

        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard let fileSize = attributes[.size] as? UInt64,
              fileSize > 0 else {
            throw ConversionError.invalidInput
        }
        
        return contentType
    }
    
    private func validateCompatibility(input: UTType, output: UTType) async throws {
        logger.debug("🔍 Validating format compatibility")
        logger.debug("📄 Input: \(input.identifier)")
        logger.debug("🎯 Output: \(output.identifier)")
        
        guard let kind = InputKind(type: input),
              kind.outputs(available: OutputFormat.available).contains(where: { $0.type == output }) else {
            throw ConversionError.incompatibleFormats(from: input, to: output, reason: "Choose another output format.")
        }

        // For audio-to-audio conversion
        if input.conforms(to: .audio) && output.conforms(to: .audio) {
            logger.debug("✅ Audio to audio conversion validated")
            return
        }
        
        // Validate audio to video conversion
        if input.conforms(to: .audio) && output.conforms(to: .audiovisualContent) {
            guard output == .mpeg4Movie else {
                throw ConversionError.incompatibleFormats(
                    from: input,
                    to: output
                )
            }
            
            // Check memory requirements
            let requiredMemory: UInt64 = 750_000_000 // 750MB for audio visualization
            let available = await ResourcePool.shared.getAvailableMemory()
            
            guard available >= requiredMemory else {
                throw ConversionError.insufficientMemory(
                    required: requiredMemory,
                    available: available
                )
            }
        }
        
        logger.debug("✅ Format compatibility validated")
    }
    
    private func createMetadata(for url: URL) async throws -> ConversionMetadata {
        let resourceValues = try url.resourceValues(forKeys: [
            .contentTypeKey,
            .nameKey,
            .fileSizeKey,
            .creationDateKey,
            .contentModificationDateKey
        ])
        
        return ConversionMetadata(
            originalFileName: resourceValues.name,
            originalFileType: resourceValues.contentType,
            creationDate: resourceValues.creationDate,
            modificationDate: resourceValues.contentModificationDate,
            fileSize: Int64(resourceValues.fileSize ?? 0)
        )
    }
    
}
