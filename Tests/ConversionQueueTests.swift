// swiftc Convierto/Processor/ConversionQueue.swift Tests/ConversionQueueTests.swift -o queue-tests
import Foundation

@main @MainActor
struct ConversionQueueTests {
    static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let available = Set(OutputFormat.allCases).subtracting([.mp3, .webP])
        func job(_ name: String, _ kind: InputKind) -> ConversionItem {
            ConversionItem(source: root.appendingPathComponent(name), size: 2048, kind: kind, available: available)!
        }
        let image = job("one_test.jpg", .image)
        let pdf = job("one_test.pdf", .pdf)
        let audio = job("mix.wav", .audio)
        let video = job("clip.mov", .movie)
        precondition(image.format == .png && !image.choices.contains(.webP))
        precondition(audio.format == .m4a && !audio.choices.contains(.mp3))
        precondition(video.format == .mp4 && video.choices.contains(.wav) && !video.choices.contains(.mp3))
        precondition(pdf.choices == [.png, .jpeg, .tiff])
        precondition(video.kind.effect(of: .m4a) == "Extract audio")
        precondition(audio.kind.effect(of: .png) == "Waveform")

        let queue = ConversionQueue()
        precondition(queue.append([image, pdf, audio, video, image]) == 4)
        precondition(queue.append([image]) == 0)
        precondition(queue.commonFormats == [.jpeg, .png, .tiff])
        queue.select(.jpeg, for: image.id)
        precondition(queue.items[0].suggestedName == "one_test converted.jpg")
        queue.select(.png, for: image.id)
        queue.select(.mp4)
        precondition(queue.items[0].format == .png)
        queue.select(.png)
        queue.select(.pdf, for: video.id)
        precondition(queue.items.allSatisfy { $0.format == .png })
        print("PASS  Inputs, defaults, capability filtering, common and individual choices")

        var active = 0
        var peak = 0
        var calls = 0
        let run = queue.start { item, report in
            active += 1
            calls += 1
            peak = max(peak, active)
            defer { active -= 1 }
            report(0.65)
            report(0.2)
            report(.nan)
            precondition(queue.items.first(where: { $0.id == item.id })?.state == .working(0.65))
            try await Task.sleep(nanoseconds: 10_000_000)
            if item.id == audio.id { throw CocoaError(.fileReadCorruptFile) }
            let url = root.appendingPathComponent(item.id.uuidString)
            try Data("result".utf8).write(to: url)
            return url
        }
        precondition(queue.running)
        queue.remove()
        queue.select(.jpeg)
        precondition(queue.items.count == 4 && queue.items[0].format == .png)
        await run?.value
        precondition(!queue.running && queue.finished == 4 && calls == 4 && peak == 2)
        precondition(queue.progress == 1)
        precondition(queue.pending.map(\.id) == [audio.id] && queue.ready.count == 3)
        queue.select(.m4a)
        precondition(queue.ready.allSatisfy { $0.format == .png })
        await queue.start(only: audio.id) { item, _ in
            calls += 1
            precondition(item.format == .m4a)
            let url = root.appendingPathComponent(item.id.uuidString)
            try Data("retry".utf8).write(to: url)
            return url
        }?.value
        precondition(calls == 5 && queue.ready.count == 4 && queue.pending.isEmpty)
        print("PASS  Bounded concurrency, edit lock, monotone progress, partial success and targeted retry")

        let duplicates = Array(queue.ready.prefix(2))
        let original = root.appendingPathComponent("one_test.png")
        try Data("keep".utf8).write(to: original)
        queue.failedToSave(image.id, message: "No space")
        precondition(queue.ready.count == 4 && queue.items[0].saveError == "No space")
        for (index, item) in duplicates.enumerated() {
            let destination = try ExportWriter.copy(item.result!, into: root, named: item.suggestedName)
            precondition(destination.lastPathComponent == "one_test \(index + 2).png")
            queue.saved(item.id, at: destination)
            precondition(!fm.fileExists(atPath: item.result!.path))
        }
        let untouched = try Data(contentsOf: original)
        precondition(untouched == Data("keep".utf8) && queue.ready.count == 2)
        queue.remove()
        precondition(fm.fileExists(atPath: root.appendingPathComponent("one_test 2.png").path))
        let folder = root.appendingPathComponent("pages", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("page".utf8).write(to: folder.appendingPathComponent("page_1.png"))
        queue.append([pdf])
        await queue.start { _, _ in folder }?.value
        let pages = queue.ready[0]
        precondition(pages.suggestedName == "one_test Pages")
        let destination = try ExportWriter.copy(folder, into: root, named: pages.suggestedName)
        queue.saved(pages.id, at: destination)
        queue.remove()
        precondition(fm.fileExists(atPath: destination.appendingPathComponent("page_1.png").path))
        print("PASS  Failed saves retain results, existing files survive, numbered duplicates and PDF folders")

        queue.append([image, audio, pdf, video])
        var started = 0
        let slow = queue.start { _, _ in
            started += 1
            try await Task.sleep(nanoseconds: 2_000_000_000)
            throw CocoaError(.fileReadUnknown)
        }
        while started < 2 { await Task.yield() }
        queue.stop()
        await slow?.value
        precondition(!queue.running && !queue.stopping && queue.pending.count == 4 && started == 2)
        precondition(queue.items.allSatisfy { $0.state == .pending })
        print("PASS  Stop cancels active work and leaves queued files available")
    }
}
