//! The one pixel buffer the image modules share (`image_import`, `background_library`, `render*`).
//!
//! RGBA, 8 bits per channel, **premultiplied alpha**, row-major, origin at the top left, no row padding
//! (`data.len() == width * height * 4`). That is what Core Graphics' `premultipliedLast` gave the Swift renderer, so the
//! drawing code ports without a conversion step. Colours are sRGB. PNG files hold straight alpha: `from_png` premultiplies and
//! `to_png` un-premultiplies.

use image::{ImageEncoder, RgbaImage};

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Bitmap {
    pub width: usize,
    pub height: usize,
    pub data: Vec<u8>,
}

impl Bitmap {
    /// Fully transparent. Width and height are at least 1.
    pub fn new(width: usize, height: usize) -> Bitmap {
        let (width, height) = (width.max(1), height.max(1));
        Bitmap { width, height, data: vec![0; width * height * 4] }
    }

    /// One premultiplied RGBA colour everywhere.
    pub fn filled(width: usize, height: usize, rgba: [u8; 4]) -> Bitmap {
        let mut b = Bitmap::new(width, height);
        for i in 0..b.data.len() {
            b.data[i] = rgba[i % 4];
        }
        b
    }

    pub fn px(&self, x: usize, y: usize) -> [u8; 4] {
        let i = (y * self.width + x) * 4;
        [self.data[i], self.data[i + 1], self.data[i + 2], self.data[i + 3]]
    }

    pub fn set_px(&mut self, x: usize, y: usize, rgba: [u8; 4]) {
        let i = (y * self.width + x) * 4;
        self.data[i..i + 4].copy_from_slice(&rgba);
    }

    /// Straight-alpha RGBA8 (what the `image` crate holds) to a premultiplied bitmap.
    pub fn from_rgba_image(img: &RgbaImage) -> Bitmap {
        let (w, h) = (img.width() as usize, img.height() as usize);
        let mut data = Vec::with_capacity(w * h * 4);
        for p in img.pixels() {
            let a = p.0[3] as u32;
            data.extend(p.0[..3].iter().map(|&c| ((c as u32 * a + 127) / 255) as u8));
            data.push(a as u8);
        }
        Bitmap { width: w, height: h, data }
    }

    /// Decodes any format the crate was built with, frame 0. None when it is not a whole image.
    pub fn from_png(bytes: &[u8]) -> Option<Bitmap> {
        let img = image::load_from_memory(bytes).ok()?;
        let rgba = img.to_rgba8();
        if rgba.width() == 0 || rgba.height() == 0 {
            return None;
        }
        Some(Bitmap::from_rgba_image(&rgba))
    }

    /// Un-premultiplies and writes a PNG (8-bit RGBA). None when the encoder fails.
    pub fn to_png(&self) -> Option<Vec<u8>> {
        let mut straight = Vec::with_capacity(self.data.len());
        for i in (0..self.data.len()).step_by(4) {
            let p = &self.data[i..i + 4];
            let a = p[3] as u32;
            if a == 0 {
                straight.extend_from_slice(&[0, 0, 0, 0]);
            } else {
                straight.extend(p[..3].iter().map(|&c| ((c as u32 * 255 + a / 2) / a).min(255) as u8));
                straight.push(a as u8);
            }
        }
        let mut out = Vec::new();
        image::codecs::png::PngEncoder::new(&mut out)
            .write_image(&straight, self.width as u32, self.height as u32, image::ExtendedColorType::Rgba8)
            .ok()?;
        Some(out)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn png_round_trip_keeps_opaque_pixels() {
        let b = Bitmap::filled(3, 2, [10, 200, 30, 255]);
        let back = Bitmap::from_png(&b.to_png().unwrap()).unwrap();
        assert_eq!(back, b);
    }

    #[test]
    fn transparent_pixels_stay_transparent() {
        let b = Bitmap::new(2, 2);
        let back = Bitmap::from_png(&b.to_png().unwrap()).unwrap();
        assert_eq!(back.px(1, 1), [0, 0, 0, 0]);
    }

    #[test]
    fn not_an_image_is_none() {
        assert!(Bitmap::from_png(b"not an image").is_none());
    }
}
