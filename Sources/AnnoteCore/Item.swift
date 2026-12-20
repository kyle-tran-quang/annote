import CAnnoteCore
import Foundation

/// PRD section 7. `Video` is a later phase.
public enum Kind: String, CaseIterable, Codable, Sendable {
    case frame = "Frame", text = "Text", build = "Build", image = "Image", note = "Note"
}

/// Only what the Copy templates need (AGENTS.md "Data format"). Frame loses size and page because the
/// Figma REST API is dropped (PRD 5.4, recommended).
public struct Props: Equatable, Codable, Sendable {
    public var link: String?      // Frame
    public var file: String?      // Frame, read from the link
    public var repo: String?      // Build
    public var branch: String?
    public var files: [String]?
    public var site: String?      // Text
    public var quote: String?
    public var app: String?       // Image
    public var window: String?
    public var size: String?
    public var dropped: String?

    public init(link: String? = nil, file: String? = nil, repo: String? = nil, branch: String? = nil,
                files: [String]? = nil, site: String? = nil, quote: String? = nil, app: String? = nil,
                window: String? = nil, size: String? = nil, dropped: String? = nil) {
        self.link = link; self.file = file; self.repo = repo; self.branch = branch; self.files = files
        self.site = site; self.quote = quote; self.app = app; self.window = window; self.size = size
        self.dropped = dropped
    }
}

public struct Item: Equatable, Identifiable, Sendable {
    public var id: Int
    public var kind: Kind
    public var title: String
    public var created: Date
    public var note: String                // "" means No note
    public var props: Props
    public var image: String?              // path relative to the project folder, e.g. images/112.png
    public var project: String             // project folder name. Derived from where the file is, not stored.
    public var fileName: String            // file name inside items/. Derived, not stored.
    /// PRD 5.17. Only for finding the item again. Written to the file only when true (that file is version 2). Feeds nothing else.
    public var starred: Bool
    /// The picture as the person styled it in the picture editor (PRD 5.24), as a path inside the project folder:
    /// `images/<id>-edit-<8 hex>.png`. `image` stays the picture as it was saved and is never changed, so the editor always starts from the
    /// original and "Use original picture" can put it back. nil when the picture was never styled. A file that carries this is version 3.
    public var edited: String?

    public init(id: Int, kind: Kind, title: String, created: Date, note: String = "", props: Props = Props(),
                image: String? = nil, project: String = "", fileName: String = "", starred: Bool = false, edited: String? = nil) {
        self.id = id; self.kind = kind; self.title = title; self.created = created; self.note = note
        self.props = props; self.image = image; self.project = project; self.fileName = fileName; self.starred = starred; self.edited = edited
    }

    public var hasNote: Bool {
        note.withCString { annote_item_has_note($0) }
    }
}

public struct Project: Equatable, Identifiable, Hashable, Sendable {
    public var id: String       // folder name
    public var name: String     // display name, from project.json
    /// What the project is, who it is for, the goal (PRD 5.14). One free text, from `about` in project.json. Empty when the key is absent.
    public var about: String
    /// The thumbnail the user chose, as a path inside the project folder: `images/<id>.png` (one of its items) or `cover-<hex>.png`
    /// (a custom image). nil means automatic: the newest item with a picture. A path whose file is gone also falls back to automatic.
    public var cover: String?
    /// Timeline headings per day or group key, independent of item titles.
    public var timelineHeadings: [String: String]
    public init(id: String, name: String, about: String = "", cover: String? = nil, timelineHeadings: [String: String] = [:]) {
        self.id = id; self.name = name; self.about = about; self.cover = cover; self.timelineHeadings = timelineHeadings
    }
}

// MARK: internal FFI JSON DTOs

struct ItemDTO: Codable {
    var id: Int
    var kind: Kind
    var title: String
    var created: Int64
    var note: String
    var props: Props
    var image: String?
    var project: String
    var fileName: String
    var starred: Bool
    var edited: String?

    init(_ i: Item) {
        id = i.id
        kind = i.kind
        title = i.title
        created = Int64(i.created.timeIntervalSince1970)
        note = i.note
        props = i.props
        image = i.image
        project = i.project
        fileName = i.fileName
        starred = i.starred
        edited = i.edited
    }

    func toItem() -> Item {
        Item(
            id: id,
            kind: kind,
            title: title,
            created: Date(timeIntervalSince1970: TimeInterval(created)),
            note: note,
            props: props,
            image: image,
            project: project,
            fileName: fileName,
            starred: starred,
            edited: edited
        )
    }
}

struct ProjectDTO: Codable {
    var id: String
    var name: String
    var about: String
    var cover: String?
    var timelineHeadings: [String: String]

    init(_ p: Project) {
        id = p.id
        name = p.name
        about = p.about
        cover = p.cover
        timelineHeadings = p.timelineHeadings
    }

    func toProject() -> Project {
        Project(id: id, name: name, about: about, cover: cover, timelineHeadings: timelineHeadings)
    }
}

enum FFIJSON {
    static func encode<T: Encodable>(_ value: T) -> String {
        let data = try! JSONEncoder().encode(value)
        return String(decoding: data, as: UTF8.self)
    }

    static func decode<T: Decodable>(_ type: T.Type, from json: String) -> T? {
        guard let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
