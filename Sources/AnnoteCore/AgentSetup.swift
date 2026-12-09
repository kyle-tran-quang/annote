import Foundation

/// PRD 5.15, "Agent setup", reading A (open #16): Annote shows the config for an MCP the user already uses and puts it on the clipboard.
/// It never writes into another app's files and never runs a command. The user places the text.
///
/// 2026-12-09 (owner): "Give it a guide to connect with the Figma MCP and other MCPs as well." So this file has two parts:
///  1. `entries`: Figma's remote server, for each agent Figma's own page spells out. Copied from that page.
///  2. `Custom`: any other MCP server, from a name and an address, written in the shape each agent expects.
///
/// SOURCES, each read 2026-12-09. Nothing below was guessed, and NOTHING was RUN: no agent was configured with any of it.
/// - Figma, remote server: https://developers.figma.com/docs/figma-mcp-server/remote-server-installation/
/// - Claude Code, `claude mcp add`, `--transport http`, `--scope`, `/mcp`, and the rule that a JSON entry with a url and no type is an error:
///   https://code.claude.com/docs/en/mcp
/// - NOT looked up, so NOT offered as a fill-in: Codex's generic syntax, and any file path for Cursor. Cursor's docs address redirected to an
///   unrelated site, so it was not read. Where the guide says "paste" for Cursor, it names no file, because none was confirmed.
/// The list is data, not logic, so a changed command is an edit to this file and nothing else. These can change at any time.
public struct AgentSetupEntry: Equatable, Identifiable, Sendable {
    /// The agent's own name. Shown in the menu and used as the id.
    public var name: String
    /// What goes on the clipboard, exactly as the source gives it.
    public var text: String
    /// Where it goes, as the source states it. A short fixed phrase, or nil when the source gives none (then the guide says nothing).
    public var whereToPaste: String?
    public var id: String { name }
}

public enum AgentSetup {
    /// Figma's hosted server. The one address every Figma entry uses.
    public static let remoteURL = "https://mcp.figma.com/mcp"

    /// One entry per agent whose setup Figma's page spells out, then "Other" for any client that takes a URL.
    /// The shapes differ (a command, a command, JSON, different JSON, a bare URL), which is why this is a list and not one snippet.
    public static let entries: [AgentSetupEntry] = [
        AgentSetupEntry(name: "Claude Code", text: "claude mcp add --transport http figma \(remoteURL)", whereToPaste: "Terminal"),
        AgentSetupEntry(name: "Codex", text: "codex mcp add figma --url \(remoteURL)", whereToPaste: "Terminal"),
        // Cursor and VS Code both use JSON, with different keys. Do not merge them.
        AgentSetupEntry(name: "Cursor", text: """
            {
              "mcpServers": {
                "figma": {
                  "url": "\(remoteURL)"
                }
              }
            }
            """, whereToPaste: nil),                  // Figma's page names no file for Cursor, and Cursor's own docs were not read.
        AgentSetupEntry(name: "VS Code", text: """
            {
              "inputs": [],
              "servers": {
                "figma": {
                  "url": "\(remoteURL)",
                  "type": "http"
                }
              }
            }
            """, whereToPaste: "mcp.json"),            // Figma's page: "MCP: Open User Configuration", which edits mcp.json.
        // Figma's page: "Add an MCP server over HTTP transport using this URL, then sign in to Figma."
        AgentSetupEntry(name: "Other", text: remoteURL, whereToPaste: nil),
    ]

    public static func entry(named name: String) -> AgentSetupEntry? { entries.first { $0.name == name } }

    /// The step after pasting, in plain words. Figma's page and Claude Code's page both end with signing in: Figma says to sign in to Figma,
    /// and Claude Code says to run `/mcp` and follow the browser steps. One fixed line, for every agent.
    public static let afterPaste = "Then sign in to Figma."

    // MARK: any other MCP server

    /// A server the person names. The text is built in the shape the source documents for each agent, and nothing else is offered.
    public enum Custom {
        /// The agents for which a generic shape is documented in a source read for this guide. Codex is NOT here: its generic syntax was not read.
        public static let agents = ["Claude Code", "Cursor", "VS Code"]

        /// A name that is safe to put in a command and in JSON: letters, digits, dash and underscore. Anything else is cleaned to a dash.
        public static func cleanName(_ raw: String) -> String? {
            let t = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let mapped = t.unicodeScalars.map { ("a"..."z").contains(Character($0)) || ("0"..."9").contains(Character($0)) || $0 == "-" || $0 == "_" ? Character($0) : "-" }
            let out = String(mapped).split(separator: "-", omittingEmptySubsequences: true).joined(separator: "-")
            return out.isEmpty ? nil : String(out.prefix(40))
        }

        /// An address Annote will write into a command: https only, a host, no spaces, no quotes, no shell characters. Local addresses are
        /// allowed over http (a server on this Mac), nothing else is. nil means refuse.
        public static func cleanURL(_ raw: String) -> String? {
            let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty, t.count <= 300, let u = URL(string: t), let scheme = u.scheme?.lowercased(), let host = u.host, !host.isEmpty else { return nil }
            let local = host == "127.0.0.1" || host == "localhost"
            guard scheme == "https" || (scheme == "http" && local) else { return nil }
            // Nothing that could end a quote or start a second command when pasted into a terminal or a JSON string.
            let banned = CharacterSet(charactersIn: " \t\r\n\"'`\\$;&|<>(){}*!#")
            guard t.rangeOfCharacter(from: banned) == nil else { return nil }
            return t
        }

        /// The text for one agent, or nil when the name or address is refused or the agent has no documented shape here.
        public static func text(agent: String, name rawName: String, url rawURL: String) -> String? {
            guard agents.contains(agent), let name = cleanName(rawName), let url = cleanURL(rawURL) else { return nil }
            switch agent {
            case "Claude Code":
                // `claude mcp add --transport http <name> <url>`, from Claude Code's own page.
                return "claude mcp add --transport http \(name) \(url)"
            case "Cursor":
                // Figma's page shows this shape for Cursor.
                return "{\n  \"mcpServers\": {\n    \"\(name)\": {\n      \"url\": \"\(url)\"\n    }\n  }\n}"
            case "VS Code":
                // Figma's page shows this shape for VS Code.
                return "{\n  \"inputs\": [],\n  \"servers\": {\n    \"\(name)\": {\n      \"url\": \"\(url)\",\n      \"type\": \"http\"\n    }\n  }\n}"
            default: return nil
            }
        }
    }
}
