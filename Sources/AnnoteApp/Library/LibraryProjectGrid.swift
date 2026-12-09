import SwiftUI
import AnnoteCore

/// All projects: a grid of cards with the tile, the name and the item count (PRD 5.8).
struct LibraryProjectGrid: View {
    let state: LibraryState
    private var model: AppModel { state.model }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 320), spacing: 24, alignment: .top)], alignment: .leading, spacing: 30) {
                ForEach(model.projects) { p in
                    let mine = model.items.filter { $0.project == p.id }
                    let count = mine.count
                    // The picture the user chose stands for the project, else the newest one, as in the reference. A project with none shows its tile.
                    let cover = model.thumbnailURL(of: p.id)
                    Button {
                        model.libraryProject = p.id; state.projectChanged()
                    } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            Color.clear.aspectRatio(1.6, contentMode: .fit)
                                .background(Color(nsColor: .controlBackgroundColor))
                                .overlay {
                                    if let cover { GeometryReader { g in LibraryItemImage(url: cover, maxPixel: 640).frame(width: g.size.width, height: g.size.height).clipped() } }
                                    else { LibraryProjectTile(name: p.name, size: 64) }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
                            HStack(alignment: .firstTextBaseline) {
                                Text(p.name).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                                Spacer(minLength: 8)
                                Text(Words.Library.itemCount(count)).font(.system(size: 14)).foregroundStyle(.secondary)
                            }
                        }.contentShape(Rectangle())
                    }
                    .buttonStyle(.hoverFill(radius: 8, outsetX: 8, outsetY: 8))
                    .projectMenu(p.id, state: state)
                    .takesItems(for: p.id, state: state)
                    .accessibilityLabel("\(p.name), \(Words.Library.itemCount(count))")
                }
            }
            .padding(EdgeInsets(top: 28, leading: 40, bottom: 40, trailing: 40))
        }
    }
}
