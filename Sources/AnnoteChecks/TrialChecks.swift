import Foundation
import AnnoteCore
@testable import AnnoteApp

/// The trial build must never reach the real log or the real settings, and the real app must never become the trial. Pure rules, no windows.
@MainActor func trialChecks(_ report: @escaping (String, Bool, String) -> Void) {
    func ok(_ n: String, _ c: Bool, _ d: String = "") { report("trial: " + n, c, d) }
    let real = URL(fileURLWithPath: "/tmp/annote-check-real-folder", isDirectory: true)
    let standard = UserDefaults(suiteName: "annote-check-trial-std-\(UUID().uuidString)")!
    let trialDefaults = UserDefaults(suiteName: "annote-check-trial-own-\(UUID().uuidString)")!
    func launch(_ args: [String], _ id: String?) -> (vault: URL, defaults: UserDefaults) {
        Trial.launch(arguments: ["Annote"] + args, bundleID: id, standard: standard, trialDefaults: trialDefaults, configuredRoot: { _ in real })
    }

    let normal = launch([], "com.annote.app")
    ok("the real app keeps the folder from Settings", normal.vault == real, normal.vault.path)
    ok("the real app keeps its own settings", normal.defaults === standard)
    let none = launch([], nil)
    ok("no bundle id (a bare executable) is the real app, never the trial", none.vault == real && none.defaults === standard)
    let lookalike = launch([], "com.annote.trial.extra")
    ok("a bundle id that only starts like the trial is the real app", lookalike.vault == real, lookalike.vault.path)
    ok("the case matters", launch([], "com.annote.Trial").vault == real)

    let trial = launch([], "com.annote.trial")
    ok("the trial uses its fixed folder, with no flag", trial.vault.path == "/tmp/annote-trial", trial.vault.path)
    ok("the trial folder is outside the home folder", !trial.vault.path.hasPrefix(FileManager.default.homeDirectoryForCurrentUser.path))
    ok("the trial never uses the folder from Settings", trial.vault != real)
    ok("the trial uses its own settings, not the normal app's", trial.defaults === trialDefaults && trial.defaults !== standard)
    ok("the trial id is not the real id", Trial.bundleID != "com.annote.app")
    ok("only the trial id is the trial", Trial.isTrial(bundleID: "com.annote.trial") && !Trial.isTrial(bundleID: "com.annote.app") && !Trial.isTrial(bundleID: nil))

    // --vault still works, and still never reads the normal settings
    let flagged = launch(["--vault", "/tmp/annote-check-flag"], "com.annote.app")
    ok("--vault picks that folder", flagged.vault.path == "/tmp/annote-check-flag", flagged.vault.path)
    ok("--vault does not use the normal settings", flagged.defaults !== standard)
    ok("--vault wins over the trial folder", launch(["--vault", "/tmp/annote-check-flag"], "com.annote.trial").vault.path == "/tmp/annote-check-flag")
    ok("--vault with no folder after it is ignored", launch(["--vault"], "com.annote.app").vault == real)

    // the bug that made the old trial forget its settings: the name changed on every launch
    ok("the scratch settings name is the same every time", Trial.stableName("/tmp/annote-try") == Trial.stableName("/tmp/annote-try"))
    ok("and differs by folder", Trial.stableName("/tmp/a") != Trial.stableName("/tmp/b"))
    ok("and is a short plain name", Trial.stableName("/tmp/annote-try").count <= 16 && Trial.stableName("/tmp/annote-try").allSatisfy { $0.isHexDigit })
    ok("a known value, so a change to the hash is noticed", Trial.stableName("") == "cbf29ce484222325", Trial.stableName(""))
    flagged.defaults.set("kept", forKey: "check-key")
    let again = launch(["--vault", "/tmp/annote-check-flag"], "com.annote.app")
    ok("a second launch on the same folder finds the same settings", again.defaults.string(forKey: "check-key") == "kept")
    UserDefaults().removePersistentDomain(forName: "annote.scratch.\(Trial.stableName("/tmp/annote-check-flag"))")
    let f = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Preferences/annote.scratch.\(Trial.stableName("/tmp/annote-check-flag")).plist")
    try? FileManager.default.removeItem(at: f)
    for d in [standard, trialDefaults] { _ = d }
}
