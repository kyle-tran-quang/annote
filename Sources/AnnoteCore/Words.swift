import Foundation

/// Every fixed UI string lives here so one check can hold it to the word budgets and the banned list
/// (AGENTS.md "Language", PRD 9). User text (notes, project names, file names) is data and is not counted.
public enum Words {
    // Note card (budget 16)
    public static func savedTo(_ project: String) -> String { "Saved to \(project)" }
    public static let hintEmptyCap = "esc", hintEmpty = "to dismiss"
    public static let hintTypingCap = "return", hintTyping = "to save"
    public static let placeholder = "Add a note"
    public static let savedToPrefix = "Saved to"
    public static let copy = "Copy", undo = "Undo", copied = "Copied"
    /// The note card's buttons (owner, 2026-12-12). "Copy" and "Undo" were unclear: Copy also saved and closed, and Undo removed the item.
    /// Save keeps the note and closes. Delete removes the item. The Save menu is "Save and copy" (the same as Command-Return) and "Copy only"
    /// (not "just copy": `banned` has "just"). `copy` and `undo` stay for the panel, the Library and the Ask pane.
    public static let save = "Save", delete = "Delete", saveAndCopy = "Save and copy", copyOnly = "Copy only"
    public static let imageCopied = "Image copied", copyImageLabel = "Copy image"
    /// Spoken for VoiceOver only, never drawn: the Save button's chevron.
    public static let saveOptions = "Save options"
    public static let saved = "Saved", savedCopied = "Saved and copied", deleted = "Deleted", today = "Today"
    /// What the island and the Library's Undo bar say after a plain Note is deleted (owner, 2026-12-18), with an Undo button beside it.
    /// Written without a dash or a question mark: the language rules ban the dash as a separator, and the button says what it does.
    public static let noteDeleted = "Note deleted"
    public static let clickToType = "Click the note to type."
    public static let noNote = "No note"

    // Menu bar and Settings (budgets are assumed, PRD 9: not set yet)
    public static let menuOpen = "Open Annote", menuSettings = "Settings", menuGesturesOff = "Disable Notch gestures", menuGesturesOn = "Enable Notch gestures", menuQuit = "Quit Annote"
    public static let setShortcut = "Save shortcut", setCorner = "Hot corner", setDisplay = "Display", setProject = "Project name", setAccess = "Screen Recording"
    public static let on = "On", off = "Off", automatic = "Automatic", notch = "Notch", island = "Island", rename = "Rename"
    public static func cornerTakenRow(_ action: String) -> String { "\(action) in macOS" }
    public static let saveFailed = "Annote could not save. Check that the Annote folder in your home folder can be written."

    // Hover (budget 22). "does" follows the frontmost app.
    public static let clickToOpen = "Click to open"
    public static let saves = "saves"
    // The hover state cannot read the clipboard (AGENTS.md: read it only on a hotkey), so it names the app, not the link.
    public static let doesFigma = "a screenshot and the Figma link you copied"
    public static let doesImage = "a screenshot of what you choose"

    // Screenshot
    /// The button next to the key caps, in the hover state and the panel footer. It does what the hotkey does.
    public static let screenshot = "Screenshot"
    public static let dragOrClick = "Drag an area or click a window."

    // Panel
    public static let timeline = "Timeline", summary = "Summary", newerWeek = "Next week", olderWeek = "Last week", week = "Week", close = "Close"
    public static let nothingYet = "Nothing saved yet."
    public static let addNote = "Add note"

    // Summary
    public static let shipped = "Shipped", decided = "Decided"
    /// The panel draws the numbers after this as buttons, one each, so a click on one opens that item. `noNoteList` is the same words as one line.
    public static let noNotePrefix = "No note:"
    public static func noNoteList(_ ids: String) -> String { "\(noNotePrefix) \(ids)" }
    public static let noNotesYet = "No notes yet."

    // Errors (12 to 20 words, fixed words only)
    public static let captureFailed = "Annote could not take the screenshot. Try again, or check Screen Recording in System Settings."
    public static let screenOff = "Screen recording is off, so Annote cannot save. Press the button to reset it and allow it again."
    public static let paused = "Saving is paused, so nothing was saved. Choose Resume from the Annote icon in the menu bar."
    public static let openSystemSettings = "Open System Settings", openSettings = "Open Settings"
    /// The button for Screen Recording while it is off, in the island error and in Settings. Same length as the one it replaces there.
    public static let resetScreen = "Reset and allow"
    public static let hotkeyLost = "Another app now uses your save shortcut. Choose a new one in Settings to keep saving."
    public static let dismiss = "Dismiss"
    public static func cornerTaken(_ corner: String, _ action: String) -> String { "\(corner) now runs \(action) in macOS. Annote's corner is off." }

    // Hotkey (errors, 12 to 20 words)
    public static let hotkeyNeedsModifier = "Add Control or Option to the shortcut. Plain keys would block typing in other apps."
    public static func hotkeyMacOS(_ what: String) -> String { "macOS uses this shortcut for \(what). Pick another one." }
    public static let hotkeyTaken = "Another app already uses this shortcut. Press a different combination, or press Esc to cancel."
    public static let hotkeyFailed = "Annote could not register this shortcut. Press a different combination, or press Esc to cancel."
    /// The window for a save shortcut that cannot work (owner, 2026-12-12: "a window that is persistent and closable that explains it").
    /// It shows the key caps, then the title, what holds the shortcut, and what to do. It is not an error line, so it has its own budget.
    public static let noticeTitle = "Save shortcut is taken"
    public static let noticeFix = "Pick another shortcut in Settings."
    /// The button that opens the page in System Settings where macOS turns the shortcut off. It replaces a sentence that only said where to go.
    public static let openKeyboardShortcuts = "Keyboard Shortcuts"
    public static func noticeCause(_ p: HotkeyProblem) -> String {
        switch p {
        case .macOS(let what): return "macOS uses it for \(what)."
        case .taken: return "Another app uses it."
        case .failed: return "Annote could not register it."
        case .needsModifier: return "It needs Control or Option."
        }
    }
    public static let hotkeyRecording = "Press the new shortcut"
    public static let hotkeyReset = "Use default", hotkeyChange = "Change"

    static let word = try! NSRegularExpression(pattern: "[A-Za-z0-9#'’]+")
    public static func count(_ s: String) -> Int { word.numberOfMatches(in: s, range: NSRange(s.startIndex..., in: s)) }

    public static let banned = ["seamless", "effortless", "powerful", "simply", "just", "ai-powered", "capture", "check out", "!", "—", "·", "✓", "✕", "●", "○", "＋", "▾"]

    /// State name, its fixed strings, and its budget. The longest `does` is used for the hover state.
    public static var budgets: [(state: String, strings: [String], max: Int)] {
        return [
            ("note card, empty", [savedTo(""), hintEmptyCap, hintEmpty, placeholder, save, delete], 16),
            ("note card, typing", [savedTo(""), hintTypingCap, hintTyping, placeholder, save, delete], 16),
            ("note card, corner", [savedTo(""), clickToType, placeholder, save, delete], 16),
            ("hover", [clickToOpen, addNote, screenshot, "Space"], 22),
            ("collapsed", [], 4),
            ("confirmation", [savedCopied], 4),
            ("selecting (ASSUMED: PRD 5.3 gives the sentence, not a budget)", [dragOrClick], 7),
            ("panel title, tabs, footer", [week + " 50", timeline, summary, olderWeek, newerWeek, screenshot, close, menuOpen], 24),
        ] + settingsBudgets + islandBudgets + libraryBudgets
    }
    public static var errors: [(String, String)] = [
        ("screenOff", screenOff), ("captureFailed", captureFailed), ("paused", paused), ("hotkeyLost", hotkeyLost),
        ("cornerTaken", cornerTaken("Bottom left", "Mission Control")), ("hotkeyNeedsModifier", hotkeyNeedsModifier),
        ("hotkeyMacOS", hotkeyMacOS("the next input source")), ("hotkeyTaken", hotkeyTaken), ("hotkeyFailed", hotkeyFailed), ("saveFailed", saveFailed),
        ("loginApprove", loginApprove), ("loginFailed", loginFailed), ("imagesRefused", Library.imagesRefused),
        ("noImageOnClipboard", Library.noImageOnClipboard),
        ("deleteFailed", Library.deleteFailed), ("undoFailed", Library.undoFailed), ("deleteProjectFailed", Library.deleteProjectFailed), ("renameFailed", Library.renameFailed),
        ("saveFolderMissing", Library.saveFolderMissing), ("moveFailed", Library.moveFailed), ("pictureSaveFailed", Library.pictureSaveFailed), ("pictureNoteFailed", Library.pictureNoteFailed), ("backgroundRefused", Library.backgroundRefused), ("aboutCheckFailed", aboutCheckFailed), ("aboutInstallFailed", aboutInstallFailed),
        ("feedbackFailed", feedbackFailed), ("feedbackBadEmail", feedbackBadEmail),
    ]
    public static var everyString: [String] {
        budgets.flatMap { $0.strings } + errors.map { $0.1 } + [nothingYet, addNote, shipped, decided, noNotesYet, noNote, dragOrClick, saved, savedCopied, deleted, today, savedToPrefix, menuOpen, menuSettings, menuGesturesOff, menuGesturesOn, menuQuit, setShortcut, setCorner, setDisplay, setProject, setAccess, on, off, automatic, notch, island, rename, cornerTakenRow("Quick Note"), openSystemSettings, resetScreen, openSettings, dismiss, hotkeyRecording, hotkeyReset, hotkeyChange, copied] + settingsStrings + islandStrings + libraryStrings
    }

    // ===== SETTINGS BLOCK (settings implementer). Merge as one piece, plus the two hooks marked SETTINGS above. =====
    public static let showInFinder = "Show in Finder", cancel = "Cancel", appName = "Annote"
    /// Open at login (PRD 5.11). The two messages are errors, so each is 12 to 20 words.
    public static let setLogin = "Open at login"
    /// The Dock icon switch. The icon shows while the Library window is open, and never when this is off.
    public static let setDock = "Show in Dock"
    /// One word on purpose: "Auto-hide" would count as two. The row is drawn only on a screen with no notch (owner, 2026-12-12).
    public static let setAutoHide = "Autohide"
    /// Spoken for VoiceOver only, never drawn: the demo is the picture. Read after the switch is turned on.
    public static let autoHideHint = "The island hides until the pointer rests at the top middle of the screen."
    /// Agent setup (PRD 5.15, reading A). The row label and the pull-down's title. The menu lists agent names (`AgentSetup.entries`).
    public static let setAgent = "Figma MCP", copySetup = "Copy setup"
    /// The MCP guide (owner, 2026-12-09: "a guide to connect with the Figma MCP and other MCPs as well"). A sheet opened from the Settings row.
    /// The row's button is "Guide". Inside: pick an agent, copy, paste, sign in. Another server: a name and an address. Fixed words only.
    public static let setGuide = "Guide", guideTitle = "Connect an MCP"
    public static let guideFigma = "Figma", guideOther = "Another server"
    public static let guideStepCopy = "Copy", guideStepPaste = "Paste in", guideStepSignIn = "Then sign in to Figma."
    public static let guideName = "Name", guideAddress = "Address"
    public static func guideCopied(_ agent: String) -> String { "Copied for \(agent)" }
    /// Said when a name or an address is refused. 12 to 20 words: what is wrong and what to do.
    public static let guideBadAddress = "Use an address that starts with https. Remove spaces and quotes."
    public static let guideBadName = "Use letters, numbers and dashes in the name."
    public static let guideNoShape = "No setup is written for this app yet. Use the address in its MCP settings."
    /// Nudge (PRD 5.20, replaces the reminder, owner 2026-12-17). One switch, so the row is its label.
    public static let setNudge = "Nudge"
    /// The headings over the Settings cards (owner's reference, 2026-12-09). The page title is `menuSettings`.
    public static let secSaving = "Saving", secApp = "App", secAccess = "Access", secConnections = "Connections", secAbout = "About"
    /// The About card (owner, 2026-12-09). Version, developer and the update check. No license or source rows (owner, 2026-12-09). The developer line is fixed text, not user data.
    public static let aboutVersion = "Version", aboutDeveloper = "Developer", aboutDeveloperValue = "Kyle Tran, 2026"
    /// The update check runs only when the button is pressed. `aboutUpToDate` and `aboutChecking` replace the button's neighbour text.
    /// The tutorial row (owner, 2026-12-17): plays first run again, so a person can see how it works. Same shape as the Updates row: a label and one button.
    public static let aboutTutorial = "Tutorial", aboutViewTutorial = "View tutorial"
    public static let aboutUpdates = "Updates", aboutCheck = "Check for updates", aboutChecking = "Checking", aboutUpToDate = "Up to date", aboutDownload = "Download"
    public static func aboutAvailable(_ version: String) -> String { "Version \(version) is available" }
    /// Installing from inside the app (owner, 2026-12-12). Update fetches and checks the new app and replaces nothing. Restart is the second press that
    /// swaps it in, so the app never quits while someone is typing. A copy that cannot replace itself keeps Download.
    public static let aboutUpdate = "Update", aboutDownloading = "Downloading", aboutRestart = "Restart", aboutRestarting = "Restarting"
    public static func aboutReady(_ version: String) -> String { "Version \(version) is ready" }
    /// An error, so 12 to 20 words: what is wrong and what to do.
    public static let aboutCheckFailed = "Annote could not check for updates. Check your connection, then try again."
    /// An error, so 12 to 20 words. Shown with Update and Download, so the person can try again or take the old way.
    public static let aboutInstallFailed = "Annote could not install the update. Download it instead, or try again."
    /// The Feedback card (owner, 2026-12-10): a message, an optional email for a reply, and Send. `feedbackSendHint` is the Send button's
    /// tooltip and spoken hint, never drawn: it is how a person learns the text leaves the Mac, without a sentence under a row (AGENTS.md "Language").
    public static let secFeedback = "Feedback", feedbackPlaceholder = "What should change?", feedbackEmailPlaceholder = "Email for a reply, optional"
    public static let feedbackSend = "Send", feedbackSending = "Sending", feedbackSent = "Sent. Thank you."
    public static let feedbackSendHint = "Sends this text to the developer over the internet"
    /// Errors, so 12 to 20 words each: what is wrong and what to do.
    public static let feedbackFailed = "Annote could not send this. Check your connection, then try again. Your text is still here."
    public static let feedbackBadEmail = "That email does not look right. Check it, or clear the field to send without a reply address."
    /// The island line, 20 words at most (PRD 9): the work since the last save, then the save shortcut as key caps (drawn by the view).
    /// The count is active time, so it says "of work" and not "since your last save" alone, which would count a lunch break.
    public static func nudgeLine(_ minutes: Int) -> String { "\(Nudge.ago(minutes: minutes)) of work since your last save." }
    /// Spoken after the key caps, so a person can act on it. Drawn: "[⌃][⌥][Space] saves what you're looking at" is `firstRunLine`.
    public static let nudgeDo = firstRunLine
    public static let loginApprove = "macOS needs your approval. Allow Annote under Login Items in System Settings."
    public static let loginFailed = "Annote could not change this. Open System Settings, then Login Items, and turn Annote on or off."
    // First run has no name step (owner, 2026-12-12): the project is "My project" and is renamed later in the Library.
    public static let firstRunContinue = "Continue"
    /// Step two of first run: the window waits for the person's first save. Skip ends it without saving anything.
    public static let firstRunTry = "Try it now", firstRunSkip = "Skip"
    /// The step after the welcome (owner, 2026-12-12: "complete all permission steps from the very beginning"). Each row's Allow asks macOS
    /// once. After that, or when macOS said no, the button says `openSystemSettings`. Annote never asks again by itself.
    public static let firstRunAllowTitle = "Allow access", firstRunAllow = "Allow"
    /// The step after the permissions (owner, 2026-12-17, from a reference of another app's setup step): a model for Ask. Optional, so it says
    /// so and has Skip. The rows are the Ask pane's own (`ModelRows`), so the two never disagree. The last line is true of Annote: Apple's
    /// model and a server on this Mac never leave it, and a download is Ollama's own, started by a press of Get a model. It is not called
    /// "nothing online" because that download is online. There is no field for a key: a hosted service would take notes off this Mac.
    public static let firstRunModelTitle = "Choose a model"
    /// What a model is for, and that skipping costs nothing: Ask still lists the notes that match your words without one, and Settings has the
    /// same choice. Two short sentences, because the step carries no help text under a row (AGENTS.md).
    public static let firstRunModelWhy = "A model lets you ask questions about your saved notes. Optional."
    public static let firstRunModelPrivate = "The model runs on this Mac. Your notes stay here."
    /// One line of reason for each permission the permissions step asks for (AGENTS.md: ask with a one-line reason). The names are `setAccess`
    /// (Screen Recording) and `permVoice`. Dictation asks for Speech Recognition and Microphone together, and runs on the Mac only.
    public static let permScreenWhy = "Saves a screenshot.", permVoice = "Dictation", permVoiceWhy = "Speak a note. Stays on this Mac."
    /// Spoken for VoiceOver only, never drawn (AGENTS.md: no help text under a row, the Display demo is the picture). Read after Display Off is chosen.
    public static let displayOffHint = "Hovering the island shows nothing. The save shortcut and a click still open it."
    /// Spoken for VoiceOver only, never drawn: the key caps are symbols.
    public static let spokenKeys: [String: String] = ["⌃": "Control", "⌥": "Option", "⇧": "Shift", "⌘": "Command"]
    /// Drawn after the key caps, so the window reads "[⌃][⌥][Space] saves what you're looking at".
    public static let firstRunLine = "saves what you're looking at"

    /// The welcome step of first run (owner, 2026-12-10): the landing page's video, three use cases and a line on privacy. It is the one
    /// state allowed more than the usual word budget (70, counted apart below), because it is shown once and carries the reasons to trust the app.
    public static let welcomeTitle = "Save the why behind your design"
    /// The small label over the three uses (owner, 2026-12-12): they are examples, not the only way to use the app.
    public static let welcomeExamples = "Example uses"
    /// Heading and line for each use case, in the order drawn.
    public static let welcomeUses: [(head: String, line: String)] = [
        ("Weekly updates", "Notes roll up into a Summary."),
        ("Reviews and write-ups", "Start from decisions you already saved."),
        ("Sharing context", "Copy a short comment to paste anywhere."),
    ]
    /// Every claim here is backed by the code: the only network calls are the update check (a button press), feedback (Send) and the local
    /// model at 127.0.0.1 (this Mac). Dictation refuses to run off the device. Checked 2026-12-10 against Update.swift, Feedback.swift,
    /// LocalModel.swift and Dictation.swift. Change the code and this line together.
    /// 2026-12-17: Ask can also use Apple's on-device model (AppleModel.swift, nothing leaves this Mac) and any server on 127.0.0.1
    /// (ModelBackend.swift). Annote's own network calls are unchanged. When the person presses Get a model, Ollama downloads it from its
    /// own library: that traffic is Ollama's, started by a press, and Annote only talks to 127.0.0.1. The line below stays true about Annote.
    /// 2026-12-17: Ask also reads the words on a saved screenshot with the system's text reader (PictureReader.swift). It runs on this Mac,
    /// uses no network and sends no picture anywhere. The words reach only the model the person chose, and for Ollama or another server
    /// that is 127.0.0.1. The line below stays true.
    public static let welcomePrivateHead = "Private"
    public static let welcomePrivate = "Screenshots and notes are plain files on your Mac. No account, no cloud, no analytics. It goes online only for feedback you send and updates you ask for."
    public static let welcomeStart = "Get started"
    /// Spoken for VoiceOver only, never drawn: what the video shows. The same description the landing page gives.
    public static let welcomeVideoLabel = "Annote demo on a MacBook Pro. The notch opens, a screenshot of a Figma frame is saved with a one line note, it appears in the project timeline, then the Handoff sheet opens the folder in Claude Code with the prompt."
    public static var welcomeFixed: [String] { [welcomeTitle, welcomeExamples] + welcomeUses.flatMap { [$0.head, $0.line] } + [welcomePrivateHead, welcomePrivate, welcomeStart] }

    /// First-run window, budget 14 (UX 4.2). The key cap "Space" counts. The project name is user text and does not.
    /// Settings, budget 80 (UX 4.8). Worst case: all four corners taken, each with the longest macOS action, Screen Recording off,
    /// "Use default" showing. The corner names are counted once, because a taken row is the corner name plus "{action} in macOS".
    static var settingsBudgets: [(state: String, strings: [String], max: Int)] {
        [("first-run window, welcome (owner, 2026-12-10: limit 70)", welcomeFixed, 70),
         // Worst case: both rows show the System Settings button. ASSUMED limit 24 (owner, 2026-12-12), two rows with a reason each.
         ("first-run window, allow access (assumed 24)", [firstRunAllowTitle, setAccess, permScreenWhy, resetScreen, permVoice, permVoiceWhy, openSystemSettings, firstRunContinue], 24),
         // ASSUMED limit 42 (owner to confirm). Worst case: a title, a reason, a privacy line and three rows (Apple getting ready, Ollama not
         // installed, a server that cannot be reached) with the longest status and button of each. The third row shows only when a port was
         // set in Settings, so most people see two rows and about 34 words.
         ("first-run window, choose a model (assumed 42)", [firstRunModelTitle, firstRunModelWhy, firstRunModelPrivate, Library.sourceApple, Library.statusGettingReady,
                       Library.sourceOllama, Library.statusNotInstalled, Library.download, Library.sourceServer, Library.statusCantReach, Library.tryAgain,
                       firstRunSkip, firstRunContinue], 42),
         ("first-run window, try it", [firstRunTry, firstRunLine, "Space", firstRunSkip], 14),
         ("settings", [setShortcut, hotkeyChange, hotkeyReset, setCorner, off, "Top left", "Top right", "Bottom left", "Bottom right"]
                      + Array(repeating: cornerTakenRow("Put Display to Sleep"), count: 4) + [
                       setDisplay, automatic, notch, island, off, setAutoHide, setAccess, off, resetScreen, setProject, showInFinder, setLogin, setDock, setAgent, copySetup, setGuide, setNudge,
                       menuSettings, secSaving, secApp, secAccess, secConnections], 80),
         // The About card, counted apart from the rest of the page (ASSUMED limit 24, like the other cards' own budgets). Worst case: an update is available.
         ("settings, About (assumed 24)", [secAbout, aboutVersion, "0.1", aboutDeveloper, aboutDeveloperValue, aboutTutorial, aboutViewTutorial,
                       aboutUpdates, aboutAvailable("0.2"), aboutUpdate, aboutCheck, aboutDownload], 24),
         // The Updates row in its other states. One of these is drawn at a time, beside the Check button, so each is counted with the row's fixed words.
         ("settings, About, an update is downloading (assumed 24)", [secAbout, aboutVersion, "0.1", aboutDeveloper, aboutDeveloperValue, aboutTutorial, aboutViewTutorial, aboutUpdates, aboutDownloading, aboutCheck], 24),
         ("settings, About, an update is ready (assumed 24)", [secAbout, aboutVersion, "0.1", aboutDeveloper, aboutDeveloperValue, aboutTutorial, aboutViewTutorial, aboutUpdates, aboutReady("0.2"), aboutRestart, aboutCheck], 24),
         ("settings, About, an update is installing (assumed 24)", [secAbout, aboutVersion, "0.1", aboutDeveloper, aboutDeveloperValue, aboutTutorial, aboutViewTutorial, aboutUpdates, aboutRestarting, aboutCheck], 24),
         // The Feedback card, counted apart like About (ASSUMED limit 16). The tooltip and the two errors are not drawn at rest, so they are not here.
         ("settings, Feedback (assumed 16)", [secFeedback, feedbackPlaceholder, feedbackEmailPlaceholder, feedbackSend, feedbackSent], 16),
         // ASSUMED limit, like the Add menu and the Copy pull-down: an open menu is counted apart from the steady page.
         ("settings, the Figma MCP menu is open (limit 8)", AgentSetup.entries.map(\.name), 8),
         ("settings, the MCP guide, Figma (assumed 30)", [guideTitle, guideFigma, guideOther] + AgentSetup.entries.map(\.name) + [guideStepCopy, guideStepPaste, "Terminal", guideStepSignIn, close], 30),
         ("settings, the MCP guide, another server (assumed 30)", [guideTitle, guideFigma, guideOther, guideName, guideAddress] + AgentSetup.Custom.agents + [guideStepCopy, guideStepPaste, "Terminal", close], 30),
         ("nudge, in the island (limit 20)", [nudgeLine(240), "Space", nudgeDo, dismiss], 20),
         ("first-run window, try it, shortcut taken", [firstRunTry, hotkeyLost, openSettings, firstRunSkip], 22),
         // The window that says the save shortcut cannot work and stays until closed (owner, 2026-12-12). ASSUMED limit 32, worst case macOS.
         ("shortcut notice window (assumed 32)", [noticeTitle, noticeCause(.macOS("the next input source")), noticeFix, openKeyboardShortcuts, "Space", openSettings, close], 32)]
    }
    static var settingsStrings: [String] { [secFeedback, feedbackPlaceholder, feedbackEmailPlaceholder, feedbackSend, feedbackSending, feedbackSent, feedbackSendHint, secAbout, aboutVersion, aboutDeveloper, aboutDeveloperValue, aboutTutorial, aboutViewTutorial, aboutUpdates, aboutCheck, aboutChecking, aboutUpToDate, aboutDownload, aboutAvailable("0.2"), aboutCheckFailed, aboutUpdate, aboutDownloading, aboutRestart, aboutRestarting, aboutReady("0.2"), aboutInstallFailed, showInFinder, cancel, appName, welcomeVideoLabel, firstRunContinue, firstRunTry, firstRunSkip, firstRunAllowTitle, firstRunAllow, permScreenWhy, permVoice, permVoiceWhy, noticeTitle, noticeFix, openKeyboardShortcuts, noticeCause(.macOS("Spotlight")), noticeCause(.taken), noticeCause(.failed(1)), noticeCause(.needsModifier), firstRunLine, displayOffHint, setLogin, setDock, setAutoHide, autoHideHint, setAgent, copySetup, setGuide, secSaving, secApp, secAccess, secConnections, guideTitle, guideFigma, guideOther, guideStepCopy, guideStepPaste, guideStepSignIn, guideName, guideAddress, guideBadAddress, guideBadName, guideNoShape, guideCopied("Cursor"), setNudge, nudgeDo, nudgeLine(45)] + Array(spokenKeys.values) }
    // ===== END SETTINGS BLOCK =====
}

// MARK: - ISLAND strings (added by the island implementer, nothing above this line was changed)
// The lead must add `islandStrings` to `Words.everyString`, and `islandBudgets` to the loop over `Words.budgets` in AnnoteChecks,
// so the banned-word and budget checks cover them. They are kept here, apart from the lists above, so this block merges cleanly.
extension Words {
    /// Note card, Frame only. Names the Figma file the link points at, so a stale link is visible (PRD 5.4). 2 fixed words.
    public static let linkedToPrefix = "Linked to"
    public static func linkedTo(_ file: String) -> String { "\(linkedToPrefix) \(file)" }
    /// Spoken by VoiceOver only. Never drawn.
    public static let islandMicIdle = "Dictate", islandMicListening = "Stop dictating", islandMicDenied = "Microphone is off"
    /// Spoken by VoiceOver only, on a Timeline row, a Summary line and a "No note" number in the panel (owner, 2026-12-10: a click opens
    /// that item in the Library window). Never drawn.
    public static let openItemHint = "Opens in Annote"
    /// The last entry of the island's project menu, with a plus, and the placeholder of the name field it opens (owner, 2026-12-17).
    public static let newProject = "New project"

    /// `saves`, `doesFigma` and `doesImage` are no longer drawn. They are the Screenshot button's spoken hint, so they stay under the banned-word check.
    public static var islandStrings: [String] { [newProject, linkedToPrefix, islandMicIdle, islandMicListening, islandMicDenied, openItemHint, screenshot, saves, doesFigma, doesImage, save, delete, saveAndCopy, copyOnly, imageCopied, copyImageLabel, saveOptions] }
    /// The note card for a Frame is the longest one: its fixed words plus "Linked to".
    public static var islandBudgets: [(state: String, strings: [String], max: Int)] {
        [("note card, Frame, corner", [savedTo(""), clickToType, placeholder, save, delete, linkedToPrefix], 16),
         ("note card, Frame, empty", [savedTo(""), hintEmptyCap, hintEmpty, placeholder, save, delete, linkedToPrefix], 16),
         ("note card, Frame, typing", [savedTo(""), hintTypingCap, hintTyping, placeholder, save, delete, linkedToPrefix], 16),
         // The picture shows "Copy image" under the pointer, and a status takes the hint's place, so neither adds to the hint.
         ("note card, Frame, corner, picture hovered", [savedTo(""), clickToType, placeholder, save, delete, linkedToPrefix, copyImageLabel], 16),
         ("note card, Frame, status", [savedTo(""), imageCopied, placeholder, save, delete, linkedToPrefix, copyImageLabel], 16),
         // An open menu is counted apart from the card, like the other menus.
         ("note card, the Save menu is open (assumed limit 8)", [saveAndCopy, copyOnly], 8),
         // The project menu is open, or its name field is: the entry and the placeholder are the same two words.
         ("project menu, New project (assumed limit 4)", [newProject], 4),
         // The confirmations are one word or phrase at a time, each its own state.
         ("confirmation, Saved", [saved], 4), ("confirmation, Deleted", [deleted], 4), ("confirmation, Image copied", [imageCopied], 4),
         // The Undo state after a Note is deleted: the message and its button (assumed limit 4, the Library's Undo bar is 4).
         ("confirmation, Note deleted with Undo (assumed limit 4)", [noteDeleted, undo], 4),
         ("panel row, editing (assumed 24)", [Library.save, cancel, addNote, "#101 Image: Screenshot of Slack"], 24),
         // The panel adds the esc key cap, the hotkey's own key name ("Space" by default) and the panel note placeholder.
         ("panel title, tabs, footer, with esc", [week + " 50", timeline, summary, olderWeek, newerWeek, screenshot, close, hintEmptyCap, "Space", addNote, menuOpen], 24)]
    }
}

// MARK: - LIBRARY BLOCK (added by the library implementer, for the lead to merge)
// Every fixed string the Library window, Themes and the Hand off sheet draw, in ONE namespace (`Words.Library`) so it cannot
// collide with another block. Item titles, notes, project names, app names, dates and counts are data and are not here.
// To hold these to the checks, add `+ libraryStrings` to `everyString` and `+ libraryBudgets` to `budgets`.
extension Words {
    public enum Library {
        // Sidebar and bar
        public static let allProjects = "All projects", projectsHeading = "Projects", newProject = "New project", handOff = "Handoff to agent", search = "Search"
        public static let themes = "Themes"
        /// The placeholder of the project's About field (PRD 5.14). The field has no label, button or help line, so this is its only word.
        public static let about = "About"
        /// Adding images by hand (PRD 5.14). "Add images" is a menu item. `add` is spoken only, the label of the plus button.
        public static let addImages = "Add images", add = "Add"
        /// The PRD's own sentence is "Only image files can be added." (6 words). Errors are 12 to 20 words and say what to do, so this is the
        /// two sentence version. OWNER DECISION NEEDED: keep this, or relax the rule for this one message.
        public static let imagesRefused = "Only image files can be added. Drop or choose an image file instead."
        /// Spoken by VoiceOver only. Never drawn.
        public static let sidebar = "Sidebar"
        // Zoom (PRD 5.8). Stop names are drawn. What each stop groups by is spoken to VoiceOver only.
        public static let zoom = "Zoom", zoomIn = "Zoom in", zoomOut = "Zoom out", closeUp = "Close-up", medium = "Medium", small = "Small", bigPicture = "Big picture"
        public static let byDay = "by day", byWeek = "by week", byMonth = "by month"
        public static func itemCount(_ n: Int) -> String { n == 1 ? "1 item" : "\(n) items" }
        public static func dateRange(_ a: String, _ b: String) -> String { "\(a) to \(b)" }
        public static let noMatch = "Nothing matches your search."
        public static let savesWhatYouSee = "saves what you're looking at."
        public static let selectAnItem = "Select an item.", save = "Save", libraryTitle = "Annote"
        public static func deletedNumber(_ id: Int) -> String { "Deleted #\(id)." }
        /// The Undo bar for a Note says what was deleted, in the island's words. Every other kind keeps its number.
        public static func deleted(_ item: Item) -> String { item.kind == .note ? Words.noteDeleted : deletedNumber(item.id) }
        /// The Undo bar after Remove from story and after the X on a heading (UX review, 2026-12-09). 2 fixed words, plus Undo.
        public static func removedNumber(_ id: Int) -> String { "Removed #\(id)." }
        public static func removedName(_ name: String) -> String { "Removed \(name)." }
        /// The plus on a Not placed row opens a menu of the headings. Menu entries are the user's own headings. The first fixed entry is below.
        public static let addToStoryEnd = "End of story"
        // Detail
        /// The accordion over the exact text Copy writes (owner, 2026-12-12). Replaces "Comment". Closed until opened.
        public static let copyAsPrompt = "Copy as prompt for agents"
        /// Spoken for VoiceOver only, never drawn: the accordion's state.
        public static let expanded = "Expanded", collapsed = "Collapsed"
        public static let noImage = "No image", delete = "Delete", editNote = "Edit note"
        public static let propFile = "File", propLink = "Link", propRepo = "Repo", propBranch = "Branch", propChanged = "Changed"
        public static let propSite = "Site", propQuote = "Quote", propProject = "Project", propWindow = "Window"
        // Themes
        public static let noThemes = "No themes yet.", nameTaken = "That name is taken."
        /// The last Themes cluster, which holds what fits no theme (owner, 2026-12-12). Themes are worked out from the items, not made by hand.
        public static let otherTheme = "Other"
        // Hand off sheet (PRD 5.10)
        public static let everything = "Everything", thisWeek = "This week", pointAgent = "Point AI agent to folder with this prompt"
        public static let showInFinder = "Show in Finder", copyPrompt = "Copy the prompt", inFolder = "In the folder"
        public static let folderLog = "the log, one comment per item", folderItems = "one file per item", folderImages = "pictures, named by item number"
        /// `send` is the Ask pane's spoken name, so it stays. The Handoff row says what it does: it opens the folder in the app. It sends nothing.
        public static let openFolderIn = "Open folder in", open = "Open"
        public static let addApp = "Add app", remove = "Remove", send = "Send"
        public static let addAppFirst = "Add an app to open the folder in.", alreadyListed = "Already in the list."
        public static let folderReady = "Folder ready.", promptCopied = "Prompt copied.", pasteThere = "Paste the prompt there."
        public static func openedIn(_ app: String) -> String { "Opened in \(app)." }
        public static let appGone = "Annote could not open that app. Remove it, then add it again."

        // ---- Library cards (PRD 5.16, 5.17) ----
        /// Spoken only (tooltip and VoiceOver), never drawn: the hover strip is four system icons (PRD 5.16, open #23).
        public static let star = "Star", unstar = "Remove star", renameItem = "Rename", addToProject = "Add to project", starredOnly = "Starred only"
        public static let starredMark = "Starred"
        /// The Add menu (PRD 5.16): Note, Image, Screenshot, Paste screenshot. "Image" replaces "Add images" so there is one door.
        public static let menuNote = "Note", menuImage = "Image", menuScreenshot = "Screenshot", menuPasteScreenshot = "Paste screenshot"
        public static let noImageOnClipboard = "No screenshot or image is on the clipboard. Copy an image first, then paste."
        /// The Copy pull-down (PRD 5.17): Copy, Copy image, Copy image and note.
        public static let copyImage = "Copy image", copyImageAndNote = "Copy image and note"
        public static let titleField = "Title"
        // ---- Move, project menu, thumbnail, item page. Menu entries, tooltips and spoken names: not counted toward the visible limit. ----
        public static let moveTo = "Move to project", back = "Back", otherItems = "Other items"
        public static let renameProject = "Rename project", thumbnail = "Thumbnail", chooseFromProject = "Choose from this project"
        public static let chooseImage = "Choose image", useAutomatic = "Automatic"
        public static let thumbnailFailed = "Annote could not set the thumbnail. Check that the save folder can be written, then try again."
        public static let moveItemFailed = "Annote could not move this item. Check that the save folder can be written, then try again."
        public static let thumbnailRefused = "Only image files can be a thumbnail. Choose an image file instead."
        public static let deleteFailed = "Annote could not delete this item. Check that the save folder can be written, then try again."
        public static let undoFailed = "Annote could not bring it back. Check that the save folder can be written, then try again."
        public static let deleteProjectFailed = "Annote could not delete this project. Check that the save folder can be written, then try again."
        public static let renameFailed = "Annote could not rename this project. Check that the save folder can be written, then try again."

        // ---- The item page's facts and the picture editor (PRD 5.8, 5.24). Row labels, section names and buttons are drawn words. ----
        public static let rowDate = "Date", rowItem = "Item"
        /// Spoken and tooltip only: the pencil, and the colour tile that opens the system colour panel.
        public static let editPicture = "Edit picture", customColor = "Custom color"
        public static let editTitle = "Edit", background = "Background", pictureSection = "Picture", sizeSection = "Size"
        public static let padding = "Padding", corners = "Corners", shadow = "Shadow", softness = "Softness", distance = "Distance"
        public static let sizeAuto = "Auto", size169 = "16:9", size43 = "4:3", size11 = "1:1", sizeCustom = "Custom", sizeWidth = "Width", sizeHeight = "Height"
        public static let resetToDefault = "Reset to default", saveToDownloads = "Save to Downloads", savedToDownloads = "Saved to Downloads"
        public static let pictureSaveFailed = "Annote could not save the picture. Check that the Downloads folder can be written, then try again."
        /// Save, in the editor, puts the picture in the note, which lives in the save folder, so its failure names that folder (not Downloads).
        public static let pictureNoteFailed = "Annote could not put the picture in the note. Check that the save folder can be written, then try again."
        /// Save in the editor puts the picture in the note (owner, 2026-12-15). "Use original picture" shows only while the note has a styled one.
        public static let useOriginal = "Use original picture"
        /// Spoken and tooltip only: what Save does, the plus tile, the cross on an added picture, and the added picture's own name.
        public static let saveInNoteHint = "Puts the picture in the note", addBackground = "Add a picture", removeBackground = "Remove", yourBackground = "Your picture"
        /// An error: 12 to 20 words, and what to do.
        public static let backgroundRefused = "Annote could not use that file. Choose an image file, and check that the save folder can be written."

        // ---- Undo bar (PRD 5.17). "Deleted #112." and the project's name are data. ----
        public static func deletedProject(_ name: String) -> String { "Deleted \(name)." }

        // ---- Project settings (PRD 5.18) ----
        public static let projectSettings = "Project settings", nameLabel = "Name", aboutLabel = "About", withNote = "With a note"
        public static let showProjectFolder = "Show project folder", deleteProject = "Delete project", itemsLabel = "Items"
        /// The decision file (PRD 5.26). The button copies one line to paste once into an agent's own instructions. It is an icon, so these two
        /// are its tooltip and spoken name and are not drawn, which is why they are not in the page's visible-word list.
        public static let copyAgentLine = "Copy line for agents", agentLineCopied = "Copied"
        public static func withNoteCount(_ n: Int, of total: Int) -> String { "\(n) of \(total)" }
        public static func itemsSummary(_ n: Int, _ from: String, _ to: String) -> String { from == to ? "\(itemCount(n)), \(from)" : "\(itemCount(n)), \(dateRange(from, to))" }
        /// The alert. Cancel is the default and Delete is destructive.
        public static func deleteProjectAsk(_ name: String, _ n: Int) -> String { "Delete \(name) and \(itemCount(n))?" }
        public static func savesWillGo(_ name: String) -> String { "Saves will go to \(name)." }
        public static let onlyProject = "Make another project first"

        // ---- Ask (PRD 5.12) ----
        public static let ask = "Ask", askPlaceholder = "Ask about this project"
        public static let noLocalModel = "No local model found.", setUp = "Set up"
        public static let startToAsk = "Start it to ask.", start = "Start"
        public static let noModelInstalled = "No model installed.", copyCommand = "Copy command"
        public static let cannotReachModel = "Can't reach the model. Start it and try again.", tryAgain = "Try again", checkAgain = "Check again"
        public static let downloadStep = "Download the app", commandStep = "Then paste this in Terminal"
        public static func askingModel(_ used: Int, _ total: Int) -> String { used >= total ? "Read \(total) of \(total) items." : "Read \(used) of \(total) items." }
        /// What a question read, said under its answer only when it is not everything in the project: the days it named, or a cut for size.
        /// "Read 8 items on December 10." or "Read 8 of 20 items on December 10." nil when it read everything and named no days.
        public static func askRead(_ used: Int, of total: Int, on days: String?) -> String? {
            guard used < total || days != nil else { return nil }
            let n = used >= total ? "\(itemCount(total))" : "\(used) of \(itemCount(total))"
            return "Read \(n)" + (days.map { " \($0)" } ?? "") + "."
        }
        /// What a request about chosen items read, said under its answer (owner, 2026-12-18). Nothing when all of them went. Otherwise how many, and which were
        /// left out: "Read 6 of 9 chosen. Left out #123, #124, #125."
        public static func askReadChosen(_ used: Int, of total: Int, left: [Int]) -> String? {
            guard used < total else { return nil }
            return "Read \(used) of \(total) chosen. Left out " + left.prefix(6).map { "#\($0)" }.joined(separator: ", ") + (left.count > 6 ? " and \(left.count - 6) more" : "") + "."
        }
        /// "Which items have no note" is answered by counting, with no model (owner, 2026-12-18). "No note on 3 items." or "Every item has a note."
        public static func noNoteOn(_ n: Int) -> String { n == 0 ? "Every item has a note." : "No note on \(itemCount(n))." }
        public static let wordMatchNote = "Matching words. No model."
        /// Naming pictures from what is on them (owner, 2026-12-18). "Name from pictures" is the project's menu, "Name from picture" an item's, and
        /// "Remove name" takes one away. "Naming 7 of 19" and Stop show while it runs. A name is read from the picture, so its tooltip says so, and
        /// "Picture shows" is the row on the item page that holds it. Spoken: "Named from picture", then the name.
        /// Asking about chosen items (owner, 2026-12-18). "Ask about this" and "Ask about 3 items" are the right-click entries and the bar's button,
        /// "Add to chat" puts them with what the chat is already about, and Select and Deselect are the box on a tile. "3 selected" and Clear are the bar.
        public static func askAbout(_ n: Int) -> String { n == 1 ? "Ask about this" : "Ask about \(n) items" }
        public static let addToChat = "Add to chat", select = "Select", deselect = "Deselect", clear = "Clear"
        public static func selected(_ n: Int) -> String { "\(n) selected" }
        public static let askAboutThese = "Ask about these items", detachItem = "Remove from chat"
        public static func moreItems(_ n: Int) -> String { "+\(n)" }
        public static let nameFromPictures = "Name from pictures", nameFromPicture = "Name from picture", removeName = "Remove name"
        public static func naming(_ done: Int, of total: Int) -> String { "Naming \(done) of \(total)" }
        public static let readFromPicture = "Read from the picture", pictureShows = "Picture shows", stopNaming = "Stop"
        public static func namedFromPicture(_ name: String) -> String { "Named from picture: \(name)" }
        /// What VoiceOver says for a step of the chain. They are spoken only, not drawn.
        public static let stepRunning = "Running", stepDone = "Done", stepFailed = "Failed"
        public static let noMatchingItems = "No item matches those words."
        /// A request that names days with nothing saved on them: "Nothing saved on December 10."
        public static func nothingSaved(_ days: String?) -> String { "Nothing saved" + (days.map { " \($0)" } ?? "") + "." }
        public static let localModel = "Local model", modelChoice = "Model"
        /// Where Ask gets its answers (PRD 5.12). Settings has one row per choice. The three sources are named by what a person would call them.
        public static let modelSource = "Model source", sourceApple = "Apple Intelligence", sourceOllama = "Ollama", sourceServer = "Other server"
        public static let sourcePort = "Port", getModel = "Get a model", get = "Get", gettingModel = "Getting", modelRecommended = "Suits this Mac"
        public static let modelTagPlaceholder = "Model name", modelTagHint = "Any name from ollama.com/library"
        public static let installed = "Installed"
        public static let appleOff = "Apple Intelligence is off.", appleDownloading = "Apple Intelligence is getting ready."
        public static let openAppleSettings = "Open System Settings"
        /// The download failed, or was refused. Errors, so 12 to 20 words each, and each says what to do.
        public static let downloadNotFound = "No model has that name. Check the spelling on ollama.com/library, then try again."
        public static let downloadStopped = "The download stopped before it finished. Check the connection and that Ollama is running, then try again."
        public static let notEnoughSpace = "There is not enough free space on this Mac for that model. Free some space or pick a smaller one."
        public static let removeFailed = "Ollama could not remove that model. Check that Ollama is running, then try again."
        public static func removeAsk(_ name: String) -> String { "Remove \(name)?" }
        public static func percentDone(_ p: Int) -> String { "\(p) percent" }
        /// The Ask card: the line under the field, the line above the suggestions, and the suggestions. A suggestion asks at once.
        public static let askIntro = "Ask in your own words, or try one of these."
        public static let askSuggestions = ["Tell the story of this project", "Where I decided the direction", "Feedback I got"]
        /// The same slot once items are chosen to ask about (owner, 2026-12-18): three requests about those items, not the project.
        public static let askSubjectSuggestions = ["Tell the story of these", "Why did I save these", "What do these have in common"]
        /// The chat (owner, 2026-12-17: "doesn't look like a proper AI chat interface"). The field says "Ask a follow-up" once there is a
        /// conversation. Stop, New chat and Copy are icons with a tooltip and a spoken name, so they are not drawn words.
        public static let askFollowUp = "Ask a follow-up", newChat = "New chat", stopAsking = "Stop", stopped = "Stopped."
        /// The items an answer used, under it (owner, 2026-12-18: "the references can be at the bottom"). The caption is one word. "3 more" is what
        /// a row of more than five says in place of the rest, and a press shows them. A chip is a picture and its number, so it has no fixed words.
        public static let sources = "Sources"
        public static func moreSources(_ n: Int) -> String { "\(n) more" }
        /// What VoiceOver says for a chip: the number, what the note says, and the day. `note` is the person's own words or "No note".
        public static func sourceSpoken(id: Int, note: String, day: String) -> String { "Entry \(id), \(note), \(day)" }
        /// The welcome list (PRD 5.12, owner 2026-12-17): shown when no model is ready. One row per source this Mac can use, each with where it
        /// stands and one button. Pressing a button chooses that source. Settings has the rest (a server's port, which model, Automatic).
        public static let chooseModel = "Choose a model", moreInSettings = "More in Settings"
        public static let statusReady = "Ready", statusNotInstalled = "Not installed", statusNotRunning = "Not running", statusNoModel = "No model"
        public static let statusCantReach = "Can't reach it", statusGettingReady = "Getting ready"
        public static let use = "Use", turnOn = "Turn on", download = "Download"


        // ---- Arrange (PRD 5.13) ----
        public static let arrange = "Arrange", notPlaced = "Not placed", addSection = "Add section", sectionName = "Section name"
        public static let moveUp = "Move up", moveDown = "Move down", addToStory = "Add to story", removeFromStory = "Remove from story"
        public static let emptyStory = "Drag items up to build the story.", copyOutline = "Copy outline", story = "Story", removeSection = "Remove section"
        public static let addTheme = "Add theme"

        // ---- Settings: save folder, local model (PRD 5.15, 5.11) ----
        public static let saveFolder = "Save folder", change = "Change", moveFiles = "Move files", leaveThem = "Leave them"
        public static let saveFolderMissing = "The save folder is missing. Plug in the drive or choose another folder in Settings."
        public static let moveAsk = "Move the saved files to the new folder?"
        /// Said above Move files and Leave them: names the folder that was picked, so the answer is about a place and not a guess.
        public static func moveAskFolder(_ folder: String) -> String { "Use \(folder)? Move the saved files there?" }
        public static let useDefault = "Use default"
        public static let moveFailed = "Annote could not move the files. They are still in the old folder."
    }

    /// Every fixed Library string, for the banned-word check.
    public static var libraryStrings: [String] {
        typealias L = Library
        return [L.allProjects, L.projectsHeading, L.newProject, L.handOff, L.search, L.themes, L.sidebar, L.zoom, L.zoomIn, L.zoomOut, L.closeUp, L.medium, L.small, L.bigPicture,
                L.byDay, L.byWeek, L.byMonth, L.savesWhatYouSee, L.selectAnItem, L.save, L.deletedNumber(112), L.propProject, L.itemCount(2), L.dateRange("Oct 1", "Dec 8"), L.noMatch, L.copyAsPrompt, L.expanded, L.collapsed, L.noImage, L.delete,
                L.editNote, L.propFile, L.propLink, L.propRepo, L.propBranch, L.propChanged, L.propSite, L.propQuote, L.propWindow,
                L.noThemes, L.otherTheme, L.nameTaken, L.everything, L.thisWeek, L.pointAgent, L.showInFinder, L.copyPrompt, L.inFolder,
                L.folderLog, L.folderItems, L.folderImages, L.openFolderIn, L.open, L.addApp, L.remove, L.send, L.addAppFirst, L.alreadyListed, L.folderReady,
                L.promptCopied, L.pasteThere, L.openedIn("Terminal"), L.renameFailed, L.appGone, L.about, L.addImages, L.add, L.imagesRefused] + libraryV2Strings
    }

    /// Every string added for PRD 5.9 to 5.18, so the banned word check covers them.
    public static var libraryV2Strings: [String] {
        typealias L = Library
        return [L.star, L.unstar, L.renameItem, L.addToProject, L.starredOnly, L.starredMark, L.menuNote, L.menuImage, L.menuScreenshot, L.menuPasteScreenshot, L.noImageOnClipboard, L.copyImage, L.copyImageAndNote,
                L.titleField, L.deleteFailed, L.undoFailed, L.deleteProjectFailed, L.deletedProject("Harbor"), L.projectSettings, L.nameLabel, L.aboutLabel,
                L.withNote, L.showProjectFolder, L.deleteProject, L.copyAgentLine, L.agentLineCopied, L.itemsLabel, L.withNoteCount(3, of: 4), L.itemsSummary(4, "Oct 1", "Dec 8"), L.deleteProjectAsk("Harbor", 9),
                L.savesWillGo("Studio"), L.onlyProject, L.ask, L.askPlaceholder, L.noLocalModel, L.setUp, L.startToAsk, L.start, L.noModelInstalled, L.copyCommand,
                L.cannotReachModel, L.tryAgain, L.checkAgain, L.downloadStep, L.commandStep, L.askingModel(8, 20), L.wordMatchNote, L.noMatchingItems, L.stepRunning, L.stepDone, L.stepFailed,
                L.localModel, L.modelChoice, L.modelSource, L.sourceApple, L.sourceOllama, L.sourceServer, L.sourcePort, L.getModel, L.get, L.gettingModel,
                L.modelRecommended, L.installed, L.modelTagPlaceholder, L.modelTagHint, L.appleOff, L.appleDownloading, L.openAppleSettings, L.downloadNotFound,
                L.downloadStopped, L.notEnoughSpace, L.removeFailed, L.removeAsk("qwen3.5:4b"), L.percentDone(40), L.arrange, L.notPlaced, L.addSection, L.sectionName,
                L.moveUp, L.moveDown, L.addToStory, L.removeFromStory, L.emptyStory, L.copyOutline, L.story, L.removeSection, L.addTheme, L.saveFolder, L.change,
                L.moveFiles, L.leaveThem, L.saveFolderMissing, L.moveAsk, L.moveAskFolder("Documents"), L.useDefault, L.moveFailed, L.askIntro, L.askFollowUp, L.newChat, L.stopAsking, L.stopped, L.sources, L.moreSources(3), L.noNoteOn(0), L.noNoteOn(3),
                L.askAbout(1), L.askAbout(3), L.addToChat, L.askReadChosen(6, of: 9, left: [123, 124, 125]) ?? "", L.askReadChosen(1, of: 9, left: Array(1...8)) ?? "", L.moreItems(5), L.select, L.deselect, L.clear, L.selected(3), L.askAboutThese, L.detachItem, L.nameFromPictures, L.nameFromPicture, L.removeName, L.naming(7, of: 19), L.readFromPicture, L.pictureShows, L.stopNaming, L.namedFromPicture("Brave"), L.moveTo, L.back, L.otherItems, L.renameProject, L.thumbnail, L.chooseFromProject, L.chooseImage, L.useAutomatic, L.thumbnailFailed, L.moveItemFailed,
                L.thumbnailRefused, L.rowDate, L.rowItem, L.editPicture, L.customColor, L.editTitle, L.background, L.pictureSection, L.sizeSection, L.padding, L.corners, L.shadow,
                L.softness, L.distance, L.sizeAuto, L.size169, L.size43, L.size11, L.sizeCustom, L.sizeWidth, L.sizeHeight, L.resetToDefault, L.saveToDownloads,
                L.savedToDownloads, L.pictureSaveFailed, L.pictureNoteFailed, L.useOriginal, L.saveInNoteHint, L.addBackground, L.removeBackground, L.yourBackground,
                L.backgroundRefused, L.chooseModel, L.moreInSettings, L.statusReady, L.statusNotInstalled, L.statusNotRunning, L.statusNoModel, L.statusCantReach,
                L.statusGettingReady, L.use, L.turnOn, L.download] + PictureBackground.Preset.allCases.map(\.title) + L.askSuggestions + L.askSubjectSuggestions
    }

    /// Visible at once. Both limits are ASSUMED (designs/01 section 4.7 gives 30 for the Library, PRD 5.10 gives 35 for the sheet).
    public static var libraryBudgets: [(state: String, strings: [String], max: Int)] {
        typealias L = Library
        return [
            ("library, a project with an item selected (assumed 30)",
             [L.allProjects, L.projectsHeading, L.newProject, L.closeUp, L.bigPicture, L.search, timeline, L.themes, "items",
              // The detail's actions (Copy, Edit note, Add to theme, Star, Delete) are icons with a tooltip, so they are not drawn words.
              // Hand off is a toolbar icon with a tooltip (owner, 2026-12-09), no longer a word in the sidebar, so it is not counted here.
              // The note is the title (owner, 2026-12-12), so an item with no note reads "Add a note" and the field has Save.
              placeholder, L.save, L.copyAsPrompt, L.propRepo, L.propBranch, L.propChanged, menuSettings, L.arrange], 30),
            ("library, empty project", [nothingYet, L.savesWhatYouSee], 10),
            // PRD 5.16, 5.17, 5.18. Tooltips, spoken names and open menus do not count toward the visible-at-once limit (assumed rule).
            ("library, the Add menu is open (PRD 5.16, limit 6)", [L.menuNote, L.menuImage, L.menuScreenshot, L.menuPasteScreenshot], 6),
            ("library, the picture's right-click menu is open (PRD 5.17, limit 8)", [L.copyImage, L.copyImageAndNote], 8),
            ("library, the Undo bar (PRD 5.17, limit 4)", [L.deletedNumber(112), undo], 4),
            ("library, the Undo bar after a Note (limit 4)", [noteDeleted, undo], 4),
            ("library, the delete project alert (PRD 5.18, limit 12)", [L.deleteProjectAsk("Harbor", 9), cancel, L.delete, L.savesWillGo("Studio")], 12),
            // 47, up from an assumed 40 (owner, 2026-12-09): the owner's wording for the second Handoff row, "Point AI agent to folder with this
            // prompt", is 8 words where "Use it yourself" was 3, the title is one word longer, and "Open folder in" says what the row does
            // where "Send to" did not. Nothing else was added. OWNER DECISION NEEDED: keep 47, or shorten one of those.
            ("library, project settings page (PRD 5.18, limit 47)",
             [L.nameLabel, L.aboutLabel, L.withNote, L.itemsLabel, L.handOff, L.showProjectFolder, L.deleteProject, L.back, L.nameTaken,
              // Handoff is the page's last section (owner, 2026-12-09), so its words are on screen with the rest. The folder's contents sit behind
              // "In the folder" and the app list is one pop-up, so neither is counted beyond the words that show.
              L.everything, L.thisWeek, L.story, L.pointAgent, L.showInFinder, L.copyPrompt, L.inFolder, L.openFolderIn, L.open, L.addApp, L.remove], 47),
            ("library, Arrange (assumed 24)", [L.addSection, L.addTheme, L.copyOutline, L.notPlaced, L.emptyStory], 24),
            ("library, Themes (assumed 12)", [L.themes, L.noThemes, L.otherTheme, L.itemCount(3)], 12),
            // The Ask pane (PRD 5.12), from the owner's picture. Every limit here is assumed. The suggestions show only when a model is ready,
            // so the no model state is the setup text and the card, never the suggestions as well.
            // The welcome list. The long case has a saved Other server as a third row and every row at its longest. It is 35, five over the
            // pane's assumed 30. That state is rare (the server is set up in Settings), so the limit for it is raised here, **owner to confirm**.
            ("library, Ask pane, choose a model, Apple off and Ollama missing (assumed 30)", [L.ask, L.askPlaceholder, L.chooseModel, L.sourceApple, off, L.turnOn, L.sourceOllama, L.statusNotInstalled, L.download, L.moreInSettings, L.checkAgain], 30),
            ("library, Ask pane, choose a model, three rows at their longest (assumed 35, owner to confirm)", [L.ask, L.askPlaceholder, L.chooseModel, L.sourceApple, off, L.turnOn, L.sourceOllama, L.statusCantReach, L.tryAgain, L.sourceServer, L.statusCantReach, L.tryAgain, L.moreInSettings, L.checkAgain], 35),
            ("library, Ask pane, a question failed (assumed 30)", [L.ask, L.askPlaceholder, L.cannotReachModel, L.tryAgain, L.wordMatchNote], 30),
            ("library, Ask pane, ready and empty (assumed 30)", [L.ask, L.askPlaceholder, L.askIntro] + L.askSuggestions, 30),
            // Items chosen (owner, 2026-12-18): the pane's title, the field's placeholder, the intro, the three suggestions for those items and the
            // chip's count. The cross's tooltip and spoken name ("Remove from chat") are not drawn, so they are not counted, as for the Feedback card.
            // 33 is measured, not chosen: it is 4 over the project's own empty state (29), which has no chip. ASSUMED, owner to confirm.
            ("library, Ask pane, ready and empty, items chosen (assumed 33, owner to confirm)", [L.ask, L.askAboutThese, L.askIntro, L.itemCount(9)] + L.askSubjectSuggestions, 33),
            ("library, Ask pane, ready with an answer (assumed 12)", [L.ask, L.askFollowUp, L.askRead(8, of: 8, on: "on December 10") ?? ""], 12),
            // The Sources row (owner, 2026-12-18) adds a caption and, past five, "N more". Counted apart from the line above, which has no
            // sources. 16 is the measured worst case: the longest read line ("Read 8 of 20 items on December 10.") plus both new words.
            // ASSUMED, owner to confirm. The follow-up buttons and the working line are counted when they land.
            ("library, Ask pane, an answer with its sources (assumed 16, owner to confirm)", [L.ask, L.askFollowUp, L.askRead(8, of: 20, on: "on December 10") ?? "", L.sources, L.moreSources(3)], 16),
            // The three buttons under the newest answer (owner, 2026-12-18). Counted with the answer above: the three longest the row can hold at once.
            // 32 is measured, not chosen: 16 for the answer and its sources plus 16 for the buttons. ASSUMED, owner to confirm.
            ("library, Ask pane, an answer with its sources and three buttons (assumed 32, owner to confirm)",
             [L.ask, L.askFollowUp, L.askRead(8, of: 20, on: "on December 10") ?? "", L.sources, L.moreSources(3), AskFollowUps.asUpdate, AskFollowUps.noNote, AskFollowUps.why(1234567)], 32),
            // The chain (owner, 2026-12-18). While a request runs its steps are always on screen, each 4 or 5 words. Once it has answered, only
            // the header stays, and a press opens the steps. Opened steps are not counted: a person opened them, like the prompt under Copy.
            // ASSUMED, owner to confirm. Both limits are measured worst cases, not chosen.
            ("library, Ask pane, a request being worked on (assumed 24, owner to confirm)",
             [L.ask, L.askFollowUp, AskTrace.planText(AskPlan(intent: .find)), AskTrace.readingText(12), AskTrace.pickText(8, of: 20), AskTrace.waitingText("Apple Intelligence")], 24),
            ("library, Ask pane, an answer with its sources, three buttons and the chain closed (assumed 36, owner to confirm)",
             [L.ask, L.askFollowUp, AskTrace.header(.worked, seconds: 33), L.askRead(8, of: 20, on: "on December 10") ?? "", L.sources, L.moreSources(3), AskFollowUps.asUpdate, AskFollowUps.noNote, AskFollowUps.why(1234567)], 36),
        ]
    }
}
