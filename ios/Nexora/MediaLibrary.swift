import Foundation

final class MediaLibrary: ObservableObject {
    @Published var items: [MediaItem] = []
    @Published var isLoading = false

    /// Форматы, которые приложение показывает и раздаёт из своей папки.
    static let videoExtensions: Set<String> = ["mp4", "m4v", "mov", "3gp"]
    static let audioExtensions: Set<String> = ["mp3", "m4a", "aac", "wav", "flac", "aif", "aiff"]
    static let photoExtensions: Set<String> = ["jpg", "jpeg", "png", "gif", "webp", "heic", "heif", "bmp"]

    static var documentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    func refresh() async {
        await MainActor.run { isLoading = true }
        let found = await Task.detached(priority: .userInitiated) { Self.scan() }.value
        await MainActor.run {
            items = found
            isLoading = false
        }
    }

    private static func scan() -> [MediaItem] {
        let fm = FileManager.default
        let docs = documentsURL
        let docsPath = docs.standardizedFileURL.path
        guard let enumerator = fm.enumerator(
            at: docs,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var result: [MediaItem] = []
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey])
            guard values?.isRegularFile == true else { continue }
            let ext = url.pathExtension.lowercased()
            let kind: MediaKind
            if videoExtensions.contains(ext) {
                kind = .video
            } else if audioExtensions.contains(ext) {
                kind = .audio
            } else if photoExtensions.contains(ext) {
                kind = .photo
            } else {
                continue
            }
            let fullPath = url.standardizedFileURL.path
            var id = fullPath
            if id.hasPrefix(docsPath + "/") {
                id = String(id.dropFirst(docsPath.count + 1))
            }
            let title = url.deletingPathExtension().lastPathComponent
                .replacingOccurrences(of: "_", with: " ")
            result.append(MediaItem(
                id: id,
                url: url,
                title: title,
                kind: kind,
                size: Int64(values?.fileSize ?? 0),
                addedAt: values?.contentModificationDate ?? Date()
            ))
        }
        return result.sorted { $0.addedAt > $1.addedAt }
    }
}
