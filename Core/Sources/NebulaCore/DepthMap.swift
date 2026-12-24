import Foundation

/// Prepares an estimated depth map for drawing one picture per eye.
/// A sharp step in depth moves neighbouring points past each other, which tears the picture and repeats
/// edges. Wide, gentle steps only stretch the background a little.
public struct DepthMap: Equatable, Sendable {
    public var values: [UInt8]
    public var width: Int
    public var height: Int

    public init(values: [UInt8], width: Int, height: Int) {
        self.values = values
        self.width = width
        self.height = height
    }

    /// Grows near things a little, so their edges move with them, and then softens every step.
    public func smoothed() -> DepthMap {
        guard width > 2, height > 2, values.count == width * height else { return self }
        let across = max(Int((Double(width) * 0.02).rounded()), 1), down = max(Int((Double(height) * 0.02).rounded()), 1)
        var next = values
        for y in 0..<height {
            for x in 0..<width {
                var most: UInt8 = 0
                for i in max(x - across, 0)...min(x + across, width - 1) { most = max(most, values[y * width + i]) }
                next[y * width + x] = most
            }
        }
        for _ in 0..<3 { Self.average(&next, lines: height, count: width, lineStep: width, step: 1, radius: across) }
        for _ in 0..<2 { Self.average(&next, lines: width, count: height, lineStep: 1, step: width, radius: down) }
        return DepthMap(values: next, width: width, height: height)
    }

    /// Mixes in the map before it so the depth does not flicker; after a cut to another scene it starts afresh.
    public func following(_ old: DepthMap?) -> DepthMap {
        guard let old, old.width == width, old.height == height, !values.isEmpty else { return self }
        var difference = 0
        for i in values.indices { difference += abs(Int(values[i]) - Int(old.values[i])) }
        guard difference / values.count < 40 else { return self }
        var next = self
        for i in values.indices { next.values[i] = UInt8((Int(values[i]) * 2 + Int(old.values[i]) * 3 + 2) / 5) }
        return next
    }

    private static func average(_ a: inout [UInt8], lines: Int, count: Int, lineStep: Int, step: Int, radius: Int) {
        var line = [Int](repeating: 0, count: count)
        let size = radius * 2 + 1
        for l in 0..<lines {
            let start = l * lineStep
            for i in 0..<count { line[i] = Int(a[start + i * step]) }
            var sum = 0
            for i in -radius...radius { sum += line[min(max(i, 0), count - 1)] }
            for i in 0..<count {
                a[start + i * step] = UInt8((sum + size / 2) / size)
                sum += line[min(i + radius + 1, count - 1)] - line[max(i - radius, 0)]
            }
        }
    }
}
