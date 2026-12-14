//
//  CollageMakerApp.swift
//  CollageMaker
//

import SwiftUI
#if DIRECT_DISTRIBUTION
import Sparkle
import Combine
#endif

@main
struct CollageMakerApp: App {
    #if DIRECT_DISTRIBUTION
    private let updates = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil
    )
    #endif

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .windowResizability(.contentSize)
        #if DIRECT_DISTRIBUTION
        .commands {
            CommandGroup(after: .appInfo) {
                CheckForUpdates(updater: updates.updater)
            }
        }
        #endif

        #if DIRECT_DISTRIBUTION
        Settings {
            UpdateSettings(updater: updates.updater)
        }
        #endif
    }
}


#if DIRECT_DISTRIBUTION
private struct CheckForUpdates: View {
    let updater: SPUUpdater
    @State private var available = false

    var body: some View {
        Button("Nach Updates suchen …", action: updater.checkForUpdates)
            .disabled(!available)
            .onReceive(updater.publisher(for: \.canCheckForUpdates)) { available = $0 }
    }
}

private struct UpdateSettings: View {
    let updater: SPUUpdater
    @State private var checks = false
    @State private var downloads = false

    var body: some View {
        Form {
            Section("Softwareupdates") {
                Toggle("Automatisch nach Updates suchen", isOn: Binding(
                    get: { checks }, set: { updater.automaticallyChecksForUpdates = $0 }
                ))
                Toggle("Updates automatisch laden und installieren", isOn: Binding(
                    get: { downloads }, set: { updater.automaticallyDownloadsUpdates = $0 }
                ))
                .disabled(!checks)
                CheckForUpdates(updater: updater)
            }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: 190)
        .onReceive(updater.publisher(for: \.automaticallyChecksForUpdates)) { checks = $0 }
        .onReceive(updater.publisher(for: \.automaticallyDownloadsUpdates)) { downloads = $0 }
    }
}
#endif
