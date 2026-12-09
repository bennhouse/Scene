import SwiftUI

@main
struct SceneMain: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @ObservedObject private var store = Shared.store
    @ObservedObject private var restorer = Shared.restorer
    @ObservedObject private var prefs = Prefs.shared

    init() {
        Shared.firstLaunch = UserDefaults.standard.object(forKey: "NSWindow Frame main") == nil
    }

    var body: some SwiftUI.Scene {
        Window("Scene", id: "main") {
            ContentView()
                .environmentObject(store)
                .environmentObject(restorer)
                .environmentObject(prefs)
        }
        .defaultSize(width: 840, height: 540)
        .windowStyle(.hiddenTitleBar)
        // Il contenuto decide solo la misura minima: altrimenti al primo avvio la finestra si
        // allunga fino all'altezza di tutto l'elenco delle finestre della scena.
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Permissions…") { NotificationCenter.default.post(name: .showWelcome, object: nil) }
            }
            CommandGroup(replacing: .importExport) {
                Button("Import Scenes…") { SceneFiles.importScenes(Shared.store, restorer: Shared.restorer) }
                Button("Export All Scenes…") { SceneFiles.export(Shared.store, only: nil, suggested: "Scene backup") }
            }
        }

        Settings {
            SettingsView()
                .environmentObject(prefs)
                .tint(.primary)
                .focusEffectDisabled()
        }
    }
}

@MainActor
enum Shared {
    static let store = SceneStore()
    static let restorer = Restorer()
    /// Nessuna posizione salvata per la finestra: è il primo avvio.
    static var firstLaunch = false
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Una sola istanza: due istanze sovrascriverebbero l'una le scene dell'altra.
        // (Gli avvii con argomenti sono i test automatici e usano il loro archivio.)
        let own = ProcessInfo.processInfo.processIdentifier
        if CLI.args.count <= 1, let other = NSRunningApplication
            .runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .first(where: { $0.processIdentifier != own }) {
            other.activate()
            NSApp.terminate(nil)
            return
        }
        NSApp.setActivationPolicy(.regular)   // icona nel Dock, nessuna voce nella menubar
        ClickAway.install()
        if CLI.args.count > 1 {
            Task { @MainActor in await CLI.run(store: Shared.store, restorer: Shared.restorer) }
        } else if !AX.isTrusted && UserDefaults.standard.bool(forKey: Permissions.welcomeKey) {
            // Al primo avvio i permessi li chiede la schermata di benvenuto.
            AX.requestTrust()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        InputBlocker.shared.end()   // la tastiera torna libera anche se si esce durante un ripristino
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { for w in sender.windows where w.canBecomeMain { w.makeKeyAndOrderFront(nil) } }
        return true
    }
}
