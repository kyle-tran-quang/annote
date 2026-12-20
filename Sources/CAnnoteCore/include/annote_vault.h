#ifndef ANNOTE_VAULT_H
#define ANNOTE_VAULT_H
// Group B C declarations. Mirrors bindings/ffi/src/vault.rs one to one.
// AnnoteStr, <stdbool.h>, <stdint.h> and <stddef.h> come from annote_core.h, which includes this file.

typedef struct {
    int64_t year;
    uint32_t week;
} AnnoteWeekId;

typedef struct {
    double x;
    double y;
} AnnotePoint;

typedef struct {
    double width;
    double height;
} AnnoteSize;

typedef struct {
    double x;
    double y;
    double width;
    double height;
} AnnoteRect;

typedef struct {
    double scale;
    double offset_x;
    double offset_y;
} AnnoteCanvasView;

typedef struct AnnoteVault AnnoteVault;
typedef struct AnnoteItemRelations AnnoteItemRelations;

typedef bool (*AnnoteTrasherFn)(void *ctx, const char *path, AnnoteStr *out_trashed, AnnoteStr *out_err);

// MARK: item

bool annote_item_has_note(const char *note);

// MARK: comment

AnnoteStr annote_comment_one_line(const char *s, size_t n);
AnnoteStr annote_comment_image_note(const char *item_json);
AnnoteStr annote_comment_make(const char *item_json, const char *vault_path);

// MARK: item_file

int64_t annote_item_file_version(const char *item_json);
AnnoteStr annote_item_file_encode(const char *item_json);
AnnoteStr annote_item_file_decode(const char *text_in, const char *project, const char *file_name);

// MARK: vault

AnnoteStr annote_vault_str_from_c(const char *s);
AnnoteVault *annote_vault_new(const char *root);
void annote_vault_free(AnnoteVault *v);
void annote_vault_set_trasher(AnnoteVault *v, AnnoteTrasherFn cb, void *ctx);
void annote_vault_set_utc_offset(AnnoteVault *v, int64_t offset);

AnnoteStr annote_vault_folder_name(const char *name);
bool annote_vault_is_cover_path(const char *s);
bool annote_vault_is_edit_path(const char *s);
AnnoteStr annote_vault_clean_title(const char *raw);

bool annote_vault_is_available(const AnnoteVault *v);
void annote_vault_relocate(AnnoteVault *v, const char *to);
AnnoteStr annote_vault_projects_json(const AnnoteVault *v);
AnnoteStr annote_vault_items_json(const AnnoteVault *v);
AnnoteStr annote_vault_movable_entries_json(const AnnoteVault *v);
int32_t annote_vault_move_everything(const AnnoteVault *v, const char *dest, AnnoteStr *out_err);
AnnoteStr annote_vault_image_path(const AnnoteVault *v, const char *item_json);
AnnoteStr annote_vault_shown_image_path(const AnnoteVault *v, const char *item_json);
AnnoteStr annote_vault_cover_path(const AnnoteVault *v, const char *project_json);

int32_t annote_vault_create_project(AnnoteVault *v, const char *name, AnnoteStr *out_project_json, AnnoteStr *out_err);
int32_t annote_vault_rename_project(AnnoteVault *v, const char *id, const char *name, const char *reserved_json, AnnoteStr *out_id, AnnoteStr *out_err);
int32_t annote_vault_set_about(AnnoteVault *v, const char *id, const char *text_in, AnnoteStr *out_err);
int32_t annote_vault_set_timeline_heading(AnnoteVault *v, const char *id, const char *key, const char *heading, AnnoteStr *out_err);
AnnoteStr annote_vault_timeline_heading(const AnnoteVault *v, const char *id, const char *key);
int32_t annote_vault_set_cover(AnnoteVault *v, const char *id, const char *path, AnnoteStr *out_err);
int32_t annote_vault_set_cover_image(AnnoteVault *v, const char *id, const uint8_t *png_ptr, size_t png_len, AnnoteStr *out_err);
int32_t annote_vault_delete_project(AnnoteVault *v, const char *id, AnnoteStr *out_trashed, AnnoteStr *out_err);
int32_t annote_vault_restore_project(AnnoteVault *v, const char *id, const char *trashed_path, AnnoteStr *out_err);
int32_t annote_vault_reload(AnnoteVault *v, AnnoteStr *out_err);
int32_t annote_vault_take_next_id(AnnoteVault *v, int64_t *out_id, AnnoteStr *out_err);
int32_t annote_vault_add(
    AnnoteVault *v,
    const char *kind,
    const char *title,
    const char *props_json,
    const uint8_t *image_ptr,
    size_t image_len,
    bool has_image,
    const char *note,
    const char *project,
    int64_t created,
    AnnoteStr *out_item_json,
    AnnoteStr *out_err
);
int32_t annote_vault_set_note(AnnoteVault *v, int64_t id, const char *note, AnnoteStr *out_err);
int32_t annote_vault_attach_image(AnnoteVault *v, int64_t id, const uint8_t *png_ptr, size_t png_len, const char *dropped, bool *out_changed, AnnoteStr *out_err);
int32_t annote_vault_set_edited(AnnoteVault *v, int64_t id, const uint8_t *png_ptr, size_t png_len, bool has_png, bool *out_changed, AnnoteStr *out_err);
int32_t annote_vault_set_title(AnnoteVault *v, int64_t id, const char *raw, bool *out_changed, AnnoteStr *out_err);
int32_t annote_vault_set_starred(AnnoteVault *v, int64_t id, bool on, AnnoteStr *out_err);
int32_t annote_vault_move_item(AnnoteVault *v, int64_t id, const char *project, AnnoteStr *out_err);
int32_t annote_vault_restore_item(
    AnnoteVault *v,
    const char *item_json,
    const char *from_project,
    const uint8_t *image_ptr,
    size_t image_len,
    bool has_image,
    const uint8_t *edited_ptr,
    size_t edited_len,
    bool has_edited,
    AnnoteStr *out_err
);
int32_t annote_vault_trash_item(AnnoteVault *v, int64_t id, AnnoteStr *out_err);

// MARK: summary

AnnoteWeekId annote_summary_week_from_secs(int64_t secs);
AnnoteStr annote_summary_week_label(int64_t year, uint32_t week);
AnnoteStr annote_summary_week_file(int64_t year, uint32_t week);
AnnoteWeekId annote_summary_week_shifted(int64_t year, uint32_t week, int64_t weeks);
AnnoteStr annote_summary_digest_json(const char *items_json);
AnnoteStr annote_summary_cite(const char *items_json);
AnnoteStr annote_summary_markdown(
    const char *shipped_json,
    const char *decided_json,
    const char *no_note_json,
    int64_t year,
    uint32_t week,
    const char *project
);

// MARK: story

AnnoteStr annote_story_clean_section(const char *raw);
AnnoteStr annote_story_item_ids_json(const char *story_json);
bool annote_story_contains(const char *story_json, int64_t id);
AnnoteStr annote_story_place(const char *story_json, int64_t id, bool has_index, int64_t index);
AnnoteStr annote_story_remove(const char *story_json, int64_t id);
AnnoteStr annote_story_move(const char *story_json, const char *entry_json, int64_t steps);
bool annote_story_add_section(const char *story_json, const char *raw, bool has_index, int64_t index, AnnoteStr *out_story_json);
AnnoteStr annote_story_remove_section(const char *story_json, int64_t index);
bool annote_story_group(const char *story_json, int64_t row, int64_t *out_start, int64_t *out_end);
int64_t annote_story_move_group(const char *story_json, int64_t row, int64_t steps, AnnoteStr *out_story_json);
AnnoteStr annote_story_remove_heading_keeping_items(const char *story_json, int64_t row);
bool annote_story_rename_section(const char *story_json, int64_t row, const char *raw, AnnoteStr *out_story_json);
AnnoteStr annote_story_place_under_heading(const char *story_json, int64_t id, int64_t row);
int64_t annote_story_heading_row(const char *story_json, int64_t row);
AnnoteStr annote_story_add_theme(const char *story_json, const char *name, const char *items_json);
AnnoteStr annote_story_not_placed_json(const char *story_json, const char *items_json);
AnnoteStr annote_story_present(const char *story_json, const int64_t *existing_ptr, size_t existing_len);
AnnoteStr annote_story_outline(const char *story_json, const char *items_json);
AnnoteStr annote_story_relative_path(const char *project, const char *slug);
AnnoteStr annote_story_encode(const char *story_json);
AnnoteStr annote_story_decode(const char *text_in);
bool annote_story_is_newer(const char *text_in);

// MARK: story_rows

AnnoteStr annote_story_row_ids_json(const char *story_json);

// MARK: themes

AnnoteStr annote_themes_library_theme_id(const char *name, bool is_other);
AnnoteStr annote_themes_group_json(const char *items_json);
bool annote_themes_is_template_title(const char *t);
AnnoteStr annote_themes_texts_json(const char *item_json);
AnnoteStr annote_themes_source(const char *item_json);
AnnoteStr annote_themes_tokens_json(const char *s);
AnnoteStr annote_themes_stem(const char *w);

// MARK: item_relations

AnnoteItemRelations *annote_relations_new(const char *items_json, const char *themes_json);
void annote_relations_free(AnnoteItemRelations *r);
AnnoteStr annote_relations_why_json(const AnnoteItemRelations *r, int64_t id, int64_t other);
AnnoteStr annote_relations_related_json(const AnnoteItemRelations *r, int64_t id);

// MARK: theme_canvas

AnnotePoint annote_canvas_view_to_screen(AnnoteCanvasView v, AnnotePoint p);
AnnotePoint annote_canvas_view_to_world(AnnoteCanvasView v, AnnotePoint p);
AnnoteRect annote_canvas_view_to_screen_rect(AnnoteCanvasView v, AnnoteRect r);
AnnoteCanvasView annote_canvas_view_panned(AnnoteCanvasView v, AnnoteSize d);
AnnoteCanvasView annote_canvas_view_zoomed_to(AnnoteCanvasView v, double new_scale, AnnotePoint anchor, double min_scale);
AnnoteCanvasView annote_canvas_view_zoomed_by(AnnoteCanvasView v, double factor, AnnotePoint anchor, double min_scale);
double annote_canvas_view_fit_scale(AnnoteRect world, AnnoteSize viewport, double padding);
AnnoteCanvasView annote_canvas_view_home(AnnoteRect world, AnnoteSize viewport, double padding);
double annote_canvas_view_stop_scale(int64_t k, double big);
int64_t annote_canvas_view_nearest_stop(double scale, double big);
AnnoteCanvasView annote_canvas_view_blended(AnnoteCanvasView v, AnnoteCanvasView target, double t, AnnoteSize viewport);
AnnoteCanvasView annote_canvas_view_keeping(AnnoteCanvasView v, AnnoteRect world, AnnoteSize viewport, double margin);

AnnoteSize annote_canvas_card_size(int64_t id);
void annote_canvas_title_wrap(const char *name, double *out_width, int64_t *out_lines);
AnnoteSize annote_canvas_title_room(const char *name);
void annote_canvas_title_style(const char *name, double scale, double *out_font, double *out_count_font, double *out_wrap);
AnnotePoint annote_canvas_edge_point(AnnoteRect r, AnnotePoint toward);
uint64_t annote_canvas_mix(int64_t a, int64_t b);
double annote_canvas_unit(int64_t a, int64_t b);
AnnoteStr annote_canvas_layout_make_json(const char *themes_json);
AnnoteStr annote_canvas_layout_links_json(const char *layout_json, int64_t id, const int64_t *others_ptr, size_t others_len);

#endif
