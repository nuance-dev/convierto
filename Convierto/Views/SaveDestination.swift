import AppKit
import UniformTypeIdentifiers

enum SaveDestination {
    case file(URL)
    case folder(URL)

    @MainActor
    static func choose(for files: [ConversionItem], in window: NSWindow) async -> SaveDestination? {
        guard let first = files.first, let output = first.result else { return nil }
        if files.count == 1 && !output.hasDirectoryPath {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [first.format.type]
            panel.nameFieldStringValue = first.suggestedName
            guard await panel.beginSheetModal(for: window) == .OK, let url = panel.url else { return nil }
            return .file(url)
        }

        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Save Here"
        panel.message = "Existing files will be kept. Duplicate names get a number."
        guard await panel.beginSheetModal(for: window) == .OK, let url = panel.url else { return nil }
        return .folder(url)
    }

    func write(_ file: ConversionItem) async throws -> URL {
        guard let source = file.result else { throw ConversionError.invalidInput }
        switch self {
        case .file(let url):
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard !FileManager.default.fileExists(atPath: url.path) else {
                throw ConversionError.exportFailed(reason: "That name is taken. Choose a different name.")
            }
            try FileManager.default.copyItem(at: source, to: url)
            return url
        case .folder(let folder):
            let scoped = folder.startAccessingSecurityScopedResource()
            defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
            return try ExportWriter.copy(source, into: folder, named: file.suggestedName)
        }
    }
}
