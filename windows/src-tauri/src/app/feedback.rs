//! AREA: feedback. Owner: feedback & updater agent.
//! Ported from `Sources/AnnoteCore/Feedback.swift`.
//! The POST itself is `services::Net::post_feedback`. This file only decides what to send and reads the answer.

pub const ENDPOINT: &str = "https://formspree.io/f/xeakevwo";
pub const MAX_LENGTH: usize = 5000;

#[derive(Debug, Clone, Copy, PartialEq, Eq, serde::Serialize, serde::Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub enum FeedbackStatus {
    #[default]
    Idle,
    Sending,
    Sent,
    BadEmail,
    Failed,
}

/// What pressing Send does before any network is used.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Prepared {
    /// Nothing typed: nothing happens.
    Idle,
    BadEmail,
    Failed,
    /// The JSON body to POST.
    Post(String),
}

/// An email address shaped like name@host.tld.
pub fn valid_email(s: &str) -> bool {
    let s = s.trim();
    if s.is_empty() || s.len() > 254 {
        return false;
    }
    let parts: Vec<&str> = s.split('@').collect();
    if parts.len() != 2 {
        return false;
    }
    let (user, domain) = (parts[0], parts[1]);
    if user.is_empty() || user.contains(char::is_whitespace) {
        return false;
    }
    if domain.is_empty() || domain.contains(char::is_whitespace) {
        return false;
    }
    let dom_parts: Vec<&str> = domain.split('.').collect();
    dom_parts.len() >= 2 && !dom_parts.iter().any(|p| p.is_empty())
}

/// Builds the JSON payload for Formspree.
pub fn payload(message: &str, email: &str) -> Option<String> {
    let m = message.trim();
    let e = email.trim();
    if m.is_empty() {
        return None;
    }
    let capped: String = m.chars().take(MAX_LENGTH).collect();
    let mut obj = serde_json::Map::new();
    obj.insert("_subject".to_string(), serde_json::Value::String("Annote feedback (app)".to_string()));
    if !e.is_empty() {
        obj.insert("email".to_string(), serde_json::Value::String(e.to_string()));
    }
    obj.insert("message".to_string(), serde_json::Value::String(capped));
    obj.insert("source".to_string(), serde_json::Value::String("Annote app".to_string()));
    serde_json::to_string(&serde_json::Value::Object(obj)).ok()
}

/// Pure: checks the message and the address and builds the body.
pub fn prepare(message: &str, email: &str) -> Prepared {
    let m = message.trim();
    let e = email.trim();
    if m.is_empty() {
        return Prepared::Idle;
    }
    if !e.is_empty() && !valid_email(e) {
        return Prepared::BadEmail;
    }
    match payload(m, e) {
        Some(body) => Prepared::Post(body),
        None => Prepared::Failed,
    }
}

/// The answer of the POST: a 2xx code is Sent, anything else is Failed.
pub fn status_for(result: Result<u16, String>) -> FeedbackStatus {
    match result {
        Ok(code) if (200..300).contains(&code) => FeedbackStatus::Sent,
        _ => FeedbackStatus::Failed,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn valid_email_checks() {
        assert!(valid_email("user@example.com"));
        assert!(valid_email("kyle@annote.app"));
        assert!(!valid_email("plainaddress"));
        assert!(!valid_email("@missinguser.com"));
        assert!(!valid_email("user@.com"));
        assert!(!valid_email("user@domain"));
        assert!(!valid_email("user @domain.com"));
    }

    #[test]
    fn prepare_decides_before_any_network() {
        assert_eq!(prepare("   ", "test@example.com"), Prepared::Idle);
        assert_eq!(prepare("Great app!", "bad-email"), Prepared::BadEmail);
        let Prepared::Post(body) = prepare("Great app!", "test@example.com") else { panic!("expected a body") };
        assert!(body.contains("Great app!"));
        assert_eq!(prepare("Great app!", "  "), Prepared::Post(payload("Great app!", "").unwrap()));
    }

    #[test]
    fn status_for_reads_the_answer() {
        assert_eq!(status_for(Ok(200)), FeedbackStatus::Sent);
        assert_eq!(status_for(Ok(299)), FeedbackStatus::Sent);
        assert_eq!(status_for(Ok(302)), FeedbackStatus::Failed);
        assert_eq!(status_for(Ok(500)), FeedbackStatus::Failed);
        assert_eq!(status_for(Err("network error".into())), FeedbackStatus::Failed);
    }
}
