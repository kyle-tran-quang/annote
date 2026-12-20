//! The real `Net` service: update check, update download, feedback POST, starting the installer, opening the release page.
//!
//! HTTP is done by the `curl.exe` in `%SystemRoot%\System32` (Windows 10 1803+ and 11), run with an absolute path, never through a
//! shell and never found on `PATH`. Everything that decides something is a pure function (argument lists, header parsing, redirect
//! rules, file name and path guards, file checks) and is tested on any OS. The process calls sit behind the small private trait
//! `Runner`, so the redirect and check flow is tested with a fake one. Nothing here logs a message, an address or a file's content.
//! On other targets every method is a harmless stand-in: the three requests report `Err`, the rest return `Err` or false.

#![cfg_attr(not(windows), allow(dead_code))]

use std::fs;
use std::io::{Read, Write};
use std::path::{Path, PathBuf};

use annote_core::sha256;
use annote_core::update::{self, PackageKind, UpdatePackage};
use annote_core::vault;

use crate::app::api::{Event, Inbox, Msg};
use crate::app::feedback;
use crate::app::services::Net;

/// Redirects followed by hand, for the download. A sixth one is a failure.
const MAX_REDIRECTS: usize = 5;
/// The latest-release JSON is a few KB. Anything past this is refused.
const LATEST_MAX: usize = 1 << 20;
/// What curl may print for one download hop (the headers). The file itself goes to disk.
const HEADERS_MAX: usize = 64 * 1024;
const SETUP_SUFFIX: &str = "-windows-x64-setup.exe";
const TEMP_FOLDER_PREFIX: &str = "annote-update-";
/// NSIS: passive progress window, update mode, start the app again after the install (`/R` needs `/P` or `/S`).
const INSTALLER_ARGS: [&str; 3] = ["/P", "/UPDATE", "/R"];
#[cfg(not(windows))]
const NOT_WINDOWS: &str = "Updates and feedback need Windows.";

// MARK: curl argument lists

/// The start of every call. `-q` must be first so curl reads no config file.
fn base_args(max_time: u32, connect_timeout: u32) -> Vec<String> {
    let mut a: Vec<String> = ["-q", "--silent", "--show-error", "--globoff", "--proto", "=https", "--proto-redir", "=https"]
        .iter()
        .map(|s| s.to_string())
        .collect();
    a.extend(["--max-time".to_string(), max_time.to_string(), "--connect-timeout".to_string(), connect_timeout.to_string()]);
    a
}

fn strings(parts: &[&str]) -> Vec<String> {
    parts.iter().map(|s| s.to_string()).collect()
}

/// GET of the latest release. No `-L`: a redirect is a failure here.
fn latest_args() -> Vec<String> {
    let mut a = base_args(30, 10);
    a.extend(strings(&["--fail", "--max-filesize", &LATEST_MAX.to_string(), "-H", "Accept: application/vnd.github+json", "--url", update::LATEST_URL]));
    a
}

/// One hop of the download: the headers go to stdout (`-D -`), the body to `file`. No `-L`, so curl never follows by itself.
fn hop_args(url: &str, file: &Path, max_bytes: i64) -> Vec<String> {
    let mut a = base_args(300, 15);
    a.extend(strings(&["--max-filesize", &max_bytes.to_string(), "-D", "-", "-o", &file.to_string_lossy(), "--url", url]));
    a
}

/// POST of the feedback JSON. The body is not here: it goes on stdin (`@-`). Any address but the form's is refused.
fn feedback_args(url: &str) -> Result<Vec<String>, String> {
    if url != feedback::ENDPOINT {
        return Err("Feedback can only go to Annote's own form.".into());
    }
    let mut a = base_args(30, 10);
    a.extend(strings(&[
        "-H",
        "Content-Type: application/json",
        "-H",
        "Accept: application/json",
        "--data-binary",
        "@-",
        "-o",
        "NUL",
        "-w",
        "%{http_code}",
        "--url",
        url,
    ]));
    Ok(a)
}

/// Plain words for a curl exit code. No address and no curl text goes in: either can carry a token.
fn curl_error(code: i32) -> String {
    match code {
        6 | 7 => "Could not connect. Check your internet connection and try again.".into(),
        28 => "The request timed out. Try again.".into(),
        22 => "The server refused the request. Try again later.".into(),
        23 => "The file could not be written. Check the free disk space and try again.".into(),
        56 => "The connection dropped. Try again.".into(),
        63 => "The answer was larger than expected. Try again later.".into(),
        35 | 51 | 58 | 59 | 60 | 66 | 77 | 83 | 90 | 91 => "The secure connection failed. Check the date and time on this PC and try again.".into(),
        _ => format!("The request failed (curl error {code}). Try again."),
    }
}

// MARK: headers and redirects

#[derive(Debug, PartialEq, Eq)]
struct Response {
    status: u16,
    location: Option<String>,
}

/// The status and `Location` of the LAST response in `curl -D -` output (an earlier `100 Continue` block is skipped).
fn parse_response(text: &str) -> Option<Response> {
    let mut found: Option<Response> = None;
    for line in text.lines() {
        let line = line.trim_end_matches('\r');
        if line.starts_with("HTTP/") {
            let status = line.split_whitespace().nth(1).and_then(|s| s.parse::<u16>().ok())?;
            found = Some(Response { status, location: None });
        } else if let (Some(r), Some((name, value))) = (found.as_mut(), line.split_once(':')) {
            if name.trim().eq_ignore_ascii_case("location") && !value.trim().is_empty() {
                r.location = Some(value.trim().to_string());
            }
        }
    }
    found
}

fn has_bad_char(s: &str) -> bool {
    s.bytes().any(|b| b <= 0x20 || b == 0x7f || b == b'\\')
}

/// The address a `Location` points to, given the address that answered. Absolute, scheme-relative (`//host/x`), root-relative
/// (`/x`) and path-relative (`x`) forms. The result is NOT yet checked: the caller runs `update::allowed_download` on it.
fn resolve_location(base: &str, location: &str) -> Result<String, String> {
    if location.is_empty() || has_bad_char(location) {
        return Err("The download address from GitHub was not valid.".into());
    }
    let first_segment = &location[..location.find(['/', '?', '#']).unwrap_or(location.len())];
    if first_segment.contains(':') {
        return Ok(location.to_string());
    }
    if location.starts_with("//") {
        return Ok(format!("https:{location}"));
    }
    let no_query = &base[..base.find(['?', '#']).unwrap_or(base.len())];
    if location.starts_with('/') {
        let authority_end = no_query.strip_prefix("https://").map_or(no_query.len(), |r| "https://".len() + r.find('/').unwrap_or(r.len()));
        return Ok(format!("{}{location}", &no_query[..authority_end]));
    }
    let dir_end = no_query.rfind('/').map_or(no_query.len(), |i| i + 1);
    Ok(format!("{}{location}", &no_query[..dir_end]))
}

// MARK: names, paths and file checks

/// "1.3.1" from "Annote-1.3.1-windows-x64-setup.exe". None for any other name. Case matters: this is the name core builds.
fn setup_version(name: &str) -> Option<&str> {
    let v = name.strip_prefix("Annote-")?.strip_suffix(SETUP_SUFFIX)?;
    let shape_ok = !v.is_empty() && v.split('.').all(|p| !p.is_empty() && p.bytes().all(|b| b.is_ascii_digit()));
    (shape_ok && PackageKind::WindowsSetup.asset_name(v) == name).then_some(v)
}

/// The file name to save as: the last path segment of the address, which must be an Annote Windows installer.
fn installer_file_name(url: &str) -> Result<String, String> {
    let path = url.split(['?', '#']).next().unwrap_or("");
    let name = path.rsplit('/').next().unwrap_or("");
    setup_version(name).map(|_| name.to_string()).ok_or_else(|| "The release has no Windows installer this app can use.".to_string())
}

/// Size and SHA-256 of the downloaded file against what GitHub lists for it.
fn verify_download(path: &Path, bytes: i64, sha256_hex: &str) -> Result<(), String> {
    let len = fs::metadata(path).map_err(|_| "The download is missing. Try again.".to_string())?.len();
    if i64::try_from(len).ok() != Some(bytes) {
        return Err("The download is the wrong size. Try again.".into());
    }
    let mut file = fs::File::open(path).map_err(|_| "The download could not be read. Try again.".to_string())?;
    let got = sha256::hex_of_reader(&mut file).map_err(|_| "The download could not be read. Try again.".to_string())?;
    if !got.eq_ignore_ascii_case(sha256_hex) {
        return Err("The download does not match the checksum GitHub lists. Try again later.".into());
    }
    Ok(())
}

fn package_ok(pkg: &UpdatePackage) -> Result<(), String> {
    let hash_ok = pkg.sha256.len() == 64 && pkg.sha256.bytes().all(|b| b.is_ascii_hexdigit());
    if !(1..=update::MAX_BYTES).contains(&pkg.bytes) || !hash_ok {
        return Err("The release lists no size or checksum this app can check.".into());
    }
    Ok(())
}

/// `\\?\C:\x` and `C:/x` become `C:\x`. No trailing backslash.
fn norm_win(path: &str) -> String {
    let p = path.replace('/', "\\");
    p.strip_prefix("\\\\?\\").unwrap_or(&p).trim_end_matches('\\').to_string()
}

/// The installer may start only when it is `<temp>\annote-update-<x>\Annote-<version>-windows-x64-setup.exe` and nothing else.
fn installer_path_ok(path: &str, temp: &str) -> Result<(), String> {
    let refuse = || Err("This file is not an update this app downloaded.".to_string());
    let (path, temp) = (norm_win(path), norm_win(temp));
    // A space is fine (user names have them). A control character or a quote is not.
    if temp.is_empty() || path.bytes().any(|b| b < 0x20 || b == 0x7f || b == b'"') || path.split('\\').any(|c| c == ".." || c == ".") {
        return refuse();
    }
    let lower_path = path.to_ascii_lowercase();
    let lower_dir = format!("{}\\", temp.to_ascii_lowercase());
    if !lower_path.starts_with(&lower_dir) {
        return refuse();
    }
    let rest: Vec<&str> = path[lower_dir.len()..].split('\\').collect();
    match rest.as_slice() {
        [folder, file]
            if folder.len() > TEMP_FOLDER_PREFIX.len() && folder.to_ascii_lowercase().starts_with(TEMP_FOLDER_PREFIX) && setup_version(file).is_some() =>
        {
            Ok(())
        }
        _ => refuse(),
    }
}

/// `open_page` takes only `https://github.com/...`: no port, no user, host exactly `github.com`.
fn page_url_ok(url: &str) -> bool {
    if url.len() > 2048 || has_bad_char(url) || url.contains(['"', '<', '>', '|', '^', '`']) || !update::allowed_download(url) {
        return false;
    }
    let Some(rest) = url.strip_prefix("https://") else { return false };
    rest[..rest.find(['/', '?', '#']).unwrap_or(rest.len())].eq_ignore_ascii_case("github.com")
}

/// `%SystemRoot%\System32\curl.exe`. None unless the root is an absolute path with a drive letter.
fn curl_path(system_root: Option<&str>) -> Option<PathBuf> {
    let root = system_root?.trim().trim_end_matches(['\\', '/']);
    let b = root.as_bytes();
    let absolute = b.len() >= 3 && b[0].is_ascii_alphabetic() && b[1] == b':' && (b[2] == b'\\' || b[2] == b'/');
    absolute.then(|| PathBuf::from(format!("{root}\\System32\\curl.exe")))
}

/// False when either place is unknown.
fn replaceable(exe: Option<&str>, local_app_data: Option<&str>) -> bool {
    match (exe, local_app_data) {
        (Some(e), Some(l)) if !e.is_empty() && !l.is_empty() => update::windows_replaceable_place(&norm_win(e), &norm_win(l)),
        _ => false,
    }
}

// MARK: the flows, over a Runner

struct RunOut {
    code: i32,
    stdout: Vec<u8>,
}

/// Runs curl. Private so the flows can be tested with a fake. `max_stdout` caps what is read: past it the run is an Err.
trait Runner {
    fn run(&self, args: &[String], stdin: Option<&[u8]>, max_stdout: usize) -> Result<RunOut, String>;
}

fn latest_with(runner: &dyn Runner) -> Result<String, String> {
    let out = runner.run(&latest_args(), None, LATEST_MAX)?;
    if out.code != 0 {
        return Err(curl_error(out.code));
    }
    String::from_utf8(out.stdout).map_err(|_| "GitHub's answer could not be read. Try again later.".to_string())
}

fn feedback_with(runner: &dyn Runner, body: &str) -> Result<u16, String> {
    let out = runner.run(&feedback_args(feedback::ENDPOINT)?, Some(body.as_bytes()), 16)?;
    if out.code != 0 {
        return Err(curl_error(out.code));
    }
    let text = String::from_utf8_lossy(&out.stdout);
    text.trim().parse::<u16>().map_err(|_| "The answer could not be read. Try again.".to_string())
}

/// Hops from `pkg.url` to the file, by hand. Every address, the first included, must pass `update::allowed_download`.
fn fetch_into(runner: &dyn Runner, pkg: &UpdatePackage, file: &Path) -> Result<(), String> {
    let mut url = pkg.url.clone();
    for hop in 0..=MAX_REDIRECTS {
        if !update::allowed_download(&url) {
            return Err("The download address is not on GitHub, so it was not used.".into());
        }
        let out = runner.run(&hop_args(&url, file, pkg.bytes), None, HEADERS_MAX)?;
        if out.code != 0 {
            return Err(curl_error(out.code));
        }
        let resp = parse_response(&String::from_utf8_lossy(&out.stdout)).ok_or_else(|| "GitHub's answer could not be read. Try again.".to_string())?;
        match resp.status {
            200 => return verify_download(file, pkg.bytes, &pkg.sha256),
            301 | 302 | 303 | 307 | 308 => {
                if hop == MAX_REDIRECTS {
                    return Err("The download was sent on too many times. Try again later.".into());
                }
                let location = resp.location.ok_or_else(|| "GitHub sent no download address. Try again later.".to_string())?;
                url = resolve_location(&url, &location)?;
                let _ = fs::remove_file(file);
            }
            s => return Err(format!("GitHub answered with status {s}. Try again later.")),
        }
    }
    Err("The download was sent on too many times. Try again later.".into())
}

/// The whole download into a fresh `<temp>\annote-update-<random>\` folder. On any failure the folder is deleted.
fn download_with(runner: &dyn Runner, pkg: &UpdatePackage, temp: &Path) -> Result<PathBuf, String> {
    package_ok(pkg)?;
    if !update::allowed_download(&pkg.url) {
        return Err("The download address is not on GitHub, so it was not used.".into());
    }
    let name = installer_file_name(&pkg.url)?;
    let dir = temp.join(format!("{TEMP_FOLDER_PREFIX}{}", vault::random_hex(16)));
    fs::create_dir(&dir).map_err(|_| "Could not make a folder for the download. Check the free disk space.".to_string())?;
    let file = dir.join(name);
    match fetch_into(runner, pkg, &file) {
        Ok(()) => Ok(file),
        Err(e) => {
            let _ = fs::remove_dir_all(&dir);
            Err(e)
        }
    }
}

// MARK: the real curl and the OS calls

/// `CREATE_NO_WINDOW`: no console flashes.
#[cfg(windows)]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;

struct CurlRunner {
    exe: PathBuf,
}

impl Runner for CurlRunner {
    fn run(&self, args: &[String], stdin: Option<&[u8]>, max_stdout: usize) -> Result<RunOut, String> {
        use std::process::{Command, Stdio};
        let mut cmd = Command::new(&self.exe);
        cmd.args(args)
            .stdin(if stdin.is_some() { Stdio::piped() } else { Stdio::null() })
            .stdout(Stdio::piped())
            .stderr(Stdio::null());
        // Run from System32 so a file in the app's own folder can never be picked up as curl's certificate store.
        if let Some(dir) = self.exe.parent() {
            cmd.current_dir(dir);
        }
        #[cfg(windows)]
        {
            use std::os::windows::process::CommandExt;
            cmd.creation_flags(CREATE_NO_WINDOW);
        }
        let mut child = cmd.spawn().map_err(|_| "Could not start curl.exe. It ships with Windows 10 (1803 or later) and Windows 11.".to_string())?;
        let writer = child.stdin.take().zip(stdin).map(|(mut pipe, data)| {
            let data = data.to_vec();
            std::thread::spawn(move || {
                let _ = pipe.write_all(&data);
            })
        });
        let mut stdout = Vec::new();
        if let Some(mut pipe) = child.stdout.take() {
            let _ = pipe.by_ref().take(max_stdout as u64 + 1).read_to_end(&mut stdout);
        }
        let too_big = stdout.len() > max_stdout;
        if too_big {
            let _ = child.kill();
        }
        let status = child.wait();
        if let Some(w) = writer {
            let _ = w.join();
        }
        if too_big {
            return Err(curl_error(63));
        }
        let code = status.map_err(|_| "curl.exe did not finish. Try again.".to_string())?.code().unwrap_or(-1);
        Ok(RunOut { code, stdout })
    }
}

#[cfg(windows)]
fn curl_runner() -> Result<CurlRunner, String> {
    let root = std::env::var("SystemRoot").ok();
    let exe = curl_path(root.as_deref()).filter(|p| p.is_file()).ok_or_else(|| "curl.exe was not found in the Windows folder. Use Windows 10 (1803 or later) or Windows 11.".to_string())?;
    Ok(CurlRunner { exe })
}

#[cfg(not(windows))]
fn curl_runner() -> Result<CurlRunner, String> {
    Err(NOT_WINDOWS.into())
}

#[cfg(windows)]
fn spawn_installer(installer: &Path) -> Result<(), String> {
    use std::os::windows::process::CommandExt;
    use std::process::{Command, Stdio};
    const DETACHED_PROCESS: u32 = 0x0000_0008;
    const CREATE_NEW_PROCESS_GROUP: u32 = 0x0000_0200;
    let mut cmd = Command::new(installer);
    cmd.args(INSTALLER_ARGS).stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null());
    // Not the app's folder: the installer replaces files there and must not find it in use.
    if let Some(dir) = installer.parent() {
        cmd.current_dir(dir);
    }
    cmd.creation_flags(DETACHED_PROCESS | CREATE_NEW_PROCESS_GROUP);
    cmd.spawn().map(drop).map_err(|_| "The installer could not start. The app was not changed. Use Download instead.".to_string())
}

#[cfg(not(windows))]
fn spawn_installer(_installer: &Path) -> Result<(), String> {
    Err(NOT_WINDOWS.into())
}

#[cfg(windows)]
fn shell_open(url: &str) -> bool {
    use windows::core::PCWSTR;
    use windows::Win32::UI::Shell::ShellExecuteW;
    use windows::Win32::UI::WindowsAndMessaging::SW_SHOWNORMAL;
    let wide = |s: &str| s.encode_utf16().chain(std::iter::once(0)).collect::<Vec<u16>>();
    let (verb, target) = (wide("open"), wide(url));
    // SAFETY: both strings are NUL terminated and outlive the call.
    let h = unsafe { ShellExecuteW(None, PCWSTR(verb.as_ptr()), PCWSTR(target.as_ptr()), PCWSTR::null(), PCWSTR::null(), SW_SHOWNORMAL) };
    h.0 as isize > 32
}

#[cfg(not(windows))]
fn shell_open(_url: &str) -> bool {
    false
}

// MARK: the service

pub struct NetWin {
    inbox: Inbox,
}

impl NetWin {
    pub fn new(inbox: Inbox) -> NetWin {
        NetWin { inbox }
    }

    /// Runs `job` on its own thread and posts `wrap(result)` to the controller. Returns at once.
    fn background<T: Send + 'static>(&self, name: &str, wrap: fn(Result<T, String>) -> Event, job: impl FnOnce() -> Result<T, String> + Send + 'static) {
        let inbox = self.inbox.clone();
        let spawned = std::thread::Builder::new().name(name.to_string()).spawn(move || {
            let _ = inbox.send(Msg::Event(wrap(job())));
        });
        if spawned.is_err() {
            let _ = self.inbox.send(Msg::Event(wrap(Err("Could not start the request. Try again.".into()))));
        }
    }
}

impl Net for NetWin {
    fn fetch_latest(&mut self) {
        self.background("annote-net-latest", Event::UpdateFetched, || latest_with(&curl_runner()?));
    }

    fn post_feedback(&mut self, body: String) {
        self.background("annote-net-feedback", Event::FeedbackPosted, move || feedback_with(&curl_runner()?, &body));
    }

    fn download_update(&mut self, pkg: UpdatePackage) {
        self.background("annote-net-download", Event::UpdateDownloaded, move || download_with(&curl_runner()?, &pkg, &std::env::temp_dir()));
    }

    fn start_installer(&mut self, installer: &Path) -> Result<(), String> {
        let temp = std::env::temp_dir();
        let (Some(path), Some(temp)) = (installer.to_str(), temp.to_str()) else {
            return Err("This file is not an update this app downloaded.".into());
        };
        installer_path_ok(path, temp)?;
        if !installer.is_file() {
            return Err("The downloaded installer is missing. Download the update again.".into());
        }
        spawn_installer(installer)
    }

    fn can_replace_self(&self) -> bool {
        let exe = std::env::current_exe().ok();
        replaceable(exe.as_deref().and_then(Path::to_str), std::env::var("LOCALAPPDATA").ok().as_deref())
    }

    fn open_page(&mut self, url: &str) -> bool {
        page_url_ok(url) && shell_open(url)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::cell::RefCell;
    use std::collections::VecDeque;

    const SETUP_URL: &str = "https://github.com/kyle-tran-quang/annote/releases/download/v1.3.1/Annote-1.3.1-windows-x64-setup.exe";
    const ASSET_URL: &str = "https://release-assets.githubusercontent.com/github-production-release-asset/1/2?sp=r&sig=abc";

    fn s(parts: &[&str]) -> Vec<String> {
        strings(parts)
    }

    fn pkg_for(data: &[u8]) -> UpdatePackage {
        UpdatePackage { url: SETUP_URL.into(), bytes: data.len() as i64, sha256: sha256::hex(data) }
    }

    /// A fake curl: answers from a script, records every argument list, and writes a body to the `-o` file when a step has one.
    struct Step {
        out: Result<RunOut, String>,
        body: Option<Vec<u8>>,
    }
    fn reply(headers: &str) -> Step {
        Step { out: Ok(RunOut { code: 0, stdout: headers.as_bytes().to_vec() }), body: None }
    }
    struct Fake {
        steps: RefCell<VecDeque<Step>>,
        calls: RefCell<Vec<Vec<String>>>,
        stdins: RefCell<Vec<Option<Vec<u8>>>>,
    }
    impl Fake {
        fn new(steps: Vec<Step>) -> Fake {
            Fake { steps: RefCell::new(steps.into()), calls: RefCell::new(vec![]), stdins: RefCell::new(vec![]) }
        }
        fn urls(&self) -> Vec<String> {
            self.calls.borrow().iter().map(|a| a[a.iter().position(|x| x == "--url").unwrap() + 1].clone()).collect()
        }
    }
    impl Runner for Fake {
        fn run(&self, args: &[String], stdin: Option<&[u8]>, _max: usize) -> Result<RunOut, String> {
            self.calls.borrow_mut().push(args.to_vec());
            self.stdins.borrow_mut().push(stdin.map(<[u8]>::to_vec));
            let step = self.steps.borrow_mut().pop_front().expect("curl was run more often than scripted");
            if let (Some(body), Some(i)) = (&step.body, args.iter().position(|a| a == "-o")) {
                fs::write(&args[i + 1], body).unwrap();
            }
            step.out
        }
    }

    fn temp_parent(tag: &str) -> PathBuf {
        let p = std::env::temp_dir().join(format!("annote-net-test-{tag}-{}", vault::random_hex(8)));
        fs::create_dir_all(&p).unwrap();
        p
    }
    fn entries(dir: &Path) -> usize {
        fs::read_dir(dir).unwrap().count()
    }

    // arguments

    #[test]
    fn latest_args_are_exact() {
        assert_eq!(
            latest_args(),
            s(&[
                "-q", "--silent", "--show-error", "--globoff", "--proto", "=https", "--proto-redir", "=https", "--max-time", "30", "--connect-timeout", "10",
                "--fail", "--max-filesize", "1048576", "-H", "Accept: application/vnd.github+json", "--url",
                "https://api.github.com/repos/kyle-tran-quang/annote/releases/latest",
            ])
        );
    }

    #[test]
    fn hop_args_are_exact_and_never_follow() {
        let a = hop_args(SETUP_URL, Path::new("C:\\t\\x.exe"), 5_000_000);
        assert_eq!(
            a,
            s(&[
                "-q", "--silent", "--show-error", "--globoff", "--proto", "=https", "--proto-redir", "=https", "--max-time", "300", "--connect-timeout", "15",
                "--max-filesize", "5000000", "-D", "-", "-o", "C:\\t\\x.exe", "--url", SETUP_URL,
            ])
        );
    }

    #[test]
    fn feedback_args_are_exact_and_body_is_not_in_them() {
        let a = feedback_args(feedback::ENDPOINT).unwrap();
        assert_eq!(
            a,
            s(&[
                "-q", "--silent", "--show-error", "--globoff", "--proto", "=https", "--proto-redir", "=https", "--max-time", "30", "--connect-timeout", "10",
                "-H", "Content-Type: application/json", "-H", "Accept: application/json", "--data-binary", "@-", "-o", "NUL", "-w", "%{http_code}", "--url",
                "https://formspree.io/f/xeakevwo",
            ])
        );
    }

    #[test]
    fn every_call_is_https_only_with_no_redirect_cookie_or_proxy_flags() {
        let all = [latest_args(), hop_args(SETUP_URL, Path::new("f"), 1), feedback_args(feedback::ENDPOINT).unwrap()];
        for a in all {
            assert_eq!(a[0], "-q");
            let at = a.iter().position(|x| x == "--proto").unwrap();
            assert_eq!(a[at + 1], "=https");
            let at = a.iter().position(|x| x == "--proto-redir").unwrap();
            assert_eq!(a[at + 1], "=https");
            for banned in ["-L", "--location", "--location-trusted", "-b", "--cookie", "-c", "--cookie-jar", "-x", "--proxy", "--proxy-user", "-k", "--insecure"] {
                assert!(!a.iter().any(|x| x == banned), "{banned}");
            }
            assert!(a.iter().any(|x| x == "--max-time") && a.iter().any(|x| x == "--connect-timeout"));
        }
    }

    #[test]
    fn feedback_refuses_any_other_address() {
        for url in ["https://formspree.io/f/other", "http://formspree.io/f/xeakevwo", "https://formspree.io/f/xeakevwo/", "https://evil.example/", ""] {
            assert!(feedback_args(url).is_err(), "{url}");
        }
    }

    #[test]
    fn curl_errors_carry_no_address() {
        assert!(curl_error(28).contains("timed out"));
        assert!(curl_error(6).contains("connect"));
        assert!(curl_error(999).contains("999"));
        assert!(!curl_error(22).contains("http"));
    }

    // headers

    #[test]
    fn parses_status_and_location() {
        for code in [301, 302, 303, 307, 308] {
            let t = format!("HTTP/2 {code}\r\nserver: GitHub.com\r\nLocation: {ASSET_URL}\r\ncontent-length: 0\r\n\r\n");
            assert_eq!(parse_response(&t), Some(Response { status: code, location: Some(ASSET_URL.into()) }));
        }
        let t = "HTTP/1.1 302 Found\r\nlocation:   /next  \r\n\r\n";
        assert_eq!(parse_response(t).unwrap().location.as_deref(), Some("/next"));
    }

    #[test]
    fn missing_or_empty_location_and_bad_status() {
        assert_eq!(parse_response("HTTP/2 302\r\nserver: x\r\n\r\n"), Some(Response { status: 302, location: None }));
        assert_eq!(parse_response("HTTP/2 302\r\nlocation:\r\n\r\n").unwrap().location, None);
        assert_eq!(parse_response("HTTP/2 200\r\n\r\n").unwrap(), Response { status: 200, location: None });
        assert_eq!(parse_response(""), None);
        assert_eq!(parse_response("HTTP/2 abc\r\n\r\n"), None);
        assert_eq!(parse_response("location: https://github.com/x\r\n"), None);
    }

    #[test]
    fn the_last_response_block_wins() {
        let t = "HTTP/1.1 100 Continue\r\nlocation: https://evil.example/\r\n\r\nHTTP/1.1 200 OK\r\ncontent-length: 5\r\n\r\n";
        assert_eq!(parse_response(t), Some(Response { status: 200, location: None }));
    }

    #[test]
    fn resolves_absolute_and_relative_locations() {
        let base = "https://github.com/a/b/releases/download/v1/x.exe?q=1";
        assert_eq!(resolve_location(base, ASSET_URL).unwrap(), ASSET_URL);
        assert_eq!(resolve_location(base, "/other/path?z=1").unwrap(), "https://github.com/other/path?z=1");
        assert_eq!(resolve_location(base, "//objects.githubusercontent.com/f").unwrap(), "https://objects.githubusercontent.com/f");
        assert_eq!(resolve_location(base, "y.exe").unwrap(), "https://github.com/a/b/releases/download/v1/y.exe");
        assert_eq!(resolve_location("https://github.com", "/p").unwrap(), "https://github.com/p");
        assert_eq!(resolve_location("https://github.com/a/b", "http://github.com/x").unwrap(), "http://github.com/x");
        for bad in ["", "https://github.com/a b", "https://github.com/a\r\nX: y", "https:\\\\github.com/x", "/a\tb"] {
            assert!(resolve_location(base, bad).is_err(), "{bad:?}");
        }
    }

    // names and checks

    #[test]
    fn chooses_the_installer_file_name() {
        assert_eq!(installer_file_name(SETUP_URL).unwrap(), "Annote-1.3.1-windows-x64-setup.exe");
        assert_eq!(installer_file_name(&format!("{SETUP_URL}?x=1#y")).unwrap(), "Annote-1.3.1-windows-x64-setup.exe");
        for bad in [
            "https://github.com/a/b/Annote-1.3.1.zip",
            "https://github.com/a/b/Annote-1.3.1-windows-x64-setup.exe.bat",
            "https://github.com/a/b/evil-windows-x64-setup.exe",
            "https://github.com/a/b/Annote--windows-x64-setup.exe",
            "https://github.com/a/b/Annote-1..2-windows-x64-setup.exe",
            "https://github.com/a/b/Annote-..%2f..-windows-x64-setup.exe",
            "https://github.com/a/b/annote-1.3.1-windows-x64-setup.exe",
            "https://github.com/a/b/",
            "",
        ] {
            assert!(installer_file_name(bad).is_err(), "{bad}");
        }
    }

    #[test]
    fn verifies_size_and_hash() {
        let dir = temp_parent("verify");
        let f = dir.join("f.bin");
        fs::write(&f, b"abc").unwrap();
        let ok = sha256::hex(b"abc");
        assert!(verify_download(&f, 3, &ok).is_ok());
        assert!(verify_download(&f, 3, &ok.to_uppercase()).is_ok());
        assert!(verify_download(&f, 4, &ok).unwrap_err().contains("size"));
        assert!(verify_download(&f, 3, &sha256::hex(b"abd")).unwrap_err().contains("checksum"));
        assert!(verify_download(&dir.join("none"), 3, &ok).is_err());
        let _ = fs::remove_dir_all(dir);
    }

    #[test]
    fn package_must_have_a_size_and_a_hash() {
        let good = pkg_for(b"abc");
        assert!(package_ok(&good).is_ok());
        assert!(package_ok(&UpdatePackage { bytes: 0, ..good.clone() }).is_err());
        assert!(package_ok(&UpdatePackage { bytes: update::MAX_BYTES + 1, ..good.clone() }).is_err());
        assert!(package_ok(&UpdatePackage { sha256: "ab".into(), ..good.clone() }).is_err());
        assert!(package_ok(&UpdatePackage { sha256: "zz".repeat(32), ..good }).is_err());
    }

    // guards

    const TEMP: &str = r"C:\Users\Kyle\AppData\Local\Temp";

    #[test]
    fn installer_guard_accepts_only_the_download_folder() {
        let ok = |p: &str| installer_path_ok(p, TEMP).is_ok();
        assert!(ok(r"C:\Users\Kyle\AppData\Local\Temp\annote-update-0123abcd\Annote-1.3.1-windows-x64-setup.exe"));
        assert!(ok(r"c:/users/kyle/appdata/local/TEMP/annote-update-0123abcd/Annote-1.3.1-windows-x64-setup.exe"));
        assert!(ok(r"\\?\C:\Users\Kyle\AppData\Local\Temp\ANNOTE-UPDATE-x\Annote-10.0-windows-x64-setup.exe"));
        for bad in [
            r"C:\Users\Kyle\AppData\Local\Temp\Annote-1.3.1-windows-x64-setup.exe",
            r"C:\Users\Kyle\AppData\Local\Temp\other\Annote-1.3.1-windows-x64-setup.exe",
            r"C:\Users\Kyle\AppData\Local\Temp\annote-update-\Annote-1.3.1-windows-x64-setup.exe",
            r"C:\Users\Kyle\AppData\Local\Temp\annote-update-1\sub\Annote-1.3.1-windows-x64-setup.exe",
            r"C:\Users\Kyle\AppData\Local\Temp\annote-update-1\..\x\Annote-1.3.1-windows-x64-setup.exe",
            r"C:\Users\Kyle\AppData\Local\Temp\annote-update-1\Annote-1.3.1-windows-x64-setup.exe.bat",
            r"C:\Users\Kyle\AppData\Local\Temp\annote-update-1\evil.exe",
            r"C:\Users\Kyle\AppData\Local\Temp\annote-update-1\Annote-1.3.1.zip",
            r"C:\Users\Kyle\Downloads\annote-update-1\Annote-1.3.1-windows-x64-setup.exe",
            r"C:\Users\Kyle\AppData\Local\TempX\annote-update-1\Annote-1.3.1-windows-x64-setup.exe",
            r"C:\Users\Kyle\AppData\Local\Temp\annote-update-1\Annote-1.3.1-windows-x64-setup.exe /x",
            "",
        ] {
            assert!(installer_path_ok(bad, TEMP).is_err(), "{bad}");
        }
        assert!(installer_path_ok(r"C:\Temp\annote-update-1\Annote-1.3.1-windows-x64-setup.exe", "").is_err());
    }

    #[test]
    fn installer_arguments_are_passive_update_relaunch() {
        assert_eq!(INSTALLER_ARGS, ["/P", "/UPDATE", "/R"]);
    }

    #[test]
    fn open_page_takes_only_github_dot_com_over_https() {
        for ok in [
            "https://github.com/kyle-tran-quang/annote/releases",
            "https://github.com/kyle-tran-quang/annote/releases/tag/v1.3.1",
            "https://GitHub.com/x",
            "https://github.com",
        ] {
            assert!(page_url_ok(ok), "{ok}");
        }
        for bad in [
            "http://github.com/x",
            "https://evil.example/",
            "https://github.com:8443/x",
            "https://user@github.com/x",
            "https://github.com@evil.example/x",
            "https://objects.githubusercontent.com/x",
            "https://api.github.com/x",
            "https://github.com.evil.example/x",
            "https://github.com/a b",
            "https://github.com/x\"&calc",
            "file:///C:/Windows/System32/calc.exe",
            "ms-settings:privacy-microphone",
            "github.com/x",
            "",
        ] {
            assert!(!page_url_ok(bad), "{bad}");
        }
    }

    #[test]
    fn finds_curl_only_under_an_absolute_system_root() {
        assert_eq!(curl_path(Some(r"C:\Windows")), Some(PathBuf::from(r"C:\Windows\System32\curl.exe")));
        assert_eq!(curl_path(Some(r"C:\Windows\")), Some(PathBuf::from(r"C:\Windows\System32\curl.exe")));
        for bad in [None, Some(""), Some("Windows"), Some(r"\\server\share"), Some(r"System32"), Some("C:")] {
            assert_eq!(curl_path(bad), None, "{bad:?}");
        }
    }

    #[test]
    fn can_replace_self_needs_both_places() {
        let local = r"C:\Users\Kyle\AppData\Local";
        assert!(replaceable(Some(r"C:\Users\Kyle\AppData\Local\Annote\annote-windows.exe"), Some(local)));
        assert!(replaceable(Some(r"\\?\C:\Users\Kyle\AppData\Local\Annote\annote-windows.exe"), Some(local)));
        assert!(!replaceable(Some(r"C:\Users\Kyle\Downloads\annote-windows.exe"), Some(local)));
        assert!(!replaceable(None, Some(local)));
        assert!(!replaceable(Some(r"C:\Users\Kyle\AppData\Local\Annote\a.exe"), None));
        assert!(!replaceable(Some(""), Some("")));
    }

    // flows

    #[test]
    fn latest_and_feedback_report_what_curl_returns() {
        let f = Fake::new(vec![Step { out: Ok(RunOut { code: 0, stdout: b"{\"tag_name\":\"v1\"}".to_vec() }), body: None }]);
        assert_eq!(latest_with(&f).unwrap(), "{\"tag_name\":\"v1\"}");
        let f = Fake::new(vec![Step { out: Ok(RunOut { code: 28, stdout: vec![] }), body: None }]);
        assert!(latest_with(&f).unwrap_err().contains("timed out"));
        let f = Fake::new(vec![Step { out: Ok(RunOut { code: 0, stdout: vec![0xff, 0xfe] }), body: None }]);
        assert!(latest_with(&f).is_err());

        let f = Fake::new(vec![Step { out: Ok(RunOut { code: 0, stdout: b"200\n".to_vec() }), body: None }]);
        assert_eq!(feedback_with(&f, "{\"message\":\"hi\"}"), Ok(200));
        assert_eq!(f.stdins.borrow()[0].as_deref(), Some(&b"{\"message\":\"hi\"}"[..]));
        assert!(!f.calls.borrow()[0].iter().any(|a| a.contains("hi")));
        let f = Fake::new(vec![Step { out: Ok(RunOut { code: 0, stdout: b"429".to_vec() }), body: None }]);
        assert_eq!(feedback_with(&f, "{}"), Ok(429));
        let f = Fake::new(vec![Step { out: Ok(RunOut { code: 0, stdout: b"000x".to_vec() }), body: None }]);
        assert!(feedback_with(&f, "{}").is_err());
        let f = Fake::new(vec![Step { out: Ok(RunOut { code: 7, stdout: vec![] }), body: None }]);
        assert!(feedback_with(&f, "{}").is_err());
    }

    #[test]
    fn downloads_through_two_redirects_and_checks_the_file() {
        let data = b"installer bytes";
        let temp = temp_parent("ok");
        let f = Fake::new(vec![
            reply(&format!("HTTP/2 302\r\nlocation: {ASSET_URL}\r\n\r\n")),
            reply("HTTP/2 302\r\nlocation: /elsewhere\r\n\r\n"),
            Step { out: Ok(RunOut { code: 0, stdout: b"HTTP/2 200\r\ncontent-length: 15\r\n\r\n".to_vec() }), body: Some(data.to_vec()) },
        ]);
        let path = download_with(&f, &pkg_for(data), &temp).unwrap();
        assert_eq!(fs::read(&path).unwrap(), data);
        assert_eq!(path.file_name().unwrap(), "Annote-1.3.1-windows-x64-setup.exe");
        assert!(path.parent().unwrap().file_name().unwrap().to_string_lossy().starts_with("annote-update-"));
        assert_eq!(path.parent().unwrap().parent().unwrap(), temp);
        assert_eq!(f.urls(), vec![SETUP_URL.to_string(), ASSET_URL.to_string(), "https://release-assets.githubusercontent.com/elsewhere".to_string()]);
        assert!(installer_path_ok(path.to_str().unwrap(), temp.to_str().unwrap()).is_ok());
        let _ = fs::remove_dir_all(temp);
    }

    #[test]
    fn a_failed_download_leaves_nothing_behind() {
        let data = b"installer bytes";
        // wrong size, wrong hash, bad status, curl failure, missing Location
        let cases: Vec<(Step, &str)> = vec![
            (Step { out: Ok(RunOut { code: 0, stdout: b"HTTP/2 200\r\n\r\n".to_vec() }), body: Some(b"short".to_vec()) }, "size"),
            (Step { out: Ok(RunOut { code: 0, stdout: b"HTTP/2 200\r\n\r\n".to_vec() }), body: Some(b"installer byteX".to_vec()) }, "checksum"),
            (reply("HTTP/2 404\r\n\r\n"), "404"),
            (Step { out: Ok(RunOut { code: 63, stdout: vec![] }), body: Some(b"part".to_vec()) }, "larger"),
            (Step { out: Err("could not start".into()), body: None }, "could not start"),
            (reply("HTTP/2 302\r\n\r\n"), "no download address"),
        ];
        for (step, want) in cases {
            let temp = temp_parent("fail");
            let f = Fake::new(vec![step]);
            let err = download_with(&f, &pkg_for(data), &temp).unwrap_err();
            assert!(err.contains(want), "{err} / {want}");
            assert_eq!(entries(&temp), 0, "{want}");
            let _ = fs::remove_dir_all(temp);
        }
    }

    #[test]
    fn more_than_five_redirects_fail() {
        let temp = temp_parent("hops");
        let hop = |n: usize| reply(&format!("HTTP/2 302\r\nlocation: https://github.com/hop{n}\r\n\r\n"));
        let f = Fake::new((0..6).map(hop).collect());
        assert!(download_with(&f, &pkg_for(b"x"), &temp).unwrap_err().contains("too many"));
        assert_eq!(f.calls.borrow().len(), 6);
        assert_eq!(entries(&temp), 0);
        // exactly five redirects and then the file is fine
        let mut steps: Vec<Step> = (0..5).map(hop).collect();
        steps.push(Step { out: Ok(RunOut { code: 0, stdout: b"HTTP/2 200\r\n\r\n".to_vec() }), body: Some(b"x".to_vec()) });
        let f = Fake::new(steps);
        assert!(download_with(&f, &pkg_for(b"x"), &temp).is_ok());
        let _ = fs::remove_dir_all(temp);
    }

    #[test]
    fn a_hop_to_a_disallowed_address_stops_before_any_request_to_it() {
        for loc in ["http://github.com/x", "https://evil.example/x", "https://github.com:8443/x", "https://user@github.com/x", "ftp://github.com/x", "//evil.example/x"] {
            let temp = temp_parent("deny");
            let f = Fake::new(vec![reply(&format!("HTTP/2 302\r\nlocation: {loc}\r\n\r\n"))]);
            let err = download_with(&f, &pkg_for(b"x"), &temp).unwrap_err();
            assert!(err.contains("not on GitHub"), "{loc}: {err}");
            assert_eq!(f.calls.borrow().len(), 1, "{loc}");
            assert_eq!(entries(&temp), 0, "{loc}");
            let _ = fs::remove_dir_all(temp);
        }
    }

    #[test]
    fn the_first_address_is_checked_too() {
        let temp = temp_parent("first");
        for url in [
            "http://github.com/a/b/Annote-1.3.1-windows-x64-setup.exe",
            "https://evil.example/a/Annote-1.3.1-windows-x64-setup.exe",
            "https://github.com/a/b/Annote-1.3.1.zip",
        ] {
            let f = Fake::new(vec![]);
            let pkg = UpdatePackage { url: url.into(), ..pkg_for(b"x") };
            assert!(download_with(&f, &pkg, &temp).is_err(), "{url}");
            assert!(f.calls.borrow().is_empty());
        }
        assert_eq!(entries(&temp), 0);
        let _ = fs::remove_dir_all(temp);
    }
}
