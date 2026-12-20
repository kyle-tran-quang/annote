//! Port of the backdrop half of `PictureRenderer.swift`.
//!
//! All functions draw into the whole of `bmp`. `canvas` is the layout's canvas in layout pixels and `k` is the preview scale
//! (`bmp` is about `canvas * k`). Swift scaled the context by `k` and drew in layout pixels, so positions and radii are
//! `fraction * canvas * k`. Origin top left.

use crate::bitmap::Bitmap;
use crate::geometry::Size;
use crate::picture::{Backdrop, Rgb, Stop};

/// Standard deviation of the grain, in levels out of 255, at strength 1.
pub const GRAIN_LEVELS: f64 = 6.0;

/// Sample a linear gradient along its normalized axis position `t`.
fn sample_gradient_stops(stops: &[Stop], t: f64) -> [f64; 3] {
    if stops.is_empty() {
        return [1.0, 1.0, 1.0];
    }
    if stops.len() == 1 || t <= stops[0].at {
        return [stops[0].color.r, stops[0].color.g, stops[0].color.b];
    }
    if t >= stops[stops.len() - 1].at {
        let last = &stops[stops.len() - 1];
        return [last.color.r, last.color.g, last.color.b];
    }
    for i in 0..stops.len() - 1 {
        let s0 = &stops[i];
        let s1 = &stops[i + 1];
        if t >= s0.at && t <= s1.at {
            let dt = s1.at - s0.at;
            let f = if dt > 0.0 { (t - s0.at) / dt } else { 0.0 };
            return [
                s0.color.r + f * (s1.color.r - s0.color.r),
                s0.color.g + f * (s1.color.g - s0.color.g),
                s0.color.b + f * (s1.color.b - s0.color.b),
            ];
        }
    }
    let last = &stops[stops.len() - 1];
    [last.color.r, last.color.g, last.color.b]
}

/// Linear gradient over the whole bitmap (extended before the first and after the last stop), then the glows (radial, alpha to 0).
pub fn draw_backdrop(bmp: &mut Bitmap, b: &Backdrop, canvas: Size, k: f64) {
    if bmp.width == 0 || bmp.height == 0 || canvas.w <= 0.0 || canvas.h <= 0.0 || k <= 0.0 {
        return;
    }

    let default_stops = [
        Stop { color: Rgb::new(1.0, 1.0, 1.0), at: 0.0 },
        Stop { color: Rgb::new(1.0, 1.0, 1.0), at: 1.0 },
    ];
    let stops = if b.stops.is_empty() { &default_stops[..] } else { &b.stops[..] };

    // Gradient start and end points in bitmap pixel coordinates
    let p0x = b.from.x * canvas.w * k;
    let p0y = b.from.y * canvas.h * k;
    let p1x = b.to.x * canvas.w * k;
    let p1y = b.to.y * canvas.h * k;
    let dx = p1x - p0x;
    let dy = p1y - p0y;
    let len_sq = dx * dx + dy * dy;

    // Draw base linear gradient layer
    for y in 0..bmp.height {
        let py = y as f64 + 0.5;
        for x in 0..bmp.width {
            let px = x as f64 + 0.5;
            let t = if len_sq > 1e-12 {
                ((px - p0x) * dx + (py - p0y) * dy) / len_sq
            } else {
                0.0
            };
            let rgb = sample_gradient_stops(stops, t);
            let r = (rgb[0] * 255.0).round().clamp(0.0, 255.0) as u8;
            let g = (rgb[1] * 255.0).round().clamp(0.0, 255.0) as u8;
            let b_ch = (rgb[2] * 255.0).round().clamp(0.0, 255.0) as u8;
            bmp.set_px(x, y, [r, g, b_ch, 255]);
        }
    }

    // Composite glows in order
    let long_side = canvas.w.max(canvas.h) * k;
    for glow in &b.glows {
        let cx = glow.x * canvas.w * k;
        let cy = glow.y * canvas.h * k;
        let radius = glow.radius * long_side;
        let alpha = glow.alpha.clamp(0.0, 1.0);
        if radius <= 0.0 || alpha <= 0.0 {
            continue;
        }

        let inv_radius = 1.0 / radius;
        for y in 0..bmp.height {
            let py = y as f64 + 0.5;
            let dy = py - cy;
            if dy.abs() > radius {
                continue;
            }
            for x in 0..bmp.width {
                let px = x as f64 + 0.5;
                let dx = px - cx;
                let dist_sq = dx * dx + dy * dy;
                if dist_sq >= radius * radius {
                    continue;
                }
                let dist = dist_sq.sqrt();
                let factor = 1.0 - dist * inv_radius;
                let src_a = alpha * factor;
                let src_r = glow.color.r * src_a;
                let src_g = glow.color.g * src_a;
                let src_b = glow.color.b * src_a;

                let idx = (y * bmp.width + x) * 4;
                let dst_r = bmp.data[idx] as f64 / 255.0;
                let dst_g = bmp.data[idx + 1] as f64 / 255.0;
                let dst_b = bmp.data[idx + 2] as f64 / 255.0;

                let out_r = src_r + dst_r * (1.0 - src_a);
                let out_g = src_g + dst_g * (1.0 - src_a);
                let out_b = src_b + dst_b * (1.0 - src_a);

                bmp.data[idx] = (out_r * 255.0).round().clamp(0.0, 255.0) as u8;
                bmp.data[idx + 1] = (out_g * 255.0).round().clamp(0.0, 255.0) as u8;
                bmp.data[idx + 2] = (out_b * 255.0).round().clamp(0.0, 255.0) as u8;
                bmp.data[idx + 3] = 255;
            }
        }
    }
}

/// An added picture scaled to cover the bitmap and centred. Never stretched.
pub fn draw_cover(bmp: &mut Bitmap, img: &Bitmap) {
    if bmp.width == 0 || bmp.height == 0 || img.width == 0 || img.height == 0 {
        return;
    }

    let scale = (bmp.width as f64 / img.width as f64).max(bmp.height as f64 / img.height as f64);
    if scale <= 0.0 || !scale.is_finite() {
        return;
    }

    let w = img.width as f64 * scale;
    let h = img.height as f64 * scale;
    let ox = (bmp.width as f64 - w) / 2.0;
    let oy = (bmp.height as f64 - h) / 2.0;

    let downscale = 1.0 / scale;

    if downscale <= 2.0 {
        // Bilinear interpolation for upscales and gentle downscales
        let max_x = img.width as isize - 1;
        let max_y = img.height as isize - 1;

        for y in 0..bmp.height {
            let sy = (y as f64 + 0.5 - oy) / scale - 0.5;
            let y0 = sy.floor() as isize;
            let fy = sy - sy.floor();

            for x in 0..bmp.width {
                let sx = (x as f64 + 0.5 - ox) / scale - 0.5;
                let x0 = sx.floor() as isize;
                let fx = sx - sx.floor();

                let sample = |ix: isize, iy: isize| -> [f64; 4] {
                    let cx = ix.clamp(0, max_x) as usize;
                    let cy = iy.clamp(0, max_y) as usize;
                    let p = img.px(cx, cy);
                    [p[0] as f64, p[1] as f64, p[2] as f64, p[3] as f64]
                };

                let p00 = sample(x0, y0);
                let p10 = sample(x0 + 1, y0);
                let p01 = sample(x0, y0 + 1);
                let p11 = sample(x0 + 1, y0 + 1);

                let w00 = (1.0 - fx) * (1.0 - fy);
                let w10 = fx * (1.0 - fy);
                let w01 = (1.0 - fx) * fy;
                let w11 = fx * fy;

                let r = w00 * p00[0] + w10 * p10[0] + w01 * p01[0] + w11 * p11[0];
                let g = w00 * p00[1] + w10 * p10[1] + w01 * p01[1] + w11 * p11[1];
                let b = w00 * p00[2] + w10 * p10[2] + w01 * p01[2] + w11 * p11[2];
                let a = w00 * p00[3] + w10 * p10[3] + w01 * p01[3] + w11 * p11[3];

                bmp.set_px(
                    x,
                    y,
                    [
                        r.round().clamp(0.0, 255.0) as u8,
                        g.round().clamp(0.0, 255.0) as u8,
                        b.round().clamp(0.0, 255.0) as u8,
                        a.round().clamp(0.0, 255.0) as u8,
                    ],
                );
            }
        }
    } else {
        // Area / box averaging for large downscales (> 2x)
        for y in 0..bmp.height {
            let y_start = (y as f64 - oy) / scale;
            let y_end = (y as f64 + 1.0 - oy) / scale;
            let y0 = y_start.floor().max(0.0) as usize;
            let y1 = (y_end.ceil() as usize).min(img.height);

            for x in 0..bmp.width {
                let x_start = (x as f64 - ox) / scale;
                let x_end = (x as f64 + 1.0 - ox) / scale;
                let x0 = x_start.floor().max(0.0) as usize;
                let x1 = (x_end.ceil() as usize).min(img.width);

                let mut sum_r = 0.0;
                let mut sum_g = 0.0;
                let mut sum_b = 0.0;
                let mut sum_a = 0.0;
                let mut total_w = 0.0;

                for iy in y0..y1 {
                    let iy_f = iy as f64;
                    let wy = (y_end.min(iy_f + 1.0) - y_start.max(iy_f)).max(0.0);
                    if wy <= 0.0 {
                        continue;
                    }
                    for ix in x0..x1 {
                        let ix_f = ix as f64;
                        let wx = (x_end.min(ix_f + 1.0) - x_start.max(ix_f)).max(0.0);
                        if wx <= 0.0 {
                            continue;
                        }
                        let w_pixel = wx * wy;
                        let p = img.px(ix, iy);
                        sum_r += p[0] as f64 * w_pixel;
                        sum_g += p[1] as f64 * w_pixel;
                        sum_b += p[2] as f64 * w_pixel;
                        sum_a += p[3] as f64 * w_pixel;
                        total_w += w_pixel;
                    }
                }

                let inv_w = if total_w > 0.0 { 1.0 / total_w } else { 0.0 };
                bmp.set_px(
                    x,
                    y,
                    [
                        (sum_r * inv_w).round().clamp(0.0, 255.0) as u8,
                        (sum_g * inv_w).round().clamp(0.0, 255.0) as u8,
                        (sum_b * inv_w).round().clamp(0.0, 255.0) as u8,
                        (sum_a * inv_w).round().clamp(0.0, 255.0) as u8,
                    ],
                );
            }
        }
    }
}

/// Grey grain added in place, same hash and table as Swift's `addGrain`. Only fully opaque pixels are touched.
pub fn add_grain(bmp: &mut Bitmap, strength: f64) {
    if strength <= 0.0 || bmp.width == 0 || bmp.height == 0 {
        return;
    }

    let k = strength.clamp(0.0, 1.0) * GRAIN_LEVELS / 0.408;
    let mut table = [0i8; 131071];
    for (i, entry) in table.iter_mut().enumerate() {
        let val = (((i as f64 - 65535.0) / 65535.0 * k).round()) as i64;
        *entry = val.clamp(-128, 127) as i8;
    }

    for y in 0..bmp.height {
        let yh = (y as u32).wrapping_mul(0x85EBCA77);
        for x in 0..bmp.width {
            let idx = (y * bmp.width + x) * 4;
            if bmp.data[idx + 3] != 255 {
                continue;
            }

            let mut z = (x as u32).wrapping_mul(0x9E3779B1) ^ yh;
            z ^= z >> 15;
            z = z.wrapping_mul(0x2C1B3C6D);
            z ^= z >> 12;
            z = z.wrapping_mul(0x297A2D39);
            z ^= z >> 15;

            let table_idx = ((z & 0xFFFF) + (z >> 16)) as usize;
            let d = table[table_idx] as i32;
            if d == 0 {
                continue;
            }

            bmp.data[idx] = (bmp.data[idx] as i32 + d).clamp(0, 255) as u8;
            bmp.data[idx + 1] = (bmp.data[idx + 1] as i32 + d).clamp(0, 255) as u8;
            bmp.data[idx + 2] = (bmp.data[idx + 2] as i32 + d).clamp(0, 255) as u8;
        }
    }
}

/// Mean lightness of a picture from a 16 pixel version of it is above 0.6.
pub fn is_light_picture(img: &Bitmap) -> bool {
    if img.width == 0 || img.height == 0 {
        return true;
    }

    let cell_w = img.width as f64 / 16.0;
    let cell_h = img.height as f64 / 16.0;
    let mut sum = 0.0;

    for ty in 0..16 {
        let y_start = ty as f64 * cell_h;
        let y_end = (ty + 1) as f64 * cell_h;
        let y0 = y_start.floor() as usize;
        let y1 = (y_end.ceil() as usize).min(img.height);

        for tx in 0..16 {
            let x_start = tx as f64 * cell_w;
            let x_end = (tx + 1) as f64 * cell_w;
            let x0 = x_start.floor() as usize;
            let x1 = (x_end.ceil() as usize).min(img.width);

            let mut r_sum = 0.0;
            let mut g_sum = 0.0;
            let mut b_sum = 0.0;
            let mut w_sum = 0.0;

            for iy in y0..y1 {
                let iy_f = iy as f64;
                let wy = (y_end.min(iy_f + 1.0) - y_start.max(iy_f)).max(0.0);
                if wy <= 0.0 {
                    continue;
                }
                for ix in x0..x1 {
                    let ix_f = ix as f64;
                    let wx = (x_end.min(ix_f + 1.0) - x_start.max(ix_f)).max(0.0);
                    if wx <= 0.0 {
                        continue;
                    }
                    let w = wx * wy;
                    let p = img.px(ix, iy);
                    r_sum += p[0] as f64 * w;
                    g_sum += p[1] as f64 * w;
                    b_sum += p[2] as f64 * w;
                    w_sum += w;
                }
            }

            if w_sum > 0.0 {
                let r = r_sum / w_sum;
                let g = g_sum / w_sum;
                let b = b_sum / w_sum;
                sum += (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255.0;
            }
        }
    }

    sum / 256.0 > 0.6
}

/// A swatch for the backdrop grid: gradient, glows and grain.
pub fn swatch(b: &Backdrop, width: usize, height: usize) -> Bitmap {
    let mut bmp = Bitmap::new(width, height);
    draw_backdrop(&mut bmp, b, Size::new(width as f64, height as f64), 1.0);
    if b.grain > 0.0 {
        add_grain(&mut bmp, b.grain);
    }
    bmp
}

/// A swatch for an added picture: the picture, covering the tile.
pub fn swatch_picture(img: &Bitmap, width: usize, height: usize) -> Bitmap {
    let mut bmp = Bitmap::new(width, height);
    draw_cover(&mut bmp, img);
    bmp
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::geometry::Point;
    use crate::picture::{Glow, Preset};

    fn grain_hash(x: u32, y: u32) -> u32 {
        let yh = y.wrapping_mul(0x85EBCA77);
        let mut z = x.wrapping_mul(0x9E3779B1) ^ yh;
        z ^= z >> 15;
        z = z.wrapping_mul(0x2C1B3C6D);
        z ^= z >> 12;
        z = z.wrapping_mul(0x297A2D39);
        z ^= z >> 15;
        (z & 0xFFFF) + (z >> 16)
    }

    #[test]
    fn grain_hash_known_values() {
        assert_eq!(grain_hash(0, 0), 0);
        assert_eq!(grain_hash(1, 0), 9364);
        assert_eq!(grain_hash(0, 1), 50230);
    }

    #[test]
    fn gradient_direction_and_end_colours() {
        let b = Backdrop {
            from: Point::new(0.5, 0.0),
            to: Point::new(0.5, 1.0),
            stops: vec![
                Stop { color: Rgb::new(1.0, 0.0, 0.0), at: 0.0 },
                Stop { color: Rgb::new(0.0, 0.0, 1.0), at: 1.0 },
            ],
            glows: vec![],
            grain: 0.0,
            shadow: Rgb::new(0.0, 0.0, 0.0),
        };
        let mut bmp = Bitmap::new(20, 100);
        draw_backdrop(&mut bmp, &b, Size::new(20.0, 100.0), 1.0);

        let top = bmp.px(10, 0);
        assert!(top[0] > 250 && top[2] < 5, "top should be red: {:?}", top);

        let bottom = bmp.px(10, 99);
        assert!(bottom[2] > 250 && bottom[0] < 5, "bottom should be blue: {:?}", bottom);

        let mid = bmp.px(10, 50);
        assert!((mid[0] as i32 - 127).abs() <= 3, "mid red: {:?}", mid);
        assert!((mid[2] as i32 - 127).abs() <= 3, "mid blue: {:?}", mid);
    }

    #[test]
    fn glow_lightens_centre_and_fades_to_edge() {
        let b = Backdrop {
            from: Point::new(0.0, 0.0),
            to: Point::new(1.0, 1.0),
            stops: vec![
                Stop { color: Rgb::new(0.0, 0.0, 0.0), at: 0.0 },
                Stop { color: Rgb::new(0.0, 0.0, 0.0), at: 1.0 },
            ],
            glows: vec![Glow {
                x: 0.5,
                y: 0.5,
                radius: 0.4,
                color: Rgb::new(1.0, 1.0, 1.0),
                alpha: 0.8,
            }],
            grain: 0.0,
            shadow: Rgb::new(0.0, 0.0, 0.0),
        };
        let mut bmp = Bitmap::new(100, 100);
        draw_backdrop(&mut bmp, &b, Size::new(100.0, 100.0), 1.0);

        let center = bmp.px(50, 50);
        assert!(center[0] > 190, "center should be lightened by glow: {:?}", center);

        let corner = bmp.px(0, 0);
        assert_eq!(corner, [0, 0, 0, 255], "corner outside glow radius stays black");
    }

    fn local_noise(bmp: &Bitmap, x0: usize, y0: usize, n: usize) -> f64 {
        let mut diffs = Vec::new();
        for y in y0..(y0 + n) {
            for x in x0..(x0 + n - 1) {
                let p1 = bmp.px(x + 1, y);
                let p0 = bmp.px(x, y);
                diffs.push(p1[1] as f64 - p0[1] as f64);
            }
        }
        let mean = diffs.iter().sum::<f64>() / diffs.len() as f64;
        let var = diffs.iter().map(|d| (d - mean) * (d - mean)).sum::<f64>() / diffs.len() as f64;
        var.sqrt()
    }

    fn mean_luma(bmp: &Bitmap, x0: usize, y0: usize, w: usize, h: usize) -> f64 {
        let mut sum = 0.0;
        let mut count = 0.0;
        for y in y0..(y0 + h) {
            for x in x0..(x0 + w) {
                let p = bmp.px(x, y);
                sum += (p[0] as f64 + p[1] as f64 + p[2] as f64) / 3.0;
                count += 1.0;
            }
        }
        sum / count
    }

    #[test]
    fn grain_adds_texture_and_keeps_mean_lightness() {
        let graphite = Preset::Graphite.backdrop();
        let mut bare = graphite.clone();
        bare.grain = 0.0;

        let with_grain = swatch(&graphite, 120, 80);
        let without_grain = swatch(&bare, 120, 80);

        let a = local_noise(&with_grain, 40, 30, 16);
        let b = local_noise(&without_grain, 40, 30, 16);

        assert!(a > b * 3.0 && a > 2.5, "grain adds texture: with {} without {}", a, b);
        assert!(a < 8.0, "grain stays fine (< 8 levels): {}", a);

        let m_with = mean_luma(&with_grain, 40, 30, 16, 16);
        let m_without = mean_luma(&without_grain, 40, 30, 16, 16);
        assert!((m_with - m_without).abs() < 1.0, "mean lightness shifted by less than 1 level: {} vs {}", m_with, m_without);
    }

    #[test]
    fn flat_colour_with_grain_zero_has_no_noise() {
        let flat = Backdrop {
            from: Point::new(0.5, 0.0),
            to: Point::new(0.5, 1.0),
            stops: vec![
                Stop { color: Rgb::new(0.4, 0.4, 0.4), at: 0.0 },
                Stop { color: Rgb::new(0.4, 0.4, 0.4), at: 1.0 },
            ],
            glows: vec![],
            grain: 0.0,
            shadow: Rgb::new(0.0, 0.0, 0.0),
        };
        let s = swatch(&flat, 100, 100);
        assert_eq!(local_noise(&s, 2, 2, 16), 0.0);
        assert_eq!(s.px(10, 10), [102, 102, 102, 255]);
    }

    #[test]
    fn same_input_gives_identical_bytes() {
        let b = Preset::Midnight.backdrop();
        let s1 = swatch(&b, 64, 48);
        let s2 = swatch(&b, 64, 48);
        assert_eq!(s1.data, s2.data);
    }

    #[test]
    fn grain_skips_non_opaque_pixels() {
        let mut bmp = Bitmap::filled(50, 50, [100, 100, 100, 128]);
        let before = bmp.data.clone();
        add_grain(&mut bmp, 1.0);
        assert_eq!(bmp.data, before);
    }

    #[test]
    fn cover_fills_edge_to_edge_and_is_centred() {
        let wide = Bitmap::filled(400, 100, [0, 240, 0, 255]);
        let mut target = Bitmap::new(200, 100);
        draw_cover(&mut target, &wide);

        let corner = target.px(1, 1);
        let edge = target.px(198, 98);
        assert!(corner[1] > 200 && corner[0] < 40, "corner is green: {:?}", corner);
        assert!(edge[1] > 200 && edge[0] < 40, "edge is green: {:?}", edge);

        // Two stripes: red top half, blue bottom half
        let mut two = Bitmap::new(100, 100);
        for y in 0..50 {
            for x in 0..100 {
                two.set_px(x, y, [255, 0, 0, 255]);
            }
        }
        for y in 50..100 {
            for x in 0..100 {
                two.set_px(x, y, [0, 0, 255, 255]);
            }
        }

        let mut covered = Bitmap::new(100, 100);
        draw_cover(&mut covered, &two);
        let top = covered.px(2, 2);
        let bottom = covered.px(2, 97);
        assert!(top[0] > 200 && top[2] < 60, "top is red: {:?}", top);
        assert!(bottom[2] > 200 && bottom[0] < 60, "bottom is blue: {:?}", bottom);
    }

    #[test]
    fn is_light_picture_dark_and_pale() {
        let dark = Bitmap::filled(30, 30, [13, 13, 13, 255]);
        let pale = Bitmap::filled(30, 30, [242, 242, 242, 255]);
        assert!(!is_light_picture(&dark));
        assert!(is_light_picture(&pale));

        let empty = Bitmap { width: 0, height: 0, data: vec![] };
        assert!(is_light_picture(&empty));
    }

    #[test]
    fn swatch_picture_matches_cover() {
        let img = Bitmap::filled(50, 50, [10, 20, 30, 255]);
        let s = swatch_picture(&img, 100, 80);
        assert_eq!(s.width, 100);
        assert_eq!(s.height, 80);
        assert_eq!(s.px(50, 40), [10, 20, 30, 255]);
    }
}
