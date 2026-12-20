//! Finds a modifier key tapped twice (`DoubleTap.swift`). Pure: it is fed samples, so it needs no keyboard and no clock.
//!
//! A sample is the time in seconds, the modifiers held now (Carbon bits), and `activity`: a count that goes up on every key
//! press, mouse press or scroll anywhere. A tap is one modifier going down alone and coming up within `MAX_HOLD`, with
//! nothing else in between. Two taps, the second starting within `GAP` of the first one's release, is a double tap. It
//! fires when the second tap is released.

use crate::hotkey::{CMD, CONTROL, OPTION, SHIFT, TAPPABLE};

pub const MAX_HOLD: f64 = 0.35;
pub const GAP: f64 = 0.4;
pub const ALL: u32 = CONTROL | OPTION | SHIFT | CMD;

#[derive(Debug, Clone, Copy)]
enum Phase {
    Idle,
    /// One modifier is held, alone.
    Down { modifier: u32, since: f64, activity: i64, first: bool },
    /// The first tap is done, waiting for the second.
    Between { modifier: u32, released: f64, activity: i64 },
    /// Something else was pressed. Wait for all keys up.
    Spoiled,
}

#[derive(Debug, Clone)]
pub struct DoubleTapDetector {
    /// The modifier to watch, or None to watch all four.
    pub target: Option<u32>,
    phase: Phase,
}

impl DoubleTapDetector {
    pub fn new(target: Option<u32>) -> Self {
        DoubleTapDetector { target, phase: Phase::Idle }
    }

    /// Returns the modifier that was tapped twice, once, at the release of the second tap.
    pub fn feed(&mut self, time: f64, held: u32, activity: i64) -> Option<u32> {
        let held = held & ALL;
        match self.phase {
            Phase::Spoiled => {
                if held == 0 {
                    self.phase = Phase::Idle;
                }
                None
            }
            Phase::Idle => {
                if held == 0 {
                    return None;
                }
                self.phase = match self.single(held) {
                    Some(m) => Phase::Down { modifier: m, since: time, activity, first: true },
                    None => Phase::Spoiled,
                };
                None
            }
            Phase::Down { modifier: m, since, activity: start, first } => {
                if held == m {
                    // Still held. A key, click or scroll meanwhile, or held too long, means it is not a tap.
                    if activity != start || time - since > MAX_HOLD {
                        self.phase = Phase::Spoiled;
                    }
                    return None;
                }
                if held != 0 {
                    self.phase = Phase::Spoiled;
                    return None;
                }
                // Released.
                if activity != start || time - since > MAX_HOLD {
                    self.phase = Phase::Idle;
                    return None;
                }
                if first {
                    self.phase = Phase::Between { modifier: m, released: time, activity };
                    return None;
                }
                self.phase = Phase::Idle;
                Some(m)
            }
            Phase::Between { modifier: m, released, activity: rested } => {
                if activity != rested || time - released > GAP {
                    self.phase = Phase::Idle;
                    return self.feed(time, held, activity);
                }
                if held == 0 {
                    return None;
                }
                self.phase = if held == m { Phase::Down { modifier: m, since: time, activity, first: false } } else { Phase::Spoiled };
                None
            }
        }
    }

    pub fn reset(&mut self) {
        self.phase = Phase::Idle;
    }

    /// The one modifier in `held`, if `held` is exactly one that this detector watches.
    fn single(&self, held: u32) -> Option<u32> {
        if !TAPPABLE.iter().any(|(b, _)| *b == held) {
            return None;
        }
        match self.target {
            Some(t) if t != held => None,
            _ => Some(held),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testkit::*;

    #[test]
    fn scripts() {
        let f = load("double-tap/detector.json");
        assert_eq!(f["constants"]["maxHold"].as_f64().unwrap(), MAX_HOLD);
        assert_eq!(f["constants"]["gap"].as_f64().unwrap(), GAP);
        assert_eq!(f["constants"]["all"].as_u64().unwrap(), u64::from(ALL));
        let cs = f["cases"].as_array().unwrap();
        assert!(!cs.is_empty());
        for c in cs {
            let mut d = DoubleTapDetector::new(c["input"]["target"].as_u64().map(|t| t as u32));
            let mut fired = Vec::new();
            for (i, s) in c["input"]["samples"].as_array().unwrap().iter().enumerate() {
                if s["reset"].as_bool() == Some(true) {
                    d.reset();
                    continue;
                }
                let r = d.feed(s["time"].as_f64().unwrap(), s["held"].as_u64().unwrap() as u32, s["activity"].as_i64().unwrap());
                if let Some(m) = r {
                    fired.push(serde_json::json!({"modifier": m, "sample": i}));
                }
            }
            assert_eq!(serde_json::Value::Array(fired), c["expected"]["fired"], "{}", name(c));
        }
    }
}
