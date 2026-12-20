import CAnnoteCore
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

/// The list and the texts live in `annote_core::agent_setup`.
public enum AgentSetup {
    private static func const(_ name: String) -> String { RustBridge.takeStringOrEmpty(annote_agent_setup_const(name)) }

    /// Figma's hosted server. The one address every Figma entry uses.
    public static let remoteURL = const("remote_url")

    /// One entry per agent whose setup Figma's page spells out, then "Other" for any client that takes a URL.
    /// The shapes differ (a command, a command, JSON, different JSON, a bare URL), which is why this is a list and not one snippet.
    public static let entries: [AgentSetupEntry] = {
        guard let json = RustBridge.takeString(annote_agent_setup_entries_json()),
              let list = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]] else { return [] }
        return list.compactMap { e in
            guard let name = e["name"] as? String, let text = e["text"] as? String else { return nil }
            return AgentSetupEntry(name: name, text: text, whereToPaste: e["whereToPaste"] as? String)
        }
    }()

    public static func entry(named name: String) -> AgentSetupEntry? { entries.first { $0.name == name } }

    /// The step after pasting, in plain words. Figma's page and Claude Code's page both end with signing in: Figma says to sign in to Figma,
    /// and Claude Code says to run `/mcp` and follow the browser steps. One fixed line, for every agent.
    public static let afterPaste = const("after_paste")

    // MARK: any other MCP server

    /// A server the person names. The text is built in the shape the source documents for each agent, and nothing else is offered.
    public enum Custom {
        /// The agents for which a generic shape is documented in a source read for this guide. Codex is NOT here: its generic syntax was not read.
        public static let agents: [String] = {
            guard let json = RustBridge.takeString(annote_agent_setup_custom_agents_json()),
                  let list = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String] else { return [] }
            return list
        }()

        /// A name that is safe to put in a command and in JSON: letters, digits, dash and underscore. Anything else is cleaned to a dash.
        public static func cleanName(_ raw: String) -> String? {
            RustBridge.takeString(annote_agent_setup_clean_name(raw))
        }

        /// An address Annote will write into a command: https only, a host, no spaces, no quotes, no shell characters. Local addresses are
        /// allowed over http (a server on this Mac), nothing else is. nil means refuse.
        public static func cleanURL(_ raw: String) -> String? {
            RustBridge.takeString(annote_agent_setup_clean_url(raw))
        }

        /// The text for one agent, or nil when the name or address is refused or the agent has no documented shape here.
        public static func text(agent: String, name rawName: String, url rawURL: String) -> String? {
            RustBridge.takeString(annote_agent_setup_custom_text(agent, rawName, rawURL))
        }
    }
}
