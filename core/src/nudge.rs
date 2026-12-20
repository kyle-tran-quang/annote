//! The nudge (PRD 5.20): one line in the island, at a pause, after a stretch of real work with nothing saved (`Nudge.swift`).
//! Only the rules live here, so they can be checked without a clock, a window or a timer.
//!
//! Dates are whole seconds since 1970. Swift takes a `Calendar`; here the shell passes `offset`, the local UTC offset in
//! seconds, and a day is 86 400 s (a day that is 23 or 25 hours long at a daylight saving change is not modelled).

pub const AFTER_MINUTES: i64 = 45;
pub const PER_DAY: i64 = 2;
pub const QUIET_DAYS: i64 = 7;
/// Seconds. Input this recently makes the minute count.
pub const ACTIVE_WITHIN: f64 = 120.0;
/// Seconds. No key for this long before it may show.
pub const PAUSE_FOR: f64 = 3.0;

const DAY: i64 = 86_400;

/// What the rules remember. App state, not a vault file: the shell stores it in its own format.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct State {
    /// Start of the day the counts below belong to.
    pub day: Option<i64>,
    /// Active minutes since the last save, today. This is the number the line says.
    pub active_since_save: i64,
    /// Active minutes since the nudge last showed, or since the last save.
    pub active_since_nudge: i64,
    pub shown_today: i64,
    pub last_dismissed_day: Option<i64>,
    /// Days in a row the nudge was dismissed with no save between.
    pub streak: i64,
    pub quiet_until: Option<i64>,
    /// The newest save this state has seen, so a new one is noticed.
    pub seen_save: Option<i64>,
}

/// `Calendar.startOfDay(for:)` at a fixed UTC offset.
pub fn start_of_day(t: i64, offset: i64) -> i64 {
    (t + offset).div_euclid(DAY) * DAY - offset
}

/// One minute passed. Returns the minutes to say when the nudge should show now, otherwise None. Changes `s`.
/// - `idle`: seconds since any input. `since_key`: seconds since the last key.
/// - `last_save`: the newest item in any project, None when nothing was ever saved.
/// - `ready`: the island is quiet and saving is not paused.
pub fn tick(s: &mut State, now: i64, idle: f64, since_key: f64, last_save: Option<i64>, ready: bool, offset: i64) -> Option<i64> {
    let today = start_of_day(now, offset);
    if s.day != Some(today) {
        s.day = Some(today);
        s.active_since_save = 0;
        s.active_since_nudge = 0;
        s.shown_today = 0;
    }
    if let Some(ls) = last_save {
        if Some(ls) != s.seen_save {
            // A save made since the last look starts the wait again and clears a long quiet. The first look only records it.
            if s.seen_save.is_some() {
                s.active_since_save = 0;
                s.active_since_nudge = 0;
                s.streak = 0;
                s.quiet_until = None;
            }
            s.seen_save = Some(ls);
        }
    }
    if idle < ACTIVE_WITHIN {
        s.active_since_save += 1;
        s.active_since_nudge += 1;
    }

    if last_save.is_none() || !ready || s.active_since_nudge < AFTER_MINUTES || since_key < PAUSE_FOR || s.shown_today >= PER_DAY {
        return None;
    }
    if let Some(d) = s.last_dismissed_day {
        if start_of_day(d, offset) == today {
            return None;
        }
    }
    if let Some(q) = s.quiet_until {
        if now < q {
            return None;
        }
    }
    s.shown_today += 1;
    s.active_since_nudge = 0;
    Some(s.active_since_save)
}

/// The person pressed Dismiss: quiet for the rest of today, and after a second day in a row, for a week.
pub fn dismiss(s: &mut State, now: i64, offset: i64) {
    let today = start_of_day(now, offset);
    match s.last_dismissed_day {
        Some(last) if last != today => {
            s.streak = if (today - last).div_euclid(DAY) == 1 && (today - last).rem_euclid(DAY) == 0 { s.streak + 1 } else { 1 };
        }
        None => s.streak = 1,
        _ => {}
    }
    s.last_dismissed_day = Some(today);
    if s.streak >= 2 {
        s.quiet_until = Some(now + QUIET_DAYS * DAY);
    }
}

/// How long, in the island's words: minutes up to 89, then whole hours.
pub fn ago(minutes: i64) -> String {
    if minutes < 90 {
        return format!("{minutes} {}", if minutes == 1 { "minute" } else { "minutes" });
    }
    format!("{} hours", (minutes as f64 / 60.0).round() as i64)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::date::parse_iso;
    use crate::testkit::*;
    use serde_json::Value as J;

    fn date(v: &J) -> Option<i64> {
        v.as_str().map(|s| parse_iso(s).unwrap_or_else(|| panic!("date {s}")))
    }

    fn state(v: &J) -> State {
        State {
            day: date(&v["day"]),
            active_since_save: v["activeSinceSave"].as_i64().unwrap(),
            active_since_nudge: v["activeSinceNudge"].as_i64().unwrap(),
            shown_today: v["shownToday"].as_i64().unwrap(),
            last_dismissed_day: date(&v["lastDismissedDay"]),
            streak: v["streak"].as_i64().unwrap(),
            quiet_until: date(&v["quietUntil"]),
            seen_save: date(&v["seenSave"]),
        }
    }

    #[test]
    fn ago_cases() {
        let cs = cases("nudge/ago.json");
        assert!(!cs.is_empty());
        for c in cs {
            assert_eq!(ago(c["input"]["minutes"].as_i64().unwrap()), c["expected"].as_str().unwrap(), "{}", name(&c));
        }
    }

    #[test]
    fn default_state() {
        let f = load("nudge/state-default.json");
        let e: J = serde_json::from_str(f["encoded"].as_str().unwrap()).unwrap();
        let d = State::default();
        assert_eq!(d.active_since_save, e["activeSinceSave"].as_i64().unwrap());
        assert_eq!(d.active_since_nudge, e["activeSinceNudge"].as_i64().unwrap());
        assert_eq!(d.shown_today, e["shownToday"].as_i64().unwrap());
        assert_eq!(d.streak, e["streak"].as_i64().unwrap());
        assert!(d.day.is_none() && d.last_dismissed_day.is_none() && d.quiet_until.is_none() && d.seen_save.is_none());
    }

    #[test]
    fn ticks() {
        let f = load("nudge/ticks.json");
        let k = &f["constants"];
        assert_eq!(AFTER_MINUTES, k["afterMinutes"].as_i64().unwrap());
        assert_eq!(PER_DAY, k["perDay"].as_i64().unwrap());
        assert_eq!(QUIET_DAYS, k["quietDays"].as_i64().unwrap());
        assert_eq!(ACTIVE_WITHIN, k["activeWithin"].as_f64().unwrap());
        assert_eq!(PAUSE_FOR, k["pauseFor"].as_f64().unwrap());
        let scripts = f["scripts"].as_array().unwrap();
        assert_eq!(scripts.len(), 13);
        for sc in scripts {
            let n = sc["name"].as_str().unwrap();
            let mut s = State::default();
            for (i, t) in sc["ticks"].as_array().unwrap().iter().enumerate() {
                if let Some(at) = date(&t["dismissAt"]) {
                    dismiss(&mut s, at, 0);
                } else {
                    let got = tick(
                        &mut s,
                        date(&t["now"]).unwrap(),
                        t["idle"].as_f64().unwrap(),
                        t["sinceKey"].as_f64().unwrap(),
                        date(&t["lastSave"]),
                        t["ready"].as_bool().unwrap(),
                        0,
                    );
                    assert_eq!(got, t["minutes"].as_i64(), "{n} tick {i}");
                }
                assert_eq!(s, state(&t["state"]), "{n} tick {i}");
            }
        }
    }
}
