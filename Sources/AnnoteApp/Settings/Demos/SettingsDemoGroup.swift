import SwiftUI

/// A setting's row, or the rows that belong to it, with its demo at the right (PRD 5.22): `Label ...... [control] [demo]`.
/// `rows` sit in a column at the left and the demo fills the height beside them, so the Reminder demo spans the Reminder row and the four
/// rows under it. `below` is a message under the whole group (a refused shortcut, a login problem), full width, so the demo stays centred on the rows.
/// When the row cannot fit the demo (the window is at its narrowest, 900 wide) the demo is dropped and the row is drawn as it was.
/// ASSUMED: `ViewThatFits` measures the rows' ideal width. Check the shots at 900 wide.
struct SettingsDemoGroup<Rows: View, Below: View, Demo: View>: View {
    private let rows: Rows
    private let below: Below
    private let demo: Demo

    init(@ViewBuilder rows: () -> Rows, @ViewBuilder below: () -> Below, @ViewBuilder demo: () -> Demo) {
        self.rows = rows(); self.below = below(); self.demo = demo()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) { rows }.frame(maxWidth: .infinity, alignment: .leading)
                    demo.padding(.vertical, 8).padding(.trailing, 12)
                }
                VStack(alignment: .leading, spacing: 0) { rows }.frame(maxWidth: .infinity, alignment: .leading)
            }
            below
        }
    }
}

extension SettingsDemoGroup where Below == EmptyView {
    init(@ViewBuilder rows: () -> Rows, @ViewBuilder demo: () -> Demo) {
        self.init(rows: rows, below: { EmptyView() }, demo: demo)
    }
}
