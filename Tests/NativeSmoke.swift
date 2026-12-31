// Build with Tests/check-native.sh on a Mac with a window server.
// This entry point bypasses the app's update checker and captures only its own view.
import AppKit
import AVFoundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

@main @MainActor
struct NativeSmoke {
    static func main() async throws {
        _ = NSApplication.shared.setActivationPolicy(.prohibited)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let queue = ConversionQueue()
        defer { queue.remove() }
        // Keep one offscreen host alive for the entire session. Tearing down
        // ContentView between snapshots invokes its onDisappear cancellation.
        let view = NSHostingView(rootView: ContentView(queue: queue))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 460),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = view
        defer { window.contentView = nil }
        precondition(!AudioProcessor.canWrite(.mp3) && !OutputFormat.available.contains(.mp3))
        var originals: [URL: Data] = [:]
        let colors: [NSColor] = [.systemIndigo, .systemOrange, .systemTeal]
        for (color, name) in zip(colors, ["Evening.png", "Dunes.png", "Lake.png"]) {
            let url = root.appendingPathComponent(name)
            try writeImage(color, to: url)
            originals[url] = try Data(contentsOf: url)
            queue.append([try await NativeConversion.inspect(url)])
        }
        let broken = root.appendingPathComponent("Missing pixels.png")
        try Data("invalid".utf8).write(to: broken)
        let repair = try await NativeConversion.inspect(broken)
        queue.append([repair])
        queue.select(.pdf, for: queue.items[1].id)
        queue.select(.tiff, for: queue.items[2].id)
        try await capture(view, name: "review", appearance: .aqua)

        await queue.start(convert: NativeConversion.convert)?.value
        precondition(queue.ready.count == 3 && queue.pending.map(\.id) == [repair.id])
        let results = queue.ready.compactMap(\.result)
        let jpeg = CGImageSourceCreateWithURL(results[0] as CFURL, nil)!
        precondition(CGImageSourceGetType(jpeg) as String? == UTType.jpeg.identifier)
        precondition(CGPDFDocument(results[1] as CFURL)?.numberOfPages == 1)
        let tiff = CGImageSourceCreateWithURL(results[2] as CFURL, nil)!
        precondition(CGImageSourceGetType(tiff) as String? == UTType.tiff.identifier)
        try await capture(view, name: "recovery", appearance: .darkAqua)

        try writeImage(.systemPink, to: broken)
        await queue.start(only: repair.id, convert: NativeConversion.convert)?.value
        precondition(queue.ready.count == 4 && queue.ready.prefix(3).compactMap(\.result) == results)
        for (url, bytes) in originals {
            let actual = try Data(contentsOf: url)
            precondition(actual == bytes)
        }
        for file in queue.ready {
            let saved = try await SaveDestination.folder(root).write(file)
            let copy = try Data(contentsOf: saved)
            let converted = try Data(contentsOf: file.result!)
            precondition(copy == converted && saved != file.source)
        }
        print("PASS  Native image and PDF outputs, failed row, targeted retry and safe copies")
        try await audioRoundTrip(in: root)
        try await pdfPages(in: root)
    }

    private static func pdfPages(in root: URL) async throws {
        let url = root.appendingPathComponent("Shapes.pdf")
        var box = CGRect(x: 0, y: 0, width: 200, height: 120)
        let writer = CGContext(url as CFURL, mediaBox: &box, nil)!
        for var page in [box, CGRect(x: 0, y: 0, width: 120, height: 200)] {
            writer.beginPage(mediaBox: &page)
            // Specify sRGB explicitly. Device RGB reds vary with the display profile.
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            writer.setFillColor(CGColor(colorSpace: space, components: [1, 0, 0, 1])!)
            writer.fill(CGRect(x: 15, y: 15, width: 25, height: 25))
            writer.endPage()
        }
        writer.closePDF()
        let original = try Data(contentsOf: url)
        for format in [OutputFormat.jpeg, .png, .tiff] {
            let queue = ConversionQueue()
            defer { queue.remove() }
            queue.append([try await NativeConversion.inspect(url)])
            queue.select(format)
            await queue.start(convert: NativeConversion.convert)?.value
            guard let folder = queue.ready.first?.result, folder.hasDirectoryPath else {
                throw ConversionError.invalidInput
            }
            let pages = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            precondition(pages.count == 2)
            for (index, page) in pages.sorted(by: { $0.path < $1.path }).enumerated() {
                let source = CGImageSourceCreateWithURL(page as CFURL, nil)!
                precondition(CGImageSourceGetType(source) as String? == format.type.identifier)
                let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
                let w = image.width, h = image.height
                precondition(w == (index == 0 ? 400 : 240) && h == (index == 0 ? 240 : 400))
                // Read defined sRGB bytes independently of AppKit display color matching.
                let canvas = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                       bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                       bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue |
                                           CGImageAlphaInfo.premultipliedLast.rawValue)!
                let bounds = CGRect(x: 0, y: 0, width: w, height: h)
                canvas.clear(bounds)
                canvas.draw(image, in: bounds)
                let bytes = canvas.data!.assumingMemoryBound(to: UInt8.self)
                func rgba(_ x: Int, _ y: Int) -> [UInt8] {
                    (0..<4).map { bytes[(h - 1 - y) * canvas.bytesPerRow + x * 4 + $0] }
                }
                let center = rgba(w / 2, h / 2), mark = rgba(50, 50)
                print(format.rawValue, w, h, "center", center, "red", mark)
                precondition(mark[0] >= 250 && mark[1] <= 5 && mark[2] <= 5 && mark[3] == 255)
                if format == .jpeg {
                    precondition(center.allSatisfy { $0 >= 250 })
                } else {
                    precondition(center[3] == 0)
                }
            }
        }
        let unchanged = try Data(contentsOf: url)
        precondition(unchanged == original)
        print("PASS  Two PDF pages, white JPEG, transparent PNG and TIFF, dimensions, red marks, original unchanged")
    }

    private static func audioRoundTrip(in root: URL) async throws {
        let url = root.appendingPathComponent("Silence.wav")
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
        do {
            var settings = format.settings
            settings[AVLinearPCMIsNonInterleaved] = false
            let file = try AVAudioFile(forWriting: url, settings: settings)
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 11_025)!
            buffer.frameLength = buffer.frameCapacity
            for channel in 0..<2 {
                buffer.floatChannelData![channel].update(repeating: 0, count: Int(buffer.frameLength))
            }
            try file.write(from: buffer)
        }
        let original = try Data(contentsOf: url)
        let queue = ConversionQueue()
        defer { queue.remove() }
        let input = try await NativeConversion.inspect(url)
        precondition(!input.choices.contains(.mp3) && input.choices.contains(.m4a))
        queue.append([input])
        queue.select(.m4a)
        await queue.start(convert: NativeConversion.convert)?.value
        guard let encoded = queue.ready.first?.result else { throw ConversionError.invalidInput }
        let compressed = try await NativeConversion.inspect(encoded)
        precondition(compressed.choices.contains(.wav))
        queue.append([compressed])
        queue.select(.wav)
        await queue.start(convert: NativeConversion.convert)?.value
        guard queue.ready.count == 2, let decoded = queue.ready.last?.result else { throw ConversionError.invalidInput }
        let audio = try AVAudioFile(forReading: decoded)
        let unchanged = try Data(contentsOf: url)
        precondition(audio.length >= 11_000 && audio.processingFormat.channelCount == 2 && unchanged == original)
        print("PASS  WAV → M4A → WAV, stereo, MP3 writer excluded, source unchanged")
        try await movieChecks(in: root, audio: encoded)
    }

    // A tiny solid-color movie makes unexpected scaling or letterboxing visible.
    private static func movieChecks(in root: URL, audio: URL) async throws {
        let input = root.appendingPathComponent("Red.mov")
        let writer = try AVAssetWriter(outputURL: input, fileType: .mov)
        let track = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 160, AVVideoHeightKey: 96
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: track,
            sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                                          kCVPixelBufferWidthKey as String: 160, kCVPixelBufferHeightKey as String: 96])
        writer.add(track)
        guard writer.startWriting() else { throw ConversionError.invalidInput }
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<4 {
            var buffer: CVPixelBuffer?
            guard let pool = adaptor.pixelBufferPool,
                  CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer
            else { throw ConversionError.invalidInput }
            CVPixelBufferLockBaseAddress(buffer, [])
            let pixels = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt32.self)
            pixels.update(repeating: 0xffff0000, count: CVPixelBufferGetBytesPerRow(buffer) * 96 / 4)
            CVPixelBufferUnlockBaseAddress(buffer, [])
            let deadline = ContinuousClock.now + .seconds(5)
            while !track.isReadyForMoreMediaData && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(5))
            }
            guard track.isReadyForMoreMediaData,
                  adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(frame), timescale: 16))
            else { throw ConversionError.invalidInput }
        }
        track.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw ConversionError.invalidInput }
        let original = try Data(contentsOf: input)
        let first = try await NativeConversion.inspect(input)
        precondition(first.choices.contains(.mp4) && !first.choices.contains(.wav) && !first.choices.contains(.m4a))
        let queue = ConversionQueue()
        defer { queue.remove() }
        queue.append([first])
        for format in [OutputFormat.mp4, .mov] {
            queue.select(format)
            await queue.start(convert: NativeConversion.convert)?.value
            guard let movie = queue.ready.last?.result, queue.pending.isEmpty else { throw ConversionError.invalidInput }
            let data = try Data(contentsOf: movie)
            let brand = String(decoding: data[8..<12], as: UTF8.self)
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: movie))
            generator.appliesPreferredTrackTransform = true
            let image = try await generator.image(at: .zero).image
            let center = NSBitmapImageRep(cgImage: image).colorAt(x: image.width / 2, y: image.height / 2)!
            print("Movie", format, brand, image.width, image.height, center)
            fflush(stdout)
            guard image.width == 160, image.height == 96, center.usingColorSpace(.sRGB)!.redComponent > 0.9,
                  format == .mov ? brand == "qt  " : ["mp42", "isom", "mp41"].contains(brand)
            else { throw ConversionError.conversionFailed(reason: "Movie format, geometry or center changed") }
            if format == .mp4 { queue.append([try await NativeConversion.inspect(movie)]) }
        }

        let composition = AVMutableComposition()
        let range = CMTimeRange(start: .zero, duration: CMTime(value: 2, timescale: 16))
        for (type, url) in [(AVMediaType.audio, audio), (.video, input)] {
            let asset = AVURLAsset(url: url)
            let source = try await asset.loadTracks(withMediaType: type).first!
            let destination = composition.addMutableTrack(withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid)!
            try destination.insertTimeRange(range, of: source, at: .zero)
        }
        let combined = root.appendingPathComponent("WithAudio.mov")
        let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality)!
        session.outputURL = combined
        session.outputFileType = .mov
        try await session.exportCancellably()
        let item = try await NativeConversion.inspect(combined)
        precondition(item.choices.contains(.wav) && item.choices.contains(.m4a) && !item.choices.contains(.mp3))
        for format in [OutputFormat.wav, .m4a] {
            let extraction = ConversionQueue()
            defer { extraction.remove() }
            extraction.append([item])
            extraction.select(format)
            await extraction.start(convert: NativeConversion.convert)?.value
            guard let url = extraction.ready.first?.result else { throw ConversionError.invalidInput }
            let sound = try AVAudioFile(forReading: url)
            precondition(sound.length > 0 && sound.processingFormat.channelCount == 2)
        }
        let unchanged = try Data(contentsOf: input)
        precondition(unchanged == original)
        print("PASS  MOV and MP4 containers, dimensions, audio track filtering and WAV/M4A extraction")
    }

    private static func writeImage(_ color: NSColor, to url: URL) throws {
        let image = NSImage(size: NSSize(width: 240, height: 160), flipped: false) { rect in
            color.setFill()
            NSBezierPath(rect: rect).fill()
            NSColor.white.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 70, dy: 30)).fill()
            return true
        }
        let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
        try bitmap.representation(using: .png, properties: [:])!.write(to: url)
    }

    private static func capture(_ view: NSView, name: String, appearance: NSAppearance.Name) async throws {
        view.window?.appearance = NSAppearance(named: appearance)
        try await Task.sleep(nanoseconds: 500_000_000)
        view.layoutSubtreeIfNeeded()
        let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let destination = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(name + ".png")
        try bitmap.representation(using: .png, properties: [:])!.write(to: destination, options: .withoutOverwriting)
    }
}
