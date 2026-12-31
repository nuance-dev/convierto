import SwiftUI

struct DropZoneView<Formats: View>: View {
    let targeted: Bool
    let choose: () -> Void
    @ViewBuilder let formats: () -> Formats

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable().frame(width: 88, height: 88)
                .accessibilityHidden(true)
            Text(targeted ? "Release to add files" : "Drop files here")
                .font(.title.weight(.semibold))
                .padding(.top, 12)
            Text("Images, PDFs, video and audio")
                .foregroundStyle(.secondary)
                .padding(.top, 5)
            Button("Choose Files…", action: choose)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut("o")
                .help("Choose files (⌘O)")
                .padding(.top, 22)
            Spacer()
            formats().padding(.bottom, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Color.clear.contentShape(Rectangle()).onTapGesture(perform: choose) }
    }
}
