//! Dates as whole seconds since 1970-01-01 UTC, and the two text forms the app writes.
//!
//! The item file keeps whole seconds (AGENTS.md "Data format"), so the core never holds a fraction.
//! No time zone database: the one local-time form (`stamp`) takes the offset from the shell.

/// Days since 1970-01-01 for a civil date. Day and month may overflow the way Foundation lets them
/// (April 31 is May 1, February 29 of a common year is March 1).
fn days_from_civil(y: i64, m: i64, d: i64) -> i64 {
    let y = if m <= 2 { y - 1 } else { y };
    let era = y.div_euclid(400);
    let yoe = y - era * 400;
    let mp = (m + 9) % 12;
    let doy = (153 * mp + 2) / 5;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    era * 146_097 + doe - 719_468 + (d - 1)
}

/// (year, month, day, hour, minute, second, weekday) for seconds since the epoch. Weekday: 1 = Monday ... 7 = Sunday.
pub fn civil(secs: i64) -> (i64, u32, u32, u32, u32, u32, u32) {
    let days = secs.div_euclid(86_400);
    let rem = secs.rem_euclid(86_400);
    let z = days + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = (doy - (153 * mp + 2) / 5 + 1) as u32;
    let m = if mp < 10 { mp + 3 } else { mp - 9 } as u32;
    let y = yoe + era * 400 + i64::from(m <= 2);
    let wd = ((days + 3).rem_euclid(7) + 1) as u32; // 1970-01-01 was a Thursday
    (y, m, d, (rem / 3600) as u32, (rem % 3600 / 60) as u32, (rem % 60) as u32, wd)
}

/// `2026-12-14T09:30:05Z`, as `ISO8601DateFormatter` with `.withInternetDateTime`.
pub fn format_iso(secs: i64) -> String {
    let (y, mo, d, h, mi, s, _) = civil(secs);
    format!("{y:04}-{mo:02}-{d:02}T{h:02}:{mi:02}:{s:02}Z")
}

/// `20261214-093005`, the start of an item's file name. `offset` is the local UTC offset in seconds that the
/// Mac app gets from the system time zone.
pub fn stamp(secs: i64, offset: i64) -> String {
    let (y, mo, d, h, mi, s, _) = civil(secs + offset);
    format!("{y:04}{mo:02}{d:02}-{h:02}{mi:02}{s:02}")
}

/// `ISO8601DateFormatter().date(from:)` with its default options. nil when Foundation gives nil.
///
/// Measured on macOS: it is lenient, so this copies what was measured rather than the format. It accepts a
/// one-digit month, day or hour, a lower case `z`, an offset with or without a colon or with hours only, any
/// text after the zone, and a day that overflows. It refuses a fraction of a second, a missing zone, a date
/// with no time, a lower case `t`, month 13, hour 25, minute or second 60.
pub fn parse_iso(text: &str) -> Option<i64> {
    let b = text.trim_start().as_bytes();
    let mut i = 0;
    let num = |i: &mut usize, min: usize, max: usize| -> Option<i64> {
        let s = *i;
        while *i < b.len() && *i - s < max && b[*i].is_ascii_digit() {
            *i += 1;
        }
        if *i - s < min {
            return None;
        }
        std::str::from_utf8(&b[s..*i]).ok()?.parse().ok()
    };
    let lit = |i: &mut usize, c: u8| -> Option<()> {
        (b.get(*i) == Some(&c)).then(|| *i += 1)
    };
    let y = num(&mut i, 1, 6)?;
    lit(&mut i, b'-')?;
    let mo = num(&mut i, 1, 2)?;
    lit(&mut i, b'-')?;
    let d = num(&mut i, 1, 2)?;
    lit(&mut i, b'T')?;
    let h = num(&mut i, 1, 2)?;
    lit(&mut i, b':')?;
    let mi = num(&mut i, 2, 2)?;
    lit(&mut i, b':')?;
    let s = num(&mut i, 2, 2)?;
    if !(1..=12).contains(&mo) || !(1..=31).contains(&d) || h > 24 || mi > 59 || s > 59 {
        return None;
    }
    let off = match b.get(i)? {
        b'Z' | b'z' => 0,
        sign @ (b'+' | b'-') => {
            i += 1;
            let oh = num(&mut i, 1, 2)?;
            if b.get(i) == Some(&b':') {
                i += 1;
            }
            let om = num(&mut i, 2, 2).unwrap_or(0);
            let t = oh * 3600 + om * 60;
            if *sign == b'-' { -t } else { t }
        }
        _ => return None,
    };
    Some(days_from_civil(y, mo, d) * 86_400 + h * 3600 + mi * 60 + s - off)
}

/// The ISO week an instant falls in, as `(week-year, week)`. Weeks start on Monday and week 1 holds the first Thursday.
pub fn iso_week(secs: i64) -> (i64, u32) {
    let (y, m, d, _, _, _, wd) = civil(secs);
    let ordinal = days_from_civil(y, i64::from(m), i64::from(d)) - days_from_civil(y, 1, 1) + 1;
    let w = (ordinal - i64::from(wd) + 10).div_euclid(7);
    if w < 1 {
        (y - 1, weeks_in_year(y - 1))
    } else if w > i64::from(weeks_in_year(y)) {
        (y + 1, 1)
    } else {
        (y, w as u32)
    }
}

fn weeks_in_year(y: i64) -> u32 {
    let p = |y: i64| (y + y.div_euclid(4) - y.div_euclid(100) + y.div_euclid(400)).rem_euclid(7);
    if p(y) == 4 || p(y - 1) == 3 {
        53
    } else {
        52
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn round_trips_through_text() {
        for s in [0, 1, 1_797_240_605, -1, -62_135_769_600, 951_782_400] {
            assert_eq!(parse_iso(&format_iso(s)), Some(s), "{s}");
        }
        assert_eq!(format_iso(1_797_240_605), "2026-12-14T09:30:05Z");
    }

    #[test]
    fn reads_what_foundation_reads() {
        // Measured with ISO8601DateFormatter on macOS 27.
        assert_eq!(parse_iso("2026-12-14T09:30:05+02:00"), Some(1_797_233_405));
        assert_eq!(parse_iso("2026-12-14T09:30:05+0200"), Some(1_797_233_405));
        assert_eq!(parse_iso("2026-12-14T09:30:05+2"), Some(1_797_233_405));
        assert_eq!(parse_iso("2026-12-14T09:30:05-05:00"), Some(1_797_258_605));
        assert_eq!(parse_iso("2026-12-14T09:30:05z"), Some(1_797_240_605));
        assert_eq!(parse_iso("2026-02-29T09:30:05Z"), Some(1_772_357_405));
        assert_eq!(parse_iso("2026-04-31T09:30:05Z"), Some(1_777_627_805));
        assert_eq!(parse_iso("2026-12-14T24:01:00Z"), Some(1_797_292_860));
        assert_eq!(parse_iso("2026-12-14T9:30:05Z"), Some(1_797_240_605));
        assert_eq!(parse_iso(" 2026-12-14T09:30:05Z"), Some(1_797_240_605));
        assert_eq!(parse_iso("2026-12-14T09:30:05ZZ"), Some(1_797_240_605));
    }

    #[test]
    fn refuses_what_foundation_refuses() {
        for bad in [
            "2026-12-14T09:30:05.250Z",
            "2026-12-14",
            "2026-12-14T09:30:05",
            "2026-12-14t09:30:05Z",
            "2026-13-14T09:30:05Z",
            "2026-12-32T09:30:05Z",
            "2026-12-14T25:00:00Z",
            "2026-12-14T09:60:05Z",
            "2026-12-14T09:30:60Z",
            "2026-12-14 09:30:05Z",
            "",
        ] {
            assert_eq!(parse_iso(bad), None, "{bad:?}");
        }
    }

    #[test]
    fn stamp_uses_the_offset() {
        assert_eq!(stamp(1_797_240_605, 0), "20261214-093005");
        assert_eq!(stamp(1_797_240_605, 3600), "20261214-103005");
    }

    #[test]
    fn iso_weeks() {
        assert_eq!(iso_week(parse_iso("2026-12-14T00:00:00Z").unwrap()), (2026, 51));
        assert_eq!(iso_week(parse_iso("2021-01-03T00:00:00Z").unwrap()), (2020, 53));
        assert_eq!(iso_week(parse_iso("2024-12-30T00:00:00Z").unwrap()), (2025, 1));
    }
}
