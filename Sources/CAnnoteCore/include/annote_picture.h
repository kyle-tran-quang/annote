#ifndef ANNOTE_PICTURE_H
#define ANNOTE_PICTURE_H
// Group C C declarations. Mirrors bindings/ffi/src/picture.rs one to one.
// AnnoteStr, AnnoteBytes, <stdbool.h>, <stdint.h> and <stddef.h> come from annote_core.h, which includes this file.
// AnnotePoint, AnnoteSize and AnnoteRect come from annote_vault.h (included before this file).
// Strings go in as NUL-terminated UTF-8 and come out as AnnoteStr (null ptr means none or error).
// AnnoteBytes with a null ptr means none or refused.

typedef struct {
    double r;
    double g;
    double b;
} AnnoteRgb;

typedef struct {
    double l;
    double c;
    double h;
} AnnoteOklch;

typedef struct {
    AnnoteRgb color;
    double at;
} AnnoteStop;

// background_kind: 0 preset (background_text is its name), 1 colour (background_color), 2 added picture (background_text is the file name).
// size is the PictureSize raw name ("auto", "wide", "standard", "square", "custom"). The strings only have to live for the call.
typedef struct {
    int32_t background_kind;
    const char *background_text;
    AnnoteRgb background_color;
    double padding;
    double corners;
    double shadow;
    double softness;
    double distance;
    const char *size;
    int64_t custom_width;
    int64_t custom_height;
} AnnotePictureStyle;

typedef struct {
    double padding;
    double corners;
    double shadow;
    double softness;
    double distance;
    int64_t custom_width;
    int64_t custom_height;
    bool background_reset;
} AnnoteStyleClamp;

typedef struct {
    AnnoteSize canvas;
    AnnoteRect picture;
    double radius;
    double shadow_alpha;
    double shadow_blur;
    double shadow_offset;
} AnnotePictureLayout;

typedef struct {
    double scale;
    AnnotePoint offset;
} AnnotePictureZoom;

typedef struct AnnoteSwipeTracker AnnoteSwipeTracker;

typedef bool (*AnnoteTakenFn)(void *ctx, const char *name);
typedef bool (*AnnoteBackgroundTrashFn)(void *ctx, const char *path);

// MARK: colour

AnnoteRgb annote_picture_rgb_from_hex(uint32_t hex);
double annote_picture_rgb_luma(AnnoteRgb c);
AnnoteRgb annote_picture_rgb_from_oklch(double l, double c, double h);
AnnoteOklch annote_picture_rgb_oklch(AnnoteRgb c);

// MARK: backdrop

size_t annote_picture_ramp(AnnoteRgb a, AnnoteRgb b, int64_t steps, AnnoteStop *out, size_t cap);
bool annote_picture_backdrop_is_light(const AnnoteStop *stops, size_t n);
AnnoteStr annote_picture_backdrop_json(int32_t kind, const char *text, AnnoteRgb color);

// MARK: preset and size

AnnoteStr annote_picture_preset_from_stored(const char *name);
AnnoteStr annote_picture_preset_title(const char *raw);
bool annote_picture_size_ratio(const char *raw, double *out);

// MARK: style and layout

AnnoteStyleClamp annote_picture_style_clamped(const AnnotePictureStyle *style);
AnnotePictureLayout annote_picture_style_layout(const AnnotePictureStyle *style, AnnoteSize picture);

// MARK: export

AnnoteStr annote_picture_export_file_name(int64_t id, AnnoteTakenFn is_taken, void *ctx);
AnnoteStr annote_picture_readout(AnnoteSize size);

// MARK: zoom

AnnoteSize annote_picture_zoom_limit(AnnoteSize content, double scale, AnnoteSize viewport);
AnnotePictureZoom annote_picture_zoom_clamped(AnnotePictureZoom z, AnnoteSize content, AnnoteSize viewport);
AnnotePictureZoom annote_picture_zoom_panned(AnnotePictureZoom z, AnnoteSize by, AnnoteSize content, AnnoteSize viewport);
AnnotePictureZoom annote_picture_zoom_zoomed(AnnotePictureZoom z, double factor, AnnotePoint anchor, AnnoteSize content, AnnoteSize viewport);
AnnotePictureZoom annote_picture_zoom_settled(AnnotePictureZoom z);
AnnoteSize annote_picture_zoom_fitted(double aspect, AnnoteSize in_box);

// MARK: swipe

AnnoteSwipeTracker *annote_swipe_new(void);
AnnoteSwipeTracker *annote_swipe_clone(const AnnoteSwipeTracker *t);
void annote_swipe_free(AnnoteSwipeTracker *t);
bool annote_swipe_feed(AnnoteSwipeTracker *t, double dx, double dy, double time, bool began, bool momentum, int32_t *out_step);
bool annote_swipe_is_sideways(const AnnoteSwipeTracker *t);
void annote_swipe_reset(AnnoteSwipeTracker *t);
bool annote_swipe_equals(const AnnoteSwipeTracker *a, const AnnoteSwipeTracker *b);

// MARK: title

AnnoteStr annote_picture_title_clean(const char *raw);

// MARK: image_import

AnnoteBytes annote_image_png_from_file(const char *path);
AnnoteBytes annote_image_png_from_bytes(const uint8_t *ptr, size_t len);
AnnoteStr annote_image_title_for_file_name(const char *name);

// MARK: background_library

bool annote_background_is_valid(const char *name);
AnnoteStr annote_background_path_for(const char *folder, const char *name);
AnnoteStr annote_background_names(const char *folder);
int32_t annote_background_add_png(const char *folder, const uint8_t *png_ptr, size_t png_len, AnnoteStr *out_name);
bool annote_background_remove(const char *folder, const char *name, AnnoteBackgroundTrashFn trash, void *ctx);
AnnoteBytes annote_background_normalised(const char *path);

// MARK: render

bool annote_render_render(
    const uint8_t *src_ptr,
    size_t src_w,
    size_t src_h,
    AnnoteSize true_size,
    const AnnotePictureStyle *style,
    double scale,
    const uint8_t *bg_ptr,
    size_t bg_w,
    size_t bg_h,
    AnnoteBytes *out_rgba,
    size_t *out_w,
    size_t *out_h
);

#endif
