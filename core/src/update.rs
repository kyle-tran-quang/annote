//! Port of the pure rules of `Update.swift` and `UpdateInstall.swift`: version parse and compare, the hosts a download may touch,
//! the place an app may replace itself, and the answer to GitHub's "latest release" JSON. No network and no file calls: the shell
//! fetches the JSON and passes the text in.

use crate::json::{self, Value};
use crate::text;
use std::cmp::Ordering;
use unicode_segmentation::UnicodeSegmentation;

pub const OWNER: &str = "kyle-tran-quang";
pub const REPO: &str = "annote";
pub const RELEASES_PAGE: &str = "https://github.com/kyle-tran-quang/annote/releases";
pub const LATEST_URL: &str = "https://api.github.com/repos/kyle-tran-quang/annote/releases/latest";
pub const APP_NAME: &str = "Annote";
/// A release zip is about 6 MB. Anything past this is refused before it is downloaded.
pub const MAX_BYTES: i64 = 150_000_000;
const HOSTS: [&str; 4] = ["github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com", "github-releases.githubusercontent.com"];

/// A dotted version such as "0.1", "1.2.3" or "v0.2". Anything after a "-" (a pre-release label) is ignored.
/// "0.1" equals "0.1.0", so equality and order ignore trailing zero parts.
#[derive(Debug, Clone)]
pub struct AppVersion {
    pub parts: Vec<i64>,
}

/// Swift `Int(String)` for a decimal text: an optional sign, then ASCII digits only, and it must fit in 64 bits.
fn swift_int(s: &str) -> Option<i64> {
    let (neg, digits) = match s.as_bytes().first()? {
        b'+' => (false, &s[1..]),
        b'-' => (true, &s[1..]),
        _ => (false, s),
    };
    if digits.is_empty() || !digits.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    let text = if neg { format!("-{digits}") } else { digits.to_string() };
    text.parse::<i64>().ok()
}

impl AppVersion {
    pub fn parse(input: &str) -> Option<AppVersion> {
        let mut s = text::trim_ws(input);
        let first = s.graphemes(true).next();
        if first == Some("v") || first == Some("V") {
            s = &s[1..];
        }
        let s = s.split('-').next().unwrap_or("");
        let nums: Option<Vec<i64>> = s.split('.').map(swift_int).collect();
        let nums = nums?;
        nums.iter().all(|&n| n >= 0).then_some(AppVersion { parts: nums })
    }

    /// `1.2.3`, without the "v" or the pre-release label, and with leading zeros gone.
    pub fn text(&self) -> String {
        self.parts.iter().map(i64::to_string).collect::<Vec<_>>().join(".")
    }
}

impl Ord for AppVersion {
    fn cmp(&self, other: &Self) -> Ordering {
        for i in 0..self.parts.len().max(other.parts.len()) {
            let x = self.parts.get(i).copied().unwrap_or(0);
            let y = other.parts.get(i).copied().unwrap_or(0);
            if x != y {
                return x.cmp(&y);
            }
        }
        Ordering::Equal
    }
}
impl PartialOrd for AppVersion {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}
impl PartialEq for AppVersion {
    fn eq(&self, other: &Self) -> bool {
        self.cmp(other) == Ordering::Equal
    }
}
impl Eq for AppVersion {}

/// The zip the app can install by itself.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UpdatePackage {
    pub url: String,
    pub bytes: i64,
    pub sha256: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum UpdateResult {
    UpToDate,
    /// `package` is None when the release has none the app can check, so only the release page is offered.
    Available { version: String, page: String, package: Option<UpdatePackage> },
    Failed,
}

/// The scheme, host, port and user of an address, as far as Swift's `URL` reports them for the shapes that matter here.
struct Parts {
    scheme: String,
    host: Option<String>,
    has_port: bool,
    has_user: bool,
}

fn percent_decode(s: &str) -> Option<String> {
    let b = s.as_bytes();
    let mut out = Vec::with_capacity(b.len());
    let mut i = 0;
    while i < b.len() {
        if b[i] == b'%' {
            let h = std::str::from_utf8(b.get(i + 1..i + 3)?).ok()?;
            out.push(u8::from_str_radix(h, 16).ok()?);
            i += 3;
        } else {
            out.push(b[i]);
            i += 1;
        }
    }
    String::from_utf8(out).ok()
}

/// nil for text `URL(string:)` refuses: a leading space, a backslash, a port that is not digits.
fn split_url(url: &str) -> Option<Parts> {
    if url.starts_with(char::is_whitespace) || url.contains('\\') {
        return None;
    }
    let (scheme, rest) = url.split_once(':')?;
    let ok_scheme = scheme.chars().next().is_some_and(|c| c.is_ascii_alphabetic())
        && scheme.chars().all(|c| c.is_ascii_alphanumeric() || matches!(c, '+' | '-' | '.'));
    if !ok_scheme {
        return None;
    }
    let mut parts = Parts { scheme: scheme.to_string(), host: None, has_port: false, has_user: false };
    let Some(after) = rest.strip_prefix("//") else { return Some(parts) };
    let end = after.find(['/', '?', '#']).unwrap_or(after.len());
    let auth = &after[..end];
    let host_port = match auth.rfind('@') {
        Some(k) => {
            parts.has_user = true;
            &auth[k + 1..]
        }
        None => auth,
    };
    let host = if host_port.starts_with('[') {
        match host_port.find(']') {
            Some(k) => {
                let port = &host_port[k + 1..];
                if let Some(p) = port.strip_prefix(':') {
                    if !p.is_empty() {
                        parts.has_port = true;
                    }
                }
                &host_port[1..k]
            }
            None => host_port,
        }
    } else if let Some((h, p)) = host_port.rsplit_once(':') {
        if !p.is_empty() {
            if !p.bytes().all(|b| b.is_ascii_digit()) {
                return None;
            }
            parts.has_port = true;
        }
        h
    } else {
        host_port
    };
    if !host.is_empty() {
        parts.host = percent_decode(host);
    }
    Some(parts)
}

/// `UpdateInstall.allowedDownload`: https, no port, no user, and a host on the short list (compared in lower case).
pub fn allowed_download(url: &str) -> bool {
    split_url(url).is_some_and(|p| {
        p.scheme == "https" && !p.has_port && !p.has_user && p.host.is_some_and(|h| HOSTS.contains(&text::lowercased(&h).as_str()))
    })
}

/// `UpdateInstall.replaceablePlace` (macOS only): where the app is, and nothing else.
pub fn replaceable_place(path: &str) -> bool {
    path.ends_with(".app") && !path.starts_with("/Volumes/") && !path.contains("/AppTranslocation/")
}

/// Windows counterpart of `replaceable_place`: the per-user NSIS installer puts the app in `<LOCALAPPDATA>\\Annote`, and an update reinstalls
/// there. A copy run from anywhere else (a build folder, a download folder) would be left as it is, so it is offered Download instead.
/// Compared without case and with either slash. `exe` is the running file, `local_app_data` the person's `%LOCALAPPDATA%`.
pub fn windows_replaceable_place(exe: &str, local_app_data: &str) -> bool {
    let norm = |s: &str| text::lowercased(&s.replace('/', "\\")).trim_end_matches('\\').to_string();
    let (exe, base) = (norm(exe), norm(local_app_data));
    if base.is_empty() || exe.contains("\\..\\") {
        return false;
    }
    let dir = format!("{base}\\annote\\");
    exe.starts_with(&dir) && !exe[dir.len()..].contains('\\')
}

/// The page to offer: the release's own address when it is on github.com over https, else the releases page.
fn release_page(obj: &std::collections::BTreeMap<String, Value>) -> String {
    obj.get("html_url")
        .and_then(Value::as_str)
        .filter(|u| split_url(u).is_some_and(|p| p.scheme == "https" && p.host.as_deref() == Some("github.com")))
        .unwrap_or(RELEASES_PAGE)
        .to_string()
}

/// Swift `Character.isHexDigit`: ASCII hex digits and their fullwidth forms.
fn is_hex_digit(g: &str) -> bool {
    let mut it = g.chars();
    match (it.next(), it.next()) {
        (Some(c), None) => matches!(c, '0'..='9' | 'a'..='f' | 'A'..='F' | '\u{FF10}'..='\u{FF19}' | '\u{FF21}'..='\u{FF26}' | '\u{FF41}'..='\u{FF46}'),
        _ => false,
    }
}

/// `UpdateInstall.installable`: the zip to install, or None when the release does not carry one the app can check.
/// The address is built from the tag and the file name. The one in the release is never used.
fn installable(release: &std::collections::BTreeMap<String, Value>, tag: &str, version: &AppVersion, kind: PackageKind) -> Option<UpdatePackage> {
    let t = tag.strip_prefix(['v', 'V']).unwrap_or(tag);
    let shape_ok = !t.is_empty() && t.split('.').all(|p| !p.is_empty() && p.bytes().all(|b| b.is_ascii_digit()));
    if !shape_ok {
        return None;
    }
    let name = kind.asset_name(&version.text());
    let Value::Array(assets) = release.get("assets")? else { return None };
    let assets: Vec<&std::collections::BTreeMap<String, Value>> = assets.iter().map(Value::as_object).collect::<Option<_>>()?;
    let asset = assets.into_iter().find(|a| a.get("name").and_then(Value::as_str) == Some(name.as_str()))?;
    // A missing state counts as uploaded. A state that is not text counts as uploaded too (`as? String ?? "uploaded"`).
    if asset.get("state").and_then(Value::as_str).unwrap_or("uploaded") != "uploaded" {
        return None;
    }
    let size = asset.get("size").and_then(Value::as_int).filter(|s| (1..=MAX_BYTES).contains(s))?;
    let digest = asset.get("digest").and_then(Value::as_str)?;
    let lower = text::lowercased(digest);
    let hex = lower.strip_prefix("sha256:")?.to_string();
    if text::count(&hex) != 64 || !hex.graphemes(true).all(is_hex_digit) {
        return None;
    }
    let url = format!("https://github.com/{OWNER}/{REPO}/releases/download/{tag}/{name}");
    allowed_download(&url).then_some(UpdatePackage { url, bytes: size, sha256: hex })
}

/// Which file of a release an app installs. The Mac app takes the zip. The Windows app takes the NSIS installer
/// (`windows-port-plan.md` sub-task 10). A Windows name must never be `Annote-<v>.zip`: the Mac app looks for that exact name.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PackageKind {
    MacZip,
    WindowsSetup,
}

impl PackageKind {
    pub fn asset_name(self, version: &str) -> String {
        match self {
            PackageKind::MacZip => format!("{APP_NAME}-{version}.zip"),
            PackageKind::WindowsSetup => format!("{APP_NAME}-{version}-windows-x64-setup.exe"),
        }
    }
}

/// `UpdateCheck.result`: the running version and GitHub's latest-release JSON in, the answer out. A running version that cannot be
/// read counts as 0, so the newest release shows as available.
pub fn result(current: &str, body: &str) -> UpdateResult {
    result_for(current, body, PackageKind::MacZip)
}

/// `result` for the file this platform installs.
pub fn result_for(current: &str, body: &str, kind: PackageKind) -> UpdateResult {
    let Some(Value::Object(obj)) = json::parse(body) else { return UpdateResult::Failed };
    let Some(tag) = obj.get("tag_name").and_then(Value::as_str) else { return UpdateResult::Failed };
    let Some(latest) = AppVersion::parse(tag) else { return UpdateResult::Failed };
    let have = AppVersion::parse(current).unwrap_or(AppVersion { parts: vec![0] });
    if have >= latest {
        return UpdateResult::UpToDate;
    }
    UpdateResult::Available { version: latest.text(), page: release_page(&obj), package: installable(&obj, tag, &latest, kind) }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testkit::*;
    use serde_json::json;

    #[test]
    fn version_parse_matches_swift() {
        for c in cases("update/version-parse.json") {
            let got = AppVersion::parse(c["input"]["text"].as_str().unwrap());
            let v = got.map_or(serde_json::Value::Null, |v| json!({ "parts": v.parts, "text": v.text() }));
            assert_eq!(v, c["expected"], "{:?}", c["input"]["text"]);
        }
    }

    #[test]
    fn version_compare_matches_swift() {
        for c in cases("update/version-compare.json") {
            let a = AppVersion::parse(c["input"]["a"].as_str().unwrap()).unwrap();
            let b = AppVersion::parse(c["input"]["b"].as_str().unwrap()).unwrap();
            let got = json!({ "equal": a == b, "greater": a > b, "less": a < b });
            assert_eq!(got, c["expected"], "{} {}", c["input"]["a"], c["input"]["b"]);
        }
    }

    #[test]
    fn allowed_download_matches_swift() {
        for c in cases("update/allowed-download.json") {
            assert_eq!(json!(allowed_download(c["input"]["url"].as_str().unwrap())), c["expected"], "{}", c["input"]["url"]);
        }
    }

    fn release_with(name: &str) -> String {
        format!(
            r#"{{"tag_name":"v1.3.1","html_url":"https://github.com/kyle-tran-quang/annote/releases/tag/v1.3.1","assets":[{{"name":"{name}","state":"uploaded","size":5000000,"digest":"sha256:{}"}}]}}"#,
            "ab".repeat(32)
        )
    }

    #[test]
    fn windows_takes_only_its_own_installer() {
        let setup = release_with("Annote-1.3.1-windows-x64-setup.exe");
        let zip = release_with("Annote-1.3.1.zip");
        let UpdateResult::Available { package: Some(p), .. } = result_for("1.3.0", &setup, PackageKind::WindowsSetup) else { panic!("setup not found") };
        assert_eq!(p.url, "https://github.com/kyle-tran-quang/annote/releases/download/v1.3.1/Annote-1.3.1-windows-x64-setup.exe");
        assert_eq!((p.bytes, p.sha256.len()), (5_000_000, 64));
        // The Mac zip is not a Windows package, and the Windows installer is not a Mac package.
        assert!(matches!(result_for("1.3.0", &zip, PackageKind::WindowsSetup), UpdateResult::Available { package: None, .. }));
        assert!(matches!(result("1.3.0", &setup), UpdateResult::Available { package: None, .. }));
        assert_eq!(PackageKind::MacZip.asset_name("1.3.1"), "Annote-1.3.1.zip");
    }

    #[test]
    fn windows_replaceable_place_is_the_per_user_install_folder_only() {
        let local = r"C:\Users\Kyle\AppData\Local";
        assert!(windows_replaceable_place(r"C:\Users\Kyle\AppData\Local\Annote\annote-windows.exe", local));
        assert!(windows_replaceable_place(r"c:/users/kyle/appdata/local/ANNOTE/Annote.exe", local));
        assert!(!windows_replaceable_place(r"C:\Users\Kyle\AppData\Local\Annote\sub\Annote.exe", local));
        assert!(!windows_replaceable_place(r"C:\Users\Kyle\Downloads\Annote.exe", local));
        assert!(!windows_replaceable_place(r"C:\Users\Kyle\AppData\Local\AnnoteTrial\Annote.exe", local));
        assert!(!windows_replaceable_place(r"C:\Users\Kyle\AppData\Local\Annote\..\x\Annote.exe", local));
        assert!(!windows_replaceable_place(r"C:\Annote\Annote.exe", ""));
    }

    #[test]
    fn replaceable_place_matches_swift() {
        for c in cases("update/replaceable-place.json") {
            assert_eq!(json!(replaceable_place(c["input"]["path"].as_str().unwrap())), c["expected"], "{}", c["input"]["path"]);
        }
    }

    #[test]
    fn result_matches_swift() {
        for c in cases("update/result.json") {
            let got = match result(c["input"]["current"].as_str().unwrap(), c["input"]["body"].as_str().unwrap()) {
                UpdateResult::UpToDate => json!({ "result": "upToDate" }),
                UpdateResult::Failed => json!({ "result": "failed" }),
                UpdateResult::Available { version, page, package } => json!({
                    "result": "available", "version": version, "page": page,
                    "package": package.map(|p| json!({ "bytes": p.bytes, "sha256": p.sha256, "url": p.url })),
                }),
            };
            assert_eq!(got, c["expected"], "{}", name(&c));
        }
    }
}
