import Foundation

public struct LibraryVideo: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var fileName: String
    public var title: String
    public var added: Date
    public var lastPlayed: Date?
    public var position: Double = 0
    public var stereo: StereoFormat = .mono
    /// Picture settings remembered for this video only.
    public var adjustments: ColorAdjustments?
    /// Set for 360 and 180 degree videos.
    public var projection: ViewMode?

    /// A stand-in for something that is streamed and not stored in the library.
    public static func streamed(title: String) -> LibraryVideo {
        LibraryVideo(id: UUID(), fileName: "", title: title, added: Date())
    }
}

public struct LibraryIndex: Codable, Equatable, Sendable {
    public private(set) var videos: [LibraryVideo] = []

    public init() {}

    @discardableResult
    public mutating func add(fileName: String, title: String, date: Date = Date()) -> LibraryVideo {
        let video = LibraryVideo(id: UUID(), fileName: fileName, title: title, added: date)
        videos.insert(video, at: 0)
        return video
    }

    public mutating func remove(_ id: UUID) { videos.removeAll { $0.id == id } }

    public mutating func update(_ video: LibraryVideo) {
        if let index = videos.firstIndex(where: { $0.id == video.id }) { videos[index] = video }
    }

    public func video(_ id: UUID) -> LibraryVideo? { videos.first { $0.id == id } }

    public var lastPlayed: LibraryVideo? {
        videos.filter { $0.lastPlayed != nil }.max { $0.lastPlayed! < $1.lastPlayed! }
    }

    /// A video watched to the last few seconds starts from the beginning next time.
    public mutating func savePosition(_ id: UUID, position: Double, duration: Double, date: Date = Date()) {
        guard var video = video(id), position.isFinite, position >= 0 else { return }
        video.position = duration > 0 && position > duration - 10 ? 0 : position
        video.lastPlayed = date
        update(video)
    }
}
