import SwiftUI
import AnnoteCore

/// The MCP guide (owner, 2026-12-09). Opened from the Settings row. Two tabs: Figma (the agents Figma documents) and Another server (any
/// MCP, from a name and an address). Everything it puts on the clipboard comes from `AgentSetup`, whose header says where each shape came from.
/// Nothing is run and no other app's file is written. The user pastes, then signs in.
@MainActor @Observable final class McpGuideState {
    enum Tab { case figma, other }
    let model: AppModel
    var tab: Tab = .figma
    /// Figma tab: the agent whose steps are shown. Another server tab: the agent the text is written for.
    var agent = AgentSetup.entries[0].name
    var customAgent = AgentSetup.Custom.agents[0]
    var name = ""
    var address = ""
    init(model: AppModel) { self.model = model }

    var entry: AgentSetupEntry? { AgentSetup.entry(named: agent) }

    /// The words under the steps when a field is refused. nil while the field is empty (nothing is wrong yet) or fine.
    var addressProblem: String? { address.trimmingCharacters(in: .whitespaces).isEmpty || AgentSetup.Custom.cleanURL(address) != nil ? nil : Words.guideBadAddress }
    var nameProblem: String? { name.trimmingCharacters(in: .whitespaces).isEmpty || AgentSetup.Custom.cleanName(name) != nil ? nil : Words.guideBadName }

    /// What Copy would put on the clipboard now. nil when there is nothing valid to copy.
    var customText: String? { AgentSetup.Custom.text(agent: customAgent, name: name, url: address) }

    /// The steps for the Figma tab: Copy, Paste in {where}, Then sign in. A step with no known place is left out (nothing is invented).
    var figmaSteps: [String] {
        guard let e = entry else { return [] }
        var out = [Words.guideStepCopy]
        if let w = e.whereToPaste { out.append("\(Words.guideStepPaste) \(w)") }
        out.append(Words.guideStepSignIn)
        return out
    }

    /// Writes to the clipboard, never reads it, and says which agent it was for in the island.
    func copyFigma() {
        guard let e = entry else { return }
        model.clipboard.write(e.text)
        model.show(.confirm(Words.guideCopied(e.name)))
    }
    func copyCustom() {
        guard let t = customText else { return }
        model.clipboard.write(t)
        model.show(.confirm(Words.guideCopied(customAgent)))
    }
}

struct McpGuideSheet: View {
    let guide: McpGuideState
    let close: () -> Void

    var body: some View {
        @Bindable var g = guide
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text(Words.guideTitle).font(.system(size: 22, weight: .semibold))
                Spacer()
                Button(Words.close, action: close).keyboardShortcut(.cancelAction)
            }
            Picker("", selection: $g.tab) {
                Text(Words.guideFigma).tag(McpGuideState.Tab.figma)
                Text(Words.guideOther).tag(McpGuideState.Tab.other)
            }
            .pickerStyle(.segmented).labelsHidden()

            switch guide.tab {
            case .figma: figma
            case .other: other
            }
            Spacer(minLength: 0)
        }
        .padding(24).frame(width: 460, height: 400, alignment: .topLeading)
    }

    private var figma: some View {
        @Bindable var g = guide
        return VStack(alignment: .leading, spacing: 14) {
            Picker("", selection: $g.agent) { ForEach(AgentSetup.entries) { Text($0.name).tag($0.name) } }
                .labelsHidden().fixedSize()
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(guide.figmaSteps.enumerated()), id: \.offset) { i, step in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(i + 1)").font(.system(size: 13, weight: .medium, design: .monospaced)).foregroundStyle(.secondary).frame(width: 14, alignment: .trailing)
                        Text(step).font(.system(size: 14))
                    }
                }
            }
            if let e = guide.entry { snippet(e.text) }
            Button(Words.guideStepCopy) { guide.copyFigma() }.buttonStyle(.borderedProminent)
        }
    }

    private var other: some View {
        @Bindable var g = guide
        return VStack(alignment: .leading, spacing: 12) {
            Picker("", selection: $g.customAgent) { ForEach(AgentSetup.Custom.agents, id: \.self) { Text($0).tag($0) } }
                .labelsHidden().fixedSize()
            TextField(Words.guideName, text: $g.name).textFieldStyle(.roundedBorder)
            if let p = guide.nameProblem { Text(p).font(.system(size: 12)).foregroundStyle(Color(nsColor: .systemRed)) }
            TextField(Words.guideAddress, text: $g.address).textFieldStyle(.roundedBorder)
            if let p = guide.addressProblem { Text(p).font(.system(size: 12)).foregroundStyle(Color(nsColor: .systemRed)) }
            if let t = guide.customText { snippet(t) }
            Button(Words.guideStepCopy) { guide.copyCustom() }.buttonStyle(.borderedProminent).disabled(guide.customText == nil)
        }
    }

    /// The text that will be copied, in a box. Selectable, so it can also be copied by hand. Never edited here.
    private func snippet(_ text: String) -> some View {
        // Wraps, so a long command is read in full before it is copied. A box that scrolled sideways cut `https://mcp.figma.com/mcp` off.
        Text(text).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).padding(10)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.quaternary))
    }
}
