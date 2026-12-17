import AppKit
import EditorCore
import SwiftUI

@main
struct ScreenDemoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = EditorModel.shared
    @StateObject private var recorder = RecordingController.shared
    @AppStorage(Theme.appearanceKey) private var appearance = Theme.AppearanceMode.system.rawValue

    init() {
        Self.copyOldSettings()
        Theme.registerFonts()
    }

    /// The app was called Video Editor, then RecorDemo (until 2026-12-17), each with another bundle id, so macOS keeps its settings
    /// (appearance, sound and camera choices, last area) under the old name. Copy them over once.
    private static func copyOldSettings() {
        let defaults = UserDefaults.standard, doneKey = "copiedSettingsFromOldName"
        guard !defaults.bool(forKey: doneKey) else { return }
        if let old = EditorCore.Settings.oldBundleIdentifiers.lazy.compactMap({ defaults.persistentDomain(forName: $0) }).first {
            for (key, value) in old where defaults.object(forKey: key) == nil { defaults.set(value, forKey: key) }
        }
        defaults.set(true, forKey: doneKey)
    }

    var body: some Scene {
        Window("Screen Demo", id: "editor") {
            ContentView()
                .environmentObject(model)
                .environmentObject(model.playback)
                .environmentObject(recorder)
                .frame(minWidth: 720, minHeight: 480)
                .onAppear { Theme.AppearanceMode.apply(appearance) }
                .onChange(of: appearance) { Theme.AppearanceMode.apply(appearance) }
                .font(Theme.fontBody)
                .tint(Theme.accent)
        }
        .defaultSize(width: 1200, height: 780)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands { AppMenus(model: model, recorder: recorder) }
    }
}

/// Opens files handed over by Finder (double-clicked projects, videos dropped on the Dock icon).
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        Task { @MainActor in
            RecordingController.shared.registerHotKey()
            DebugSnapshot.runIfRequested()
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        Task { @MainActor in await EditorModel.shared.open(url) }
    }

    /// Quitting with unsaved edits asks first.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated { EditorModel.shared.confirmDiscardChanges() } ? .terminateNow : .terminateCancel
    }

    /// Closing the window quits, but not while recording: the editor window is hidden then, and
    /// a whole-display recording has no other window showing (Mari found the app quitting).
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        MainActor.assumeIsolated { !RecordingController.shared.isBusy }
    }
}
