import Foundation

/// Every fixed UI string lives here so one check can hold it to the word budgets and the banned list
/// (AGENTS.md "Language", PRD 9). User text (notes, project names, file names) is data and is not counted.
public enum Words {
    // Note card (budget 16)
    public static func savedTo(_ project: String) -> String { "Saved to \(project)" }
    public static let hintEmptyCap = "esc", hintEmpty = "to dismiss"
    public static let hintTypingCap = "return", hintTyping = "to save"
    public static let placeholder = "Why this?"
    public static let savedToPrefix = "Saved to"
    public static let copy = "Copy", undo = "Undo", copied = "Copied"
    public static let saved = "Saved", savedCopied = "Saved and copied", deleted = "Deleted", today = "Today"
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
    public static let screenOff = "Screen recording is off. Allow Annote in System Settings, then save again."
    public static let paused = "Saving is paused, so nothing was saved. Choose Resume from the Annote icon in the menu bar."
    public static let openSystemSettings = "Open System Settings", openSettings = "Open Settings"
    public static let hotkeyLost = "Another app now uses your save shortcut. Choose a new one in Settings to keep saving."
    public static let dismiss = "Dismiss"
    public static func cornerTaken(_ corner: String, _ action: String) -> String { "\(corner) now runs \(action) in macOS. Annote's corner is off." }

    // Hotkey (errors, 12 to 20 words)
    public static let hotkeyNeedsModifier = "Add Control or Option to the shortcut. Plain keys would block typing in other apps."
    public static func hotkeyMacOS(_ what: String) -> String { "macOS uses this shortcut for \(what). Pick another one." }
    public static let hotkeyTaken = "Another app already uses this shortcut. Press a different combination, or press Esc to cancel."
    public static let hotkeyFailed = "Annote could not register this shortcut. Press a different combination, or press Esc to cancel."
    public static let hotkeyRecording = "Press the new shortcut"
    public static let hotkeyReset = "Use default", hotkeyChange = "Change"

    static let word = try! NSRegularExpression(pattern: "[A-Za-z0-9#'’]+")
    public static func count(_ s: String) -> Int { word.numberOfMatches(in: s, range: NSRange(s.startIndex..., in: s)) }

    public static let banned = ["seamless", "effortless", "powerful", "simply", "just", "ai-powered", "capture", "check out", "!", "—", "·", "✓", "✕", "●", "○", "＋", "▾"]

    /// State name, its fixed strings, and its budget. The longest `does` is used for the hover state.
    public static var budgets: [(state: String, strings: [String], max: Int)] {
        return [
            ("note card, empty", [savedTo(""), hintEmptyCap, hintEmpty, placeholder, copy, undo], 16),
            ("note card, typing", [savedTo(""), hintTypingCap, hintTyping, placeholder, copy, undo], 16),
            ("note card, corner", [savedTo(""), clickToType, placeholder, copy, undo], 16),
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
        ("saveFolderMissing", Library.saveFolderMissing), ("moveFailed", Library.moveFailed), ("aboutCheckFailed", aboutCheckFailed),
        ("feedbackFailed", feedbackFailed), ("feedbackBadEmail", feedbackBadEmail),
    ]
    public static var everyString: [String] {
        budgets.flatMap { $0.strings } + errors.map { $0.1 } + [nothingYet, addNote, shipped, decided, noNotesYet, noNote, dragOrClick, saved, savedCopied, deleted, today, savedToPrefix, menuOpen, menuSettings, menuGesturesOff, menuGesturesOn, menuQuit, setShortcut, setCorner, setDisplay, setProject, setAccess, on, off, automatic, notch, island, rename, cornerTakenRow("Quick Note"), openSystemSettings, openSettings, dismiss, hotkeyRecording, hotkeyReset, hotkeyChange, copied] + settingsStrings + islandStrings + libraryStrings
    }

    // ===== SETTINGS BLOCK (settings implementer). Merge as one piece, plus the two hooks marked SETTINGS above. =====
    public static let showInFinder = "Show in Finder", cancel = "Cancel", appName = "Annote"
    /// Open at login (PRD 5.11). The two messages are errors, so each is 12 to 20 words.
    public static let setLogin = "Open at login"
    /// The Dock icon switch. The icon shows while the Library window is open, and never when this is off.
    public static let setDock = "Show in Dock"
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
    /// Reminder (open #5, the owner's request: set it up in Settings, for habit). The row label, then each choice. Off is `off`.
    public static let setReminder = "Reminder"
    /// The headings over the Settings cards (owner's reference, 2026-12-09). The page title is `menuSettings`.
    public static let secSaving = "Saving", secApp = "App", secAccess = "Access", secConnections = "Connections", secAbout = "About"
    /// The About card (owner, 2026-12-09). Version, developer and the update check. No license or source rows (owner, 2026-12-09). The developer line is fixed text, not user data.
    public static let aboutVersion = "Version", aboutDeveloper = "Developer", aboutDeveloperValue = "Kyle Tran, 2026"
    /// The update check runs only when the button is pressed. `aboutUpToDate` and `aboutChecking` replace the button's neighbour text.
    public static let aboutUpdates = "Updates", aboutCheck = "Check for updates", aboutChecking = "Checking", aboutUpToDate = "Up to date", aboutDownload = "Download"
    public static func aboutAvailable(_ version: String) -> String { "Version \(version) is available" }
    /// An error, so 12 to 20 words: what is wrong and what to do.
    public static let aboutCheckFailed = "Annote could not check for updates. Check your connection, then try again."
    /// The Feedback card (owner, 2026-12-10): a message, an optional email for a reply, and Send. `feedbackSendHint` is the Send button's
    /// tooltip and spoken hint, never drawn: it is how a person learns the text leaves the Mac, without a sentence under a row (AGENTS.md "Language").
    public static let secFeedback = "Feedback", feedbackPlaceholder = "What should change?", feedbackEmailPlaceholder = "Email for a reply, optional"
    public static let feedbackSend = "Send", feedbackSending = "Sending", feedbackSent = "Sent. Thank you."
    public static let feedbackSendHint = "Sends this text to the developer over the internet"
    /// Errors, so 12 to 20 words each: what is wrong and what to do.
    public static let feedbackFailed = "Annote could not send this. Check your connection, then try again. Your text is still here."
    public static let feedbackBadEmail = "That email does not look right. Check it, or clear the field to send without a reply address."
    public static func reminderChoice(_ minutes: Int) -> String { minutes % 60 == 0 ? "\(minutes / 60) \(minutes == 60 ? "hour" : "hours")" : "\(minutes) minutes" }
    /// The island line, 20 words at most (PRD 9): the time since the last save, then the save shortcut as key caps (drawn by the view).
    public static func reminderLine(_ minutes: Int) -> String { "\(Reminder.ago(minutes: minutes)) since your last save." }
    /// Spoken after the key caps, so a person can act on it. Drawn: "[⌃][⌥][Space] saves what you're looking at" is `firstRunLine`.
    public static let reminderDo = firstRunLine
    /// The rows that appear under the Reminder choice once it is on (owner, 2026-12-09: "a reminder settings flow").
    /// From and Until are hours on the 24-hour clock ("09:00"), any hour; Until can be "24:00", the end of the day. Weekends is a switch. "Show a sample" shows the nudge now.
    public static let reminderFrom = "From", reminderUntil = "Until", reminderWeekends = "Weekends", reminderSample = "Sample", reminderShow = "Show"
    public static func reminderHour(_ h: Int) -> String { String(format: "%02d:00", h) }
    public static let loginApprove = "macOS needs your approval. Allow Annote under Login Items in System Settings."
    public static let loginFailed = "Annote could not change this. Open System Settings, then Login Items, and turn Annote on or off."
    public static let firstRunTitle = "Name your project", firstRunNext = "Next"
    /// Step two of first run: the window waits for the person's first save. Skip ends it without saving anything.
    public static let firstRunTry = "Try it now", firstRunSkip = "Skip"
    /// The step between the two, shown only while Screen Recording is off. Allow asks macOS. macOS asks once, and afterwards only points to
    /// System Settings, so the button then says `openSystemSettings`.
    public static let firstRunAllowTitle = "Allow Screen Recording", firstRunAllowLine = "Annote needs it to save a screenshot.", firstRunAllow = "Allow"
    /// Spoken for VoiceOver only, never drawn (AGENTS.md: no help text under a row, the Display demo is the picture). Read after Display Off is chosen.
    public static let displayOffHint = "Hovering the island shows nothing. The save shortcut and a click still open it."
    /// Spoken for VoiceOver only, never drawn: the key caps are symbols.
    public static let spokenKeys: [String: String] = ["⌃": "Control", "⌥": "Option", "⇧": "Shift", "⌘": "Command"]
    /// Drawn after the key caps, so the window reads "[⌃][⌥][Space] saves what you're looking at".
    public static let firstRunLine = "saves what you're looking at"

    /// The welcome step of first run (owner, 2026-12-10): the landing page's video, three use cases and a line on privacy. It is the one
    /// state allowed more than the usual word budget (70, counted apart below), because it is shown once and carries the reasons to trust the app.
    public static let welcomeTitle = "Save the why behind your design"
    /// Heading and line for each use case, in the order drawn.
    public static let welcomeUses: [(head: String, line: String)] = [
        ("Weekly updates", "Notes roll up into a Summary."),
        ("Case studies", "Start from decisions you already wrote down."),
        ("Coding agents", "Copy gives Claude Code or Cursor the context."),
    ]
    /// Every claim here is backed by the code: the only network calls are the update check (a button press), feedback (Send) and the local
    /// model at 127.0.0.1 (this Mac). Dictation refuses to run off the device. Checked 2026-12-10 against Update.swift, Feedback.swift,
    /// LocalModel.swift and Dictation.swift. Change the code and this line together.
    public static let welcomePrivateHead = "Private"
    public static let welcomePrivate = "Screenshots and notes are plain files on your Mac. No account, no cloud, no analytics. It goes online only for feedback you send and updates you check for."
    public static let welcomeStart = "Get started"
    /// Spoken for VoiceOver only, never drawn: what the video shows. The same description the landing page gives.
    public static let welcomeVideoLabel = "Annote demo on a MacBook Pro. The notch opens, a screenshot of a Figma frame is saved with a one line note, it appears in the project timeline, then the Handoff sheet opens the folder in Claude Code with the prompt."
    public static var welcomeFixed: [String] { [welcomeTitle] + welcomeUses.flatMap { [$0.head, $0.line] } + [welcomePrivateHead, welcomePrivate, welcomeStart] }

    /// First-run window, budget 14 (UX 4.2). The key cap "Space" counts. The project name is user text and does not.
    /// Settings, budget 80 (UX 4.8). Worst case: all four corners taken, each with the longest macOS action, Screen Recording off,
    /// "Use default" showing. The corner names are counted once, because a taken row is the corner name plus "{action} in macOS".
    static var settingsBudgets: [(state: String, strings: [String], max: Int)] {
        [("first-run window, welcome (owner, 2026-12-10: limit 70)", welcomeFixed, 70),
         ("first-run window, name", [firstRunTitle, setProject, Library.saveFolder, Library.change, firstRunNext], 14),
         ("first-run window, allow", [firstRunAllowTitle, firstRunAllowLine, firstRunAllow, firstRunSkip], 14),
         ("first-run window, allow, asked", [firstRunAllowTitle, firstRunAllowLine, openSystemSettings, firstRunSkip], 14),
         ("first-run window, try it", [firstRunTry, firstRunLine, "Space", firstRunSkip], 14),
         ("settings", [setShortcut, hotkeyChange, hotkeyReset, setCorner, off, "Top left", "Top right", "Bottom left", "Bottom right"]
                      + Array(repeating: cornerTakenRow("Put Display to Sleep"), count: 4) + [
                       setDisplay, automatic, notch, island, off, setAccess, off, openSystemSettings, setProject, showInFinder, setLogin, setDock, setAgent, copySetup, setGuide, setReminder, off,
                       reminderFrom, reminderUntil, reminderWeekends, reminderSample, reminderShow,
                       menuSettings, secSaving, secApp, secAccess, secConnections], 80),
         // The About card, counted apart from the rest of the page (ASSUMED limit 24, like the other cards' own budgets). Worst case: an update is available.
         ("settings, About (assumed 24)", [secAbout, aboutVersion, "0.1", aboutDeveloper, aboutDeveloperValue,
                       aboutUpdates, aboutAvailable("0.2"), aboutCheck, aboutDownload], 24),
         // The Feedback card, counted apart like About (ASSUMED limit 16). The tooltip and the two errors are not drawn at rest, so they are not here.
         ("settings, Feedback (assumed 16)", [secFeedback, feedbackPlaceholder, feedbackEmailPlaceholder, feedbackSend, feedbackSent], 16),
         // ASSUMED limit, like the Add menu and the Copy pull-down: an open menu is counted apart from the steady page.
         ("settings, the Figma MCP menu is open (limit 8)", AgentSetup.entries.map(\.name), 8),
         ("settings, the MCP guide, Figma (assumed 30)", [guideTitle, guideFigma, guideOther] + AgentSetup.entries.map(\.name) + [guideStepCopy, guideStepPaste, "Terminal", guideStepSignIn, close], 30),
         ("settings, the MCP guide, another server (assumed 30)", [guideTitle, guideFigma, guideOther, guideName, guideAddress] + AgentSetup.Custom.agents + [guideStepCopy, guideStepPaste, "Terminal", close], 30),
         ("settings, the Reminder menu is open (limit 8)", [off] + Reminder.choices.map(reminderChoice), 8),
         ("reminder, in the island (limit 20)", [reminderLine(240), "Space", reminderDo, dismiss], 20),
         ("first-run window, try it, shortcut taken", [firstRunTry, hotkeyLost, openSettings, firstRunSkip], 22)]
    }
    static var settingsStrings: [String] { [secFeedback, feedbackPlaceholder, feedbackEmailPlaceholder, feedbackSend, feedbackSending, feedbackSent, feedbackSendHint, secAbout, aboutVersion, aboutDeveloper, aboutDeveloperValue, aboutUpdates, aboutCheck, aboutChecking, aboutUpToDate, aboutDownload, aboutAvailable("0.2"), aboutCheckFailed, showInFinder, cancel, appName, welcomeVideoLabel, firstRunTitle, firstRunNext, firstRunTry, firstRunSkip, firstRunAllowTitle, firstRunAllowLine, firstRunAllow, firstRunLine, displayOffHint, setLogin, setDock, setAgent, copySetup, setGuide, secSaving, secApp, secAccess, secConnections, guideTitle, guideFigma, guideOther, guideStepCopy, guideStepPaste, guideStepSignIn, guideName, guideAddress, guideBadAddress, guideBadName, guideNoShape, guideCopied("Cursor"), setReminder, reminderDo, reminderFrom, reminderUntil, reminderWeekends, reminderSample, reminderShow] + Reminder.choices.map(reminderChoice) + [reminderHour(9), reminderHour(18)] + Array(spokenKeys.values) }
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

    /// `saves`, `doesFigma` and `doesImage` are no longer drawn. They are the Screenshot button's spoken hint, so they stay under the banned-word check.
    public static var islandStrings: [String] { [linkedToPrefix, islandMicIdle, islandMicListening, islandMicDenied, openItemHint, screenshot, saves, doesFigma, doesImage] }
    /// The note card for a Frame is the longest one: its fixed words plus "Linked to".
    public static var islandBudgets: [(state: String, strings: [String], max: Int)] {
        [("note card, Frame, corner", [savedTo(""), clickToType, placeholder, copy, undo, linkedToPrefix], 16),
         ("note card, Frame, empty", [savedTo(""), hintEmptyCap, hintEmpty, placeholder, copy, undo, linkedToPrefix], 16),
         ("note card, Frame, typing", [savedTo(""), hintTypingCap, hintTyping, placeholder, copy, undo, linkedToPrefix], 16),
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
        public static let selectAnItem = "Select an item.", save = "Save", cancel = "Cancel", libraryTitle = "Annote"
        public static func deletedNumber(_ id: Int) -> String { "Deleted #\(id)." }
        /// The Undo bar after Remove from story and after the X on a heading (UX review, 2026-12-09). 2 fixed words, plus Undo.
        public static func removedNumber(_ id: Int) -> String { "Removed #\(id)." }
        public static func removedName(_ name: String) -> String { "Removed \(name)." }
        /// The plus on a Not placed row opens a menu of the headings. Menu entries are the user's own headings. The first fixed entry is below.
        public static let addToStoryEnd = "End of story"
        // Detail
        public static let comment = "Comment", noImage = "No image", delete = "Delete", addToTheme = "Add to theme", editNote = "Edit note"
        public static let propFile = "File", propLink = "Link", propRepo = "Repo", propBranch = "Branch", propChanged = "Changed"
        public static let propSite = "Site", propQuote = "Quote", propProject = "Project", propApp = "App", propWindow = "Window", propSize = "Size"
        // Themes
        public static let newTheme = "New theme", noThemes = "No themes yet.", themeName = "Theme name", nameTaken = "That name is taken."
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

        // ---- Undo bar (PRD 5.17). "Deleted #112." and the project's name are data. ----
        public static func deletedProject(_ name: String) -> String { "Deleted \(name)." }

        // ---- Project settings (PRD 5.18) ----
        public static let projectSettings = "Project settings", nameLabel = "Name", aboutLabel = "About", withNote = "With a note"
        public static let showProjectFolder = "Show project folder", deleteProject = "Delete project", itemsLabel = "Items"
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
        public static let wordMatchNote = "Matching words. No model."
        public static let thinking = "Thinking"
        public static let noMatchingItems = "No item matches those words."
        public static let localModel = "Local model", modelChoice = "Model"
        /// The Ask card: the line under the field, the line above the suggestions, and the suggestions. A suggestion asks at once.
        public static let askHint = "Finds in the timeline"
        public static let askIntro = "Ask in your own words, or try one of these."
        public static let askSuggestions = ["Where I decided the direction", "Feedback I got", "The final visuals"]

        // ---- Themes, suggestions (PRD 5.9) ----
        /// Shown while the model groups the project by itself, under the loading picture (PRD 5.9).
        public static let findingThemes = "Finding themes"
        public static let suggestThemes = "Suggest themes", accept = "Accept", drop = "Drop", noSuggestions = "No themes to suggest.", acceptAll = "Accept all"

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
                L.byDay, L.byWeek, L.byMonth, L.savesWhatYouSee, L.selectAnItem, L.save, L.cancel, L.deletedNumber(112), L.propProject, L.itemCount(2), L.dateRange("Oct 1", "Dec 8"), L.noMatch, L.comment, L.noImage, L.delete, L.addToTheme,
                L.editNote, L.propFile, L.propLink, L.propRepo, L.propBranch, L.propChanged, L.propSite, L.propQuote, L.propApp, L.propWindow, L.propSize,
                L.newTheme, L.noThemes, L.themeName, L.nameTaken, L.everything, L.thisWeek, L.pointAgent, L.showInFinder, L.copyPrompt, L.inFolder,
                L.folderLog, L.folderItems, L.folderImages, L.openFolderIn, L.open, L.addApp, L.remove, L.send, L.addAppFirst, L.alreadyListed, L.folderReady,
                L.promptCopied, L.pasteThere, L.openedIn("Terminal"), L.renameFailed, L.appGone, L.about, L.addImages, L.add, L.imagesRefused] + libraryV2Strings
    }

    /// Every string added for PRD 5.9 to 5.18, so the banned word check covers them.
    public static var libraryV2Strings: [String] {
        typealias L = Library
        return [L.star, L.unstar, L.renameItem, L.addToProject, L.starredOnly, L.starredMark, L.menuNote, L.menuImage, L.menuScreenshot, L.menuPasteScreenshot, L.noImageOnClipboard, L.copyImage, L.copyImageAndNote,
                L.titleField, L.deleteFailed, L.undoFailed, L.deleteProjectFailed, L.deletedProject("Harbor"), L.projectSettings, L.nameLabel, L.aboutLabel,
                L.withNote, L.showProjectFolder, L.deleteProject, L.itemsLabel, L.withNoteCount(3, of: 4), L.itemsSummary(4, "Oct 1", "Dec 8"), L.deleteProjectAsk("Harbor", 9),
                L.savesWillGo("Studio"), L.onlyProject, L.ask, L.askPlaceholder, L.noLocalModel, L.setUp, L.startToAsk, L.start, L.noModelInstalled, L.copyCommand,
                L.cannotReachModel, L.tryAgain, L.checkAgain, L.downloadStep, L.commandStep, L.askingModel(8, 20), L.wordMatchNote, L.thinking, L.noMatchingItems,
                L.localModel, L.modelChoice, L.suggestThemes, L.accept, L.drop, L.noSuggestions, L.acceptAll, L.arrange, L.notPlaced, L.addSection, L.sectionName,
                L.moveUp, L.moveDown, L.addToStory, L.removeFromStory, L.emptyStory, L.copyOutline, L.story, L.removeSection, L.addTheme, L.saveFolder, L.change,
                L.moveFiles, L.leaveThem, L.saveFolderMissing, L.moveAsk, L.moveAskFolder("Documents"), L.useDefault, L.moveFailed, L.askHint, L.askIntro,
                L.moveTo, L.back, L.otherItems, L.renameProject, L.thumbnail, L.chooseFromProject, L.chooseImage, L.useAutomatic, L.thumbnailFailed, L.moveItemFailed,
                L.thumbnailRefused] + L.askSuggestions
    }

    /// Visible at once. Both limits are ASSUMED (designs/01 section 4.7 gives 30 for the Library, PRD 5.10 gives 35 for the sheet).
    public static var libraryBudgets: [(state: String, strings: [String], max: Int)] {
        typealias L = Library
        return [
            ("library, a project with an item selected (assumed 30)",
             [L.allProjects, L.projectsHeading, L.newProject, L.closeUp, L.bigPicture, L.search, timeline, L.themes, "items",
              // The detail's actions (Copy, Add note, Edit note, Add to theme, Star, Rename, Delete) are icons with a tooltip, so they are not drawn words.
              // Hand off is a toolbar icon with a tooltip (owner, 2026-12-09), no longer a word in the sidebar, so it is not counted here.
              noNote, L.comment, L.propRepo, L.propBranch, L.propChanged, menuSettings, L.arrange], 30),
            ("library, empty project", [nothingYet, L.savesWhatYouSee], 10),
            // PRD 5.16, 5.17, 5.18. Tooltips, spoken names and open menus do not count toward the visible-at-once limit (assumed rule).
            ("library, the Add menu is open (PRD 5.16, limit 6)", [L.menuNote, L.menuImage, L.menuScreenshot, L.menuPasteScreenshot], 6),
            ("library, the Copy pull-down is open (PRD 5.17, limit 8)", [copy, L.copyImage, L.copyImageAndNote], 8),
            ("library, the Undo bar (PRD 5.17, limit 4)", [L.deletedNumber(112), undo], 4),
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
            ("library, Themes while the model groups the items (assumed 12)", [L.themes, L.findingThemes, L.askingModel(8, 20), L.newTheme, L.suggestThemes], 12),
            // The Ask pane (PRD 5.12), from the owner's picture. Every limit here is assumed. The suggestions show only when a model is ready,
            // so the no model state is the setup text and the card, never the suggestions as well.
            ("library, Ask pane, no model (assumed 30)", [L.ask, L.askPlaceholder, L.askHint, L.noLocalModel, L.setUp, L.checkAgain, L.wordMatchNote, L.commandStep], 30),
            ("library, Ask pane, ready and empty (assumed 30)", [L.ask, L.askPlaceholder, L.askHint, L.askIntro] + L.askSuggestions, 30),
            ("library, Ask pane, ready with an answer (assumed 12)", [L.ask, L.askPlaceholder, L.askHint, L.thinking], 12),
        ]
    }
}
