//! Prototype: dictation.
//!
//! Questions answered here:
//!   1. `availability`: which speech recognisers exist on this PC, which languages, and does audio leave the machine?
//!   2. `permission`: is microphone access allowed for desktop apps, and where does the product send the user if not?
//!   3. `listen` (MANUAL): speak for 5 s. Reports text LENGTH and confidence only, never the text, plus any new network
//!      connection seen while recognising.
//!   4. `open_privacy_settings`: open Settings > Privacy > Microphone (or Speech).
//!
//! Local-first (AGENTS.md): audio must not leave the machine. If only the online recogniser works, the product drops the
//! mic button or asks the owner. Nothing here opens a network connection. The recognised text is dropped as soon as its
//! length is taken: it never reaches a report, a log or a file.
//!
//! Pure logic (parsers, decisions, step names) is outside `cfg(windows)` and has unit tests that run on any host.

use super::Report;
#[cfg(windows)]
use super::Outcome;

pub const STEPS: &[&str] = &[
    "availability",
    "permission",
    "listen",
    "listen:list",
    "open_privacy_settings",
    "open_privacy_settings:speech",
];

pub const MIC_PAGE: &str = "ms-settings:privacy-microphone";
pub const SPEECH_PAGE: &str = "ms-settings:privacy-speech";
/// Words for the on-device list grammar test (`listen:list`).
pub const LIST_WORDS: &[&str] = &["annote", "note", "copy", "save", "undo"];
pub const INITIAL_SILENCE_SECS: f64 = 6.0;
pub const END_SILENCE_SECS: f64 = 1.5;

/// `"listen:list"` becomes `("listen", Some("list"))`.
pub fn split_step(step: &str) -> (&str, Option<&str>) {
    match step.split_once(':') {
        Some((a, b)) => (a, Some(b)),
        None => (step, None),
    }
}

/// What a WinRT/SAPI error code usually means. Codes come from Microsoft's documentation; anything else gets no hint.
pub fn hresult_hint(code: u32) -> &'static str {
    match code {
        0x8004_5509 => "The privacy statement was declined: Settings > Privacy > Speech > Online speech recognition is off.",
        0x8004_503A => "SPERR_NOT_FOUND: the speech language is missing or not finished installing.",
        0x8007_0005 => "Access denied: microphone access is probably off for desktop apps.",
        _ => "",
    }
}

/// `SpeechRecognitionResultStatus`.
pub fn status_name(status: i32) -> &'static str {
    match status {
        0 => "Success",
        1 => "TopicLanguageNotSupported",
        2 => "GrammarLanguageMismatch",
        3 => "GrammarCompilationFailure",
        4 => "AudioDeviceUnavailable",
        5 => "MicrophoneUnavailable",
        6 => "NetworkFailure",
        7 => "TimeoutExceeded",
        8 => "PauseLimitExceeded",
        9 => "UserCanceled",
        10 => "Unknown",
        _ => "Unrecognised status",
    }
}

/// `SpeechRecognitionConfidence`.
pub fn confidence_name(c: i32) -> &'static str {
    match c {
        0 => "High",
        1 => "Medium",
        2 => "Low",
        3 => "Rejected",
        _ => "Unrecognised confidence",
    }
}

/// `HasAccepted` under `OnlineSpeechPrivacy`: 1 accepted, 0 declined, missing means the user was never asked.
pub fn online_speech_state(has_accepted: Option<u32>) -> &'static str {
    match has_accepted {
        Some(1) => "on",
        Some(0) => "off",
        Some(_) => "unknown value",
        None => "not set (never asked)",
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Consent {
    Allowed,
    Denied,
    DeniedByPolicy,
    /// Nothing says allow and nothing says deny.
    Unknown,
}

/// Combine the microphone consent values. Each text is the registry `Value`: `"Allow"` or `"Deny"` (any case).
/// `policy` is `LetAppsAccessMicrophone` (0 user decides, 1 force allow, 2 force deny).
/// `desktop_toggle` is the "Let desktop apps access your microphone" switch (`...\microphone\NonPackaged`).
/// `this_app` is the per-app key for the running exe. A Deny anywhere wins.
pub fn consent_state(
    policy: Option<u32>,
    hklm: Option<&str>,
    hkcu: Option<&str>,
    desktop_toggle: Option<&str>,
    this_app: Option<&str>,
) -> Consent {
    if policy == Some(2) {
        return Consent::DeniedByPolicy;
    }
    let is = |v: Option<&str>, w: &str| v.is_some_and(|s| s.eq_ignore_ascii_case(w));
    if [hklm, hkcu, desktop_toggle, this_app].iter().any(|v| is(*v, "deny")) {
        return Consent::Denied;
    }
    let user_allows = is(hkcu, "allow") || (hkcu.is_none() && is(hklm, "allow"));
    let desktop_ok = desktop_toggle.is_none() || is(desktop_toggle, "allow");
    if user_allows && desktop_ok {
        Consent::Allowed
    } else {
        Consent::Unknown
    }
}

/// What the product tells the user. There is no prompt for desktop apps: the only route is Settings.
pub fn consent_advice(c: Consent) -> &'static str {
    match c {
        Consent::Allowed => "Microphone access is on for desktop apps. No prompt exists on Windows; the first recording just works.",
        Consent::Denied => "Microphone access is off. Windows never prompts desktop apps: show a message and open ms-settings:privacy-microphone.",
        Consent::DeniedByPolicy => "Microphone access is blocked by an administrator policy. The user cannot change it: hide the mic button and say why.",
        Consent::Unknown => "Nothing denies the microphone, but nothing records an allow either. Try `listen`; if it fails with access denied, open ms-settings:privacy-microphone.",
    }
}

/// Desktop apps appear under `NonPackaged` with the exe path where `\` became `#`.
pub fn nonpackaged_key_name(exe: &str) -> String {
    exe.replace(['\\', '/'], "#")
}

pub fn exe_from_nonpackaged_key(key: &str) -> String {
    key.replace('#', "\\")
}

/// SAPI/OneCore recogniser token names look like `MS-1033-80-DESK`. The second field is the Windows language id.
pub fn lcid_from_token(name: &str) -> Option<u32> {
    let mut parts = name.split('-');
    parts.next()?;
    parts.next()?.parse().ok()
}

/// Length of recognised text in characters. The text itself is never kept.
pub fn text_len(text: &str) -> usize {
    text.chars().count()
}

/// WinRT `TimeSpan` is in 100 ns ticks.
pub fn timespan_ticks(secs: f64) -> i64 {
    (secs * 10_000_000.0).round() as i64
}

// ---------------------------------------------------------------------------------------------------------------------------
// Local-first verdict
// ---------------------------------------------------------------------------------------------------------------------------

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Facts {
    pub recogniser_created: bool,
    pub list_compiles: bool,
    pub dictation_compiles: bool,
    /// `HasAccepted`.
    pub online_accepted: Option<u32>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Verdict {
    /// No usable WinRT recogniser. The product has no mic button on this PC.
    NoRecogniser,
    /// Only fixed-word list grammars compile. Microsoft documents those as on-device. Not free text.
    ListOnly,
    /// Free-text dictation compiles and Online speech recognition is on. Microsoft documents this grammar as a web service.
    FreeTextOnline,
    /// Free-text dictation compiles but Online speech recognition is off or unset. Whether it works offline is not documented: `listen` decides.
    FreeTextUnverified,
}

pub fn local_first_verdict(f: &Facts) -> Verdict {
    if !f.recogniser_created || (!f.list_compiles && !f.dictation_compiles) {
        return Verdict::NoRecogniser;
    }
    if !f.dictation_compiles {
        return Verdict::ListOnly;
    }
    if f.online_accepted == Some(1) {
        Verdict::FreeTextOnline
    } else {
        Verdict::FreeTextUnverified
    }
}

impl Verdict {
    pub fn statement(self) -> &'static str {
        match self {
            Verdict::NoRecogniser => "No usable WinRT recogniser here. The product must hide the mic button on this PC.",
            Verdict::ListOnly => "Only fixed word lists compile. They run on the device (documented), but they cannot take free-text notes. The product cannot offer dictation of notes locally here.",
            Verdict::FreeTextOnline => "Free-text dictation compiles and Online speech recognition is ON. Microsoft documents the dictation grammar as a remote web service, so audio probably leaves the machine. Local-first says: drop the mic button, or ask the owner first.",
            Verdict::FreeTextUnverified => "Free-text dictation compiles but Online speech recognition is off or unset. Microsoft says only device-based recognition is used when it is off, but does not say the dictation grammar works then. Run `listen` with the network unplugged to find out.",
        }
    }
}

/// Per engine: does audio leave the machine, and where that comes from. Documentation only, none of it was run here.
pub const ENGINES: &[(&str, &str, &str)] = &[
    (
        "Windows.Media.SpeechRecognition dictation / web-search grammar",
        "yes (documented)",
        "Microsoft: these predefined grammars are performed by a remote web service and need a network connection and the Online speech recognition setting.",
    ),
    (
        "Windows.Media.SpeechRecognition list / SRGS grammar",
        "no (documented)",
        "Microsoft: custom list and SRGS grammars are recognised on the device.",
    ),
    ("Win+H voice typing", "yes (documented)", "OS UI, not an API. Uses online recognition."),
    (
        "Voice access (Windows 11 22H2 and later)",
        "no (documented)",
        "On-device, but an accessibility feature with no app API; English, Spanish, French, German.",
    ),
    (
        "SAPI (ISpRecognizer)",
        "no (by design, not verified)",
        "Legacy and fully offline, low quality. Listed only; not exercised here.",
    ),
];

// ---------------------------------------------------------------------------------------------------------------------------
// TCP table parsing (to see new connections while recognising)
// ---------------------------------------------------------------------------------------------------------------------------

pub const TCP_SYN_SENT: u32 = 2;
pub const TCP_ESTABLISHED: u32 = 5;

#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
pub struct Conn {
    pub pid: u32,
    pub remote: String,
    pub port: u16,
    pub state: u32,
}

pub type ConnKey = (u32, String, u16);

pub fn conn_key(c: &Conn) -> ConnKey {
    (c.pid, c.remote.clone(), c.port)
}

fn u32_at(b: &[u8], at: usize) -> Option<u32> {
    let s = b.get(at..at + 4)?;
    Some(u32::from_le_bytes([s[0], s[1], s[2], s[3]]))
}

/// A port in `MIB_TCPROW` is network byte order in the low 16 bits of a DWORD, so its first two bytes are the port.
fn port_at(b: &[u8], at: usize) -> Option<u16> {
    let s = b.get(at..at + 2)?;
    Some(u16::from_be_bytes([s[0], s[1]]))
}

/// `MIB_TCPTABLE_OWNER_PID`: a u32 count, then 24 byte rows
/// (state, local addr, local port, remote addr, remote port, pid).
pub fn parse_tcp4_table(buf: &[u8]) -> Vec<Conn> {
    const ROW: usize = 24;
    let Some(n) = u32_at(buf, 0) else { return Vec::new() };
    let rows = (n as usize).min(buf.len().saturating_sub(4) / ROW);
    (0..rows)
        .filter_map(|i| {
            let at = 4 + i * ROW;
            let a = buf.get(at + 12..at + 16)?;
            Some(Conn {
                state: u32_at(buf, at)?,
                remote: std::net::Ipv4Addr::new(a[0], a[1], a[2], a[3]).to_string(),
                port: port_at(buf, at + 16)?,
                pid: u32_at(buf, at + 20)?,
            })
        })
        .collect()
}

/// `MIB_TCP6TABLE_OWNER_PID`: a u32 count, then 56 byte rows
/// (local addr 16, local scope 4, local port 4, remote addr 16, remote scope 4, remote port 4, state 4, pid 4).
pub fn parse_tcp6_table(buf: &[u8]) -> Vec<Conn> {
    const ROW: usize = 56;
    let Some(n) = u32_at(buf, 0) else { return Vec::new() };
    let rows = (n as usize).min(buf.len().saturating_sub(4) / ROW);
    (0..rows)
        .filter_map(|i| {
            let at = 4 + i * ROW;
            let a: [u8; 16] = buf.get(at + 24..at + 40)?.try_into().ok()?;
            Some(Conn {
                state: u32_at(buf, at + 48)?,
                remote: std::net::Ipv6Addr::from(a).to_string(),
                port: port_at(buf, at + 44)?,
                pid: u32_at(buf, at + 52)?,
            })
        })
        .collect()
}

/// A connection attempt or an established connection to an address that is not this PC.
pub fn live_remote(c: &Conn) -> bool {
    if c.state != TCP_SYN_SENT && c.state != TCP_ESTABLISHED {
        return false;
    }
    match c.remote.parse::<std::net::IpAddr>() {
        Ok(ip) => !ip.is_loopback() && !ip.is_unspecified(),
        Err(_) => false,
    }
}

/// Live remote connections in `now` whose key is not in `before`.
pub fn new_since(before: &std::collections::BTreeSet<ConnKey>, now: &[Conn]) -> Vec<Conn> {
    now.iter().filter(|c| live_remote(c) && !before.contains(&conn_key(c))).cloned().collect()
}

// ---------------------------------------------------------------------------------------------------------------------------
// Entry point
// ---------------------------------------------------------------------------------------------------------------------------

pub fn run(app: &tauri::AppHandle, step: &str) -> Report {
    #[cfg(windows)]
    {
        let _ = app;
        win::run(step)
    }
    #[cfg(not(windows))]
    {
        let _ = app;
        Report::skipped_not_windows("dictation", step)
    }
}

#[cfg(windows)]
mod win {
    use super::*;

    const REG_ONLINE_PRIVACY: &str = r"Software\Microsoft\Speech_OneCore\Settings\OnlineSpeechPrivacy";
    const REG_MIC_CONSENT: &str = r"Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone";

    use crate::proto::shell::{file_name_of, reg};
    use serde_json::{json, Value};
    use std::collections::{BTreeMap, BTreeSet};
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::{Arc, Mutex};
    use std::time::{Duration, Instant};
    use windows::core::{Interface, HSTRING, PCWSTR, PWSTR};
    use windows::Storage::Search::QueryOptions;
    use windows::Foundation::{TimeSpan, TypedEventHandler};
    use windows::Media::SpeechRecognition::{
        ISpeechRecognitionConstraint, SpeechRecognitionHypothesisGeneratedEventArgs, SpeechRecognitionListConstraint, SpeechRecognitionScenario,
        SpeechRecognitionTopicConstraint, SpeechRecognizer,
    };
    use windows::Wdk::System::SystemServices::RtlGetVersion;
    use windows::Win32::Foundation::CloseHandle;
    use windows::Win32::NetworkManagement::IpHelper::{GetExtendedTcpTable, TCP_TABLE_OWNER_PID_ALL};
    use windows::Win32::Networking::WinSock::{AF_INET, AF_INET6};
    use windows::Win32::System::Registry::{HKEY_CURRENT_USER, HKEY_LOCAL_MACHINE};
    use windows::Win32::System::SystemInformation::OSVERSIONINFOW;
    use windows::Win32::System::Threading::{OpenProcess, QueryFullProcessImageNameW, PROCESS_NAME_WIN32, PROCESS_QUERY_LIMITED_INFORMATION};
    use windows::Win32::System::WinRT::{RoInitialize, RoUninitialize, RO_INIT_MULTITHREADED};
    use windows::Win32::UI::Shell::ShellExecuteW;
    use windows::Win32::UI::WindowsAndMessaging::SW_SHOWNORMAL;

    pub fn run(step: &str) -> Report {
        let (name, arg) = split_step(step);
        match (name, arg) {
            ("availability", None) => availability(step),
            ("permission", None) => permission(step),
            ("listen", None) => listen(step, false),
            ("listen", Some("list")) => listen(step, true),
            ("open_privacy_settings", None) => open_settings(step, MIC_PAGE),
            ("open_privacy_settings", Some("speech")) => open_settings(step, SPEECH_PAGE),
            _ => Report::new("dictation", step, Outcome::Skipped, format!("Unknown step. Known: {}.", STEPS.join(", "))),
        }
    }

    fn hex(e: &windows::core::Error) -> String {
        format!("0x{:08X}", e.code().0 as u32)
    }

    fn fail(step: &str, what: &str, e: &windows::core::Error) -> Report {
        let code = e.code().0 as u32;
        let hint = hresult_hint(code);
        let detail = if hint.is_empty() { format!("{what} failed: {}.", hex(e)) } else { format!("{what} failed: {}. {hint}", hex(e)) };
        Report::new("dictation", step, Outcome::Fail, detail).with_data(json!({ "hresult": hex(e), "message": e.message() }))
    }

    /// Run `f` on a fresh multithreaded-apartment thread, because Tauri's main thread is a single-threaded apartment and
    /// a blocking `.get()` there can stall the message loop.
    fn on_mta<T: Send + 'static>(f: impl FnOnce() -> T + Send + 'static) -> Option<T> {
        std::thread::spawn(move || {
            // SAFETY: balanced with RoUninitialize below, on this thread only.
            let _ = unsafe { RoInitialize(RO_INIT_MULTITHREADED) };
            let out = f();
            unsafe { RoUninitialize() };
            out
        })
        .join()
        .ok()
    }

    fn os_build() -> Option<u32> {
        let mut v = OSVERSIONINFOW { dwOSVersionInfoSize: std::mem::size_of::<OSVERSIONINFOW>() as u32, ..Default::default() };
        // SAFETY: `v` is a local with its size field set.
        let status = unsafe { RtlGetVersion(&mut v) };
        status.is_ok().then_some(v.dwBuildNumber)
    }

    fn has_accepted() -> Option<u32> {
        let k = reg::open_read(HKEY_CURRENT_USER, REG_ONLINE_PRIVACY).ok()?;
        reg::read_dword(&k, "HasAccepted")
    }

    fn tags<I: IntoIterator<Item = windows::Globalization::Language>>(v: windows::core::Result<I>) -> Value {
        match v {
            Ok(list) => Value::Array(list.into_iter().filter_map(|l| l.LanguageTag().ok()).map(|h| Value::String(h.to_string())).collect()),
            Err(e) => json!({ "error": hex(&e) }),
        }
    }

    /// Try to compile one constraint on a fresh recogniser. `Ok(status)` is a `SpeechRecognitionResultStatus`.
    fn compile(make: impl FnOnce() -> windows::core::Result<ISpeechRecognitionConstraint>) -> windows::core::Result<i32> {
        let rec = SpeechRecognizer::new()?;
        rec.Constraints()?.Append(&make()?)?;
        let result = rec.CompileConstraintsAsync()?.get()?;
        let status = result.Status()?.0;
        let _ = rec.Close();
        Ok(status)
    }

    fn dictation_constraint() -> windows::core::Result<ISpeechRecognitionConstraint> {
        SpeechRecognitionTopicConstraint::Create(SpeechRecognitionScenario::Dictation, &HSTRING::from("dictation"))?.cast()
    }

    /// `windows` 0.61 does not re-export the WinRT collection types (they live in `windows-collections`, which is not a
    /// dependency here), so an `IVector<HSTRING>` is borrowed from an empty `QueryOptions::FileTypeFilter()` and filled.
    /// It is only a string list container; no file search happens.
    fn list_constraint() -> windows::core::Result<ISpeechRecognitionConstraint> {
        let words = QueryOptions::new()?.FileTypeFilter()?;
        for w in LIST_WORDS {
            words.Append(&HSTRING::from(*w))?;
        }
        SpeechRecognitionListConstraint::Create(&words)?.cast()
    }

    fn compile_json(r: &windows::core::Result<i32>) -> Value {
        match r {
            Ok(s) => json!({ "status": status_name(*s), "compiles": *s == 0 }),
            Err(e) => json!({ "error": hex(e), "message": e.message(), "hint": hresult_hint(e.code().0 as u32) }),
        }
    }

    fn recogniser_tokens(root: &str) -> Value {
        let Ok(k) = reg::open_read(HKEY_LOCAL_MACHINE, root) else { return Value::Null };
        let names = reg::subkeys(&k);
        json!(names.iter().map(|n| json!({ "token": n, "lcid": lcid_from_token(n) })).collect::<Vec<_>>())
    }

    fn availability(step: &str) -> Report {
        let Some((data, facts)) = on_mta(|| {
            let accepted = has_accepted();
            let system_language = SpeechRecognizer::SystemSpeechLanguage().and_then(|l| l.LanguageTag()).map(|h| h.to_string()).ok();
            let topic_languages = tags(SpeechRecognizer::SupportedTopicLanguages());
            let grammar_languages = tags(SpeechRecognizer::SupportedGrammarLanguages());
            let created = SpeechRecognizer::new();
            let recogniser_created = created.is_ok();
            let created_json = match &created {
                Ok(_) => json!("ok"),
                Err(e) => json!({ "error": hex(e), "message": e.message(), "hint": hresult_hint(e.code().0 as u32) }),
            };
            drop(created);
            let dict = compile(dictation_constraint);
            let list = compile(list_constraint);
            let facts = Facts {
                recogniser_created,
                list_compiles: matches!(list, Ok(0)),
                dictation_compiles: matches!(dict, Ok(0)),
                online_accepted: accepted,
            };
            let data = json!({
                "os_build": os_build(),
                "online_speech_recognition": online_speech_state(accepted),
                "online_speech_has_accepted": accepted,
                "system_speech_language": system_language,
                "supported_topic_languages": topic_languages,
                "supported_grammar_languages": grammar_languages,
                "recogniser_created": created_json,
                "dictation_grammar": compile_json(&dict),
                "list_grammar": compile_json(&list),
                "onecore_recogniser_tokens": recogniser_tokens(r"SOFTWARE\Microsoft\Speech_OneCore\Recognizers\Tokens"),
                "sapi_recogniser_tokens": recogniser_tokens(r"SOFTWARE\Microsoft\Speech\Recognizers\Tokens"),
                "win_h_voice_typing": "OS UI, not an API. Cannot be detected or driven from the app.",
                "voice_access": match os_build() {
                    Some(b) if b >= 22621 => "OS build is new enough (22H2 or later); not verified here. No app API.",
                    _ => "OS build is older than Windows 11 22H2, so it is not available.",
                },
                "engines_audio_leaves_machine": ENGINES.iter().map(|(n, leaves, why)| json!({ "engine": n, "audio_leaves_machine": leaves, "source": why })).collect::<Vec<_>>(),
            });
            (data, facts)
        }) else {
            return Report::new("dictation", step, Outcome::Fail, "The probe thread panicked.");
        };
        let verdict = local_first_verdict(&facts);
        let outcome = match verdict {
            Verdict::NoRecogniser => Outcome::Fail,
            Verdict::ListOnly => Outcome::Pass,
            Verdict::FreeTextOnline | Verdict::FreeTextUnverified => Outcome::Manual,
        };
        let mut data = data;
        data["local_first_verdict"] = json!(format!("{verdict:?}"));
        data["local_first_statement"] = json!(verdict.statement());
        Report::new("dictation", step, outcome, verdict.statement()).with_data(data)
    }

    fn consent_value(root: windows::Win32::System::Registry::HKEY, sub: &str) -> Option<String> {
        let k = reg::open_read(root, sub).ok()?;
        reg::read_string(&k, "Value")
    }

    fn permission(step: &str) -> Report {
        let policy = reg::open_read(HKEY_LOCAL_MACHINE, r"SOFTWARE\Policies\Microsoft\Windows\AppPrivacy")
            .ok()
            .and_then(|k| reg::read_dword(&k, "LetAppsAccessMicrophone"));
        let hklm = consent_value(HKEY_LOCAL_MACHINE, REG_MIC_CONSENT);
        let hkcu = consent_value(HKEY_CURRENT_USER, REG_MIC_CONSENT);
        let np = format!(r"{REG_MIC_CONSENT}\NonPackaged");
        let desktop = consent_value(HKEY_CURRENT_USER, &np);
        let exe = std::env::current_exe().ok().map(|p| p.to_string_lossy().into_owned());
        let app_key = exe.as_deref().map(nonpackaged_key_name);
        let this_app = app_key.as_deref().and_then(|n| consent_value(HKEY_CURRENT_USER, &format!(r"{np}\{n}")));
        let state = consent_state(policy, hklm.as_deref(), hkcu.as_deref(), desktop.as_deref(), this_app.as_deref());
        let outcome = match state {
            Consent::Allowed => Outcome::Pass,
            Consent::Denied | Consent::DeniedByPolicy => Outcome::Fail,
            Consent::Unknown => Outcome::Manual,
        };
        Report::new("dictation", step, outcome, consent_advice(state)).with_data(json!({
            "state": format!("{state:?}"),
            "policy_LetAppsAccessMicrophone": policy,
            "hklm_microphone": hklm,
            "hkcu_microphone": hkcu,
            "hkcu_desktop_apps_toggle": desktop,
            "this_app_key": app_key,
            "this_app_value": this_app,
            "prompt_exists_for_desktop_apps": false,
            "settings_uri": MIC_PAGE,
            "how": "ShellExecuteW(NULL, \"open\", \"ms-settings:privacy-microphone\", NULL, NULL, SW_SHOWNORMAL). Run the step `open_privacy_settings`.",
            "assumption": "The registry layout is observed behaviour, not a documented contract. A missing per-app key just means this exe never recorded.",
        }))
    }

    // ----- network watch -----

    fn tcp_bytes(af: u32) -> Vec<u8> {
        let mut size = 0u32;
        // SAFETY: the first call only asks for the size; the loop below passes a buffer of at least that size.
        unsafe {
            let _ = GetExtendedTcpTable(None, &mut size, false, af, TCP_TABLE_OWNER_PID_ALL, 0);
            for _ in 0..4 {
                let mut buf = vec![0u8; size as usize + 1024];
                let mut got = buf.len() as u32;
                if GetExtendedTcpTable(Some(buf.as_mut_ptr().cast()), &mut got, false, af, TCP_TABLE_OWNER_PID_ALL, 0) == 0 {
                    buf.truncate(got as usize);
                    return buf;
                }
                size = got;
            }
        }
        Vec::new()
    }

    fn tcp_snapshot() -> Vec<Conn> {
        let mut all = parse_tcp4_table(&tcp_bytes(u32::from(AF_INET.0)));
        all.extend(parse_tcp6_table(&tcp_bytes(u32::from(AF_INET6.0))));
        all
    }

    fn process_name(pid: u32) -> String {
        // SAFETY: the handle is closed before returning; the buffer length is passed in `len`.
        unsafe {
            let Ok(h) = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid) else { return format!("pid {pid} (no access)") };
            let mut buf = [0u16; 520];
            let mut len = buf.len() as u32;
            let r = QueryFullProcessImageNameW(h, PROCESS_NAME_WIN32, PWSTR(buf.as_mut_ptr()), &mut len);
            let _ = CloseHandle(h);
            match r {
                Ok(()) => file_name_of(&String::from_utf16_lossy(&buf[..len as usize])).to_string(),
                Err(_) => format!("pid {pid}"),
            }
        }
    }

    /// Samples the TCP table every 100 ms until stopped. Remembers when each live remote connection was first seen.
    struct Watch {
        stop: Arc<AtomicBool>,
        seen: Arc<Mutex<BTreeMap<ConnKey, (u128, u32)>>>,
        join: Option<std::thread::JoinHandle<()>>,
        t0: Instant,
    }

    impl Watch {
        fn start() -> Watch {
            let stop = Arc::new(AtomicBool::new(false));
            let seen = Arc::new(Mutex::new(BTreeMap::new()));
            let t0 = Instant::now();
            let (s2, m2) = (stop.clone(), seen.clone());
            let join = std::thread::spawn(move || {
                while !s2.load(Ordering::Relaxed) {
                    let ms = t0.elapsed().as_millis();
                    for c in tcp_snapshot().into_iter().filter(live_remote) {
                        if let Ok(mut m) = m2.lock() {
                            m.entry(conn_key(&c)).or_insert((ms, c.state));
                        }
                    }
                    std::thread::sleep(Duration::from_millis(100));
                }
            });
            Watch { stop, seen, join: Some(join), t0 }
        }
        fn ms(&self) -> u128 {
            self.t0.elapsed().as_millis()
        }
        fn finish(mut self) -> BTreeMap<ConnKey, (u128, u32)> {
            self.stop.store(true, Ordering::Relaxed);
            if let Some(j) = self.join.take() {
                let _ = j.join();
            }
            self.seen.lock().map(|m| m.clone()).unwrap_or_default()
        }
    }

    #[derive(Default)]
    struct Heard {
        first_ms: Option<u128>,
        max_len: usize,
        count: u32,
    }

    fn listen(step: &str, list: bool) -> Report {
        let owned = step.to_string();
        on_mta(move || listen_report(&owned, list)).unwrap_or_else(|| Report::new("dictation", step, Outcome::Fail, "The recognition thread panicked."))
    }

    fn listen_report(step: &str, list: bool) -> Report {
        let mk = |outcome, detail: String, data: Value| Report::new("dictation", step, outcome, detail).with_data(data);
        let rec = match SpeechRecognizer::new() {
            Ok(r) => r,
            Err(e) => return fail(step, "Creating the recogniser", &e),
        };
        let constraint = if list { list_constraint() } else { dictation_constraint() };
        let constraint = match constraint {
            Ok(c) => c,
            Err(e) => return fail(step, "Building the grammar", &e),
        };
        if let Err(e) = rec.Constraints().and_then(|c| c.Append(&constraint)) {
            return fail(step, "Adding the grammar", &e);
        }
        match rec.CompileConstraintsAsync().and_then(|op| op.get()).and_then(|r| r.Status()) {
            Ok(s) if s.0 == 0 => {}
            Ok(s) => return mk(Outcome::Fail, format!("The grammar did not compile: {}.", status_name(s.0)), json!({ "compile_status": status_name(s.0) })),
            Err(e) => return fail(step, "Compiling the grammar", &e),
        }
        if let Ok(t) = rec.Timeouts() {
            let _ = t.SetInitialSilenceTimeout(TimeSpan { Duration: timespan_ticks(INITIAL_SILENCE_SECS) });
            let _ = t.SetEndSilenceTimeout(TimeSpan { Duration: timespan_ticks(END_SILENCE_SECS) });
        }

        let heard = Arc::new(Mutex::new(Heard::default()));
        let start: Arc<Mutex<Option<Instant>>> = Arc::new(Mutex::new(None));
        let (h2, s2) = (heard.clone(), start.clone());
        let handler = TypedEventHandler::<SpeechRecognizer, SpeechRecognitionHypothesisGeneratedEventArgs>::new(move |_sender, args| {
            let a = args.ok()?;
            // The text is measured and dropped here. It is never stored.
            let len = text_len(&a.Hypothesis()?.Text()?.to_string());
            let at = s2.lock().ok().and_then(|s| s.map(|t| t.elapsed().as_millis()));
            if let Ok(mut h) = h2.lock() {
                h.count += 1;
                h.max_len = h.max_len.max(len);
                if h.first_ms.is_none() {
                    h.first_ms = at;
                }
            }
            Ok(())
        });
        let token = rec.HypothesisGenerated(&handler).ok();

        // Quiet baseline first: background connections the OS makes anyway are seen in this second.
        let watch = Watch::start();
        std::thread::sleep(Duration::from_millis(1000));
        let rec_start_ms = watch.ms();
        if let Ok(mut s) = start.lock() {
            *s = Some(Instant::now());
        }
        let outcome = rec.RecognizeAsync().and_then(|op| op.get());
        let total_ms = start.lock().ok().and_then(|s| s.map(|t| t.elapsed().as_millis())).unwrap_or(0);
        let rec_end_ms = watch.ms();
        std::thread::sleep(Duration::from_millis(1500));
        let seen = watch.finish();
        if let Some(t) = token {
            let _ = rec.RemoveHypothesisGenerated(t);
        }
        let _ = rec.Close();

        let background: BTreeSet<ConnKey> = seen.iter().filter(|(_, (ms, _))| *ms < rec_start_ms).map(|(k, _)| k.clone()).collect();
        let new_conns: Vec<_> = seen
            .iter()
            .filter(|(k, _)| !background.contains(*k))
            .take(25)
            .map(|(k, (ms, state))| {
                json!({
                    "process": process_name(k.0),
                    "pid": k.0,
                    "remote": k.1,
                    "port": k.2,
                    "state": if *state == TCP_ESTABLISHED { "established" } else { "syn_sent" },
                    "first_seen_ms": *ms as i64 - rec_start_ms as i64,
                    "during_recognition": *ms <= rec_end_ms,
                })
            })
            .collect();
        let new_count = seen.len() - background.len();
        let net = json!({
            "method": "GetExtendedTcpTable (IPv4 and IPv6, all processes) every 100 ms from 1 s before to 1.5 s after recognition. Read only; no networking is added.",
            "limits": "A connection shorter than 100 ms can be missed, and a recogniser service in another process opens its own connections (look at the process names). UDP/QUIC is not covered. Cross-check with Resource Monitor > Network.",
            "background_before_recognition": background.len(),
            "new_connections": new_count,
            "new_connection_list": new_conns,
        });
        let h = heard.lock().map(|h| (h.first_ms, h.max_len, h.count)).unwrap_or((None, 0, 0));
        match outcome {
            Err(e) => {
                let mut r = fail(step, "Recognising", &e);
                r.data["network"] = net;
                r.data["hypothesis_events"] = json!(h.2);
                r
            }
            Ok(res) => {
                let status = res.Status().map(|s| s.0).unwrap_or(10);
                let confidence = res.Confidence().map(|c| c.0).ok();
                let raw = res.RawConfidence().ok();
                let final_len = res.Text().map(|t| text_len(&t.to_string())).unwrap_or(0);
                // `res` goes out of scope with the text; nothing keeps it.
                let detail = if status == 0 {
                    format!(
                        "Heard {final_len} characters, confidence {}, {} ms to the first partial result, {total_ms} ms in all, {new_count} new network connection(s) seen. Text is not shown or stored.",
                        confidence.map(confidence_name).unwrap_or("unknown"),
                        h.0.map(|m| m.to_string()).unwrap_or_else(|| "no".into()),
                    )
                } else {
                    format!("Recognition ended with {} after {total_ms} ms; {new_count} new network connection(s) seen.", status_name(status))
                };
                mk(
                    Outcome::Manual,
                    detail,
                    json!({
                        "grammar": if list { "list (on device, documented)" } else { "dictation (online, documented)" },
                        "status": status_name(status),
                        "confidence": confidence.map(confidence_name),
                        "raw_confidence": raw,
                        "text_length": final_len,
                        "text_kept": false,
                        "longest_partial_length": h.1,
                        "hypothesis_events": h.2,
                        "ms_to_first_partial": h.0,
                        "ms_total": total_ms,
                        "network": net,
                        "owner_check": "New connections from SpeechRuntime.exe, svchost.exe or this app during recognition mean audio may have left the PC. None, with Online speech recognition OFF and Wi-Fi unplugged, is the local-first pass.",
                    }),
                )
            }
        }
    }

    fn open_settings(step: &str, uri: &str) -> Report {
        let w = reg::wide(uri);
        let open = reg::wide("open");
        // SAFETY: both strings are NUL terminated and outlive the call.
        let h = unsafe { ShellExecuteW(None, PCWSTR(open.as_ptr()), PCWSTR(w.as_ptr()), PCWSTR::null(), PCWSTR::null(), SW_SHOWNORMAL) };
        let code = h.0 as isize;
        if code > 32 {
            Report::new("dictation", step, Outcome::Manual, format!("Asked Windows to open {uri}. Look at the screen: Settings should show the page."))
                .with_data(json!({ "uri": uri, "shell_execute_result": code }))
        } else {
            Report::new("dictation", step, Outcome::Fail, format!("ShellExecuteW could not open {uri}: code {code}."))
                .with_data(json!({ "uri": uri, "shell_execute_result": code }))
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn step_names_split() {
        assert_eq!(split_step("listen"), ("listen", None));
        assert_eq!(split_step("listen:list"), ("listen", Some("list")));
        for s in STEPS {
            let (n, _) = split_step(s);
            assert!(["availability", "permission", "listen", "open_privacy_settings"].contains(&n));
        }
    }

    #[test]
    fn status_and_confidence_names() {
        assert_eq!(status_name(0), "Success");
        assert_eq!(status_name(6), "NetworkFailure");
        assert_eq!(status_name(10), "Unknown");
        assert_eq!(status_name(99), "Unrecognised status");
        assert_eq!(confidence_name(0), "High");
        assert_eq!(confidence_name(3), "Rejected");
    }

    #[test]
    fn hints_for_documented_codes_only() {
        assert!(hresult_hint(0x8004_5509).contains("Online speech recognition"));
        assert!(hresult_hint(0x8004_503A).contains("language"));
        assert_eq!(hresult_hint(0x1234_5678), "");
    }

    #[test]
    fn online_state_words() {
        assert_eq!(online_speech_state(Some(1)), "on");
        assert_eq!(online_speech_state(Some(0)), "off");
        assert_eq!(online_speech_state(None), "not set (never asked)");
    }

    #[test]
    fn consent_deny_wins() {
        let c = |p, a, b, d, t| consent_state(p, a, b, d, t);
        assert_eq!(c(None, None, Some("Allow"), Some("Allow"), None), Consent::Allowed);
        assert_eq!(c(None, None, Some("Allow"), Some("Deny"), None), Consent::Denied);
        assert_eq!(c(None, None, Some("Allow"), Some("Allow"), Some("deny")), Consent::Denied);
        assert_eq!(c(None, Some("Deny"), Some("Allow"), None, None), Consent::Denied);
        assert_eq!(c(Some(2), None, Some("Allow"), Some("Allow"), None), Consent::DeniedByPolicy);
        assert_eq!(c(None, None, None, None, None), Consent::Unknown);
        assert_eq!(c(None, Some("Allow"), None, None, None), Consent::Allowed);
        assert_eq!(c(Some(1), None, None, None, None), Consent::Unknown);
    }

    #[test]
    fn advice_mentions_settings_page_when_denied() {
        assert!(consent_advice(Consent::Denied).contains(MIC_PAGE));
        assert!(consent_advice(Consent::DeniedByPolicy).contains("administrator"));
    }

    #[test]
    fn nonpackaged_key_round_trip() {
        let exe = r"C:\Program Files\Annote\annote.exe";
        let k = nonpackaged_key_name(exe);
        assert_eq!(k, "C:#Program Files#Annote#annote.exe");
        assert_eq!(exe_from_nonpackaged_key(&k), exe);
    }

    #[test]
    fn token_language_ids() {
        assert_eq!(lcid_from_token("MS-1033-80-DESK"), Some(1033));
        assert_eq!(lcid_from_token("MS-2057-80-DESK"), Some(2057));
        assert_eq!(lcid_from_token("garbage"), None);
        assert_eq!(lcid_from_token("MS-xx-80"), None);
    }

    #[test]
    fn text_length_counts_characters_not_bytes() {
        assert_eq!(text_len(""), 0);
        assert_eq!(text_len("héllo"), 5);
    }

    #[test]
    fn timespan_is_100ns_ticks() {
        assert_eq!(timespan_ticks(1.0), 10_000_000);
        assert_eq!(timespan_ticks(1.5), 15_000_000);
    }

    #[test]
    fn verdicts() {
        let f = |rec, list, dict, acc| Facts { recogniser_created: rec, list_compiles: list, dictation_compiles: dict, online_accepted: acc };
        assert_eq!(local_first_verdict(&f(false, true, true, Some(1))), Verdict::NoRecogniser);
        assert_eq!(local_first_verdict(&f(true, false, false, Some(1))), Verdict::NoRecogniser);
        assert_eq!(local_first_verdict(&f(true, true, false, Some(0))), Verdict::ListOnly);
        assert_eq!(local_first_verdict(&f(true, true, true, Some(1))), Verdict::FreeTextOnline);
        assert_eq!(local_first_verdict(&f(true, true, true, Some(0))), Verdict::FreeTextUnverified);
        assert_eq!(local_first_verdict(&f(true, false, true, None)), Verdict::FreeTextUnverified);
        assert!(Verdict::FreeTextOnline.statement().contains("drop the mic button"));
    }

    #[test]
    fn engines_cover_every_option_in_the_brief() {
        let all: String = ENGINES.iter().map(|e| e.0).collect::<Vec<_>>().join("|");
        assert!(all.contains("SpeechRecognition") && all.contains("Win+H") && all.contains("SAPI"));
        assert!(ENGINES.iter().all(|e| !e.1.is_empty() && !e.2.is_empty()));
    }

    fn tcp4_row(state: u32, remote: [u8; 4], port: u16, pid: u32) -> Vec<u8> {
        let mut r = Vec::new();
        r.extend(state.to_le_bytes());
        r.extend([192, 168, 1, 5]);
        r.extend([0xC3, 0x50, 0, 0]);
        r.extend(remote);
        r.extend(port.to_be_bytes());
        r.extend([0, 0]);
        r.extend(pid.to_le_bytes());
        r
    }

    #[test]
    fn parses_tcp4_rows() {
        let mut buf = 2u32.to_le_bytes().to_vec();
        buf.extend(tcp4_row(TCP_ESTABLISHED, [20, 50, 80, 213], 443, 4321));
        buf.extend(tcp4_row(TCP_ESTABLISHED, [127, 0, 0, 1], 5000, 99));
        let rows = parse_tcp4_table(&buf);
        assert_eq!(rows.len(), 2);
        assert_eq!(rows[0], Conn { pid: 4321, remote: "20.50.80.213".into(), port: 443, state: 5 });
        assert!(live_remote(&rows[0]));
        assert!(!live_remote(&rows[1]), "loopback is not a network connection");
    }

    #[test]
    fn truncated_tcp4_table_does_not_panic() {
        let mut buf = 5u32.to_le_bytes().to_vec();
        buf.extend(tcp4_row(5, [1, 2, 3, 4], 80, 1));
        buf.extend([0u8; 7]);
        assert_eq!(parse_tcp4_table(&buf).len(), 1);
        assert!(parse_tcp4_table(&[]).is_empty());
        assert!(parse_tcp4_table(&[1, 0]).is_empty());
    }

    #[test]
    fn parses_tcp6_rows() {
        let mut row = vec![0u8; 56];
        row[24..40].copy_from_slice(&std::net::Ipv6Addr::new(0x2603, 0x1030, 0, 0, 0, 0, 0, 1).octets());
        row[44..46].copy_from_slice(&443u16.to_be_bytes());
        row[48..52].copy_from_slice(&TCP_ESTABLISHED.to_le_bytes());
        row[52..56].copy_from_slice(&777u32.to_le_bytes());
        let mut buf = 1u32.to_le_bytes().to_vec();
        buf.extend(row);
        let rows = parse_tcp6_table(&buf);
        assert_eq!(rows, vec![Conn { pid: 777, remote: "2603:1030::1".into(), port: 443, state: 5 }]);
        assert!(live_remote(&rows[0]));
    }

    #[test]
    fn only_syn_sent_and_established_count() {
        let c = |state| Conn { pid: 1, remote: "8.8.8.8".into(), port: 53, state };
        assert!(live_remote(&c(TCP_SYN_SENT)));
        assert!(live_remote(&c(TCP_ESTABLISHED)));
        assert!(!live_remote(&c(1)), "listening");
        assert!(!live_remote(&c(11)), "time wait");
        let unspecified = Conn { pid: 1, remote: "0.0.0.0".into(), port: 0, state: 5 };
        assert!(!live_remote(&unspecified));
    }

    #[test]
    fn new_since_ignores_what_was_already_there() {
        let a = Conn { pid: 1, remote: "1.1.1.1".into(), port: 443, state: 5 };
        let b = Conn { pid: 2, remote: "2.2.2.2".into(), port: 443, state: 5 };
        let before: std::collections::BTreeSet<ConnKey> = [conn_key(&a)].into();
        let fresh = new_since(&before, &[a, b.clone()]);
        assert_eq!(fresh, vec![b]);
    }
}
