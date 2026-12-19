import Foundation
import AnnoteCore

// The decision file (PRD 5.26). Each project folder holds a DECISIONS.md that an agent can read as context. The app keeps it current.
// A change is written `ProjectContext.settleSeconds` after the last change, and never later than `longestWaitSeconds` after the first,
// so a save and the note typed straight after it are one write, and a steady stream of changes still writes. Launch catches up, and
// quitting writes what is waiting. A file whose text did not change is not rewritten (`ProjectContext.write`).
extension AppModel {
    /// Something in the log changed. Called from `refresh()` and when About changes. Cheap: it only sets a timer.
    func noteContextChange() {
        let first = contextFirstChange ?? now()
        contextFirstChange = first
        let waited = now().timeIntervalSince(first)
        scheduler.after(min(ProjectContext.settleSeconds, max(0, ProjectContext.longestWaitSeconds - waited)), "context") { [weak self] in self?.writeContextNow() }
    }

    /// Writes every project's file that changed. A failed write is skipped and tried again at the next change: the file is a copy, and
    /// the item files are the record, so a failure never shows an error in the island. Nothing is written while the save folder is
    /// missing, and no folder is ever made for it.
    public func writeContextNow() {
        scheduler.cancel("context"); contextFirstChange = nil
        guard vault.isAvailable else { return }
        for p in vault.projects { _ = try? ProjectContext.write(project: p, items: vault.items, root: vault.root) }
    }

    /// For quitting: writes what is waiting, and nothing if nothing is.
    public func flushContext() { if contextFirstChange != nil { writeContextNow() } }

    /// The line the project page copies (PRD 5.26). The file is written first, so the path in it is a real file.
    public func agentLine(for project: String) -> String? {
        guard let p = projects.first(where: { $0.id == project }) else { return nil }
        writeContextNow()
        return ProjectContext.agentLine(project: p, root: vault.root)
    }
}
