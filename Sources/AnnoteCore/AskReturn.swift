import Foundation

/// Where Back goes after an item is opened from an answer (owner, 2026-12-18: "clicking on a reference seems buggy").
///
/// Cause, measured in a real Library window with synthetic clicks: the link worked. The landing was the bug. Opening an item sets the
/// side pane to "detail", and the Ask pane shows only while that is "ask", so the chat closed under the person's click, and Back landed on
/// a list with no chat: two clicks to get the conversation back.
///
/// The rule: an item opened FROM the Ask pane remembers that, and Back restores the chat. Moving between items on the page (arrow keys, the
/// strip along the bottom) keeps the memory, because the person is still looking at what an answer pointed to. Leaving the page by any
/// other way (a new route) drops it, so a later Back never opens a chat that nothing asked for.
public enum AskReturn {
    /// How an item came to be shown.
    public enum Route: Equatable {
        /// A source chip or a reference in an answer: the one route that remembers the chat.
        case fromAsk
        /// An arrow key or the strip on the item page. Same page, a different item.
        case navigate
        /// Anything else: a card, a Themes tile, an Arrange row, the island's panel.
        case other
    }

    /// What "Back returns to the chat" becomes when an item is shown by `route`. `chatShowing` is whether the Ask pane was open at that moment,
    /// and `was` is the memory as it stood.
    public static func remembers(route: Route, chatShowing: Bool, was: Bool) -> Bool {
        switch route {
        case .fromAsk: return chatShowing || was      // from the chat, or from an item that itself came from the chat
        case .navigate: return was                    // the same page: nothing changes
        case .other: return false
        }
    }
}
