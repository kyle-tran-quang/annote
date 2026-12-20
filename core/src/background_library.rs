//! Port of `BackgroundLibrary.swift`. The pictures a person added as picture editor backgrounds. Plain files, like everything else here.
//!
//! They live in `Custom backgrounds/` inside the save folder, next to the projects, so they travel with the log and follow a changed save
//! folder. The vault does not read the folder as a project: a project is a folder with a `project.json`, and this has none. The name has
//! a space in it on purpose, so no project folder can have this name.
//!
//! A file is named `bg-<8 hex>.png` and nothing else is ever read or written. The name is the only thing stored in a saved look, so a
//! hand edited default can never point outside this folder. Every added picture is converted to PNG on the way in, and a very large one
//! is brought down to `MAX_SIDE`.

use crate::image_import;
use crate::vault;
use image::imageops::FilterType;
use std::collections::hash_map::RandomState;
use std::hash::{BuildHasher, Hasher};
use std::io;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

pub const FOLDER_NAME: &str = "Custom backgrounds";
/// A picture used as a backdrop is never drawn wider than this.
pub const MAX_SIDE: u32 = 3000;
/// The tile in the grid.
pub const TILE_PIXELS: u32 = 240;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum AddError {
    NotAnImage,
    CannotWrite,
}

#[derive(Clone, Debug)]
pub struct BackgroundLibrary {
    pub folder: PathBuf,
}

impl BackgroundLibrary {
    pub fn new(folder: PathBuf) -> BackgroundLibrary {
        BackgroundLibrary { folder }
    }

    /// `<root>/Custom backgrounds`.
    pub fn folder_in(root: &Path) -> PathBuf {
        root.join(FOLDER_NAME)
    }

    /// `bg-` and eight lower case hex digits, then `.png`. Same rule as `vault::is_background_name`.
    pub fn is_valid(name: &str) -> bool {
        vault::is_background_name(name)
    }

    /// The file for a name, or None when the name is not one of ours or the file is gone.
    pub fn path_for(&self, name: &str) -> Option<PathBuf> {
        if !Self::is_valid(name) {
            return None;
        }
        let p = self.folder.join(name);
        p.exists().then_some(p)
    }

    /// Every added picture, oldest first (creation time, then name).
    pub fn names(&self) -> Vec<String> {
        let Ok(entries) = std::fs::read_dir(&self.folder) else { return vec![] };
        let mut found: Vec<(Option<SystemTime>, String)> = entries
            .filter_map(|e| e.ok())
            .filter_map(|e| {
                let name = e.file_name().into_string().ok()?;
                if !Self::is_valid(&name) {
                    return None;
                }
                let meta = e.metadata().ok();
                // Where the OS has no creation time the modified time stands in.
                let when = meta.and_then(|m| m.created().or_else(|_| m.modified()).ok());
                Some((when, name))
            })
            .collect();
        found.sort();
        found.into_iter().map(|(_, n)| n).collect()
    }

    /// Reads `path` as an image, shrinks it to `MAX_SIDE`, writes a new file and returns its name. The same picture twice is one file.
    pub fn add_from_file(&self, path: &Path) -> Result<String, AddError> {
        let png = Self::normalised(path).ok_or(AddError::NotAnImage)?;
        self.add_png(&png)
    }

    /// As `add_from_file` for PNG bytes that are already normalised.
    pub fn add_png(&self, png: &[u8]) -> Result<String, AddError> {
        for existing in self.names() {
            if std::fs::read(self.folder.join(&existing)).is_ok_and(|d| d == png) {
                return Ok(existing);
            }
        }
        std::fs::create_dir_all(&self.folder).map_err(|_| AddError::CannotWrite)?;
        let mut name = new_name();
        while self.folder.join(&name).exists() {
            name = new_name();
        }
        let target = self.folder.join(&name);
        // Written next to the target under a name this library never reads, then renamed, so a reader never sees half a file.
        let temp = self.folder.join(format!(".{name}.tmp"));
        let written = std::fs::write(&temp, png).and_then(|_| std::fs::rename(&temp, &target));
        if written.is_err() {
            let _ = std::fs::remove_file(&temp);
            return Err(AddError::CannotWrite);
        }
        Ok(name)
    }

    /// Deletes one added picture through `trash` (the Recycle Bin in the app). False when the name is not ours or the file is gone.
    pub fn remove(&self, name: &str, trash: impl FnOnce(&Path) -> io::Result<()>) -> bool {
        match self.path_for(name) {
            Some(p) => trash(&p).is_ok(),
            None => false,
        }
    }

    /// PNG bytes for a picture file: whole image, frame 0, upright, long side brought down to `MAX_SIDE`, never enlarged.
    pub fn normalised(path: &Path) -> Option<Vec<u8>> {
        if !std::fs::metadata(path).ok()?.is_file() {
            return None;
        }
        let data = std::fs::read(path).ok()?;
        let (image, _) = image_import::decode_upright(&data)?;
        let image = if image.width().max(image.height()) > MAX_SIDE {
            image.resize(MAX_SIDE, MAX_SIDE, FilterType::Lanczos3)
        } else {
            image
        };
        image_import::encode_png(image)
    }
}

/// `bg-` and eight lower case hex digits, then `.png`. There is no random number crate, so the digits come from the standard
/// library's randomly keyed hasher mixed with the clock, the process and a counter.
fn new_name() -> String {
    static COUNTER: AtomicU64 = AtomicU64::new(0);
    let mut h = RandomState::new().build_hasher();
    h.write_u128(SystemTime::now().duration_since(UNIX_EPOCH).unwrap_or(Duration::ZERO).as_nanos());
    h.write_u32(std::process::id());
    h.write_u64(COUNTER.fetch_add(1, Ordering::Relaxed));
    format!("bg-{:08x}.png", h.finish() as u32)
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::{DynamicImage, ImageFormat, Rgb, RgbImage, Rgba, RgbaImage};
    use std::fs;
    use std::io::Cursor;
    use std::thread::sleep;

    /// A unique folder in the temp dir, removed when dropped.
    struct TempDir(PathBuf);
    impl TempDir {
        fn new(label: &str) -> TempDir {
            static N: AtomicU64 = AtomicU64::new(0);
            let p = std::env::temp_dir().join(format!("annote-bg-{}-{}-{}", label, std::process::id(), N.fetch_add(1, Ordering::SeqCst)));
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

    fn solid(w: u32, h: u32, rgb: [u8; 3]) -> DynamicImage {
        DynamicImage::ImageRgb8(RgbImage::from_pixel(w, h, Rgb(rgb)))
    }

    fn size_of_file(p: &Path) -> (u32, u32) {
        let img = image::load_from_memory_with_format(&fs::read(p).unwrap(), ImageFormat::Png).unwrap();
        (img.width(), img.height())
    }

    fn library(d: &TempDir) -> BackgroundLibrary {
        BackgroundLibrary::new(BackgroundLibrary::folder_in(&d.0))
    }

    #[test]
    fn folder_name_has_a_space_and_capitals() {
        assert!(FOLDER_NAME.contains(' ') && FOLDER_NAME.chars().any(|c| c.is_uppercase()));
        assert_eq!(BackgroundLibrary::folder_in(Path::new("/x")), Path::new("/x").join("Custom backgrounds"));
        assert_eq!((MAX_SIDE, TILE_PIXELS), (3000, 240));
    }

    #[test]
    fn valid_and_invalid_names() {
        for good in ["bg-0a1b2c3d.png", "bg-ffffffff.png", "bg-00000000.png"] {
            assert!(BackgroundLibrary::is_valid(good), "{good}");
        }
        for bad in [
            "bg-0a1b2c3d.jpg", "bg-0A1B2C3D.png", "bg-0a1b2c3.png", "bg-0a1b2c3d4.png", "bg-0a1b2c3g.png", "../bg-0a1b2c3d.png",
            "x/bg-0a1b2c3d.png", "bg-0a1b2c3d.png ", ".png", "", "bg-.png", "bg-0a1b2c3d", "../x.png",
        ] {
            assert!(!BackgroundLibrary::is_valid(bad), "{bad:?}");
        }
    }

    #[test]
    fn looking_makes_no_folder_and_bad_names_have_no_path() {
        let d = TempDir::new("look");
        let lib = library(&d);
        assert!(lib.names().is_empty());
        assert!(!lib.folder.exists());
        assert_eq!(lib.path_for("bg-0a1b2c3d.png"), None);
        for bad in ["../x.png", "bg-0A1B2C3D.png", "bg-0a1b2c3.png", "holiday.png"] {
            assert_eq!(lib.path_for(bad), None, "{bad}");
        }
    }

    #[test]
    fn add_copies_dedupes_and_leaves_the_original() {
        let d = TempDir::new("add");
        let lib = library(&d);
        let src = d.file("picked.png");
        fs::write(&src, encode(&solid(800, 500, [200, 80, 50]), ImageFormat::Png)).unwrap();
        let before = fs::read(&src).unwrap();
        let name = lib.add_from_file(&src).unwrap();
        assert!(BackgroundLibrary::is_valid(&name));
        let p = lib.path_for(&name).expect("file for the name");
        assert!(fs::read(&p).unwrap().starts_with(&[0x89, 0x50, 0x4E, 0x47]));
        assert_eq!(fs::read(&src).unwrap(), before);
        assert_eq!(lib.names(), vec![name.clone()]);
        // the same picture twice is one file
        assert_eq!(lib.add_from_file(&src).unwrap(), name);
        assert_eq!(lib.names().len(), 1);
        // a small picture is not enlarged
        assert_eq!(size_of_file(&p), (800, 500));
        // no half-written files are left behind
        assert_eq!(fs::read_dir(&lib.folder).unwrap().count(), 1);
    }

    #[test]
    fn judged_by_content_not_by_extension() {
        let d = TempDir::new("content");
        let lib = library(&d);
        let jpg = d.file("photo.png");
        fs::write(&jpg, encode(&solid(300, 200, [50, 120, 180]), ImageFormat::Jpeg)).unwrap();
        let n = lib.add_from_file(&jpg).unwrap();
        assert_eq!(size_of_file(&lib.path_for(&n).unwrap()), (300, 200));
        for (file, format, shade) in [("a.tif", ImageFormat::Tiff, 99), ("b.gif", ImageFormat::Gif, 150), ("c.bmp", ImageFormat::Bmp, 200)] {
            let p = d.file(file);
            fs::write(&p, encode(&DynamicImage::ImageRgba8(RgbaImage::from_pixel(40, 30, Rgba([9, shade, 199, 255]))), format)).unwrap();
            let n = lib.add_from_file(&p).unwrap_or_else(|_| panic!("{file} refused"));
            assert_eq!(size_of_file(&lib.path_for(&n).unwrap()), (40, 30), "{file}");
        }
        assert_eq!(lib.names().len(), 4);
    }

    #[test]
    fn refusals_add_nothing() {
        let d = TempDir::new("refuse");
        let lib = library(&d);
        let text = d.file("notes.png");
        fs::write(&text, "not a picture").unwrap();
        assert_eq!(lib.add_from_file(&text), Err(AddError::NotAnImage));
        assert_eq!(lib.add_from_file(&d.0), Err(AddError::NotAnImage));
        assert_eq!(lib.add_from_file(&d.file("gone.png")), Err(AddError::NotAnImage));
        let png = encode(&DynamicImage::ImageRgb8(RgbImage::from_fn(64, 64, |x, y| Rgb([(x * 4) as u8, (y * 4) as u8, (x * y) as u8]))), ImageFormat::Png);
        let cut_png = d.file("cut.png");
        fs::write(&cut_png, &png[..png.len() - 20]).unwrap();
        assert_eq!(lib.add_from_file(&cut_png), Err(AddError::NotAnImage));
        let jpg = encode(&DynamicImage::ImageRgb8(RgbImage::from_fn(96, 96, |x, y| Rgb([(x * 7) as u8 ^ y as u8, (y * 3) as u8, (x ^ y) as u8]))), ImageFormat::Jpeg);
        let cut_jpg = d.file("cut.jpg");
        fs::write(&cut_jpg, &jpg[..jpg.len() / 2]).unwrap();
        assert_eq!(lib.add_from_file(&cut_jpg), Err(AddError::NotAnImage));
        assert!(lib.names().is_empty());
        assert!(!lib.folder.exists(), "the folder is made on the first add only");
    }

    #[test]
    fn a_blocked_folder_is_cannot_write() {
        let d = TempDir::new("blocked");
        fs::write(d.file("Custom backgrounds"), "a file where the folder should be").unwrap();
        let lib = library(&d);
        let png = encode(&solid(4, 4, [1, 2, 3]), ImageFormat::Png);
        assert_eq!(lib.add_png(&png), Err(AddError::CannotWrite));
    }

    #[test]
    fn a_large_picture_is_brought_down_in_proportion() {
        let d = TempDir::new("big");
        let lib = library(&d);
        let big = d.file("big.png");
        fs::write(&big, encode(&solid(6000, 1000, [20, 20, 20]), ImageFormat::Png)).unwrap();
        let n = lib.add_from_file(&big).unwrap();
        assert_eq!(size_of_file(&lib.path_for(&n).unwrap()), (3000, 500));
        let tall = d.file("tall.png");
        fs::write(&tall, encode(&solid(1000, 4500, [20, 40, 20]), ImageFormat::Png)).unwrap();
        let n = lib.add_from_file(&tall).unwrap();
        assert_eq!(size_of_file(&lib.path_for(&n).unwrap()), (667, 3000));
        // exactly at the limit is not touched
        let edge = d.file("edge.png");
        fs::write(&edge, encode(&solid(3000, 10, [1, 1, 1]), ImageFormat::Png)).unwrap();
        let n = lib.add_from_file(&edge).unwrap();
        assert_eq!(size_of_file(&lib.path_for(&n).unwrap()), (3000, 10));
    }

    #[test]
    fn transparency_is_kept() {
        let d = TempDir::new("alpha");
        let mut img = RgbaImage::from_pixel(20, 20, Rgba([255, 0, 0, 255]));
        img.put_pixel(3, 3, Rgba([0, 0, 255, 0]));
        let src = d.file("a.tif");
        fs::write(&src, encode(&DynamicImage::ImageRgba8(img), ImageFormat::Tiff)).unwrap();
        let out = image::load_from_memory(&BackgroundLibrary::normalised(&src).unwrap()).unwrap().to_rgba8();
        assert_eq!(out.get_pixel(3, 3).0[3], 0);
        assert_eq!(out.get_pixel(10, 10).0[3], 255);
    }

    #[test]
    fn names_are_oldest_first() {
        let d = TempDir::new("order");
        let lib = library(&d);
        fs::create_dir_all(&lib.folder).unwrap();
        // created in an order that is not the order of the names
        for n in ["bg-00000002.png", "bg-00000003.png", "bg-00000001.png"] {
            fs::write(lib.folder.join(n), n).unwrap();
            sleep(Duration::from_millis(30));
        }
        assert_eq!(lib.names(), vec!["bg-00000002.png", "bg-00000003.png", "bg-00000001.png"]);
        // pictures added through the library land at the end
        let added = lib.add_png(&encode(&solid(4, 4, [1, 2, 3]), ImageFormat::Png)).unwrap();
        assert_eq!(lib.names().last(), Some(&added));
    }

    #[test]
    fn files_the_app_did_not_make_are_not_listed() {
        let d = TempDir::new("stray");
        let lib = library(&d);
        let n = lib.add_png(&encode(&solid(4, 4, [1, 2, 3]), ImageFormat::Png)).unwrap();
        fs::write(lib.folder.join("readme.txt"), "x").unwrap();
        fs::write(lib.folder.join("holiday.png"), encode(&solid(10, 10, [255, 255, 255]), ImageFormat::Png)).unwrap();
        fs::write(lib.folder.join("bg-ABCDEF12.png"), "x").unwrap();
        assert_eq!(lib.names(), vec![n]);
    }

    #[test]
    fn new_names_are_valid_and_vary() {
        let names: std::collections::HashSet<String> = (0..50).map(|_| new_name()).collect();
        assert!(names.iter().all(|n| BackgroundLibrary::is_valid(n)));
        assert!(names.len() > 40);
    }

    #[test]
    fn remove_only_trashes_valid_existing_names() {
        let d = TempDir::new("remove");
        let lib = library(&d);
        let src = d.file("picked.png");
        fs::write(&src, encode(&solid(30, 20, [9, 9, 9]), ImageFormat::Png)).unwrap();
        let name = lib.add_from_file(&src).unwrap();
        let other = lib.add_png(&encode(&solid(8, 8, [1, 1, 1]), ImageFormat::Png)).unwrap();
        let mut trashed: Vec<PathBuf> = vec![];
        assert!(lib.remove(&name, |p| {
            trashed.push(p.to_path_buf());
            fs::remove_file(p)
        }));
        assert_eq!(trashed, vec![lib.folder.join(&name)]);
        assert_eq!(lib.names(), vec![other.clone()]);
        // the same one again does nothing
        assert!(!lib.remove(&name, |p| {
            trashed.push(p.to_path_buf());
            Ok(())
        }));
        for evil in ["../picked.png", "picked.png", "bg-0a1b2c3d.png"] {
            assert!(!lib.remove(evil, |p| {
                trashed.push(p.to_path_buf());
                Ok(())
            }));
        }
        assert_eq!(trashed.len(), 1);
        assert!(src.exists());
        // a trash that fails leaves the file where it is
        assert!(!lib.remove(&other, |_| Err(io::Error::new(io::ErrorKind::PermissionDenied, "no"))));
        assert!(lib.path_for(&other).is_some());
    }
}
