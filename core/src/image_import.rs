//! Port of `ImageImport.swift`. Turns a file the user chose or dropped into PNG bytes for an Image item. Pure: never writes to the source file.
//! Judged by content and never by file extension, so a PNG named .jpg is accepted and a text file named .png is refused.

use image::{DynamicImage, ImageDecoder, ImageFormat, ImageReader, Limits};
use std::io::Cursor;
use std::path::Path;

const PNG_SIGNATURE: [u8; 8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

/// A decoded picture is never allowed more than this much memory. A header that claims 60000 x 60000 pixels is refused before any decoding.
const MAX_DECODE_BYTES: u64 = 1024 * 1024 * 1024;

/// PNG bytes for a file that holds a whole image, or None. Never writes to or moves `path`.
pub fn png_from_file(path: &Path) -> Option<Vec<u8>> {
    if !std::fs::metadata(path).ok()?.is_file() {
        return None;
    }
    png_from_bytes(&std::fs::read(path).ok()?)
}

/// PNG bytes for image data that holds a whole image, or None.
pub fn png_from_bytes(data: &[u8]) -> Option<Vec<u8>> {
    let (image, format) = decode_upright(data)?;
    // A whole PNG is passed on byte for byte (bytes may follow its IEND chunk).
    if format == ImageFormat::Png {
        return Some(data.to_vec());
    }
    encode_png(image)
}

/// Walks the PNG chunks. True when it reaches IEND with every chunk inside the data.
pub fn has_iend(data: &[u8]) -> bool {
    if data.len() < 20 || data[..8] != PNG_SIGNATURE {
        return false;
    }
    let mut i = 8usize;
    while i + 12 <= data.len() {
        let len = u32::from_be_bytes([data[i], data[i + 1], data[i + 2], data[i + 3]]) as usize;
        if i + 12 + len > data.len() {
            return false;
        }
        if &data[i + 4..i + 8] == b"IEND" {
            return true;
        }
        i += 12 + len;
    }
    false
}

/// The file name without its extension, for the item's title. An empty result is "Image".
pub fn title_for_file_name(name: &str) -> String {
    const KNOWN: [&str; 10] = ["png", "jpg", "jpeg", "gif", "tiff", "tif", "bmp", "heic", "heif", "webp"];
    let base_start = name.rfind('/').map_or(0, |i| i + 1);
    let stem = match name.rfind('.') {
        // A dot at the start of the last component is a hidden file's name, not an extension. A dot at the very end has no extension.
        Some(dot) if dot > base_start && dot + 1 < name.len() => &name[..dot],
        _ => name,
    };
    let mut t = stem.trim();
    if let Some(rest) = t.strip_prefix('.') {
        if !rest.contains('.') && KNOWN.contains(&rest.to_ascii_lowercase().as_str()) {
            t = "";
        }
    }
    if t.is_empty() {
        "Image".to_string()
    } else {
        t.to_string()
    }
}

/// Frame 0 of a whole image, upright (EXIF orientation applied), and the format it was read as. None for anything that is not a whole
/// image: empty data, a format that is not supported, a damaged or cut-off file, a PNG without its IEND chunk, a zero size picture.
pub(crate) fn decode_upright(data: &[u8]) -> Option<(DynamicImage, ImageFormat)> {
    if data.is_empty() {
        return None;
    }
    let format = image::guess_format(data).ok()?;
    // A cut-off PNG decodes with black rows, and the JPEG decoder is forgiving about a missing end, so both must have their end.
    if (format == ImageFormat::Png && !has_iend(data)) || (format == ImageFormat::Jpeg && !has_jpeg_end(data)) {
        return None;
    }
    let mut decoder = ImageReader::with_format(Cursor::new(data), format).into_decoder().ok()?;
    let (w, h) = decoder.dimensions();
    if w == 0 || h == 0 {
        return None;
    }
    let mut limits = Limits::default();
    limits.max_alloc = Some(MAX_DECODE_BYTES);
    limits.reserve(decoder.total_bytes()).ok()?;
    decoder.set_limits(limits).ok()?;
    let orientation = decoder.orientation().ok();
    // Decode the whole image, so a damaged file fails here.
    let mut image = DynamicImage::from_decoder(decoder).ok()?;
    if let Some(o) = orientation {
        image.apply_orientation(o);
    }
    if image.width() == 0 || image.height() == 0 {
        return None;
    }
    Some((image, format))
}

/// Walks the JPEG markers and the scan data. True when it reaches the EOI marker. Bytes may follow it.
fn has_jpeg_end(d: &[u8]) -> bool {
    if d.len() < 4 || d[0] != 0xFF || d[1] != 0xD8 {
        return false;
    }
    let mut i = 2usize;
    loop {
        // A marker is 0xFF and a code. Extra 0xFF bytes in front are fill.
        if i >= d.len() || d[i] != 0xFF {
            return false;
        }
        while i + 1 < d.len() && d[i + 1] == 0xFF {
            i += 1;
        }
        let Some(&code) = d.get(i + 1) else { return false };
        match code {
            0xD9 => return true,
            0x01 | 0xD0..=0xD8 => i += 2,
            0x00 => return false,
            _ => {
                if i + 4 > d.len() {
                    return false;
                }
                let len = usize::from(d[i + 2]) << 8 | usize::from(d[i + 3]);
                if len < 2 || i + 2 + len > d.len() {
                    return false;
                }
                i += 2 + len;
                if code == 0xDA {
                    // Scan data runs to the next marker. 0xFF 0x00 is a stuffed byte and 0xFF 0xD0..0xD7 a restart.
                    while i + 1 < d.len() && !(d[i] == 0xFF && d[i + 1] != 0x00 && !(0xD0..=0xD7).contains(&d[i + 1])) {
                        i += 1;
                    }
                }
            }
        }
    }
}

/// The picture as PNG bytes. Size and transparency are kept.
pub(crate) fn encode_png(image: DynamicImage) -> Option<Vec<u8>> {
    // The PNG encoder has no floating point colour types.
    let image = match image {
        DynamicImage::ImageRgb32F(_) => DynamicImage::ImageRgb16(image.to_rgb16()),
        DynamicImage::ImageRgba32F(_) => DynamicImage::ImageRgba16(image.to_rgba16()),
        other => other,
    };
    let mut out = Cursor::new(Vec::new());
    image.write_to(&mut out, ImageFormat::Png).ok()?;
    Some(out.into_inner())
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::codecs::gif::GifEncoder;
    use image::{Delay, Frame, Rgb, RgbImage, Rgba, RgbaImage};
    use std::fs;
    use std::path::PathBuf;
    use std::sync::atomic::{AtomicUsize, Ordering};

    /// A unique folder in the temp dir, removed when dropped.
    struct TempDir(PathBuf);
    impl TempDir {
        fn new(label: &str) -> TempDir {
            static N: AtomicUsize = AtomicUsize::new(0);
            let p = std::env::temp_dir().join(format!("annote-import-{}-{}-{}", label, std::process::id(), N.fetch_add(1, Ordering::SeqCst)));
            fs::create_dir_all(&p).unwrap();
            TempDir(p)
        }
        fn file(&self, name: &str) -> PathBuf {
            self.0.join(name)
        }
    }
    impl Drop for TempDir {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    fn encode(img: &DynamicImage, format: ImageFormat) -> Vec<u8> {
        let mut c = Cursor::new(Vec::new());
        img.write_to(&mut c, format).unwrap();
        c.into_inner()
    }

    /// Noisy so a cut-off file really loses picture data.
    fn noisy(w: u32, h: u32) -> RgbImage {
        RgbImage::from_fn(w, h, |x, y| {
            let n = x.wrapping_mul(2654435761).wrapping_add(y.wrapping_mul(40503)) >> 7;
            Rgb([(x * 4) as u8 ^ n as u8, (y * 4) as u8, n as u8])
        })
    }

    fn rgba_png(w: u32, h: u32, px: [u8; 4]) -> Vec<u8> {
        encode(&DynamicImage::ImageRgba8(RgbaImage::from_pixel(w, h, Rgba(px))), ImageFormat::Png)
    }

    fn decode_png(bytes: &[u8]) -> DynamicImage {
        assert_eq!(&bytes[..8], &PNG_SIGNATURE);
        image::load_from_memory_with_format(bytes, ImageFormat::Png).unwrap()
    }

    #[test]
    fn whole_png_passes_through_unchanged() {
        let d = TempDir::new("png");
        let bytes = rgba_png(40, 30, [200, 10, 10, 255]);
        fs::write(d.file("a.png"), &bytes).unwrap();
        assert_eq!(png_from_file(&d.file("a.png")), Some(bytes.clone()));
        assert_eq!(png_from_bytes(&bytes), Some(bytes));
    }

    #[test]
    fn png_named_jpg_is_accepted() {
        let d = TempDir::new("pngjpg");
        let bytes = rgba_png(8, 8, [1, 2, 3, 255]);
        fs::write(d.file("really-a-png.jpg"), &bytes).unwrap();
        assert_eq!(png_from_file(&d.file("really-a-png.jpg")), Some(bytes));
    }

    #[test]
    fn png_with_bytes_after_iend_is_whole() {
        let mut bytes = rgba_png(8, 8, [1, 2, 3, 255]);
        bytes.extend(vec![0u8; 5000]);
        assert_eq!(png_from_bytes(&bytes), Some(bytes.clone()));
    }

    #[test]
    fn other_formats_become_png_at_the_same_size() {
        let img = DynamicImage::ImageRgb8(noisy(37, 23));
        let rgba = DynamicImage::ImageRgba8(RgbaImage::from_pixel(37, 23, Rgba([10, 200, 30, 255])));
        for (name, bytes) in [
            ("jpeg", encode(&img, ImageFormat::Jpeg)),
            ("tiff", encode(&img, ImageFormat::Tiff)),
            ("gif", encode(&rgba, ImageFormat::Gif)),
            ("bmp", encode(&img, ImageFormat::Bmp)),
        ] {
            let out = png_from_bytes(&bytes).unwrap_or_else(|| panic!("{name} refused"));
            let back = decode_png(&out);
            assert_eq!((back.width(), back.height()), (37, 23), "{name}");
        }
    }

    #[test]
    fn jpeg_colour_survives() {
        let img = DynamicImage::ImageRgb8(RgbImage::from_pixel(32, 32, Rgb([200, 30, 30])));
        let out = png_from_bytes(&encode(&img, ImageFormat::Jpeg)).unwrap();
        let p = decode_png(&out).to_rgb8().get_pixel(16, 16).0;
        assert!(p[0] > 170 && p[1] < 70 && p[2] < 70, "{p:?}");
    }

    #[test]
    fn transparency_is_kept() {
        let mut img = RgbaImage::from_pixel(20, 20, Rgba([255, 0, 0, 255]));
        img.put_pixel(3, 3, Rgba([0, 0, 255, 0]));
        let tiff = encode(&DynamicImage::ImageRgba8(img.clone()), ImageFormat::Tiff);
        let out = decode_png(&png_from_bytes(&tiff).unwrap()).to_rgba8();
        assert_eq!(out.get_pixel(3, 3).0[3], 0);
        assert_eq!(out.get_pixel(10, 10).0[3], 255);
        // a whole PNG is untouched, so its transparency is too
        let png = encode(&DynamicImage::ImageRgba8(img), ImageFormat::Png);
        assert_eq!(decode_png(&png_from_bytes(&png).unwrap()).to_rgba8().get_pixel(3, 3).0[3], 0);
    }

    #[test]
    fn animated_gif_gives_its_first_picture() {
        let mut out = Vec::new();
        {
            let mut enc = GifEncoder::new(&mut out);
            for px in [[255, 0, 0, 255], [0, 255, 0, 255], [0, 0, 255, 255]] {
                let f = Frame::from_parts(RgbaImage::from_pixel(20, 20, Rgba(px)), 0, 0, Delay::from_numer_denom_ms(100, 1));
                enc.encode_frame(f).unwrap();
            }
        }
        let p = decode_png(&png_from_bytes(&out).unwrap()).to_rgba8().get_pixel(10, 10).0;
        assert!(p[0] > 200 && p[2] < 60, "{p:?}");
    }

    #[test]
    fn refuses_what_is_not_a_whole_image() {
        let d = TempDir::new("refuse");
        fs::write(d.file("text.png"), "this is not a picture").unwrap();
        assert_eq!(png_from_file(&d.file("text.png")), None);
        fs::write(d.file("empty.png"), "").unwrap();
        assert_eq!(png_from_file(&d.file("empty.png")), None);
        assert_eq!(png_from_bytes(&[]), None);
        fs::write(d.file("vector.svg"), "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"/>").unwrap();
        assert_eq!(png_from_file(&d.file("vector.svg")), None);
        fs::write(d.file("doc.pdf"), "%PDF-1.4\n%%EOF\n").unwrap();
        assert_eq!(png_from_file(&d.file("doc.pdf")), None);
        assert_eq!(png_from_file(&d.file("not-there.png")), None);
        fs::create_dir_all(d.file("a-folder.png")).unwrap();
        assert_eq!(png_from_file(&d.file("a-folder.png")), None);
        assert_eq!(png_from_file(d.0.as_path()), None);
    }

    #[test]
    fn refuses_a_png_that_stops_before_its_end() {
        let png = encode(&DynamicImage::ImageRgb8(noisy(64, 64)), ImageFormat::Png);
        assert!(has_iend(&png));
        assert_eq!(png_from_bytes(&png[..png.len() - 20]), None);
        assert_eq!(png_from_bytes(&png[..png.len() / 2]), None);
    }

    #[test]
    fn refuses_a_jpeg_that_stops_half_way() {
        let jpg = encode(&DynamicImage::ImageRgb8(noisy(96, 96)), ImageFormat::Jpeg);
        assert!(png_from_bytes(&jpg).is_some());
        assert_eq!(png_from_bytes(&jpg[..jpg.len() / 2]), None);
        let d = TempDir::new("cutjpg");
        fs::write(d.file("cut.jpg"), &jpg[..jpg.len() / 2]).unwrap();
        assert_eq!(png_from_file(&d.file("cut.jpg")), None);
    }

    #[test]
    fn refuses_a_png_header_that_claims_a_huge_size() {
        let mut png = rgba_png(8, 8, [1, 2, 3, 255]);
        let w = 60000u32.to_be_bytes();
        png[16..20].copy_from_slice(&w);
        png[20..24].copy_from_slice(&w);
        assert_eq!(png_from_bytes(&png), None);
    }

    #[test]
    fn source_file_is_not_changed() {
        let d = TempDir::new("source");
        let jpg = encode(&DynamicImage::ImageRgb8(noisy(30, 30)), ImageFormat::Jpeg);
        fs::write(d.file("shot.jpg"), &jpg).unwrap();
        let _ = png_from_file(&d.file("shot.jpg")).unwrap();
        assert_eq!(fs::read(d.file("shot.jpg")).unwrap(), jpg);
        assert_eq!(fs::read_dir(&d.0).unwrap().count(), 1);
    }

    #[test]
    fn has_iend_walks_the_chunks() {
        let png = rgba_png(4, 4, [0, 0, 0, 255]);
        assert!(has_iend(&png));
        assert!(!has_iend(&png[..png.len() - 1]));
        assert!(!has_iend(&[]));
        assert!(!has_iend(&PNG_SIGNATURE));
        let mut bad = png.clone();
        bad[0] = 0;
        assert!(!has_iend(&bad));
        // 20 bytes is the minimum: signature plus one empty IEND chunk is 20 bytes
        let mut tiny = PNG_SIGNATURE.to_vec();
        tiny.extend([0, 0, 0, 0, b'I', b'E', b'N', b'D', 0xAE, 0x42, 0x60, 0x82]);
        assert_eq!(tiny.len(), 20);
        assert!(has_iend(&tiny));
        // a chunk that claims more than the data holds
        let mut over = PNG_SIGNATURE.to_vec();
        over.extend([0, 0, 1, 0, b'I', b'D', b'A', b'T', 0, 0, 0, 0, 0, 0, 0, 0]);
        assert!(!has_iend(&over));
    }

    #[test]
    fn titles() {
        assert_eq!(title_for_file_name("Mock up v2.final.jpg"), "Mock up v2.final");
        assert_eq!(title_for_file_name(".png"), "Image");
        assert_eq!(title_for_file_name(".JPG"), "Image");
        assert_eq!(title_for_file_name(""), "Image");
        assert_eq!(title_for_file_name("   "), "Image");
        assert_eq!(title_for_file_name("  shot 1 .png"), "shot 1");
        assert_eq!(title_for_file_name("shot"), "shot");
        assert_eq!(title_for_file_name("a.b.c"), "a.b");
        assert_eq!(title_for_file_name("photo.heic"), "photo");
    }
}
