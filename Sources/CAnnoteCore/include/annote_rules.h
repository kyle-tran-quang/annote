#ifndef ANNOTE_RULES_H
#define ANNOTE_RULES_H
// Group A C declarations. Mirrors bindings/ffi/src/rules.rs one to one.
// AnnoteStr, <stdbool.h>, <stdint.h> and <stddef.h> come from annote_core.h, which includes this file.
// Strings go in as NUL-terminated UTF-8 and come out as AnnoteStr (null ptr means none or error).

// MARK: words

AnnoteStr annote_words_saved_to(const char *project);
AnnoteStr annote_words_corner_taken_row(const char *action);
AnnoteStr annote_words_no_note_list(const char *ids);
AnnoteStr annote_words_corner_taken(const char *corner, const char *action);
AnnoteStr annote_words_hotkey_macos(const char *what);
AnnoteStr annote_words_guide_copied(const char *agent);
AnnoteStr annote_words_about_available(const char *version);
AnnoteStr annote_words_about_ready(const char *version);
AnnoteStr annote_words_nudge_line(const char *ago);
AnnoteStr annote_words_linked_to(const char *file);
// kind: 0 needs a modifier, 1 macOS holds it (what names the action), 2 another app holds it, 3 registering failed (code).
AnnoteStr annote_words_notice_cause(int32_t kind, const char *what, int64_t code);
int64_t annote_words_count(const char *s);
// One fixed string by its snake_case name ("library." before the Library ones). Null when unknown.
AnnoteStr annote_words_named(const char *name);
// A list as JSON: budgets, settings_budgets, island_budgets, library_budgets, errors, every_string, settings_strings,
// island_strings, library_strings, library_v2_strings, welcome_fixed, banned, ask_suggestions, ask_subject_suggestions, spoken_keys.
AnnoteStr annote_words_list_json(const char *which);

// MARK: words, Library

AnnoteStr annote_words_library_item_count(int64_t n);
AnnoteStr annote_words_library_date_range(const char *a, const char *b);
AnnoteStr annote_words_library_deleted_number(int64_t id);
AnnoteStr annote_words_library_removed_number(int64_t id);
AnnoteStr annote_words_library_removed_name(const char *name);
AnnoteStr annote_words_library_opened_in(const char *app);
AnnoteStr annote_words_library_deleted_project(const char *name);
AnnoteStr annote_words_library_with_note_count(int64_t n, int64_t of_total);
AnnoteStr annote_words_library_items_summary(int64_t n, const char *from, const char *to);
AnnoteStr annote_words_library_delete_project_ask(const char *name, int64_t n);
AnnoteStr annote_words_library_saves_will_go(const char *name);
AnnoteStr annote_words_library_asking_model(int64_t used, int64_t total);
// Null when it read everything and named no days. days may be null.
AnnoteStr annote_words_library_ask_read(int64_t used, int64_t of_total, const char *days);
// Null when all of them went. left points at left_len item numbers.
AnnoteStr annote_words_library_ask_read_chosen(int64_t used, int64_t of_total, const int64_t *left, size_t left_len);
AnnoteStr annote_words_library_no_note_on(int64_t n);
AnnoteStr annote_words_library_ask_about(int64_t n);
AnnoteStr annote_words_library_selected(int64_t n);
AnnoteStr annote_words_library_more_items(int64_t n);
AnnoteStr annote_words_library_naming(int64_t done, int64_t of_total);
AnnoteStr annote_words_library_named_from_picture(const char *name);
// days may be null.
AnnoteStr annote_words_library_nothing_saved(const char *days);
AnnoteStr annote_words_library_remove_ask(const char *name);
AnnoteStr annote_words_library_percent_done(int64_t p);
AnnoteStr annote_words_library_more_sources(int64_t n);
AnnoteStr annote_words_library_source_spoken(int64_t id, const char *note, const char *day);
AnnoteStr annote_words_library_move_ask_folder(const char *folder);

// MARK: note rules

// name: idle_seconds, hover_rearm_seconds, corner_dwell, corner_cooldown, typing_window, toast_seconds, error_seconds,
// undo_seconds, reveal_dwell, reveal_hide_delay. 0 when unknown.
double annote_note_rules_constant(const char *name);
// mode: 0 save, 1 skip, 2 idle. Null means "leave the note as it is".
AnnoteStr annote_note_rules_note_to_store(int32_t mode, const char *draft);
bool annote_note_rules_should_idle_close(const char *draft, bool pointer_inside);
bool annote_note_rules_corner_takes_keyboard(double seconds_since_key);

// MARK: Figma link

// {"fileKey","fileName","nodeID","url"}, or null when the text is not a Figma frame link.
AnnoteStr annote_figma_link_parse(const char *raw);

// MARK: geometry

typedef struct AnnoteGeoPoint {
    double x;
    double y;
} AnnoteGeoPoint;

typedef struct AnnoteGeoRect {
    double x;
    double y;
    double w;
    double h;
} AnnoteGeoRect;

typedef struct AnnoteGeoWindow {
    uint32_t id;
    int32_t pid;
    int64_t layer;
    double alpha;
    AnnoteGeoRect frame;
} AnnoteGeoWindow;

double annote_geometry_notch_width(double screen_width, double left, double right);
AnnoteGeoPoint annote_geometry_from_cocoa(AnnoteGeoPoint p, double primary_height);
AnnoteGeoRect annote_geometry_to_cocoa(AnnoteGeoRect r, double primary_height);
// The index in windows (front to back) of the window under p, or -1.
int64_t annote_geometry_top_window(AnnoteGeoPoint p, const AnnoteGeoWindow *windows, size_t len, int32_t excluding_pid);
bool annote_geometry_is_drag(AnnoteGeoPoint a, AnnoteGeoPoint b, double threshold);
AnnoteGeoRect annote_geometry_selection_rect(AnnoteGeoPoint a, AnnoteGeoPoint b);
AnnoteStr annote_geometry_size_text(AnnoteGeoRect r);
// name: zone_width, zone_height, margin. 0 when unknown.
double annote_geometry_reveal_constant(const char *name);
AnnoteGeoRect annote_geometry_reveal_zone(AnnoteGeoRect screen);
AnnoteGeoRect annote_geometry_reveal_keep(AnnoteGeoRect screen, AnnoteGeoRect panel);
// 0 top left, 1 top right, 2 bottom left, 3 bottom right, -1 none.
int32_t annote_geometry_corner_at(AnnoteGeoPoint p, const AnnoteGeoRect *frames, size_t len, double inset);

// MARK: double tap (an opaque handle, one per detector)

void *annote_double_tap_new(bool has_target, uint32_t target);
void annote_double_tap_free(void *h);
void *annote_double_tap_clone(void *h);
// The modifier tapped twice, or -1.
int64_t annote_double_tap_feed(void *h, double time, uint32_t held, int64_t activity);
void annote_double_tap_reset(void *h);
// The modifier to watch, or -1 for all four.
int64_t annote_double_tap_target(void *h);
void annote_double_tap_set_target(void *h, bool has_target, uint32_t target);
double annote_double_tap_max_hold(void);
double annote_double_tap_gap(void);
uint32_t annote_double_tap_all(void);

// MARK: hotkey

// name: cmd, shift, option, control, space_key_code, shift_flag, control_flag, option_flag, cmd_flag. 0 when unknown.
uint32_t annote_hotkey_constant(const char *name);
AnnoteStr annote_hotkey_double_tap_symbol(uint32_t modifier);
AnnoteStr annote_hotkey_caps_json(uint32_t key_code, uint32_t modifiers, const char *key, bool double_tap);
AnnoteStr annote_hotkey_display(uint32_t key_code, uint32_t modifiers, const char *key, bool double_tap);
AnnoteStr annote_hotkey_special_key_name(uint32_t key_code);
bool annote_hotkey_is_function_key(uint32_t key_code);
uint32_t annote_hotkey_carbon_from_flags(uint64_t raw);
// plist is the value of AppleSymbolicHotKeys as JSON. Answers [{"id","keyCode","flags","name"}].
AnnoteStr annote_system_shortcuts_parse(const char *plist);
// The index in shortcuts of the one that clashes with the hotkey, or -1.
int64_t annote_system_shortcuts_conflict(uint32_t key_code, uint32_t modifiers, const char *shortcuts);
// {"kind","what","code"} for the problem with the shortcut, or null when it is fine.
AnnoteStr annote_hotkey_validate(uint32_t key_code, uint32_t modifiers, const char *key, bool double_tap, const char *shortcuts);
AnnoteStr annote_hotkey_problem_message(int32_t kind, const char *what, int64_t code);
AnnoteStr annote_hotkey_problem_key(int32_t kind, const char *what, int64_t code);
AnnoteStr annote_settings_page_keyboard_pane(void);
AnnoteStr annote_settings_page_section(const char *action);
// Null when the problem has no page.
AnnoteStr annote_settings_page_link(int32_t kind, const char *what, int64_t code);
AnnoteStr annote_settings_page_fallback(void);

// MARK: hot corner

// corner: 0 top left, 1 top right, 2 bottom left, 3 bottom right.
AnnoteStr annote_hot_corner_title(int32_t corner);
// What macOS runs from this corner, or null when it leaves the corner free.
AnnoteStr annote_hot_corner_action(int32_t corner, bool has_value, int64_t value);

// MARK: nudge

typedef struct AnnoteNudgeState {
    bool has_day;
    int64_t day;
    int64_t active_since_save;
    int64_t active_since_nudge;
    int64_t shown_today;
    bool has_last_dismissed_day;
    int64_t last_dismissed_day;
    int64_t streak;
    bool has_quiet_until;
    int64_t quiet_until;
    bool has_seen_save;
    int64_t seen_save;
} AnnoteNudgeState;

// name: after_minutes, per_day, quiet_days. 0 when unknown.
int64_t annote_nudge_constant(const char *name);
// name: active_within, pause_for. 0 when unknown.
double annote_nudge_constant_seconds(const char *name);
// Answers the minutes to say when the nudge should show now, otherwise -1. Changes state.
int64_t annote_nudge_tick(AnnoteNudgeState *state, int64_t now, double idle, double since_key, bool has_last_save, int64_t last_save, bool ready, int64_t offset);
void annote_nudge_dismiss(AnnoteNudgeState *state, int64_t now, int64_t offset);
AnnoteStr annote_nudge_ago(int64_t minutes);

// MARK: update

// {"parts":[..],"text":".."}, or null when the text is not a version.
AnnoteStr annote_app_version_parse(const char *text);
// -1, 0 or 1. A text that is not a version counts as 0.
int32_t annote_app_version_compare(const char *a, const char *b);
// name: owner, repo, releases_page, latest_url. Null when unknown.
AnnoteStr annote_update_const(const char *name);
// {"kind":"upToDate"|"failed"} or {"kind":"available","version","page","package":{"url","bytes","sha256"}|null}.
AnnoteStr annote_update_result(const char *current, const char *body);

// MARK: agent setup

// name: remote_url, after_paste. Null when unknown.
AnnoteStr annote_agent_setup_const(const char *name);
AnnoteStr annote_agent_setup_entries_json(void);
AnnoteStr annote_agent_setup_custom_agents_json(void);
AnnoteStr annote_agent_setup_clean_name(const char *raw);
AnnoteStr annote_agent_setup_clean_url(const char *raw);
AnnoteStr annote_agent_setup_custom_text(const char *agent, const char *name, const char *url);

#endif
