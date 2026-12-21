//! Port of the picture half of `PictureRenderer.swift`: shadows, the rounded picture and its hairline.
//!
//! `layout` is in layout pixels and `k` is the preview scale (the bitmap is about `layout.canvas * k`). Origin top left.
//! All edges are anti-aliased. Drawing composites source-over onto premultiplied pixels.

use crate::bitmap::Bitmap;
use crate::picture::{PictureLayout, Rgb};

/// Signed distance to a rounded rectangle centered at `(rect_x + rect_w / 2, rect_y + rect_h / 2)`.
/// Negative inside, zero on the boundary, positive outside.
pub(crate) fn sd_rounded_box(px: f64, py: f64, rect_x: f64, rect_y: f64, rect_w: f64, rect_h: f64, radius: f64) -> f64 {
    let r = radius.min(rect_w * 0.5).min(rect_h * 0.5).max(0.0);
    let cx = rect_x + rect_w * 0.5;
    let cy = rect_y + rect_h * 0.5;
    let qx = (px - cx).abs() - (rect_w * 0.5 - r);
    let qy = (py - cy).abs() - (rect_h * 0.5 - r);
    let ox = qx.max(0.0);
    let oy = qy.max(0.0);
    let inside_dist = qx.max(qy).min(0.0);
    let outside_dist = (ox * ox + oy * oy).sqrt();
    inside_dist + outside_dist - r
}

struct ShadowLayer {
    rect_x: f64,
    rect_y: f64,
    rect_w: f64,
    rect_h: f64,
    radius: f64,
    blur: f64,
    offset: f64,
    alpha: f64,
    tint: Rgb,
}

/// Helper to render one shadow layer with separable Gaussian blur and composite it source-over.
fn render_shadow_layer(bmp: &mut Bitmap, layer: &ShadowLayer) {
    if layer.alpha <= 0.001 || layer.rect_w <= 0.0 || layer.rect_h <= 0.0 {
        return;
    }

    let w = bmp.width;
    let h = bmp.height;
    let sigma = layer.blur / 2.0;

    let margin = (4.0 * sigma).ceil().max(1.0);
    let min_x = (((layer.rect_x - margin).floor() as isize).max(0) as usize).min(w);
    let max_x = (((layer.rect_x + layer.rect_w + margin).ceil() as isize).max(0) as usize).min(w);
    let min_y = (((layer.rect_y + layer.offset - margin).floor() as isize).max(0) as usize).min(h);
    let max_y = (((layer.rect_y + layer.rect_h + layer.offset + margin).ceil() as isize).max(0) as usize).min(h);

    if min_x >= max_x || min_y >= max_y {
        return;
    }

    if sigma <= 0.01 {
        // Direct unblurred shape
        for y in min_y..max_y {
            let py = y as f64 + 0.5 - layer.offset;
            for x in min_x..max_x {
                let px = x as f64 + 0.5;
                let d = sd_rounded_box(px, py, layer.rect_x, layer.rect_y, layer.rect_w, layer.rect_h, layer.radius);
                let cov = (0.5 - d).clamp(0.0, 1.0);
                if cov <= 0.0001 {
                    continue;
                }
                let sa = (layer.alpha * cov).clamp(0.0, 1.0);
                let sr = layer.tint.r * sa;
                let sg = layer.tint.g * sa;
                let sb = layer.tint.b * sa;

                let dst = bmp.px(x, y);
                let inv_sa = 1.0 - sa;
                let out_r = sr * 255.0 + (dst[0] as f64) * inv_sa;
                let out_g = sg * 255.0 + (dst[1] as f64) * inv_sa;
                let out_b = sb * 255.0 + (dst[2] as f64) * inv_sa;
                let out_a = sa * 255.0 + (dst[3] as f64) * inv_sa;

                bmp.set_px(
                    x,
                    y,
                    [
                        out_r.round().clamp(0.0, 255.0) as u8,
                        out_g.round().clamp(0.0, 255.0) as u8,
                        out_b.round().clamp(0.0, 255.0) as u8,
                        out_a.round().clamp(0.0, 255.0) as u8,
                    ],
                );
            }
        }
        return;
    }

    // Build 1D Gaussian kernel
    let r = ((3.5 * sigma).ceil() as usize).min(w.max(h));
    let mut kernel = Vec::with_capacity(2 * r + 1);
    let mut k_sum = 0.0;
    for i in -(r as isize)..=(r as isize) {
        let val = (-(i as f64 * i as f64) / (2.0 * sigma * sigma)).exp();
        kernel.push(val);
        k_sum += val;
    }
    for val in &mut kernel {
        *val /= k_sum;
    }

    // Compute shape coverage buffer
    let mut mask = vec![0.0f32; w * h];
    for y in min_y..max_y {
        let py = y as f64 + 0.5 - layer.offset;
        for x in min_x..max_x {
            let px = x as f64 + 0.5;
            let d = sd_rounded_box(px, py, layer.rect_x, layer.rect_y, layer.rect_w, layer.rect_h, layer.radius);
            mask[y * w + x] = (0.5 - d).clamp(0.0, 1.0) as f32;
        }
    }

    // Horizontal separable blur. One row of sums at a time: each tap adds a shifted copy of the row, so every pixel still
    // adds its taps in kernel order (same result as a per-pixel loop), and the inner loop is vectorizable.
    let mut temp = vec![0.0f32; w * h];
    let mut sums = vec![0.0f64; w];
    for y in min_y..max_y {
        let row = &mask[y * w..(y + 1) * w];
        let acc = &mut sums[min_x..max_x];
        acc.fill(0.0);
        for (ki, &kw) in kernel.iter().enumerate() {
            // Pixel x reads column x + ki - r, which must be inside 0..w.
            let x_lo = min_x.max(r.saturating_sub(ki));
            let x_hi = max_x.min((w + r).saturating_sub(ki));
            if x_lo >= x_hi {
                continue;
            }
            let src = &row[x_lo + ki - r..x_hi + ki - r];
            for (s, &m) in acc[x_lo - min_x..x_hi - min_x].iter_mut().zip(src) {
                *s += m as f64 * kw;
            }
        }
        for (o, &s) in temp[y * w + min_x..y * w + max_x].iter_mut().zip(acc.iter()) {
            *o = s as f32;
        }
    }

    // Vertical separable blur and composite. One row of sums at a time, taps added in kernel order for each pixel.
    for y in min_y..max_y {
        let ki_lo = r.saturating_sub(y);
        let ki_hi = (h + r - y).min(kernel.len());
        let sums = &mut sums[min_x..max_x];
        sums.fill(0.0);
        for (ki, &kw) in kernel.iter().enumerate().take(ki_hi).skip(ki_lo) {
            let src_y = y + ki - r;
            let src = &temp[src_y * w + min_x..src_y * w + max_x];
            for (s, &t) in sums.iter_mut().zip(src) {
                *s += t as f64 * kw;
            }
        }

        for x in min_x..max_x {
            let val = sums[x - min_x];
            if val <= 0.0001 {
                continue;
            }

            let sa = (layer.alpha * val).clamp(0.0, 1.0);
            let sr = layer.tint.r * sa;
            let sg = layer.tint.g * sa;
            let sb = layer.tint.b * sa;

            let dst = bmp.px(x, y);
            let inv_sa = 1.0 - sa;
            let out_r = sr * 255.0 + (dst[0] as f64) * inv_sa;
            let out_g = sg * 255.0 + (dst[1] as f64) * inv_sa;
            let out_b = sb * 255.0 + (dst[2] as f64) * inv_sa;
            let out_a = sa * 255.0 + (dst[3] as f64) * inv_sa;

            bmp.set_px(
                x,
                y,
                [
                    out_r.round().clamp(0.0, 255.0) as u8,
                    out_g.round().clamp(0.0, 255.0) as u8,
                    out_b.round().clamp(0.0, 255.0) as u8,
                    out_a.round().clamp(0.0, 255.0) as u8,
                ],
            );
        }
    }
}

/// Two shadows, a wide soft one and a tight one under it, tinted `tint`. Nothing is drawn under the picture itself.
pub fn draw_shadows(bmp: &mut Bitmap, layout: &PictureLayout, k: f64, tint: Rgb) {
    if layout.shadow_alpha <= 0.001 || k <= 0.0 || bmp.width == 0 || bmp.height == 0 {
        return;
    }

    let rect_x = layout.picture.x * k;
    let rect_y = layout.picture.y * k;
    let rect_w = layout.picture.w * k;
    let rect_h = layout.picture.h * k;
    let radius = layout.radius * k;

    // Layer 1: wide soft shadow
    render_shadow_layer(
        bmp,
        &ShadowLayer {
            rect_x,
            rect_y,
            rect_w,
            rect_h,
            radius,
            blur: layout.shadow_blur * k,
            offset: layout.shadow_offset * k,
            alpha: layout.shadow_alpha,
            tint,
        },
    );

    // Layer 2: tight shadow
    render_shadow_layer(
        bmp,
        &ShadowLayer {
            rect_x,
            rect_y,
            rect_w,
            rect_h,
            radius,
            blur: (layout.shadow_blur / 4.0) * k,
            offset: (layout.shadow_offset / 4.0) * k,
            alpha: layout.shadow_alpha * 0.7,
            tint,
        },
    );
}

/// `source` resampled (high quality) into `layout.picture`, clipped to its rounded rectangle.
pub fn draw_picture(bmp: &mut Bitmap, source: &Bitmap, layout: &PictureLayout, k: f64) {
    if k <= 0.0 || bmp.width == 0 || bmp.height == 0 || source.width == 0 || source.height == 0 {
        return;
    }

    let ox = layout.picture.x * k;
    let oy = layout.picture.y * k;
    let dw = layout.picture.w * k;
    let dh = layout.picture.h * k;
    let radius = layout.radius * k;

    if dw <= 0.0 || dh <= 0.0 {
        return;
    }

    let min_x = (((ox - 1.0).floor() as isize).max(0) as usize).min(bmp.width);
    let max_x = (((ox + dw + 1.0).ceil() as isize).max(0) as usize).min(bmp.width);
    let min_y = (((oy - 1.0).floor() as isize).max(0) as usize).min(bmp.height);
    let max_y = (((oy + dh + 1.0).ceil() as isize).max(0) as usize).min(bmp.height);

    if min_x >= max_x || min_y >= max_y {
        return;
    }

    let scale_x = dw / source.width as f64;
    let scale_y = dh / source.height as f64;

    if scale_x >= 0.5 && scale_y >= 0.5 {
        // Bilinear interpolation for upscales and gentle downscales
        let max_sx = source.width as isize - 1;
        let max_sy = source.height as isize - 1;

        for y in min_y..max_y {
            let py = y as f64 + 0.5;
            let v = (py - oy) / dh * source.height as f64 - 0.5;
            let y0 = v.floor() as isize;
            let fy = v - v.floor();
            let cy0 = y0.clamp(0, max_sy) as usize;
            let cy1 = (y0 + 1).clamp(0, max_sy) as usize;

            for x in min_x..max_x {
                let px = x as f64 + 0.5;
                let dist = sd_rounded_box(px, py, ox, oy, dw, dh, radius);
                let clip_cov = (0.5 - dist).clamp(0.0, 1.0);
                if clip_cov <= 0.0 {
                    continue;
                }

                let u = (px - ox) / dw * source.width as f64 - 0.5;
                let x0 = u.floor() as isize;
                let fx = u - u.floor();
                let cx0 = x0.clamp(0, max_sx) as usize;
                let cx1 = (x0 + 1).clamp(0, max_sx) as usize;

                let p00 = source.px(cx0, cy0);
                let p10 = source.px(cx1, cy0);
                let p01 = source.px(cx0, cy1);
                let p11 = source.px(cx1, cy1);

                let w00 = (1.0 - fx) * (1.0 - fy);
                let w10 = fx * (1.0 - fy);
                let w01 = (1.0 - fx) * fy;
                let w11 = fx * fy;

                let sr = w00 * p00[0] as f64 + w10 * p10[0] as f64 + w01 * p01[0] as f64 + w11 * p11[0] as f64;
                let sg = w00 * p00[1] as f64 + w10 * p10[1] as f64 + w01 * p01[1] as f64 + w11 * p11[1] as f64;
                let sb = w00 * p00[2] as f64 + w10 * p10[2] as f64 + w01 * p01[2] as f64 + w11 * p11[2] as f64;
                let sa = w00 * p00[3] as f64 + w10 * p10[3] as f64 + w01 * p01[3] as f64 + w11 * p11[3] as f64;

                let src_a = (sa / 255.0) * clip_cov;
                let src_r = (sr / 255.0) * clip_cov;
                let src_g = (sg / 255.0) * clip_cov;
                let src_b = (sb / 255.0) * clip_cov;

                let dst = bmp.px(x, y);
                let inv_a = 1.0 - src_a;
                let out_r = src_r * 255.0 + (dst[0] as f64) * inv_a;
                let out_g = src_g * 255.0 + (dst[1] as f64) * inv_a;
                let out_b = src_b * 255.0 + (dst[2] as f64) * inv_a;
                let out_a = src_a * 255.0 + (dst[3] as f64) * inv_a;

                bmp.set_px(
                    x,
                    y,
                    [
                        out_r.round().clamp(0.0, 255.0) as u8,
                        out_g.round().clamp(0.0, 255.0) as u8,
                        out_b.round().clamp(0.0, 255.0) as u8,
                        out_a.round().clamp(0.0, 255.0) as u8,
                    ],
                );
            }
        }
    } else {
        // Area / box averaging for downscales > 2x
        for y in min_y..max_y {
            let py = y as f64 + 0.5;
            let y_start = (y as f64 - oy) / scale_y;
            let y_end = (y as f64 + 1.0 - oy) / scale_y;
            let iy0 = (y_start.floor() as isize).max(0) as usize;
            let iy1 = ((y_end.ceil() as isize).max(0) as usize).min(source.height);

            for x in min_x..max_x {
                let px = x as f64 + 0.5;
                let dist = sd_rounded_box(px, py, ox, oy, dw, dh, radius);
                let clip_cov = (0.5 - dist).clamp(0.0, 1.0);
                if clip_cov <= 0.0 {
                    continue;
                }

                let x_start = (x as f64 - ox) / scale_x;
                let x_end = (x as f64 + 1.0 - ox) / scale_x;
                let ix0 = (x_start.floor() as isize).max(0) as usize;
                let ix1 = ((x_end.ceil() as isize).max(0) as usize).min(source.width);

                let mut sum_r = 0.0;
                let mut sum_g = 0.0;
                let mut sum_b = 0.0;
                let mut sum_a = 0.0;
                let mut total_w = 0.0;

                for iy in iy0..iy1 {
                    let iy_f = iy as f64;
                    let wy = (y_end.min(iy_f + 1.0) - y_start.max(iy_f)).max(0.0);
                    if wy <= 0.0 {
                        continue;
                    }
                    for ix in ix0..ix1 {
                        let ix_f = ix as f64;
                        let wx = (x_end.min(ix_f + 1.0) - x_start.max(ix_f)).max(0.0);
                        if wx <= 0.0 {
                            continue;
                        }
                        let w_pixel = wx * wy;
                        let p = source.px(ix, iy);
                        sum_r += p[0] as f64 * w_pixel;
                        sum_g += p[1] as f64 * w_pixel;
                        sum_b += p[2] as f64 * w_pixel;
                        sum_a += p[3] as f64 * w_pixel;
                        total_w += w_pixel;
                    }
                }

                let inv_w = if total_w > 0.0 { 1.0 / total_w } else { 0.0 };
                let sr = sum_r * inv_w;
                let sg = sum_g * inv_w;
                let sb = sum_b * inv_w;
                let sa = sum_a * inv_w;

                let src_a = (sa / 255.0) * clip_cov;
                let src_r = (sr / 255.0) * clip_cov;
                let src_g = (sg / 255.0) * clip_cov;
                let src_b = (sb / 255.0) * clip_cov;

                let dst = bmp.px(x, y);
                let inv_a = 1.0 - src_a;
                let out_r = src_r * 255.0 + (dst[0] as f64) * inv_a;
                let out_g = src_g * 255.0 + (dst[1] as f64) * inv_a;
                let out_b = src_b * 255.0 + (dst[2] as f64) * inv_a;
                let out_a = src_a * 255.0 + (dst[3] as f64) * inv_a;

                bmp.set_px(
                    x,
                    y,
                    [
                        out_r.round().clamp(0.0, 255.0) as u8,
                        out_g.round().clamp(0.0, 255.0) as u8,
                        out_b.round().clamp(0.0, 255.0) as u8,
                        out_a.round().clamp(0.0, 255.0) as u8,
                    ],
                );
            }
        }
    }
}

/// The edge line round the picture: dark on a light backdrop, light on a dark one.
pub fn draw_hairline(bmp: &mut Bitmap, layout: &PictureLayout, k: f64, light_backdrop: bool) {
    if k <= 0.0 || bmp.width == 0 || bmp.height == 0 {
        return;
    }

    let ox = layout.picture.x * k;
    let oy = layout.picture.y * k;
    let dw = layout.picture.w * k;
    let dh = layout.picture.h * k;
    let radius = layout.radius * k;

    if dw <= 0.0 || dh <= 0.0 {
        return;
    }

    let layout_lw = f64::max(1.0, f64::max(layout.canvas.w, layout.canvas.h) / 1500.0);
    let stroke_width = layout_lw * k;
    let hw = stroke_width / 2.0;

    let min_x = (((ox - hw - 1.5).floor() as isize).max(0) as usize).min(bmp.width);
    let max_x = (((ox + dw + hw + 1.5).ceil() as isize).max(0) as usize).min(bmp.width);
    let min_y = (((oy - hw - 1.5).floor() as isize).max(0) as usize).min(bmp.height);
    let max_y = (((oy + dh + hw + 1.5).ceil() as isize).max(0) as usize).min(bmp.height);

    if min_x >= max_x || min_y >= max_y {
        return;
    }

    let stroke_alpha = if light_backdrop { 0.10 } else { 0.16 };
    let color_val = if light_backdrop { 0.0 } else { 1.0 };

    for y in min_y..max_y {
        let py = y as f64 + 0.5;
        for x in min_x..max_x {
            let px = x as f64 + 0.5;
            let dist = sd_rounded_box(px, py, ox, oy, dw, dh, radius);
            let cov = (hw.min(dist + 0.5) - (-hw).max(dist - 0.5)).max(0.0).clamp(0.0, 1.0);
            if cov <= 0.0001 {
                continue;
            }

            let sa = stroke_alpha * cov;
            let sr = color_val * sa;
            let sg = color_val * sa;
            let sb = color_val * sa;

            let dst = bmp.px(x, y);
            let inv_sa = 1.0 - sa;
            let out_r = sr * 255.0 + (dst[0] as f64) * inv_sa;
            let out_g = sg * 255.0 + (dst[1] as f64) * inv_sa;
            let out_b = sb * 255.0 + (dst[2] as f64) * inv_sa;
            let out_a = sa * 255.0 + (dst[3] as f64) * inv_sa;

            bmp.set_px(
                x,
                y,
                [
                    out_r.round().clamp(0.0, 255.0) as u8,
                    out_g.round().clamp(0.0, 255.0) as u8,
                    out_b.round().clamp(0.0, 255.0) as u8,
                    out_a.round().clamp(0.0, 255.0) as u8,
                ],
            );
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::geometry::{Rect, Size};

    fn make_test_layout() -> PictureLayout {
        PictureLayout {
            canvas: Size::new(200.0, 200.0),
            picture: Rect::new(40.0, 40.0, 120.0, 120.0),
            radius: 10.0,
            shadow_alpha: 0.3,
            shadow_blur: 16.0,
            shadow_offset: 10.0,
        }
    }

    #[test]
    fn sd_rounded_box_inside_and_outside() {
        let d_inside = sd_rounded_box(50.0, 50.0, 40.0, 40.0, 120.0, 120.0, 10.0);
        assert!(d_inside < 0.0, "interior point should have negative signed distance");

        let d_outside = sd_rounded_box(10.0, 10.0, 40.0, 40.0, 120.0, 120.0, 10.0);
        assert!(d_outside > 0.0, "exterior point should have positive signed distance");

        let d_edge = sd_rounded_box(40.0, 100.0, 40.0, 40.0, 120.0, 120.0, 10.0);
        assert!(d_edge.abs() < 1e-6, "flat edge point should have zero signed distance");
    }

    #[test]
    fn draw_picture_clips_and_composites_upright() {
        let layout = make_test_layout();
        let mut canvas = Bitmap::filled(200, 200, [255, 255, 255, 255]);

        // Source: top half red, bottom half blue
        let mut src = Bitmap::new(100, 100);
        for y in 0..100 {
            for x in 0..100 {
                if y < 50 {
                    src.set_px(x, y, [255, 0, 0, 255]);
                } else {
                    src.set_px(x, y, [0, 0, 255, 255]);
                }
            }
        }

        draw_picture(&mut canvas, &src, &layout, 1.0);

        // Top of picture should be red
        let top_px = canvas.px(100, 60);
        assert!(top_px[0] > 200 && top_px[2] < 50, "top should be red: {top_px:?}");

        // Bottom of picture should be blue
        let bot_px = canvas.px(100, 140);
        assert!(bot_px[2] > 200 && bot_px[0] < 50, "bottom should be blue: {bot_px:?}");

        // Far outside should still be white backdrop
        let outside_px = canvas.px(10, 10);
        assert_eq!(outside_px, [255, 255, 255, 255]);
    }

    #[test]
    fn draw_shadows_darkens_below_picture() {
        let layout = make_test_layout();
        let mut canvas = Bitmap::filled(200, 200, [255, 255, 255, 255]);
        let tint = Rgb::new(0.0, 0.0, 0.0);

        draw_shadows(&mut canvas, &layout, 1.0, tint);

        let below = canvas.px(100, 165);
        let above = canvas.px(100, 35);
        assert!(
            below[0] < above[0],
            "shadow should fall below picture: below={below:?}, above={above:?}"
        );
    }

    #[test]
    fn draw_hairline_applies_contrast_edge() {
        let layout = make_test_layout();

        // Light backdrop gets dark hairline
        let mut light_canvas = Bitmap::filled(200, 200, [255, 255, 255, 255]);
        draw_hairline(&mut light_canvas, &layout, 1.0, true);
        let edge_px = light_canvas.px(40, 100);
        assert!(edge_px[0] < 255, "light backdrop should be darkened at edge: {edge_px:?}");

        // Dark backdrop gets light hairline
        let mut dark_canvas = Bitmap::filled(200, 200, [0, 0, 0, 255]);
        draw_hairline(&mut dark_canvas, &layout, 1.0, false);
        let dark_edge = dark_canvas.px(40, 100);
        assert!(dark_edge[0] > 0, "dark backdrop should be lightened at edge: {dark_edge:?}");
    }
}
