//! The Rust renderer against real Mac output (`core/fixtures/render/`, written by `scripts/fixtures.sh` from the real `PictureRenderer`).
//!
//! The sizes must match exactly. The pixels cannot: Core Graphics and this renderer rasterise differently (anti-aliasing, gradient and blur
//! maths), so the picture is compared with a tolerance. The grain is not: it is an integer hash, and `grain.json` is matched bit for bit.
//! Run with `--nocapture` to see the table. `ANNOTE_WRITE_RESULTS=1` also rewrites `core/fixtures/render/RESULTS.md`.

use crate::bitmap::Bitmap;
use crate::geometry::Size;
use crate::picture::{PictureBackground, PictureSize, PictureStyle, Preset, Rgb};
use crate::render::render;
use crate::render_backdrop::add_grain;
use serde_json::Value;
use std::fs;
use std::path::PathBuf;

fn dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("fixtures/render")
}

fn read_json(name: &str) -> Value {
    let text = fs::read_to_string(dir().join(name)).unwrap_or_else(|e| panic!("{name}: {e}"));
    serde_json::from_str(&text).unwrap_or_else(|e| panic!("{name}: {e}"))
}

fn load(path: &str) -> Bitmap {
    let bytes = fs::read(dir().join(path)).unwrap_or_else(|e| panic!("{path}: {e}"));
    Bitmap::from_png(&bytes).unwrap_or_else(|| panic!("{path}: not a PNG"))
}

fn num(v: &Value) -> f64 {
    v.as_f64().expect("a number")
}

fn style_from(j: &Value) -> PictureStyle {
    let b = &j["background"];
    let background = match b["kind"].as_str().expect("background kind") {
        "preset" => PictureBackground::Preset(
            Preset::from_raw(b["preset"].as_str().unwrap()).expect("a known preset"),
        ),
        "color" => PictureBackground::Color(Rgb::new(num(&b["r"]), num(&b["g"]), num(&b["b"]))),
        "image" => PictureBackground::Image(b["name"].as_str().unwrap().to_string()),
        k => panic!("unknown background kind {k}"),
    };
    PictureStyle {
        background,
        padding: num(&j["padding"]),
        corners: num(&j["corners"]),
        shadow: num(&j["shadow"]),
        softness: num(&j["softness"]),
        distance: num(&j["distance"]),
        size: PictureSize::from_raw(j["size"].as_str().unwrap()).expect("a known size"),
        custom_width: j["custom_width"].as_i64().unwrap(),
        custom_height: j["custom_height"].as_i64().unwrap(),
    }
}

/// Mean absolute difference per channel (all four, premultiplied, 0 to 255) and the share of pixels where any channel differs by more than `LEVELS`.
const LEVELS: i32 = 24;
#[allow(clippy::needless_range_loop, clippy::chunks_exact_to_as_chunks)]
fn compare(a: &Bitmap, b: &Bitmap) -> (f64, f64) {
    assert_eq!((a.width, a.height), (b.width, b.height));
    let mut sum = 0u64;
    let mut over = 0usize;
    for (pa, pb) in a.data.chunks_exact(4).zip(b.data.chunks_exact(4)) {
        let mut worst = 0;
        for c in 0..4 {
            let d = (i32::from(pa[c]) - i32::from(pb[c])).abs();
            sum += d as u64;
            worst = worst.max(d);
        }
        if worst > LEVELS {
            over += 1;
        }
    }
    let px = (a.width * a.height) as f64;
    (sum as f64 / (px * 4.0), over as f64 / px)
}

/// Which family a case is in. The limit is per family, so a regression in one cannot hide behind a loose limit made for another.
fn class(name: &str) -> &'static str {
    if name.starts_with("preset-") || name == "colour" {
        "backdrop"
    } else if name.starts_with("size-") || name.starts_with("padding-") {
        "layout"
    } else if name.starts_with("shadow-") {
        "shadow"
    } else if name.starts_with("scale-")
        || name.starts_with("preview-")
        || name.starts_with("true-size")
    {
        "preview"
    } else if name.starts_with("image-") {
        "image backdrop"
    } else {
        "source"
    }
}

/// (largest mean difference, largest share of pixels over `LEVELS`) for a class. Set from the first measured run (worst mean per class: backdrop
/// 0.18, layout 0.31, shadow 0.29, preview 0.58, source 0.43, image backdrop 0.16; no pixel anywhere differed by more than 24), at about
/// twice the worst value, so a real change in the drawing fails and the last bit of a float does not.
fn limit(class: &str) -> (f64, f64) {
    match class {
        "backdrop" => (0.4, 0.005),
        "layout" => (0.6, 0.005),
        "shadow" => (0.6, 0.005),
        "preview" => (1.2, 0.005),
        "source" => (0.9, 0.005),
        "image backdrop" => (0.4, 0.005),
        other => panic!("no limit for class {other}"),
    }
}

struct Row {
    name: String,
    class: &'static str,
    mean: f64,
    over: f64,
    size: (usize, usize),
}

#[test]
fn render_matches_mac_output() {
    let cases = read_json("cases.json");
    let mut rows: Vec<Row> = vec![];
    let mut failures: Vec<String> = vec![];
    for c in cases["cases"].as_array().expect("cases") {
        let name = c["name"].as_str().unwrap().to_string();
        let style = style_from(&c["style"]);
        let ts = c["true_size"].as_array().unwrap();
        let true_size = Size::new(num(&ts[0]), num(&ts[1]));
        let source = load(&format!("src/{}.png", c["source"].as_str().unwrap()));
        let backdrop = c["backdrop_image"]
            .as_str()
            .map(|n| load(&format!("src/{n}.png")));
        let expected = load(c["output"]["png"].as_str().unwrap());
        let (ew, eh) = (
            c["output"]["width"].as_u64().unwrap() as usize,
            c["output"]["height"].as_u64().unwrap() as usize,
        );
        assert_eq!(
            (expected.width, expected.height),
            (ew, eh),
            "{name}: the fixture PNG does not match its own cases.json"
        );

        let got = render(
            &source,
            true_size,
            &style,
            num(&c["scale"]),
            backdrop.as_ref(),
        )
        .unwrap_or_else(|| panic!("{name}: no bitmap"));
        if (got.width, got.height) != (ew, eh) {
            failures.push(format!(
                "{name}: size {}x{}, Mac {ew}x{eh}",
                got.width, got.height
            ));
            continue;
        }
        let (mean, over) = compare(&got, &expected);
        let class = class(&name);
        let (max_mean, max_over) = limit(class);
        if mean > max_mean || over > max_over {
            failures.push(format!("{name} [{class}]: mean {mean:.2} (limit {max_mean}), over {LEVELS} on {:.2}% (limit {:.2}%)", over * 100.0, max_over * 100.0));
        }
        rows.push(Row {
            name,
            class,
            mean,
            over,
            size: (ew, eh),
        });
    }

    println!(
        "\n{:<26} {:<15} {:>9} {:>10} {:>9}",
        "case", "class", "size", "mean diff", ">24 share"
    );
    for r in &rows {
        println!(
            "{:<26} {:<15} {:>9} {:>10.3} {:>8.2}%",
            r.name,
            r.class,
            format!("{}x{}", r.size.0, r.size.1),
            r.mean,
            r.over * 100.0
        );
    }
    if std::env::var("ANNOTE_WRITE_RESULTS").is_ok() {
        let mut md = String::from(
            "# Render comparison, Rust against Mac\n\nWritten by `ANNOTE_WRITE_RESULTS=1 cargo test -p annote-core --lib tests_render -- --nocapture`. Not generated by `scripts/fixtures.sh`.\n\n\
             Mean diff is the mean absolute difference per channel (red, green, blue, alpha; premultiplied; 0 to 255) over every pixel. Share is the share of pixels where any channel differs by more than 24. \
             Open `out/<case>.png` (Mac) next to a render of the same case to judge a difference by eye.\n\n| case | class | size | mean diff | share over 24 |\n|---|---|---|---|---|\n",
        );
        for r in &rows {
            md.push_str(&format!(
                "| {} | {} | {}x{} | {:.3} | {:.2}% |\n",
                r.name,
                r.class,
                r.size.0,
                r.size.1,
                r.mean,
                r.over * 100.0
            ));
        }
        fs::write(dir().join("RESULTS.md"), md).unwrap();
    }
    assert!(
        failures.is_empty(),
        "render differs from the Mac output:\n{}",
        failures.join("\n")
    );
}

#[test]
fn grain_matches_mac_bit_for_bit() {
    let g = read_json("grain.json");
    let (w, h) = (
        g["width"].as_u64().unwrap() as usize,
        g["height"].as_u64().unwrap() as usize,
    );
    for c in g["cases"].as_array().unwrap() {
        let strength = num(&c["strength"]);
        let mut bmp = Bitmap::filled(w, h, [128, 128, 128, 255]);
        add_grain(&mut bmp, strength);
        for (y, row) in c["rows"].as_array().unwrap().iter().enumerate() {
            for (x, d) in row.as_array().unwrap().iter().enumerate() {
                let want = 128 + d.as_i64().unwrap();
                let px = bmp.px(x, y);
                assert_eq!(
                    [
                        i64::from(px[0]),
                        i64::from(px[1]),
                        i64::from(px[2]),
                        i64::from(px[3])
                    ],
                    [want, want, want, 255],
                    "grain at strength {strength}, x {x}, y {y}"
                );
            }
        }
    }
}
