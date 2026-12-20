import CAnnoteCore
import Foundation

enum RustBridge {
    static func takeString(_ s: AnnoteStr) -> String? {
        guard let ptr = s.ptr else { return nil }
        defer { annote_free_str(s) }
        return String(cString: ptr)
    }

    static func takeStringOrEmpty(_ s: AnnoteStr) -> String {
        takeString(s) ?? ""
    }

    static func takeData(_ b: AnnoteBytes) -> Data {
        guard let ptr = b.ptr, b.len > 0 else {
            annote_free_bytes(b)
            return Data()
        }
        defer { annote_free_bytes(b) }
        return Data(bytes: ptr, count: b.len)
    }

    static var coreVersion: String {
        takeStringOrEmpty(annote_core_version())
    }
}
