//! AREA: first-run. Owner: first-run agent.
//! Ported from `Sources/AnnoteApp/Settings/FirstRun.swift`.

use serde::{Deserialize, Serialize};

pub const DONE_KEY: &str = "firstRunDone";
pub const STEP_KEY: &str = "firstRunStep";

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub enum FirstRunStep {
    #[default]
    Welcome,
    Allow,
    Model,
    TryIt,
}

impl FirstRunStep {
    pub fn from_raw(s: &str) -> Option<FirstRunStep> {
        match s {
            "welcome" => Some(FirstRunStep::Welcome),
            "allow" | "name" => Some(FirstRunStep::Allow),
            "model" => Some(FirstRunStep::Model),
            "tryIt" => Some(FirstRunStep::TryIt),
            _ => None,
        }
    }

    pub fn raw(self) -> &'static str {
        match self {
            FirstRunStep::Welcome => "welcome",
            FirstRunStep::Allow => "allow",
            FirstRunStep::Model => "model",
            FirstRunStep::TryIt => "tryIt",
        }
    }
}

pub fn should_show(project_names: &[String], item_count: usize, done: bool) -> bool {
    project_names == ["My project"] && item_count == 0 && !done
}

pub fn step_at_launch(project_names: &[String], item_count: usize, done: bool, saved: Option<FirstRunStep>, granted: bool) -> Option<FirstRunStep> {
    if done {
        return None;
    }
    if let Some(s) = saved {
        if matches!(s, FirstRunStep::Allow | FirstRunStep::Model | FirstRunStep::TryIt) {
            if item_count > 0 {
                return None;
            }
            if s == FirstRunStep::Allow {
                return Some(FirstRunStep::Allow);
            }
            if s == FirstRunStep::Model {
                return Some(FirstRunStep::Model);
            }
            return if granted { Some(FirstRunStep::TryIt) } else { Some(FirstRunStep::Allow) };
        }
    }
    if !should_show(project_names, item_count, done) {
        return None;
    }
    Some(FirstRunStep::Welcome)
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FirstRunState {
    pub active: bool,
    pub step: FirstRunStep,
    pub screen_granted: bool,
    pub voice_granted: bool,
    pub replay: bool,
    pub finished: bool,
}

impl Default for FirstRunState {
    fn default() -> Self {
        FirstRunState {
            active: false,
            step: FirstRunStep::Welcome,
            screen_granted: true,
            voice_granted: true,
            replay: false,
            finished: false,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn should_show_only_for_pristine_single_project() {
        assert!(should_show(&["My project".into()], 0, false));
        assert!(!should_show(&["My project".into()], 1, false));
        assert!(!should_show(&["Studio".into()], 0, false));
        assert!(!should_show(&["My project".into()], 0, true));
    }

    #[test]
    fn step_at_launch_rules() {
        assert_eq!(step_at_launch(&["My project".into()], 0, false, None, true), Some(FirstRunStep::Welcome));
        assert_eq!(step_at_launch(&["My project".into()], 0, false, Some(FirstRunStep::Allow), false), Some(FirstRunStep::Allow));
        assert_eq!(step_at_launch(&["My project".into()], 0, false, Some(FirstRunStep::TryIt), false), Some(FirstRunStep::Allow));
        assert_eq!(step_at_launch(&["My project".into()], 0, false, Some(FirstRunStep::TryIt), true), Some(FirstRunStep::TryIt));
        assert_eq!(step_at_launch(&["My project".into()], 0, true, None, true), None);
    }
}
