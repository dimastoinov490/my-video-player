import Foundation

enum MediaKind: String {
    case video
    case audio
    case photo
}

struct MediaItem: Identifiable, Hashable {
    let id: String
    let url: URL
    let title: String
    let kind: MediaKind
    let size: Int64
    let addedAt: Date
}
