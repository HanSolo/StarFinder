import Foundation
import ImageIO
import UniformTypeIdentifiers

nonisolated struct MetadataEntry: Identifiable, Sendable {
    let id    : Int
    let group : String
    let key   : String
    let value : String
}

nonisolated struct PhotoDetails: Sendable {
    var summary : [MetadataEntry] = []
    var all     : [MetadataEntry] = []
}

nonisolated enum PhotoMetadata {
    static let rawExtensions: Set<String> = [
        "arw", "sr2", "srf", "cr2", "cr3", "crw", "nef", "nrw", "raf", "rw2", "rwl", "dng",
        "orf", "pef", "srw", "3fr", "erf", "iiq", "kdc", "mrw", "raw"
    ]
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "jpe", "heic", "heif", "png", "tif", "tiff"]

    static func isRaw(_ url: URL) -> Bool {
        let ext: String = url.pathExtension.lowercased()
        if rawExtensions.contains(ext) { return true }
        if let type: UTType = UTType(filenameExtension: ext), type.conforms(to: .rawImage) { return true }
        return false
    }

    static func isSupported(_ url: URL) -> Bool {
        let ext: String = url.pathExtension.lowercased()
        if imageExtensions.contains(ext) || rawExtensions.contains(ext) { return true }
        if let type: UTType = UTType(filenameExtension: ext), type.conforms(to: .image) { return true }
        return false
    }

    // MARK: - Capture date and rating

    static func captureDate(url: URL) -> Date? {
        guard let properties: [String: Any] = readProperties(url: url),
              let exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any],
              let text = exif[kCGImagePropertyExifDateTimeOriginal as String] as? String else { return nil }
        let formatter: DateFormatter = DateFormatter()
        formatter.locale     = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.date(from: text)
    }

    /// Rating of one file and where it was found.
    static func rating(url: URL) -> (value: Int, source: String)? {
        guard let handle: FileHandle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let head: Data = try? handle.read(upToCount: 196_608) else { return nil }
        let xmp  : Int? = rating(inHead: head)
        let sony : Int? = sonyRating(inHead: head)
        if let value: Int = xmp, value > 0 { return (value, "XMP") }
        if let value: Int = sony { return (value, "Sony MakerNote") }
        if let value: Int = xmp { return (value, "XMP") }
        return nil
    }

    /// A sidecar rating wins (it is the later edit), then the RAW, then the other files.
    static func rating(of shot: PhotoShot) -> (value: Int, source: String)? {
        for url in shot.sidecars {
            if let found: (value: Int, source: String) = rating(url: url) { return (found.value, "XMP sidecar") }
        }
        var zero: (value: Int, source: String)? = nil
        for url in shot.photos {
            guard let found: (value: Int, source: String) = rating(url: url) else { continue }
            if found.value > 0 { return found }
            zero = found
        }
        return zero
    }

    // MARK: - EXIF panel

    static func details(of shot: PhotoShot) -> PhotoDetails {
        var result: PhotoDetails = PhotoDetails()
        var nextID: Int = 0
        func entry(_ group: String, _ key: String, _ value: String) -> MetadataEntry {
            nextID += 1
            return MetadataEntry(id: nextID, group: group, key: key, value: value)
        }

        let properties : [String: Any] = readProperties(url: shot.primary) ?? [:]
        let exif : [String: Any] = properties[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]
        let tiff : [String: Any] = properties[kCGImagePropertyTIFFDictionary as String] as? [String: Any] ?? [:]
        let aux  : [String: Any] = properties[kCGImagePropertyExifAuxDictionary as String] as? [String: Any] ?? [:]
        let gps  : [String: Any] = properties[kCGImagePropertyGPSDictionary as String] as? [String: Any] ?? [:]

        func add(_ label: String, _ value: String?) {
            if let text: String = value, !text.isEmpty { result.summary.append(entry("Summary", label, text)) }
        }
        add("Camera", tiff[kCGImagePropertyTIFFModel as String] as? String)
        add("Lens", (exif[kCGImagePropertyExifLensModel as String] as? String) ?? (aux[kCGImagePropertyExifAuxLensModel as String] as? String))
        if let focal = exif[kCGImagePropertyExifFocalLength as String] as? NSNumber {
            add("Focal length", "\(focal.doubleValue.formatted(.number.precision(.fractionLength(0...1)))) mm")
        }
        if let aperture = exif[kCGImagePropertyExifFNumber as String] as? NSNumber {
            add("Aperture", "f/\(aperture.doubleValue.formatted(.number.precision(.fractionLength(0...1))))")
        }
        if let time = exif[kCGImagePropertyExifExposureTime as String] as? NSNumber, time.doubleValue > 0 {
            let seconds: Double = time.doubleValue
            add("Shutter", seconds < 1 ? "1/\(Int((1 / seconds).rounded())) s" : "\(seconds.formatted()) s")
        }
        let isoList: [NSNumber]? = exif[kCGImagePropertyExifISOSpeedRatings as String] as? [NSNumber]
        let iso: NSNumber? = isoList?.first ?? (exif[kCGImagePropertyExifISOSpeed as String] as? NSNumber)
        add("ISO", iso?.stringValue)
        add("Date", exif[kCGImagePropertyExifDateTimeOriginal as String] as? String)
        if let latitude = gps[kCGImagePropertyGPSLatitude as String] as? NSNumber,
           let longitude = gps[kCGImagePropertyGPSLongitude as String] as? NSNumber {
            let latitudeRef  : String = gps[kCGImagePropertyGPSLatitudeRef as String] as? String ?? ""
            let longitudeRef : String = gps[kCGImagePropertyGPSLongitudeRef as String] as? String ?? ""
            add("GPS", "\(latitude.doubleValue) \(latitudeRef), \(longitude.doubleValue) \(longitudeRef)")
        }
        if let found: (value: Int, source: String) = rating(of: shot) {
            add("Rating", "\(found.value) (\(found.source))")
        } else {
            add("Rating", "none found")
        }

        // Every property ImageIO reports, nested dictionaries flattened
        func flatten(_ dictionary: [String: Any], group: String, prefix: String) {
            for key in dictionary.keys.sorted() {
                let value: Any = dictionary[key] as Any
                if let nested = value as? [String: Any] {
                    let name: String = key.trimmingCharacters(in: CharacterSet(charactersIn: "{}"))
                    flatten(nested, group: name, prefix: "")
                } else {
                    result.all.append(entry(group, prefix + key, describe(value)))
                }
            }
        }
        flatten(properties, group: "File", prefix: "")

        // XMP tags
        if let source: CGImageSource = CGImageSourceCreateWithURL(shot.primary as CFURL, nil),
           let metadata: CGImageMetadata = CGImageSourceCopyMetadataAtIndex(source, 0, nil) {
            CGImageMetadataEnumerateTagsUsingBlock(metadata, nil, nil) { (path: CFString, tag: CGImageMetadataTag) -> Bool in
                if let value: CFTypeRef = CGImageMetadataTagCopyValue(tag) {
                    result.all.append(entry("XMP", path as String, describe(value)))
                }
                return true
            }
        }
        return result
    }

    private static func describe(_ value: Any) -> String {
        if let list = value as? [Any] {
            return list.map { (item: Any) -> String in describe(item) }.joined(separator: ", ")
        }
        if let data = value as? Data { return "\(data.count) bytes" }
        if CFGetTypeID(value as CFTypeRef) == CGImageMetadataTagGetTypeID() {
            let tag: CGImageMetadataTag = value as! CGImageMetadataTag
            if let inner: CFTypeRef = CGImageMetadataTagCopyValue(tag) { return describe(inner) }
        }
        return String(String(describing: value).prefix(500))
    }

    private static func readProperties(url: URL) -> [String: Any]? {
        let options: CFDictionary = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source: CGImageSource = CGImageSourceCreateWithURL(url as CFURL, options) else { return nil }
        return CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
    }

    // MARK: - Sony

    /// Sony writes no XMP: the rating is tag 0x2002 of the Sony MakerNote (0...5). Found by walking the TIFF
    /// structure (IFD0 -> Exif IFD -> MakerNote), which works for ARW and for JPEG from the same camera.
    /// (Checked with an ILCE-7 ARW whose rating was set to 5 by a tool; not yet with an in-camera rating.)
    static func sonyRating(inHead data: Data) -> Int? {
        guard let base: Int = tiffStart(in: data), base + 8 <= data.count else { return nil }
        let little: Bool = data[base] == 0x49

        func u16(_ at: Int) -> Int? {
            guard at >= 0, at + 2 <= data.count else { return nil }
            let a: Int = Int(data[at])
            let b: Int = Int(data[at + 1])
            return little ? (a | (b << 8)) : ((a << 8) | b)
        }
        func u32(_ at: Int) -> Int? {
            guard let first: Int = u16(at), let second: Int = u16(at + 2) else { return nil }
            return little ? (first | (second << 16)) : ((first << 16) | second)
        }
        /// Position of the value of tag `wanted` in the IFD at `ifd` (the 4 bytes after tag, type and count), and its type.
        func find(_ wanted: Int, ifd: Int) -> (valueAt: Int, type: Int, count: Int)? {
            guard let n: Int = u16(ifd), n < 500 else { return nil }
            for i in 0..<n {
                let entry: Int = ifd + 2 + i * 12
                guard let tag: Int = u16(entry), let type: Int = u16(entry + 2), let count: Int = u32(entry + 4) else { return nil }
                if tag == wanted { return (entry + 8, type, count) }
            }
            return nil
        }

        guard let ifd0Offset: Int = u32(base + 4) else { return nil }
        let ifd0: Int = base + ifd0Offset
        // Only Sony: tag 0x2002 means something else for other makes
        guard let make = find(0x010F, ifd: ifd0), make.count >= 4, make.count > 4,
              let makeOffset: Int = u32(make.valueAt), base + makeOffset + 4 <= data.count else { return nil }
        let text: [UInt8] = Array(data[(base + makeOffset)..<(base + makeOffset + 4)])
        guard text == [0x53, 0x4F, 0x4E, 0x59] else { return nil }                      // "SONY"

        guard let exif = find(0x8769, ifd: ifd0), let exifOffset: Int = u32(exif.valueAt) else { return nil }
        guard let note = find(0x927C, ifd: base + exifOffset), let noteOffset: Int = u32(note.valueAt) else { return nil }
        var noteIFD: Int = base + noteOffset
        if noteIFD + 9 <= data.count, Array(data[noteIFD..<(noteIFD + 8)]) == Array("SONY DSC".utf8) { noteIFD += 12 }

        guard let entry = find(0x2002, ifd: noteIFD) else { return nil }
        let value: Int?
        switch entry.type {
            case 3  : value = u16(entry.valueAt)
            case 4  : value = u32(entry.valueAt)
            default : value = nil
        }
        guard let rating: Int = value, rating >= 0, rating <= 5 else { return nil }
        return rating
    }

    /// Start of the TIFF structure: the file itself for TIFF-based RAW formats, behind "Exif" for a JPEG.
    private static func tiffStart(in data: Data) -> Int? {
        if data.count > 8 {
            let little: Bool = data[0] == 0x49 && data[1] == 0x49 && data[2] == 0x2A && data[3] == 0x00
            let big   : Bool = data[0] == 0x4D && data[1] == 0x4D && data[2] == 0x00 && data[3] == 0x2A
            if little || big { return 0 }
        }
        let marker: Data = Data([0x45, 0x78, 0x69, 0x66, 0x00, 0x00])                    // "Exif\0\0"
        if let found = data.range(of: marker, options: [], in: 0..<min(data.count, 65_536)) { return found.upperBound }
        return nil
    }

    /// The in-camera star rating: cameras write it as the XMP property xmp:Rating near the start of the file
    /// (checked with a Nikon Z9 NEF; other brands may store it elsewhere).
    static func rating(inHead data: Data) -> Int? {
        let key: Data = Data("xmp:Rating".utf8)
        var from: Int = data.startIndex
        while from < data.endIndex, let found = data.range(of: key, options: [], in: from..<data.endIndex) {
            var i: Int = found.upperBound
            while i < data.endIndex, data[i] == 0x20 { i += 1 }
            if i < data.endIndex, data[i] == 0x3E || data[i] == 0x3D {      // ">" or "="
                i += 1
                if i < data.endIndex, data[i] == 0x22 || data[i] == 0x27 { i += 1 }
                if i < data.endIndex, data[i] == 0x2D { return nil }          // "-1": rejected
                var value: Int = 0
                var digits: Int = 0
                while i < data.endIndex, data[i] >= 0x30, data[i] <= 0x39, digits < 2 {
                    value = value * 10 + Int(data[i] - 0x30)
                    digits += 1
                    i += 1
                }
                return digits == 0 ? nil : min(value, 5)
            }
            from = found.upperBound
        }
        return nil
    }
}
