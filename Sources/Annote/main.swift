import AppKit
import AnnoteApp
import AnnoteCore

// `Annote --diagnose` prints facts about this Mac (no window, no user content) and exits. It settles the Unverified list in PRD 12.
if CommandLine.arguments.contains("--diagnose") { print(Diagnostics.run()); exit(0) }

// `Annote --render-icon <folder>` writes the app icon as an .iconset folder and exits. scripts/bundle.sh turns it into Annote.icns.
if let i = CommandLine.arguments.firstIndex(of: "--render-icon"), CommandLine.arguments.indices.contains(i + 1) {
    let dir = URL(fileURLWithPath: (CommandLine.arguments[i + 1] as NSString).expandingTildeInPath, isDirectory: true)
    do { try MainActor.assumeIsolated { try DockIcon.writeIconset(to: dir) }; exit(0) }
    catch { print("could not write the icon: \(error)"); exit(1) }
}

// `Annote --render-menubar <file.png>` draws the menu bar mark on a light and a dark bar, to look at, and exits.
if let i = CommandLine.arguments.firstIndex(of: "--render-menubar"), CommandLine.arguments.indices.contains(i + 1) {
    let url = URL(fileURLWithPath: (CommandLine.arguments[i + 1] as NSString).expandingTildeInPath)
    do { try MainActor.assumeIsolated { try DockIcon.writeMenuBarPreview(to: url) }; exit(0) }
    catch { print("could not write the preview: \(error)"); exit(1) }
}

#if DEBUG
// `Annote --render-previews <folder>` draws the island states to PNG files with fake data and exits. No window, no user content.
if let i = CommandLine.arguments.firstIndex(of: "--render-previews"), CommandLine.arguments.indices.contains(i + 1) {
    let dir = URL(fileURLWithPath: (CommandLine.arguments[i + 1] as NSString).expandingTildeInPath, isDirectory: true)
    let sem = DispatchSemaphore(value: 0)
    Task { @MainActor in
        do { let files = try await PreviewRender.renderAll(to: dir); print("wrote \(files.count) files to \(dir.path)") }
        catch { print("could not render: \(error)") }
        sem.signal()
    }
    while sem.wait(timeout: .now()) != .success { RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05)) }
    exit(0)
}
#endif

// `Annote --vault /some/folder` keeps everything (items, images, project) in that folder instead of ~/Annote, and its settings in a
// separate preferences domain, so the app can be tried without touching your real log. The settings name is the same on every launch.
// The trial build (`scripts/bundle.sh trial`, bundle id com.annote.trial) does the same with no flag, because macOS starts an app again
// with no arguments after a Screen Recording grant. See Trial.swift.
let launch = Trial.launch(arguments: CommandLine.arguments, bundleID: Bundle.main.bundleIdentifier, standard: .standard,
                          trialDefaults: Trial.isTrial ? UserDefaults.standard : nil, configuredRoot: Vault.configuredRoot)
let vault = launch.vault, prefs = launch.defaults

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate(vaultRoot: vault, defaults: prefs)
    app.delegate = delegate
    app.run()
}
