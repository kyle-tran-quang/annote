//! Item file rules against the fixtures Swift wrote (`core/fixtures/item-file/`).

use crate::item::Item;
use crate::item_file;
use crate::testkit::*;

#[test]
fn encode_is_byte_for_byte() {
    for c in cases("item-file/encode.json") {
        let it = item_from(&c["input"]);
        let want = &c["expected"];
        assert_eq!(item_file::encode(&it), want["text"].as_str().unwrap(), "{}", name(&c));
        assert_eq!(item_file::version_of(&it), want["version"].as_i64().unwrap(), "{} version", name(&c));
    }
}

#[test]
fn encode_matches_the_golden_files() {
    // The same text is also kept as plain .md files, so a person can read them.
    for c in cases("item-file/encode.json") {
        let golden = std::fs::read_to_string(fixtures_dir().join("item-file/encode").join(format!("{}.md", name(&c)))).unwrap();
        assert_eq!(item_file::encode(&item_from(&c["input"])), golden, "{}", name(&c));
    }
}

#[test]
fn decode_reads_what_swift_reads() {
    for c in cases("item-file/decode.json") {
        let i = &c["input"];
        let got = item_file::decode(i["text"].as_str().unwrap(), i["project"].as_str().unwrap_or("p"), i["fileName"].as_str().unwrap_or("f.md"));
        let want = &c["expected"];
        if want.is_null() {
            assert!(got.is_none(), "{} should be skipped", name(&c));
        } else {
            let got: Item = got.unwrap_or_else(|| panic!("{} should be read", name(&c)));
            assert_eq!(&item_to_json(&got), want, "{}", name(&c));
        }
    }
}

#[test]
fn every_encoded_item_reads_back() {
    for c in cases("item-file/roundtrip.json") {
        assert_eq!(c["roundTrips"], true, "{}", name(&c));
    }
    for c in cases("item-file/encode.json") {
        let it = item_from(&c["input"]);
        let back = item_file::decode(&item_file::encode(&it), &it.project, &it.file_name).unwrap();
        assert_eq!(back, it, "{}", name(&c));
    }
}

#[test]
fn version_follows_star_and_edit() {
    for c in cases("item-file/version.json") {
        let mut it = crate::item::Item::new(1, crate::item::Kind::Note, "T", 0);
        it.starred = c["input"]["starred"].as_bool().unwrap();
        if c["input"]["edited"].as_bool().unwrap() {
            it.edited = Some("images/1-edit-0a1b2c3d.png".into());
        }
        assert_eq!(item_file::version_of(&it), c["expected"].as_i64().unwrap(), "{}", name(&c));
    }
}
