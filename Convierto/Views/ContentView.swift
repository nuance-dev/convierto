import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct ContentView: View {
    @State private var queue: ConversionQueue

    init(queue: ConversionQueue? = nil) {
        _queue = State(initialValue: queue ?? ConversionQueue())
    }

    @State private var choosingFiles = false
    @State private var targeted = false
    @State private var busyText: String?
    @State private var notices: [String] = []
    @State private var showDetails = false
    @State private var discard = false
    @State private var removalID: UUID?
    @State private var showingFormats = false
    @State private var preferred: OutputFormat?
    @AppStorage("isDarkMode") private var dark = false

    private var locked: Bool { queue.running || busyText != nil }

    var body: some View {
        VStack(spacing: 0) {
            if let notice = notices.first {
                HStack(alignment: .firstTextBaseline) {
                    Label(notice, systemImage: "exclamationmark.triangle")
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if notices.count > 1 {
                        Button("Details…") { showDetails = true }
                    }
                    Button("Dismiss") { notices = [] }
                }
                .padding()
                Divider()
            }

            if queue.items.isEmpty {
                DropZoneView(targeted: targeted, choose: { choosingFiles = true }) {
                    formatButton
                }
                .disabled(locked)
                if let busyText { ProgressView(busyText).padding() }
            } else {
                header
                Divider()
                List(queue.items) { item in
                    ConversionRow(item: item, queue: queue, locked: locked, save: { save([item]) }, remove: { remove(item) })
                        .listRowInsets(EdgeInsets(top: 0, leading: 18, bottom: 0, trailing: 18))
                }
                .listStyle(.plain)
                Divider()
                footer
            }
        }
        .frame(minWidth: 520, minHeight: 360)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay {
            if targeted && !locked {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(Color.accentColor, lineWidth: 3)
                    .padding(5)
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard !locked, !urls.isEmpty else { return false }
            add(urls)
            return true
        } isTargeted: { targeted = $0 }
        .fileImporter(isPresented: $choosingFiles, allowedContentTypes: [.image, .movie, .audio, .pdf],
                      allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): add(urls)
            case .failure(let error): notices = [error.localizedDescription]
            }
        }
        .navigationTitle("Convierto")
        .toolbar {
            if !queue.items.isEmpty {
                Button { choosingFiles = true } label: { Label("Add Files…", systemImage: "plus") }
                    .keyboardShortcut("o")
                    .help("Add files (⌘O)")
                    .disabled(locked)
            }
            Button { dark.toggle() } label: {
                Label(dark ? "Use Light Mode" : "Use Dark Mode", systemImage: dark ? "sun.max" : "moon")
            }
            .help(dark ? "Use Light Mode" : "Use Dark Mode")
        }
        .confirmationDialog("Discard unsaved conversions?", isPresented: $discard, titleVisibility: .visible) {
            Button("Discard", role: .destructive) { queue.remove(removalID) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your original files and any saved copies will stay on disk.")
        }
        .sheet(isPresented: $showDetails) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Import details").font(.headline)
                List(notices.indices, id: \.self) { index in
                    Text(notices[index]).textSelection(.enabled)
                }
                Button("Done") { showDetails = false }.keyboardShortcut(.defaultAction)
            }
            .padding().frame(width: 440, height: 300)
        }
        .onDisappear { queue.stop() }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(queue.items.count == 1 ? "1 file" : "\(queue.items.count) files")
                .font(.title2.weight(.semibold))
            Text(ByteCountFormatter.string(fromByteCount: queue.items.reduce(0) { $0 + $1.size }, countStyle: .file))
                .foregroundStyle(.secondary)
            Spacer()
            Button("Clear All") { remove(nil) }
                .buttonStyle(.borderless)
                .disabled(locked)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if let busyText {
                ProgressView().controlSize(.small)
                Text(busyText)
                Spacer()
            } else if queue.running {
                VStack(alignment: .leading, spacing: 5) {
                    Text(queue.stopping ? "Stopping…" : "\(queue.finished) of \(queue.total) processed")
                        .monospacedDigit()
                    ProgressView(value: queue.progress)
                        .accessibilityLabel("Conversion progress")
                }
                Button("Stop", action: queue.stop)
                    .keyboardShortcut(.cancelAction)
                    .disabled(queue.stopping)
            } else {
                let count = queue.pending.count
                let ready = queue.ready.count
                if count > 0 { formatButton }
                Spacer(minLength: 0)
                if ready > 0 {
                    let saveButton = Button(ready == 1 ? "Save…" : "Save \(ready) Files…") { save(queue.ready) }
                        .keyboardShortcut("s")
                    if count == 0 {
                        saveButton.buttonStyle(.borderedProminent)
                    } else {
                        saveButton.buttonStyle(.bordered)
                    }
                }
                if count > 0 {
                    Button(convertTitle) { queue.start(convert: NativeConversion.convert) }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                } else if ready == 0 {
                    Label("Saved", systemImage: "checkmark.circle")
                    Button("Done") { queue.remove() }.keyboardShortcut(.defaultAction)
                }
            }
        }
        .controlSize(.large)
        .padding(.horizontal, 18)
        .frame(minHeight: 68)
    }

    private var convertTitle: String {
        let retry = queue.pending.allSatisfy { if case .failed = $0.state { return true }; return false }
        let verb = retry ? "Retry" : "Convert"
        let count = queue.pending.count
        return count == 1 ? verb : "\(verb) \(count) Files"
    }

    private var formatButton: some View {
        let empty = queue.items.isEmpty
        let formats = empty ? OutputFormat.allCases.filter(OutputFormat.available.contains) : queue.commonFormats
        let title = empty ? preferred?.rawValue ?? "Browse Formats" : queue.pending.count > 1 ? "Set All To" : "Format"
        return Button { showingFormats.toggle() } label: {
            HStack(spacing: 5) {
                Text(title)
                Image(systemName: "chevron.down").imageScale(.small)
                Text("⌘K").foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.borderless)
        .keyboardShortcut("k")
        .disabled(formats.isEmpty)
        .popover(isPresented: $showingFormats) {
            FormatSelectorMenu(formats: formats, empty: empty) { format in
                if empty { preferred = format }
                else if let format { queue.select(format) }
                showingFormats = false
            }
        }
    }

    private func add(_ urls: [URL]) {
        guard !locked, !urls.isEmpty else { return }
        notices = []
        busyText = "Checking files…"
        Task {
            var entries: [ConversionItem] = []
            var issues: [String] = []
            for url in urls {
                do { entries.append(try await NativeConversion.inspect(url)) }
                catch { issues.append("\(url.lastPathComponent) — \(error.localizedDescription)") }
            }
            let added = queue.append(entries)
            if let preferred {
                for item in entries where item.choices.contains(preferred) {
                    queue.select(preferred, for: item.id)
                }
                if entries.contains(where: { !$0.choices.contains(preferred) }) {
                    issues.append("Some files can’t use \(preferred.rawValue). Review their output formats.")
                }
                if added > 0 { self.preferred = nil }
            }
            if added < entries.count { issues.append("Skipped files already in the list.") }
            notices = issues
            busyText = nil
        }
    }

    private func remove(_ item: ConversionItem?) {
        guard !locked else { return }
        notices = []
        if item?.result != nil || (item == nil && !queue.ready.isEmpty) {
            removalID = item?.id
            discard = true
        } else {
            queue.remove(item?.id)
        }
    }

    private func save(_ files: [ConversionItem]) {
        guard !locked, let window = NSApp.keyWindow else { return }
        busyText = "Choosing a destination…"
        Task {
            defer { busyText = nil }
            guard let target = await SaveDestination.choose(for: files, in: window) else { return }
            for (index, file) in files.enumerated() {
                busyText = "Saving \(index + 1) of \(files.count)…"
                do {
                    let destination = try await target.write(file)
                    queue.saved(file.id, at: destination)
                } catch {
                    queue.failedToSave(file.id, message: error.localizedDescription)
                }
            }
        }
    }
}
