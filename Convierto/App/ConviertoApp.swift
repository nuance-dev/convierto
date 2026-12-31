import SwiftUI
import AppKit

@main
struct ConviertoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @AppStorage("isDarkMode") private var isDarkMode = false
    @StateObject private var updater = UpdateChecker()
    @State private var showingUpdateSheet = false
    
    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(isDarkMode ? .dark : .light)
                .sheet(isPresented: $showingUpdateSheet) {
                    MenuBarView(updater: updater)
                }
                .onAppear {
                    // Check for updates when app launches
                    updater.checkForUpdates()
                    
                    // Set up observer for update availability
                    updater.onUpdateAvailable = {
                        showingUpdateSheet = true
                    }
                }
                .coordinateSpace(name: "window")
                .clipShape(Rectangle())
        }
        .defaultSize(width: 640, height: 460)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates...") {
                    showingUpdateSheet = true
                    updater.checkForUpdates()
                }
                .keyboardShortcut("U", modifiers: [.command])
                
                if updater.updateAvailable {
                    Button("Download Update") {
                        if let url = updater.downloadURL {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
                
                Divider()
            }
        }
    }
}
