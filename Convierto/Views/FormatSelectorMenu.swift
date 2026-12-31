import UniformTypeIdentifiers
import SwiftUI

struct FormatSelectorMenu: View {
    let formats: [OutputFormat]
    let empty: Bool
    let choose: (OutputFormat?) -> Void
    @State private var query = ""
    @FocusState private var focused: Bool

    private var matches: [OutputFormat] {
        formats.filter {
            query.isEmpty || $0.rawValue.localizedCaseInsensitiveContains(query)
                || $0.fileExtension.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Find a format", text: $query)
                .focused($focused)
                .onSubmit { if let first = matches.first { choose(first) } }
            Text(empty ? "Apply to compatible files on the next import." : "Available for every pending file.")
                .font(.callout).foregroundStyle(.secondary)
            Divider()
            if empty && query.isEmpty {
                Button("Automatic") { choose(nil) }
            }
            if matches.isEmpty { Text("No matching formats").foregroundStyle(.secondary) }
            ForEach(matches, id: \.self) { format in
                Button {
                    choose(format)
                } label: {
                    HStack {
                        Text(format.rawValue).fontWeight(.medium)
                        Spacer()
                        Text(format.type.localizedDescription ?? format.fileExtension)
                            .lineLimit(1).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
            }
        }
        .buttonStyle(.borderless)
        .controlSize(.regular)
        .padding(14)
        .frame(width: 290)
        .onAppear { focused = true }
    }
}
