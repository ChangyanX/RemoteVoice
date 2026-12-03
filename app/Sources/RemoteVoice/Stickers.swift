import AppKit
import UniformTypeIdentifiers

/// Images for the "send image" action. Plain file names live in
/// ~/Library/Application Support/RemoteVoice/Stickers; absolute or ~ paths are used as they are.
enum Stickers {
    static var directory: URL { ConfigStore.defaultDirectory.appendingPathComponent("Stickers", isDirectory: true) }
    static let extensions: Set<String> = ["png", "gif", "jpg", "jpeg", "heic", "webp", "tiff", "bmp"]

    static func resolve(_ file: String, in folder: URL = directory) -> URL {
        if file.hasPrefix("/") || file.hasPrefix("~") { return URL(fileURLWithPath: (file as NSString).expandingTildeInPath) }
        return folder.appendingPathComponent(file)
    }

    /// Image file names in the folder, sorted like Finder.
    static func list(in folder: URL = directory) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { extensions.contains(($0 as NSString).pathExtension.lowercased()) }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    static func ensureDirectory() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// Copies a picked image into the folder (keeps the config portable); returns the stored file name.
    static func importFile(_ url: URL) -> String? {
        ensureDirectory()
        if url.deletingLastPathComponent().standardizedFileURL == directory.standardizedFileURL { return url.lastPathComponent }
        let base = url.deletingPathExtension().lastPathComponent, ext = url.pathExtension
        var name = url.lastPathComponent, n = 2
        while FileManager.default.fileExists(atPath: directory.appendingPathComponent(name).path) {
            name = "\(base) \(n).\(ext)"; n += 1
        }
        do { try FileManager.default.copyItem(at: url, to: directory.appendingPathComponent(name)); return name }
        catch { Log.info("stickers: copy failed \(error)"); return nil }
    }

    static func pasteboardType(for url: URL) -> NSPasteboard.PasteboardType? {
        guard let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image) else { return nil }
        return NSPasteboard.PasteboardType(type.identifier)
    }

    /// A copy of every item currently on the clipboard, to put back later.
    static func snapshot(_ pasteboard: NSPasteboard) -> [NSPasteboardItem] {
        (pasteboard.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }
            return copy
        }
    }

    /// Display name without the extension ("狗头.png" → "狗头").
    static func title(_ file: String) -> String { ((file as NSString).lastPathComponent as NSString).deletingPathExtension }
}
