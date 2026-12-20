//! Port of `PictureRenderer.render`.
//! Calls `render_backdrop::*` (Agent B) and `render_picture::*` (Agent C) in the order Swift draws them.

use crate::bitmap::Bitmap;
use crate::geometry::Size;
use crate::picture::{PictureBackground, PictureStyle};
use crate::render_backdrop::{add_grain, draw_backdrop, draw_cover, is_light_picture};
use crate::render_picture::{draw_hairline, draw_picture, draw_shadows};

/// `source` may be smaller than `true_size` (a preview decodes a smaller copy). `true_size` is what the layout and the saved file go by.
/// `scale` is 1 for the saved file and less for a preview. `backdrop_image` is the added picture for `PictureBackground::Image`;
/// None draws the plain ground instead. None when the bitmap cannot be made.
pub fn render(
    source: &Bitmap,
    true_size: Size,
    style: &PictureStyle,
    scale: f64,
    backdrop_image: Option<&Bitmap>,
) -> Option<Bitmap> {
    let layout = style.layout(true_size);
    let k = f64::max(0.01, scale);
    let w = f64::max(1.0, (layout.canvas.w * k).round()) as usize;
    let h = f64::max(1.0, (layout.canvas.h * k).round()) as usize;

    let mut bmp = Bitmap::new(w, h);
    let backdrop = style.background.backdrop();
    let is_image_bg = matches!(style.background, PictureBackground::Image(_));

    // 1. Backdrop
    if is_image_bg {
        if let Some(bg) = backdrop_image {
            draw_cover(&mut bmp, bg);
        } else {
            draw_backdrop(&mut bmp, &backdrop, layout.canvas, k);
        }
    } else {
        draw_backdrop(&mut bmp, &backdrop, layout.canvas, k);
    }

    // 2. Grain on the backdrop only
    if backdrop.grain > 0.0 && !is_image_bg {
        add_grain(&mut bmp, backdrop.grain);
    }

    // 3. Shadows with backdrop.shadow tint
    draw_shadows(&mut bmp, &layout, k, backdrop.shadow);

    // 4. Picture clipped to rounded rect
    draw_picture(&mut bmp, source, &layout, k);

    // 5. Hairline
    let light = if is_image_bg {
        backdrop_image.map(is_light_picture).unwrap_or(true)
    } else {
        backdrop.is_light()
    };
    draw_hairline(&mut bmp, &layout, k, light);

    Some(bmp)
}

#[cfg(test)]
#[allow(clippy::field_reassign_with_default)]
mod tests {
    use super::*;
    use crate::picture::{Preset, Rgb};

    fn make_source(w: usize, h: usize) -> Bitmap {
        let mut b = Bitmap::new(w, h);
        for y in 0..h {
            for x in 0..w {
                if y < h / 2 {
                    b.set_px(x, y, [255, 0, 0, 255]);
                } else {
                    b.set_px(x, y, [0, 0, 255, 255]);
                }
            }
        }
        b
    }

    fn make_solid(w: usize, h: usize, rgba: [u8; 4]) -> Bitmap {
        Bitmap::filled(w, h, rgba)
    }

    #[test]
    fn render_output_size_matches_layout() {
        let size = Size::new(200.0, 100.0);
        let src = make_source(200, 100);
        let style = PictureStyle::default();
        let layout = style.layout(size);

        let full = render(&src, size, &style, 1.0, None).expect("render should succeed");
        assert_eq!(full.width, (layout.canvas.w * 1.0).round() as usize);
        assert_eq!(full.height, (layout.canvas.h * 1.0).round() as usize);

        let half = render(&src, size, &style, 0.5, None).expect("render half scale should succeed");
        assert_eq!(half.width, (layout.canvas.w * 0.5).round() as usize);
        assert_eq!(half.height, (layout.canvas.h * 0.5).round() as usize);
    }

    #[test]
    fn render_picture_upright_and_on_top_of_backdrop() {
        let size = Size::new(200.0, 100.0);
        let src = make_source(200, 100);
        let mut style = PictureStyle::default();
        style.background = PictureBackground::Color(Rgb::new(0.0, 1.0, 0.0)); // green backdrop
        style.corners = 0.0;
        style.padding = 30.0;
        style.shadow = 0.0;

        let layout = style.layout(size);
        let r = render(&src, size, &style, 1.0, None).expect("render");

        // Top half inside picture: red
        let top_px = r.px(layout.picture.x as usize + 10, layout.picture.y as usize + 10);
        assert!(top_px[0] > 200 && top_px[2] < 50, "top should be red: {top_px:?}");

        // Bottom half inside picture: blue
        let bot_px = r.px(layout.picture.x as usize + 10, (layout.picture.y + layout.picture.h - 10.0) as usize);
        assert!(bot_px[2] > 200 && bot_px[0] < 50, "bottom should be blue: {bot_px:?}");

        // Outside picture: green backdrop
        let bg_px = r.px(5, 5);
        assert!(bg_px[1] > 200 && bg_px[0] < 50, "backdrop should be green: {bg_px:?}");
    }

    #[test]
    fn render_rounded_corners_show_backdrop() {
        let size = Size::new(200.0, 100.0);
        let src = make_source(200, 100);
        let mut style = PictureStyle::default();
        style.background = PictureBackground::Color(Rgb::new(0.0, 1.0, 0.0)); // green
        style.corners = 100.0;
        style.padding = 20.0;
        style.shadow = 0.0;

        let layout = style.layout(size);
        let r = render(&src, size, &style, 1.0, None).expect("render");

        // Corner of the picture bounding box should show green backdrop
        let corner_px = r.px(layout.picture.x as usize + 1, layout.picture.y as usize + 1);
        assert!(corner_px[1] > 200 && corner_px[0] < 60, "corner should show backdrop: {corner_px:?}");

        // Center should still be picture (red or blue)
        let mid_px = r.px((layout.picture.x + layout.picture.w / 2.0) as usize, (layout.picture.y + layout.picture.h / 2.0) as usize);
        assert!(mid_px[0] > 200 || mid_px[2] > 200, "middle should be picture: {mid_px:?}");
    }

    #[test]
    fn render_shadow_below_picture_and_zero_when_off() {
        let size = Size::new(200.0, 100.0);
        let src = make_source(200, 100);
        let mut style = PictureStyle::default();
        style.background = PictureBackground::Color(Rgb::new(1.0, 1.0, 1.0)); // white
        style.padding = 60.0;
        style.corners = 0.0;
        style.shadow = 100.0;
        style.softness = 40.0;
        style.distance = 100.0;

        let layout = style.layout(size);
        let r = render(&src, size, &style, 1.0, None).expect("render");

        let mid_x = (layout.picture.x + layout.picture.w / 2.0) as usize;
        let below = r.px(mid_x, (layout.picture.y + layout.picture.h + 4.0) as usize);
        let above = r.px(mid_x, (layout.picture.y - 4.0) as usize);

        assert!(
            below[0] < above[0].saturating_sub(15),
            "shadow falls below: below={below:?}, above={above:?}"
        );
        assert!(below[0] > 40, "shadow is soft, not black: {below:?}");

        let far = r.px(1, r.height - 2);
        assert!(far[0] > 245 && far[1] > 245, "far backdrop is clean: {far:?}");

        // Shadow = 0
        style.shadow = 0.0;
        let r_no_shadow = render(&src, size, &style, 1.0, None).expect("render");
        let p_no_shadow = r_no_shadow.px(mid_x, (layout.picture.y + layout.picture.h + 4.0) as usize);
        assert!(
            p_no_shadow[0] > 245 && p_no_shadow[1] > 245,
            "backdrop untouched with 0 shadow: {p_no_shadow:?}"
        );
    }

    #[test]
    fn render_shadow_tint_warm_and_cool() {
        let size = Size::new(200.0, 100.0);
        let src = make_source(200, 100);

        // Warm backdrop (Sand)
        let mut warm_style = PictureStyle::default();
        warm_style.background = PictureBackground::Preset(Preset::Sand);
        warm_style.padding = 60.0;
        warm_style.corners = 0.0;
        warm_style.shadow = 100.0;
        warm_style.softness = 30.0;
        warm_style.distance = 100.0;

        let l_warm = warm_style.layout(size);
        let r_warm = render(&src, size, &warm_style, 1.0, None).expect("render warm");
        let mid_x = (l_warm.picture.x + l_warm.picture.w / 2.0) as usize;
        let under_warm = r_warm.px(mid_x, (l_warm.picture.y + l_warm.picture.h + 5.0) as usize);
        let far_warm = r_warm.px(2, r_warm.height - 3);

        assert!(
            under_warm[0] < far_warm[0].saturating_sub(8) && under_warm[0] > under_warm[2],
            "warm shadow has red above blue: under={under_warm:?}, far={far_warm:?}"
        );

        // Cool backdrop (Midnight)
        let mut cool_style = PictureStyle::default();
        cool_style.background = PictureBackground::Preset(Preset::Midnight);
        cool_style.padding = 60.0;
        cool_style.corners = 0.0;
        cool_style.shadow = 100.0;
        cool_style.softness = 30.0;
        cool_style.distance = 100.0;

        let l_cool = cool_style.layout(size);
        let r_cool = render(&src, size, &cool_style, 1.0, None).expect("render cool");
        let mid_x_c = (l_cool.picture.x + l_cool.picture.w / 2.0) as usize;
        let under_cool = r_cool.px(mid_x_c, (l_cool.picture.y + l_cool.picture.h + 5.0) as usize);

        assert!(
            under_cool[2] >= under_cool[0],
            "cool shadow has blue not below red: {under_cool:?}"
        );
    }

    #[test]
    fn render_preview_half_scale_matches_look() {
        let size = Size::new(200.0, 100.0);
        let src = make_source(200, 100);
        let style = PictureStyle::default();
        let lr = style.layout(size);

        let full = render(&src, size, &style, 1.0, None).expect("full render");
        let half = render(&src, size, &style, 0.5, None).expect("half render");

        assert!((half.width as isize * 2 - full.width as isize).abs() <= 2);
        assert!((half.height as isize * 2 - full.height as isize).abs() <= 2);

        let a = full.px((lr.picture.x + lr.picture.w / 2.0) as usize, (lr.picture.y + 8.0) as usize);
        let c = half.px(((lr.picture.x + lr.picture.w / 2.0) * 0.5) as usize, ((lr.picture.y + 8.0) * 0.5) as usize);

        let dr = (a[0] as i32 - c[0] as i32).abs();
        let db = (a[2] as i32 - c[2] as i32).abs();
        assert!(dr <= 15 && db <= 15, "scaled colors match: full={a:?}, half={c:?}");
    }

    #[test]
    fn render_image_backdrop_covers_and_is_upright() {
        let size = Size::new(200.0, 100.0);
        let src = make_solid(200, 100, [255, 255, 255, 255]); // white screenshot
        let mut two = Bitmap::new(100, 100);
        for y in 0..100 {
            for x in 0..100 {
                if y < 50 {
                    two.set_px(x, y, [255, 0, 0, 255]); // red top
                } else {
                    two.set_px(x, y, [0, 0, 255, 255]); // blue bottom
                }
            }
        }

        let mut style = PictureStyle::default();
        style.background = PictureBackground::Image("bg-test.png".to_string());
        style.padding = 100.0;
        style.shadow = 0.0;
        style.corners = 0.0;

        let r = render(&src, size, &style, 1.0, Some(&two)).expect("render image bg");

        // Top and bottom corners of backdrop
        let top = r.px(2, 2);
        let bottom = r.px(2, r.height - 3);
        assert!(top[0] > 200 && top[2] < 60, "top should be red: {top:?}");
        assert!(bottom[2] > 200 && bottom[0] < 60, "bottom should be blue: {bottom:?}");

        // Middle should be the white picture
        let l = style.layout(size);
        let m = r.px((l.picture.x + l.picture.w / 2.0) as usize, (l.picture.y + l.picture.h / 2.0) as usize);
        assert!(m[0] > 240 && m[1] > 240 && m[2] > 240, "screenshot on top: {m:?}");

        // Missing backdrop image falls back to plain ground without failing
        let fallback = render(&src, size, &style, 1.0, None).expect("fallback render");
        assert!(fallback.width > 0 && fallback.height > 0);
    }

    #[test]
    fn render_is_deterministic() {
        let size = Size::new(200.0, 100.0);
        let src = make_source(200, 100);
        let style = PictureStyle::default();

        let r1 = render(&src, size, &style, 1.0, None).unwrap();
        let r2 = render(&src, size, &style, 1.0, None).unwrap();

        assert_eq!(r1.data, r2.data, "same input must give identical bytes");
    }
}
