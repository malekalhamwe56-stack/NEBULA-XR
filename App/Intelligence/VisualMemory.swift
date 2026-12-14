import AVFoundation
import Combine
import Foundation
import NebulaCore
import Vision

struct MemoryEntry: Codable {
    var videoID: UUID
    var time: Double
    var words: String   // classifier labels and on-screen text, lower case
}

/// Search inside videos the user chose to index. Stored only on the iPhone.
@MainActor
final class VisualMemory: ObservableObject {
    static let shared = VisualMemory()

    @Published private(set) var entries: [MemoryEntry] = Storage.load([MemoryEntry].self, "memory.json") ?? []
    @Published private(set) var progress: Double?

    func isIndexed(_ id: UUID) -> Bool { entries.contains { $0.videoID == id } }

    func index(_ video: LibraryVideo) async {
        guard progress == nil else { return }
        progress = 0
        defer { progress = nil }
        let asset = AVURLAsset(url: LibraryStore.shared.url(for: video))
        if (try? await asset.load(.hasProtectedContent)) ?? false { return }
        let length = (try? await asset.load(.duration))?.seconds ?? 0
        guard length > 0 else { return }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 960, height: 960)
        let step = max(length / 400, 5)
        var found: [MemoryEntry] = []
        var time = 0.0
        while time < length {
            if let image = try? await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)).image {
                nonisolated(unsafe) let frame = image
                let words = await Task.detached(priority: .utility) { VisualMemory.describe(frame) }.value
                if !words.isEmpty { found.append(MemoryEntry(videoID: video.id, time: time, words: words)) }
            }
            progress = time / length
            time += step
        }
        entries.removeAll { $0.videoID == video.id }
        entries += found
        save()
    }

    nonisolated private static func describe(_ image: CGImage) -> String {
        let classify = VNClassifyImageRequest()
        let read = VNRecognizeTextRequest()
        read.recognitionLanguages = ["ar-SA", "en-US"]
        try? VNImageRequestHandler(cgImage: image).perform([classify, read])
        var words = (classify.results ?? []).filter { $0.confidence > 0.3 }.map(\.identifier)
        words += (read.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        return words.joined(separator: " ").lowercased()
    }

    func search(_ query: String) -> [MemoryEntry] {
        let wanted = query.lowercased().trimmingCharacters(in: .whitespaces)
        guard !wanted.isEmpty else { return [] }
        return Array(entries.filter { $0.words.contains(wanted) }.prefix(60))
    }

    func forget(_ id: UUID) {
        entries.removeAll { $0.videoID == id }
        save()
    }

    func forgetAll() {
        entries = []
        save()
    }

    private func save() { Storage.save(entries, "memory.json") }
}
