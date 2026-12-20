import CAnnoteCore
import Foundation

// Every fixed UI string lives in `annote_core::words`, so one check can hold it to the word budgets and the banned list
// (AGENTS.md "Language", PRD 9). User text (notes, project names, file names) is data and is not counted.
// This file only asks Rust for them. Each name here is the Swift name, and its key in Rust is the snake_case form (`library.` before
// the Library ones). The lists and the formatted lines come from Rust too, so the Mac and the Windows UI say the same words.

/// One fixed string from Rust by its key. Empty when the key is unknown.
fileprivate func fixed(_ key: String) -> String { RustBridge.takeStringOrEmpty(annote_words_named(key)) }
fileprivate func libFixed(_ key: String) -> String { fixed("library." + key) }

fileprivate func wordsJSON(_ which: String) -> Any? {
    guard let text = RustBridge.takeString(annote_words_list_json(which)) else { return nil }
    return try? JSONSerialization.jsonObject(with: Data(text.utf8), options: [.fragmentsAllowed])
}
fileprivate func stringList(_ which: String) -> [String] { wordsJSON(which) as? [String] ?? [] }
fileprivate func budgetList(_ which: String) -> [(state: String, strings: [String], max: Int)] {
    (wordsJSON(which) as? [[String: Any]] ?? []).compactMap { b in
        guard let state = b["state"] as? String, let strings = b["strings"] as? [String], let max = (b["max"] as? NSNumber)?.intValue else { return nil }
        return (state: state, strings: strings, max: max)
    }
}

public enum Words {
    // Note card (budget 16)
    public static func savedTo(_ project: String) -> String { RustBridge.takeStringOrEmpty(annote_words_saved_to(project)) }
    public static let hintEmptyCap = fixed("hint_empty_cap"), hintEmpty = fixed("hint_empty")
    public static let hintTypingCap = fixed("hint_typing_cap"), hintTyping = fixed("hint_typing")
    public static let placeholder = fixed("placeholder")
    public static let savedToPrefix = fixed("saved_to_prefix")
    public static let copy = fixed("copy"), undo = fixed("undo"), copied = fixed("copied")
    /// The note card's buttons (owner, 2026-12-12). Save keeps the note and closes. Delete removes the item. The Save menu is "Save and copy"
    /// (the same as Command-Return) and "Copy only". `copy` and `undo` stay for the panel, the Library and the Ask pane.
    public static let save = fixed("save"), delete = fixed("delete"), saveAndCopy = fixed("save_and_copy"), copyOnly = fixed("copy_only")
    public static let imageCopied = fixed("image_copied"), copyImageLabel = fixed("copy_image_label")
    /// Spoken for VoiceOver only, never drawn: the Save button's chevron.
    public static let saveOptions = fixed("save_options")
    public static let saved = fixed("saved"), savedCopied = fixed("saved_copied"), deleted = fixed("deleted"), today = fixed("today")
    /// What the island and the Library's Undo bar say after a plain Note is deleted (owner, 2026-12-18), with an Undo button beside it.
    public static let noteDeleted = fixed("note_deleted")
    public static let clickToType = fixed("click_to_type")
    public static let noNote = fixed("no_note")

    // Menu bar and Settings (budgets are assumed, PRD 9: not set yet)
    public static let menuOpen = fixed("menu_open"), menuSettings = fixed("menu_settings"), menuGesturesOff = fixed("menu_gestures_off"), menuGesturesOn = fixed("menu_gestures_on"), menuQuit = fixed("menu_quit")
    public static let setShortcut = fixed("set_shortcut"), setCorner = fixed("set_corner"), setDisplay = fixed("set_display"), setProject = fixed("set_project"), setAccess = fixed("set_access")
    public static let on = fixed("on"), off = fixed("off"), automatic = fixed("automatic"), notch = fixed("notch"), island = fixed("island"), rename = fixed("rename")
    public static func cornerTakenRow(_ action: String) -> String { RustBridge.takeStringOrEmpty(annote_words_corner_taken_row(action)) }
    public static let saveFailed = fixed("save_failed")

    // Hover (budget 22). "does" follows the frontmost app.
    public static let clickToOpen = fixed("click_to_open")
    public static let saves = fixed("saves")
    // The hover state cannot read the clipboard (AGENTS.md: read it only on a hotkey), so it names the app, not the link.
    public static let doesFigma = fixed("does_figma")
    public static let doesImage = fixed("does_image")

    // Screenshot
    /// The button next to the key caps, in the hover state and the panel footer. It does what the hotkey does.
    public static let screenshot = fixed("screenshot")
    public static let dragOrClick = fixed("drag_or_click")

    // Panel
    public static let timeline = fixed("timeline"), summary = fixed("summary"), newerWeek = fixed("newer_week"), olderWeek = fixed("older_week"), week = fixed("week"), close = fixed("close")
    public static let nothingYet = fixed("nothing_yet")
    public static let addNote = fixed("add_note")

    // Summary
    public static let shipped = fixed("shipped"), decided = fixed("decided")
    /// The panel draws the numbers after this as buttons, one each, so a click on one opens that item. `noNoteList` is the same words as one line.
    public static let noNotePrefix = fixed("no_note_prefix")
    public static func noNoteList(_ ids: String) -> String { RustBridge.takeStringOrEmpty(annote_words_no_note_list(ids)) }
    public static let noNotesYet = fixed("no_notes_yet")

    // Errors (12 to 20 words, fixed words only)
    public static let captureFailed = fixed("capture_failed")
    public static let screenOff = fixed("screen_off")
    public static let paused = fixed("paused")
    public static let openSystemSettings = fixed("open_system_settings"), openSettings = fixed("open_settings")
    /// The button for Screen Recording while it is off, in the island error and in Settings. Same length as the one it replaces there.
    public static let resetScreen = fixed("reset_screen")
    public static let hotkeyLost = fixed("hotkey_lost")
    public static let dismiss = fixed("dismiss")
    public static func cornerTaken(_ corner: String, _ action: String) -> String { RustBridge.takeStringOrEmpty(annote_words_corner_taken(corner, action)) }

    // Hotkey (errors, 12 to 20 words)
    public static let hotkeyNeedsModifier = fixed("hotkey_needs_modifier")
    public static func hotkeyMacOS(_ what: String) -> String { RustBridge.takeStringOrEmpty(annote_words_hotkey_macos(what)) }
    public static let hotkeyTaken = fixed("hotkey_taken")
    public static let hotkeyFailed = fixed("hotkey_failed")
    /// The window for a save shortcut that cannot work (owner, 2026-12-12: "a window that is persistent and closable that explains it").
    /// It shows the key caps, then the title, what holds the shortcut, and what to do. It is not an error line, so it has its own budget.
    public static let noticeTitle = fixed("notice_title")
    public static let noticeFix = fixed("notice_fix")
    /// The button that opens the page in System Settings where macOS turns the shortcut off. It replaces a sentence that only said where to go.
    public static let openKeyboardShortcuts = fixed("open_keyboard_shortcuts")
    public static func noticeCause(_ p: HotkeyProblem) -> String {
        let q = p.parts
        return RustBridge.takeStringOrEmpty(annote_words_notice_cause(q.kind, q.what, q.code))
    }
    public static let hotkeyRecording = fixed("hotkey_recording")
    public static let hotkeyReset = fixed("hotkey_reset"), hotkeyChange = fixed("hotkey_change")

    public static func count(_ s: String) -> Int { Int(annote_words_count(s)) }

    public static let banned = stringList("banned")

    /// State name, its fixed strings, and its budget. The longest `does` is used for the hover state.
    public static var budgets: [(state: String, strings: [String], max: Int)] { budgetList("budgets") }
    public static var errors: [(String, String)] = {
        (wordsJSON("errors") as? [[String]] ?? []).compactMap { $0.count == 2 ? ($0[0], $0[1]) : nil }
    }()
    public static var everyString: [String] { stringList("every_string") }

    // ===== SETTINGS BLOCK =====
    public static let showInFinder = fixed("show_in_finder"), cancel = fixed("cancel"), appName = fixed("app_name")
    /// Open at login (PRD 5.11). The two messages are errors, so each is 12 to 20 words.
    public static let setLogin = fixed("set_login")
    /// The Dock icon switch. The icon shows while the Library window is open, and never when this is off.
    public static let setDock = fixed("set_dock")
    /// One word on purpose: "Auto-hide" would count as two. The row is drawn only on a screen with no notch (owner, 2026-12-12).
    public static let setAutoHide = fixed("set_auto_hide")
    /// Spoken for VoiceOver only, never drawn: the demo is the picture. Read after the switch is turned on.
    public static let autoHideHint = fixed("auto_hide_hint")
    /// Agent setup (PRD 5.15, reading A). The row label and the pull-down's title. The menu lists agent names (`AgentSetup.entries`).
    public static let setAgent = fixed("set_agent"), copySetup = fixed("copy_setup")
    /// The MCP guide (owner, 2026-12-09). A sheet opened from the Settings row. Fixed words only.
    public static let setGuide = fixed("set_guide"), guideTitle = fixed("guide_title")
    public static let guideFigma = fixed("guide_figma"), guideOther = fixed("guide_other")
    public static let guideStepCopy = fixed("guide_step_copy"), guideStepPaste = fixed("guide_step_paste"), guideStepSignIn = fixed("guide_step_sign_in")
    public static let guideName = fixed("guide_name"), guideAddress = fixed("guide_address")
    public static func guideCopied(_ agent: String) -> String { RustBridge.takeStringOrEmpty(annote_words_guide_copied(agent)) }
    /// Said when a name or an address is refused. 12 to 20 words: what is wrong and what to do.
    public static let guideBadAddress = fixed("guide_bad_address")
    public static let guideBadName = fixed("guide_bad_name")
    public static let guideNoShape = fixed("guide_no_shape")
    /// Nudge (PRD 5.20, replaces the reminder, owner 2026-12-17). One switch, so the row is its label.
    public static let setNudge = fixed("set_nudge")
    /// The headings over the Settings cards (owner's reference, 2026-12-09). The page title is `menuSettings`.
    public static let secSaving = fixed("sec_saving"), secApp = fixed("sec_app"), secAccess = fixed("sec_access"), secConnections = fixed("sec_connections"), secAbout = fixed("sec_about")
    /// The About card (owner, 2026-12-09). Version, developer and the update check. The developer line is fixed text, not user data.
    public static let aboutVersion = fixed("about_version"), aboutDeveloper = fixed("about_developer"), aboutDeveloperValue = fixed("about_developer_value")
    /// The tutorial row (owner, 2026-12-17): plays first run again, so a person can see how it works.
    public static let aboutTutorial = fixed("about_tutorial"), aboutViewTutorial = fixed("about_view_tutorial")
    public static let aboutUpdates = fixed("about_updates"), aboutCheck = fixed("about_check"), aboutChecking = fixed("about_checking"), aboutUpToDate = fixed("about_up_to_date"), aboutDownload = fixed("about_download")
    public static func aboutAvailable(_ version: String) -> String { RustBridge.takeStringOrEmpty(annote_words_about_available(version)) }
    /// Installing from inside the app (owner, 2026-12-12). Update fetches and checks the new app and replaces nothing. Restart is the second press that
    /// swaps it in, so the app never quits while someone is typing. A copy that cannot replace itself keeps Download.
    public static let aboutUpdate = fixed("about_update"), aboutDownloading = fixed("about_downloading"), aboutRestart = fixed("about_restart"), aboutRestarting = fixed("about_restarting")
    public static func aboutReady(_ version: String) -> String { RustBridge.takeStringOrEmpty(annote_words_about_ready(version)) }
    /// An error, so 12 to 20 words: what is wrong and what to do.
    public static let aboutCheckFailed = fixed("about_check_failed")
    /// An error, so 12 to 20 words. Shown with Update and Download, so the person can try again or take the old way.
    public static let aboutInstallFailed = fixed("about_install_failed")
    /// The Feedback card (owner, 2026-12-10): a message, an optional email for a reply, and Send. `feedbackSendHint` is the Send button's
    /// tooltip and spoken hint, never drawn.
    public static let secFeedback = fixed("sec_feedback"), feedbackPlaceholder = fixed("feedback_placeholder"), feedbackEmailPlaceholder = fixed("feedback_email_placeholder")
    public static let feedbackSend = fixed("feedback_send"), feedbackSending = fixed("feedback_sending"), feedbackSent = fixed("feedback_sent")
    public static let feedbackSendHint = fixed("feedback_send_hint")
    /// Errors, so 12 to 20 words each: what is wrong and what to do.
    public static let feedbackFailed = fixed("feedback_failed")
    public static let feedbackBadEmail = fixed("feedback_bad_email")
    /// The island line, 20 words at most (PRD 9): the work since the last save, then the save shortcut as key caps (drawn by the view).
    public static func nudgeLine(_ minutes: Int) -> String {
        RustBridge.takeStringOrEmpty(annote_words_nudge_line(Nudge.ago(minutes: minutes)))
    }
    /// Spoken after the key caps, so a person can act on it. Drawn: "[⌃][⌥][Space] saves what you're looking at" is `firstRunLine`.
    public static let nudgeDo = fixed("nudge_do")
    public static let loginApprove = fixed("login_approve")
    public static let loginFailed = fixed("login_failed")
    // First run has no name step (owner, 2026-12-12): the project is "My project" and is renamed later in the Library.
    public static let firstRunContinue = fixed("first_run_continue")
    /// Step two of first run: the window waits for the person's first save. Skip ends it without saving anything.
    public static let firstRunTry = fixed("first_run_try"), firstRunSkip = fixed("first_run_skip")
    /// The step after the welcome (owner, 2026-12-12). Each row's Allow asks macOS once. After that, or when macOS said no, the button says `openSystemSettings`.
    public static let firstRunAllowTitle = fixed("first_run_allow_title"), firstRunAllow = fixed("first_run_allow")
    /// The step after the permissions (owner, 2026-12-17): a model for Ask. Optional, so it says so and has Skip.
    public static let firstRunModelTitle = fixed("first_run_model_title")
    /// What a model is for, and that skipping costs nothing. Two short sentences, because the step carries no help text under a row (AGENTS.md).
    public static let firstRunModelWhy = fixed("first_run_model_why")
    public static let firstRunModelPrivate = fixed("first_run_model_private")
    /// One line of reason for each permission the permissions step asks for (AGENTS.md: ask with a one-line reason).
    public static let permScreenWhy = fixed("perm_screen_why"), permVoice = fixed("perm_voice"), permVoiceWhy = fixed("perm_voice_why")
    /// Spoken for VoiceOver only, never drawn (AGENTS.md: no help text under a row, the Display demo is the picture). Read after Display Off is chosen.
    public static let displayOffHint = fixed("display_off_hint")
    /// Spoken for VoiceOver only, never drawn: the key caps are symbols.
    public static let spokenKeys: [String: String] = wordsJSON("spoken_keys") as? [String: String] ?? [:]
    /// Drawn after the key caps, so the window reads "[⌃][⌥][Space] saves what you're looking at".
    public static let firstRunLine = fixed("first_run_line")

    /// The welcome step of first run (owner, 2026-12-10): the landing page's video, three use cases and a line on privacy. It is the one
    /// state allowed more than the usual word budget (70, counted apart), because it is shown once and carries the reasons to trust the app.
    public static let welcomeTitle = fixed("welcome_title")
    /// The small label over the three uses (owner, 2026-12-12): they are examples, not the only way to use the app.
    public static let welcomeExamples = fixed("welcome_examples")
    /// Heading and line for each use case, in the order drawn.
    public static let welcomeUses: [(head: String, line: String)] = (0..<3).map { (head: fixed("welcome_uses.\($0).head"), line: fixed("welcome_uses.\($0).line")) }
    /// Every claim in the privacy line is backed by the code. Change the code and this line together (see `annote_core::words`).
    public static let welcomePrivateHead = fixed("welcome_private_head")
    public static let welcomePrivate = fixed("welcome_private")
    public static let welcomeStart = fixed("welcome_start")
    /// Spoken for VoiceOver only, never drawn: what the video shows. The same description the landing page gives.
    public static let welcomeVideoLabel = fixed("welcome_video_label")
    public static var welcomeFixed: [String] { stringList("welcome_fixed") }

    /// First-run window, budget 14 (UX 4.2). Settings, budget 80 (UX 4.8). The worst cases are listed in Rust.
    static var settingsBudgets: [(state: String, strings: [String], max: Int)] { budgetList("settings_budgets") }
    static var settingsStrings: [String] { stringList("settings_strings") }
    // ===== END SETTINGS BLOCK =====
}

// MARK: - ISLAND strings
extension Words {
    /// Note card, Frame only. Names the Figma file the link points at, so a stale link is visible (PRD 5.4). 2 fixed words.
    public static let linkedToPrefix = fixed("linked_to_prefix")
    public static func linkedTo(_ file: String) -> String { RustBridge.takeStringOrEmpty(annote_words_linked_to(file)) }
    /// Spoken by VoiceOver only. Never drawn.
    public static let islandMicIdle = fixed("island_mic_idle"), islandMicListening = fixed("island_mic_listening"), islandMicDenied = fixed("island_mic_denied")
    /// Spoken by VoiceOver only, on a Timeline row, a Summary line and a "No note" number in the panel (owner, 2026-12-10: a click opens
    /// that item in the Library window). Never drawn.
    public static let openItemHint = fixed("open_item_hint")
    /// The last entry of the island's project menu, with a plus, and the placeholder of the name field it opens (owner, 2026-12-17).
    public static let newProject = fixed("new_project")

    /// `saves`, `doesFigma` and `doesImage` are no longer drawn. They are the Screenshot button's spoken hint, so they stay under the banned-word check.
    public static var islandStrings: [String] { stringList("island_strings") }
    /// The note card for a Frame is the longest one: its fixed words plus "Linked to".
    public static var islandBudgets: [(state: String, strings: [String], max: Int)] { budgetList("island_budgets") }
}

// MARK: - LIBRARY BLOCK
// Every fixed string the Library window, Themes and the Hand off sheet draw, in ONE namespace (`Words.Library`) so it cannot
// collide with another block. Item titles, notes, project names, app names, dates and counts are data and are not here.
extension Words {
    public enum Library {
        // Sidebar and bar
        public static let allProjects = libFixed("all_projects"), projectsHeading = libFixed("projects_heading"), newProject = libFixed("new_project"), handOff = libFixed("hand_off"), search = libFixed("search")
        public static let themes = libFixed("themes")
        /// The placeholder of the project's About field (PRD 5.14). The field has no label, button or help line, so this is its only word.
        public static let about = libFixed("about")
        /// Adding images by hand (PRD 5.14). "Add images" is a menu item. `add` is spoken only, the label of the plus button.
        public static let addImages = libFixed("add_images"), add = libFixed("add")
        public static let imagesRefused = libFixed("images_refused")
        /// Spoken by VoiceOver only. Never drawn.
        public static let sidebar = libFixed("sidebar")
        // Zoom (PRD 5.8). Stop names are drawn. What each stop groups by is spoken to VoiceOver only.
        public static let zoom = libFixed("zoom"), zoomIn = libFixed("zoom_in"), zoomOut = libFixed("zoom_out"), closeUp = libFixed("close_up"), medium = libFixed("medium"), small = libFixed("small"), bigPicture = libFixed("big_picture")
        public static let byDay = libFixed("by_day"), byWeek = libFixed("by_week"), byMonth = libFixed("by_month")
        public static func itemCount(_ n: Int) -> String { RustBridge.takeStringOrEmpty(annote_words_library_item_count(Int64(n))) }
        public static func dateRange(_ a: String, _ b: String) -> String { RustBridge.takeStringOrEmpty(annote_words_library_date_range(a, b)) }
        public static let noMatch = libFixed("no_match")
        public static let savesWhatYouSee = libFixed("saves_what_you_see")
        public static let selectAnItem = libFixed("select_an_item"), save = libFixed("save"), libraryTitle = libFixed("library_title")
        public static func deletedNumber(_ id: Int) -> String { RustBridge.takeStringOrEmpty(annote_words_library_deleted_number(Int64(id))) }
        /// The Undo bar for a Note says what was deleted, in the island's words. Every other kind keeps its number.
        public static func deleted(_ item: Item) -> String { item.kind == .note ? Words.noteDeleted : deletedNumber(item.id) }
        /// The Undo bar after Remove from story and after the X on a heading (UX review, 2026-12-09). 2 fixed words, plus Undo.
        public static func removedNumber(_ id: Int) -> String { RustBridge.takeStringOrEmpty(annote_words_library_removed_number(Int64(id))) }
        public static func removedName(_ name: String) -> String { RustBridge.takeStringOrEmpty(annote_words_library_removed_name(name)) }
        /// The plus on a Not placed row opens a menu of the headings. Menu entries are the user's own headings. The first fixed entry is below.
        public static let addToStoryEnd = libFixed("add_to_story_end")
        // Detail
        /// The accordion over the exact text Copy writes (owner, 2026-12-12). Replaces "Comment". Closed until opened.
        public static let copyAsPrompt = libFixed("copy_as_prompt")
        /// Spoken for VoiceOver only, never drawn: the accordion's state.
        public static let expanded = libFixed("expanded"), collapsed = libFixed("collapsed")
        public static let noImage = libFixed("no_image"), delete = libFixed("delete"), editNote = libFixed("edit_note")
        public static let propFile = libFixed("prop_file"), propLink = libFixed("prop_link"), propRepo = libFixed("prop_repo"), propBranch = libFixed("prop_branch"), propChanged = libFixed("prop_changed")
        public static let propSite = libFixed("prop_site"), propQuote = libFixed("prop_quote"), propProject = libFixed("prop_project"), propWindow = libFixed("prop_window")
        // Themes
        public static let noThemes = libFixed("no_themes"), nameTaken = libFixed("name_taken")
        /// The last Themes cluster, which holds what fits no theme (owner, 2026-12-12). Themes are worked out from the items, not made by hand.
        public static let otherTheme = libFixed("other_theme")
        // Hand off sheet (PRD 5.10)
        public static let everything = libFixed("everything"), thisWeek = libFixed("this_week"), pointAgent = libFixed("point_agent")
        public static let showInFinder = libFixed("show_in_finder"), copyPrompt = libFixed("copy_prompt"), inFolder = libFixed("in_folder")
        public static let folderLog = libFixed("folder_log"), folderItems = libFixed("folder_items"), folderImages = libFixed("folder_images")
        /// `send` is the Ask pane's spoken name, so it stays. The Handoff row says what it does: it opens the folder in the app. It sends nothing.
        public static let openFolderIn = libFixed("open_folder_in"), open = libFixed("open")
        public static let addApp = libFixed("add_app"), remove = libFixed("remove"), send = libFixed("send")
        public static let addAppFirst = libFixed("add_app_first"), alreadyListed = libFixed("already_listed")
        public static let folderReady = libFixed("folder_ready"), promptCopied = libFixed("prompt_copied"), pasteThere = libFixed("paste_there")
        public static func openedIn(_ app: String) -> String { RustBridge.takeStringOrEmpty(annote_words_library_opened_in(app)) }
        public static let appGone = libFixed("app_gone")

        // ---- Library cards (PRD 5.16, 5.17) ----
        /// Spoken only (tooltip and VoiceOver), never drawn: the hover strip is four system icons (PRD 5.16, open #23).
        public static let star = libFixed("star"), unstar = libFixed("unstar"), renameItem = libFixed("rename_item"), addToProject = libFixed("add_to_project"), starredOnly = libFixed("starred_only")
        public static let starredMark = libFixed("starred_mark")
        /// The Add menu (PRD 5.16): Note, Image, Screenshot, Paste screenshot. "Image" replaces "Add images" so there is one door.
        public static let menuNote = libFixed("menu_note"), menuImage = libFixed("menu_image"), menuScreenshot = libFixed("menu_screenshot"), menuPasteScreenshot = libFixed("menu_paste_screenshot")
        public static let noImageOnClipboard = libFixed("no_image_on_clipboard")
        /// The Copy pull-down (PRD 5.17): Copy, Copy image, Copy image and note.
        public static let copyImage = libFixed("copy_image"), copyImageAndNote = libFixed("copy_image_and_note")
        public static let titleField = libFixed("title_field")
        // ---- Move, project menu, thumbnail, item page. Menu entries, tooltips and spoken names: not counted toward the visible limit. ----
        public static let moveTo = libFixed("move_to"), back = libFixed("back"), otherItems = libFixed("other_items")
        public static let renameProject = libFixed("rename_project"), thumbnail = libFixed("thumbnail"), chooseFromProject = libFixed("choose_from_project")
        public static let chooseImage = libFixed("choose_image"), useAutomatic = libFixed("use_automatic")
        public static let thumbnailFailed = libFixed("thumbnail_failed")
        public static let moveItemFailed = libFixed("move_item_failed")
        public static let thumbnailRefused = libFixed("thumbnail_refused")
        public static let deleteFailed = libFixed("delete_failed")
        public static let undoFailed = libFixed("undo_failed")
        public static let deleteProjectFailed = libFixed("delete_project_failed")
        public static let renameFailed = libFixed("rename_failed")

        // ---- The item page's facts and the picture editor (PRD 5.8, 5.24). Row labels, section names and buttons are drawn words. ----
        public static let rowDate = libFixed("row_date"), rowItem = libFixed("row_item")
        /// Spoken and tooltip only: the pencil, and the colour tile that opens the system colour panel.
        public static let editPicture = libFixed("edit_picture"), customColor = libFixed("custom_color")
        public static let editTitle = libFixed("edit_title"), background = libFixed("background"), pictureSection = libFixed("picture_section"), sizeSection = libFixed("size_section")
        public static let padding = libFixed("padding"), corners = libFixed("corners"), shadow = libFixed("shadow"), softness = libFixed("softness"), distance = libFixed("distance")
        public static let sizeAuto = libFixed("size_auto"), size169 = libFixed("size_16_9"), size43 = libFixed("size_4_3"), size11 = libFixed("size_1_1"), sizeCustom = libFixed("size_custom"), sizeWidth = libFixed("size_width"), sizeHeight = libFixed("size_height")
        public static let resetToDefault = libFixed("reset_to_default"), saveToDownloads = libFixed("save_to_downloads"), savedToDownloads = libFixed("saved_to_downloads")
        public static let pictureSaveFailed = libFixed("picture_save_failed")
        /// Save, in the editor, puts the picture in the note, which lives in the save folder, so its failure names that folder (not Downloads).
        public static let pictureNoteFailed = libFixed("picture_note_failed")
        /// Save in the editor puts the picture in the note (owner, 2026-12-15). "Use original picture" shows only while the note has a styled one.
        public static let useOriginal = libFixed("use_original")
        /// Spoken and tooltip only: what Save does, the plus tile, the cross on an added picture, and the added picture's own name.
        public static let saveInNoteHint = libFixed("save_in_note_hint"), addBackground = libFixed("add_background"), removeBackground = libFixed("remove_background"), yourBackground = libFixed("your_background")
        /// An error: 12 to 20 words, and what to do.
        public static let backgroundRefused = libFixed("background_refused")

        // ---- Undo bar (PRD 5.17). "Deleted #112." and the project's name are data. ----
        public static func deletedProject(_ name: String) -> String { RustBridge.takeStringOrEmpty(annote_words_library_deleted_project(name)) }

        // ---- Project settings (PRD 5.18) ----
        public static let projectSettings = libFixed("project_settings"), nameLabel = libFixed("name_label"), aboutLabel = libFixed("about_label"), withNote = libFixed("with_note")
        public static let showProjectFolder = libFixed("show_project_folder"), deleteProject = libFixed("delete_project"), itemsLabel = libFixed("items_label")
        /// The decision file (PRD 5.26). The button copies one line to paste once into an agent's own instructions. It is an icon, so these two
        /// are its tooltip and spoken name and are not drawn, which is why they are not in the page's visible-word list.
        public static let copyAgentLine = libFixed("copy_agent_line"), agentLineCopied = libFixed("agent_line_copied")
        public static func withNoteCount(_ n: Int, of total: Int) -> String { RustBridge.takeStringOrEmpty(annote_words_library_with_note_count(Int64(n), Int64(total))) }
        public static func itemsSummary(_ n: Int, _ from: String, _ to: String) -> String { RustBridge.takeStringOrEmpty(annote_words_library_items_summary(Int64(n), from, to)) }
        /// The alert. Cancel is the default and Delete is destructive.
        public static func deleteProjectAsk(_ name: String, _ n: Int) -> String { RustBridge.takeStringOrEmpty(annote_words_library_delete_project_ask(name, Int64(n))) }
        public static func savesWillGo(_ name: String) -> String { RustBridge.takeStringOrEmpty(annote_words_library_saves_will_go(name)) }
        public static let onlyProject = libFixed("only_project")

        // ---- Ask (PRD 5.12) ----
        public static let ask = libFixed("ask"), askPlaceholder = libFixed("ask_placeholder")
        public static let noLocalModel = libFixed("no_local_model"), setUp = libFixed("set_up")
        public static let startToAsk = libFixed("start_to_ask"), start = libFixed("start")
        public static let noModelInstalled = libFixed("no_model_installed"), copyCommand = libFixed("copy_command")
        public static let cannotReachModel = libFixed("cannot_reach_model"), tryAgain = libFixed("try_again"), checkAgain = libFixed("check_again")
        public static let downloadStep = libFixed("download_step"), commandStep = libFixed("command_step")
        public static func askingModel(_ used: Int, _ total: Int) -> String { RustBridge.takeStringOrEmpty(annote_words_library_asking_model(Int64(used), Int64(total))) }
        /// What a question read, said under its answer only when it is not everything in the project: the days it named, or a cut for size.
        /// "Read 8 items on December 10." or "Read 8 of 20 items on December 10." nil when it read everything and named no days.
        public static func askRead(_ used: Int, of total: Int, on days: String?) -> String? {
            RustBridge.takeString(annote_words_library_ask_read(Int64(used), Int64(total), days))
        }
        /// What a request about chosen items read, said under its answer (owner, 2026-12-18). Nothing when all of them went. Otherwise how many, and which were
        /// left out: "Read 6 of 9 chosen. Left out #123, #124, #125."
        public static func askReadChosen(_ used: Int, of total: Int, left: [Int]) -> String? {
            let numbers = left.map(Int64.init)
            return numbers.withUnsafeBufferPointer {
                RustBridge.takeString(annote_words_library_ask_read_chosen(Int64(used), Int64(total), $0.baseAddress, $0.count))
            }
        }
        /// "Which items have no note" is answered by counting, with no model (owner, 2026-12-18). "No note on 3 items." or "Every item has a note."
        public static func noNoteOn(_ n: Int) -> String { RustBridge.takeStringOrEmpty(annote_words_library_no_note_on(Int64(n))) }
        public static let wordMatchNote = libFixed("word_match_note")
        /// Asking about chosen items (owner, 2026-12-18). "Ask about this" and "Ask about 3 items" are the right-click entries and the bar's button,
        /// "Add to chat" puts them with what the chat is already about, and Select and Deselect are the box on a tile. "3 selected" and Clear are the bar.
        public static func askAbout(_ n: Int) -> String { RustBridge.takeStringOrEmpty(annote_words_library_ask_about(Int64(n))) }
        public static let addToChat = libFixed("add_to_chat"), select = libFixed("select"), deselect = libFixed("deselect"), clear = libFixed("clear")
        public static func selected(_ n: Int) -> String { RustBridge.takeStringOrEmpty(annote_words_library_selected(Int64(n))) }
        public static let askAboutThese = libFixed("ask_about_these"), detachItem = libFixed("detach_item")
        public static func moreItems(_ n: Int) -> String { RustBridge.takeStringOrEmpty(annote_words_library_more_items(Int64(n))) }
        /// Naming pictures from what is on them (owner, 2026-12-18). A name is read from the picture, so its tooltip says so.
        public static let nameFromPictures = libFixed("name_from_pictures"), nameFromPicture = libFixed("name_from_picture"), removeName = libFixed("remove_name")
        public static func naming(_ done: Int, of total: Int) -> String { RustBridge.takeStringOrEmpty(annote_words_library_naming(Int64(done), Int64(total))) }
        public static let readFromPicture = libFixed("read_from_picture"), pictureShows = libFixed("picture_shows"), stopNaming = libFixed("stop_naming")
        public static func namedFromPicture(_ name: String) -> String { RustBridge.takeStringOrEmpty(annote_words_library_named_from_picture(name)) }
        /// What VoiceOver says for a step of the chain. They are spoken only, not drawn.
        public static let stepRunning = libFixed("step_running"), stepDone = libFixed("step_done"), stepFailed = libFixed("step_failed")
        public static let noMatchingItems = libFixed("no_matching_items")
        /// A request that names days with nothing saved on them: "Nothing saved on December 10."
        public static func nothingSaved(_ days: String?) -> String { RustBridge.takeStringOrEmpty(annote_words_library_nothing_saved(days)) }
        public static let localModel = libFixed("local_model"), modelChoice = libFixed("model_choice")
        /// Where Ask gets its answers (PRD 5.12). Settings has one row per choice. The three sources are named by what a person would call them.
        public static let modelSource = libFixed("model_source"), sourceApple = libFixed("source_apple"), sourceOllama = libFixed("source_ollama"), sourceServer = libFixed("source_server")
        public static let sourcePort = libFixed("source_port"), getModel = libFixed("get_model"), get = libFixed("get"), gettingModel = libFixed("getting_model"), modelRecommended = libFixed("model_recommended")
        public static let modelTagPlaceholder = libFixed("model_tag_placeholder"), modelTagHint = libFixed("model_tag_hint")
        public static let installed = libFixed("installed")
        public static let appleOff = libFixed("apple_off"), appleDownloading = libFixed("apple_downloading")
        public static let openAppleSettings = libFixed("open_apple_settings")
        /// The download failed, or was refused. Errors, so 12 to 20 words each, and each says what to do.
        public static let downloadNotFound = libFixed("download_not_found")
        public static let downloadStopped = libFixed("download_stopped")
        public static let notEnoughSpace = libFixed("not_enough_space")
        public static let removeFailed = libFixed("remove_failed")
        public static func removeAsk(_ name: String) -> String { RustBridge.takeStringOrEmpty(annote_words_library_remove_ask(name)) }
        public static func percentDone(_ p: Int) -> String { RustBridge.takeStringOrEmpty(annote_words_library_percent_done(Int64(p))) }
        /// The Ask card: the line under the field, the line above the suggestions, and the suggestions. A suggestion asks at once.
        public static let askIntro = libFixed("ask_intro")
        public static let askSuggestions = stringList("ask_suggestions")
        /// The same slot once items are chosen to ask about (owner, 2026-12-18): three requests about those items, not the project.
        public static let askSubjectSuggestions = stringList("ask_subject_suggestions")
        /// The chat (owner, 2026-12-17). The field says "Ask a follow-up" once there is a conversation. Stop, New chat and Copy are icons
        /// with a tooltip and a spoken name, so they are not drawn words.
        public static let askFollowUp = libFixed("ask_follow_up"), newChat = libFixed("new_chat"), stopAsking = libFixed("stop_asking"), stopped = libFixed("stopped")
        /// The items an answer used, under it (owner, 2026-12-18). The caption is one word. "3 more" is what a row of more than five says in place of the rest.
        public static let sources = libFixed("sources")
        public static func moreSources(_ n: Int) -> String { RustBridge.takeStringOrEmpty(annote_words_library_more_sources(Int64(n))) }
        /// What VoiceOver says for a chip: the number, what the note says, and the day. `note` is the person's own words or "No note".
        public static func sourceSpoken(id: Int, note: String, day: String) -> String { RustBridge.takeStringOrEmpty(annote_words_library_source_spoken(Int64(id), note, day)) }
        /// The welcome list (PRD 5.12, owner 2026-12-17): shown when no model is ready. One row per source this Mac can use, each with where it
        /// stands and one button. Pressing a button chooses that source.
        public static let chooseModel = libFixed("choose_model"), moreInSettings = libFixed("more_in_settings")
        public static let statusReady = libFixed("status_ready"), statusNotInstalled = libFixed("status_not_installed"), statusNotRunning = libFixed("status_not_running"), statusNoModel = libFixed("status_no_model")
        public static let statusCantReach = libFixed("status_cant_reach"), statusGettingReady = libFixed("status_getting_ready")
        public static let use = libFixed("use"), turnOn = libFixed("turn_on"), download = libFixed("download")


        // ---- Arrange (PRD 5.13) ----
        public static let arrange = libFixed("arrange"), notPlaced = libFixed("not_placed"), addSection = libFixed("add_section"), sectionName = libFixed("section_name")
        public static let moveUp = libFixed("move_up"), moveDown = libFixed("move_down"), addToStory = libFixed("add_to_story"), removeFromStory = libFixed("remove_from_story")
        public static let emptyStory = libFixed("empty_story"), copyOutline = libFixed("copy_outline"), story = libFixed("story"), removeSection = libFixed("remove_section")
        public static let addTheme = libFixed("add_theme")

        // ---- Settings: save folder, local model (PRD 5.15, 5.11) ----
        public static let saveFolder = libFixed("save_folder"), change = libFixed("change"), moveFiles = libFixed("move_files"), leaveThem = libFixed("leave_them")
        public static let saveFolderMissing = libFixed("save_folder_missing")
        public static let moveAsk = libFixed("move_ask")
        /// Said above Move files and Leave them: names the folder that was picked, so the answer is about a place and not a guess.
        public static func moveAskFolder(_ folder: String) -> String { RustBridge.takeStringOrEmpty(annote_words_library_move_ask_folder(folder)) }
        public static let useDefault = libFixed("use_default")
        public static let moveFailed = libFixed("move_failed")
    }

    /// Every fixed Library string, for the banned-word check.
    public static var libraryStrings: [String] { stringList("library_strings") }

    /// Every string added for PRD 5.9 to 5.18, so the banned word check covers them.
    public static var libraryV2Strings: [String] { stringList("library_v2_strings") }

    /// Visible at once. Both limits are ASSUMED (designs/01 section 4.7 gives 30 for the Library, PRD 5.10 gives 35 for the sheet).
    public static var libraryBudgets: [(state: String, strings: [String], max: Int)] { budgetList("library_budgets") }
}
