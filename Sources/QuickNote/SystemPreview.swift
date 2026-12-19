import AppKit
import ImageIO
import UniformTypeIdentifiers

enum SystemPreview {
    // Preview may autosave edits. Never hand it the hash-addressed original in Images/.
    static func makeCopy(data: Data, name: String) throws -> URL {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let identifier = CGImageSourceGetType(source),
              let type = UTType(identifier as String),
              let ext = type.preferredFilenameExtension else { throw CocoaError(.fileReadCorruptFile) }

        let invalid = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/:"))
        var base = name.components(separatedBy: invalid).joined(separator: "-")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        let suffix = (base as NSString).pathExtension
        if !suffix.isEmpty, UTType(filenameExtension: suffix)?.conforms(to: .image) == true {
            base = (base as NSString).deletingPathExtension
        }
        // Leave room for the real extension, including for long multibyte captions.
        var stem = ""
        for character in base {
            guard stem.utf8.count + character.utf8.count <= 200 else { break }
            stem.append(character)
        }
        let filename = (stem.isEmpty ? "QuickNote" : stem) + "." + ext
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent("QuickNote-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let url = directory.appendingPathComponent(filename)
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            try? fm.removeItem(at: directory)
            throw error
        }
    }

    static func open(_ url: URL, completion: @escaping (Error?) -> Void) {
        let preview = URL(fileURLWithPath: "/System/Applications/Preview.app", isDirectory: true)
        NSWorkspace.shared.open([url], withApplicationAt: preview, configuration: .init()) { _, error in
            DispatchQueue.main.async { completion(error) }
        }
    }
}
