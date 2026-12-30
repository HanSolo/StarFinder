import Foundation

/// One shot: all files with the same name in the same folder (RAW, JPEG, XMP sidecar).
nonisolated struct PhotoShot: Identifiable, Hashable, Sendable {
    /// The photo files, RAW first.
    var photos      : [URL]
    var sidecars    : [URL]
    var modified    : Date
    /// Bytes of all files of the shot.
    var size        : Int64
    var captureDate : Date?
    /// 0...5, nil if the files have no rating.
    var rating      : Int?

    var id       : URL      { photos[0] }
    var primary  : URL      { photos[0] }
    var name     : String   { primary.deletingPathExtension().lastPathComponent }
    var sortDate : Date     { captureDate ?? modified }
    var allFiles : [URL]    { photos + sidecars }

    var badge: String {
        let extensions: [String] = photos.map { (url: URL) -> String in url.pathExtension.uppercased() }
        return extensions.joined(separator: "+")
    }

    var hasRaw: Bool { PhotoMetadata.isRaw(primary) }
}
