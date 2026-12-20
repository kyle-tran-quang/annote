//! Agent setup rules and snippet generator.
//! Ported from `Sources/AnnoteCore/AgentSetup.swift`.

pub const REMOTE_URL: &str = "https://mcp.figma.com/mcp";
pub const AFTER_PASTE: &str = "Then sign in to Figma.";

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AgentSetupEntry {
    pub name: &'static str,
    pub text: &'static str,
    pub where_to_paste: Option<&'static str>,
}

pub const ENTRIES: [AgentSetupEntry; 5] = [
    AgentSetupEntry {
        name: "Claude Code",
        text: "claude mcp add --transport http figma https://mcp.figma.com/mcp",
        where_to_paste: Some("Terminal"),
    },
    AgentSetupEntry {
        name: "Codex",
        text: "codex mcp add figma --url https://mcp.figma.com/mcp",
        where_to_paste: Some("Terminal"),
    },
    AgentSetupEntry {
        name: "Cursor",
        text: "{\n  \"mcpServers\": {\n    \"figma\": {\n      \"url\": \"https://mcp.figma.com/mcp\"\n    }\n  }\n}",
        where_to_paste: None,
    },
    AgentSetupEntry {
        name: "VS Code",
        text: "{\n  \"inputs\": [],\n  \"servers\": {\n    \"figma\": {\n      \"url\": \"https://mcp.figma.com/mcp\",\n      \"type\": \"http\"\n    }\n  }\n}",
        where_to_paste: Some("mcp.json"),
    },
    AgentSetupEntry {
        name: "Other",
        text: REMOTE_URL,
        where_to_paste: None,
    },
];

pub fn entry_named(name: &str) -> Option<&'static AgentSetupEntry> {
    ENTRIES.iter().find(|e| e.name == name)
}

pub mod custom {
    pub const AGENTS: [&str; 3] = ["Claude Code", "Cursor", "VS Code"];

    pub fn clean_name(raw: &str) -> Option<String> {
        let t = raw.trim().to_lowercase();
        let mapped: String = t
            .chars()
            .map(|c| if c.is_ascii_lowercase() || c.is_ascii_digit() || c == '-' || c == '_' { c } else { '-' })
            .collect();
        let parts: Vec<&str> = mapped.split('-').filter(|p| !p.is_empty()).collect();
        let out = parts.join("-");
        if out.is_empty() {
            None
        } else {
            Some(out.chars().take(40).collect())
        }
    }

    pub fn clean_url(raw: &str) -> Option<String> {
        let t = raw.trim();
        if t.is_empty() || t.len() > 300 {
            return None;
        }
        let banned = " \t\r\n\"'`\\$;&|<>(){}*!#";
        if t.chars().any(|c| banned.contains(c)) {
            return None;
        }
        let (scheme, rest) = t.split_once("://")?;
        let scheme = scheme.to_lowercase();
        let host = rest.split(['/', '?', ':', '#']).next()?;
        if host.is_empty() {
            return None;
        }
        let local = host == "127.0.0.1" || host == "localhost";
        if scheme == "https" || (scheme == "http" && local) {
            Some(t.to_string())
        } else {
            None
        }
    }

    pub fn text(agent: &str, raw_name: &str, raw_url: &str) -> Option<String> {
        if !AGENTS.contains(&agent) {
            return None;
        }
        let name = clean_name(raw_name)?;
        let url = clean_url(raw_url)?;
        match agent {
            "Claude Code" => Some(format!("claude mcp add --transport http {name} {url}")),
            "Cursor" => Some(format!("{{\n  \"mcpServers\": {{\n    \"{name}\": {{\n      \"url\": \"{url}\"\n    }}\n  }}\n}}")),
            "VS Code" => Some(format!("{{\n  \"inputs\": [],\n  \"servers\": {{\n    \"{name}\": {{\n      \"url\": \"{url}\",\n      \"type\": \"http\"\n    }}\n  }}\n}}")),
            _ => None,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn entries_list_contains_expected_agents() {
        assert_eq!(ENTRIES.len(), 5);
        assert_eq!(entry_named("Claude Code").unwrap().where_to_paste, Some("Terminal"));
        assert_eq!(entry_named("VS Code").unwrap().where_to_paste, Some("mcp.json"));
    }

    #[test]
    fn custom_clean_name_and_url() {
        assert_eq!(custom::clean_name(" My Server! "), Some("my-server".to_string()));
        assert_eq!(custom::clean_url("https://example.com/mcp"), Some("https://example.com/mcp".to_string()));
        assert_eq!(custom::clean_url("http://localhost:3000/mcp"), Some("http://localhost:3000/mcp".to_string()));
        assert_eq!(custom::clean_url("http://example.com/mcp"), None);
        assert_eq!(custom::clean_url("https://example.com/mcp; rm -rf"), None);
    }
}
