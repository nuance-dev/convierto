import Foundation
import Observation

enum OutputFormat: String, CaseIterable {
    case jpeg = "JPEG", png = "PNG", heic = "HEIC", tiff = "TIFF"
    case gif = "GIF", bmp = "BMP", webP = "WebP", pdf = "PDF"
    case mp4 = "MP4", mov = "MOV", m4a = "M4A", wav = "WAV", mp3 = "MP3"

    var fileExtension: String { self == .jpeg ? "jpg" : rawValue.lowercased() }
}

enum InputKind {
    case image, movie, audio, pdf

    // Frame, waveform and page rendering use ImageProcessor.saveImage, which
    // supports fewer encoders than direct Image I/O conversion.
    func outputs(available: Set<OutputFormat>) -> [OutputFormat] {
        let rendered: [OutputFormat] = [.png, .jpeg, .tiff]
        let candidates: [OutputFormat]
        switch self {
        case .image: candidates = [.jpeg, .png, .heic, .tiff, .gif, .bmp, .webP, .pdf]
        case .movie: candidates = [.mp4, .mov, .m4a, .wav, .mp3] + rendered
        case .audio: candidates = [.m4a, .wav, .mp3, .mp4] + rendered
        case .pdf: candidates = rendered
        }
        return candidates.filter(available.contains)
    }

    func effect(of format: OutputFormat) -> String? {
        switch (self, format) {
        case (.movie, .m4a), (.movie, .wav), (.movie, .mp3): return "Extract audio"
        case (.movie, .png), (.movie, .jpeg), (.movie, .tiff): return "First frame"
        case (.audio, .mp4): return "Audio visualization"
        case (.audio, .png), (.audio, .jpeg), (.audio, .tiff): return "Waveform"
        case (.pdf, _): return "One image per page"
        default: return nil
        }
    }
}

struct ConversionItem: Identifiable {
    enum State: Equatable {
        case pending, working(Double), failed(String), ready(URL), saved(URL)
    }

    let id = UUID()
    let source: URL
    let size: Int64
    let kind: InputKind
    let choices: [OutputFormat]
    fileprivate(set) var format: OutputFormat
    fileprivate(set) var state = State.pending
    fileprivate(set) var saveError: String?

    init?(source: URL, size: Int64, kind: InputKind, available: Set<OutputFormat>) {
        let choices = kind.outputs(available: available)
        let ext = source.pathExtension.lowercased()
        let preferred = choices.first { $0.fileExtension != ext && $0.rawValue.lowercased() != ext }
        guard let format = preferred ?? choices.first else { return nil }
        self.source = source
        self.size = size
        self.kind = kind
        self.choices = choices
        self.format = format
    }

    var canConvert: Bool {
        switch state {
        case .pending, .failed: return true
        default: return false
        }
    }

    var result: URL? {
        if case let .ready(url) = state { return url }
        return nil
    }

    var suggestedName: String {
        let stem = source.deletingPathExtension().lastPathComponent
        if result?.hasDirectoryPath == true { return "\(stem) Pages" }
        let suffix = source.pathExtension.lowercased() == format.fileExtension ? " converted" : ""
        return "\(stem)\(suffix).\(format.fileExtension)"
    }
}

@MainActor @Observable
final class ConversionQueue {
    typealias Convert = @MainActor (ConversionItem, @escaping @MainActor (Double) -> Void) async throws -> URL
    private(set) var items: [ConversionItem] = []
    private(set) var stopping = false
    private(set) var total = 0
    private(set) var finished = 0
    private var task: Task<Void, Never>?
    @ObservationIgnored private var generation = UUID()
    var running: Bool { task != nil }
    var pending: [ConversionItem] { items.filter(\.canConvert) }
    var ready: [ConversionItem] { items.filter { $0.result != nil } }

    var progress: Double {
        let completed = items.reduce(Double(finished)) { sum, item in
            if case let .working(value) = item.state { return sum + value }
            return sum
        }
        return total == 0 ? 0 : completed / Double(total)
    }

    var commonFormats: [OutputFormat] {
        let files = pending
        return files.first?.choices.filter { format in
            files.allSatisfy { $0.choices.contains(format) }
        } ?? []
    }

    @discardableResult
    func append(_ incoming: [ConversionItem]) -> Int {
        guard !running else { return 0 }
        var seen = Set(items.map { $0.source.standardizedFileURL })
        let unique = incoming.filter { seen.insert($0.source.standardizedFileURL).inserted }
        items.append(contentsOf: unique)
        return unique.count
    }

    func select(_ format: OutputFormat, for id: UUID? = nil) {
        guard !running, id != nil || commonFormats.contains(format) else { return }
        for i in items.indices where id == nil || items[i].id == id {
            guard items[i].canConvert, items[i].choices.contains(format), items[i].format != format else { continue }
            items[i].format = format
            items[i].state = .pending
        }
    }

    func remove(_ id: UUID? = nil) {
        guard !running else { return }
        items.removeAll { item in
            guard id == nil || item.id == id else { return false }
            if let temporary = item.result { try? FileManager.default.removeItem(at: temporary) }
            return true
        }
    }

    func saved(_ id: UUID, at destination: URL) {
        guard let i = items.firstIndex(where: { $0.id == id }), let temporary = items[i].result else { return }
        items[i].state = .saved(destination)
        items[i].saveError = nil
        try? FileManager.default.removeItem(at: temporary)
    }

    func failedToSave(_ id: UUID, message: String) {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].result != nil else { return }
        items[i].saveError = message
    }

    func stop() {
        guard let task else { return }
        stopping = true
        task.cancel()
    }

    @discardableResult
    func start(only id: UUID? = nil, convert: @escaping Convert) -> Task<Void, Never>? {
        let jobs = pending.filter { id == nil || $0.id == id }
        guard !running, !jobs.isEmpty else { return nil }
        generation = UUID()
        total = jobs.count
        finished = 0
        for i in items.indices where items[i].canConvert && (id == nil || items[i].id == id) {
            items[i].state = .pending
        }
        task = Task {
            // Keep at most two codecs active. Rows stay locked until both unwind.
            await withTaskGroup(of: Void.self) { group in
                for (index, item) in jobs.enumerated() {
                    if index >= 2 { await group.next() }
                    guard !Task.isCancelled else { break }
                    group.addTask { await self.process(item, convert: convert) }
                }
            }
            stopping = false
            task = nil
        }
        return task
    }

    private func process(_ item: ConversionItem, convert: Convert) async {
        guard !Task.isCancelled, let i = items.firstIndex(where: { $0.id == item.id }) else { return }
        let run = generation
        items[i].state = .working(0)
        do {
            let output = try await convert(item) { [weak self] fraction in
                guard let self, self.generation == run, fraction.isFinite, self.items.indices.contains(i),
                      self.items[i].id == item.id, case let .working(previous) = self.items[i].state else { return }
                self.items[i].state = .working(min(1, max(previous, fraction)))
            }
            // A codec may finish successfully just as Stop is pressed.
            items[i].state = .ready(output)
        } catch {
            items[i].state = Task.isCancelled ? .pending : .failed(error.localizedDescription)
        }
        if !items[i].canConvert || !Task.isCancelled { finished += 1 }
    }
}

enum ExportWriter {
    // copyItem never replaces an existing file, even if it appeared after
    // the panel closed. Number colliding names only for folder exports.
    static func copy(_ source: URL, into folder: URL, named name: String) throws -> URL {
        let directory = source.hasDirectoryPath
        let original = folder.appendingPathComponent(name, isDirectory: directory)
        let stem = directory ? name : original.deletingPathExtension().lastPathComponent
        let suffix = directory ? "" : "." + original.pathExtension
        var destination = original
        var number = 2
        while FileManager.default.fileExists(atPath: destination.path) {
            destination = folder.appendingPathComponent("\(stem) \(number)\(suffix)", isDirectory: directory)
            number += 1
        }
        try FileManager.default.copyItem(at: source, to: destination)
        return destination
    }
}
