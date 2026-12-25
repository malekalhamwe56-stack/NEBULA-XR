import Foundation

/// Measures how far the lens spreads red and blue, from a photo taken through it. The glasses show one white
/// disc in the middle of each of the 20 squares; the first is the largest and the last of the top row the
/// second largest, which tells how the camera is held.
public enum FringeMeter {
    public enum Outcome: Equatable, Sendable {
        case dark
        case bright
        /// Fewer discs in view than needed.
        case seen(Int)
        /// Where the lens puts blue and red, compared with green, in display pixels.
        case measured([FringeCell])
    }

    public struct Reading: Equatable, Sendable {
        public var outcome: Outcome
        /// The brightest green, 0...255.
        public var peak: Int
    }

    private struct Blob {
        var area = 0
        var x = 0.0
        var y = 0.0
        var left = Int.max
        var right = 0
        var top = Int.max
        var bottom = 0
    }

    private typealias Point = (x: Double, y: Double)

    /// The picture is BGRA, 8 bits. `displayWidth` is the width of the glasses' picture in pixels.
    public static func read(_ pixels: UnsafePointer<UInt8>, width: Int, height: Int, rowBytes: Int,
                            displayWidth: Double = 1920, tall share: Float = ChannelCorrection.height) -> Reading {
        let step = max(width / 960, 1)
        let across = width / step, down = height / step
        guard across > 40, down > 40 else { return Reading(outcome: .dark, peak: 0) }
        var green = [UInt8](repeating: 0, count: across * down)
        var counts = [Int](repeating: 0, count: 256)
        for j in 0..<down {
            let row = pixels + j * step * rowBytes
            for i in 0..<across {
                let value = row[i * step * 4 + 1]
                green[j * across + i] = value
                counts[Int(value)] += 1
            }
        }
        func level(_ share: Double) -> Int {
            var left = Int(Double(green.count) * share)
            for value in stride(from: 255, through: 0, by: -1) {
                left -= counts[value]
                if left < 0 { return value }
            }
            return 0
        }
        let peak = level(0.002), ground = level(0.5)
        if peak >= 250 { return Reading(outcome: .bright, peak: peak) }
        if peak - ground < 40 { return Reading(outcome: .dark, peak: peak) }

        let blobs = find(green, across, down, threshold: ground + (peak - ground) * 3 / 10)
        guard blobs.count >= 18 else { return Reading(outcome: .seen(blobs.count), peak: peak) }
        guard let places = arrange(blobs, share) else { return Reading(outcome: .seen(blobs.count), peak: peak) }
        let found = places.compactMap { $0 }.count
        guard found >= 18, let map = Map(places, displayWidth: displayWidth, share: share) else {
            return Reading(outcome: .seen(found), peak: peak)
        }

        var cells = [FringeCell?](repeating: nil, count: places.count)
        for (index, blob) in places.enumerated() {
            guard let blob else { continue }
            let radius = Int(Double(max(blob.right - blob.left, blob.bottom - blob.top)) * 0.85) * step
            guard let centres = centres(pixels, width, height, rowBytes,
                                        Int(blob.x * Double(step)), Int(blob.y * Double(step)), radius) else { continue }
            let blue = map.display(centres.blue.x - centres.green.x, centres.blue.y - centres.green.y, scale: Double(step))
            let red = map.display(centres.red.x - centres.green.x, centres.red.y - centres.green.y, scale: Double(step))
            cells[index] = FringeCell(blueX: Float(blue.x), blueY: Float(blue.y), redX: Float(red.x), redY: Float(red.y))
        }
        guard cells.compactMap({ $0 }).count >= 18 else {
            return Reading(outcome: .seen(cells.compactMap { $0 }.count), peak: peak)
        }
        return Reading(outcome: .measured(filled(cells)), peak: peak)
    }

    /// What takes the measured spread away again, added to the squares that were on while measuring.
    public static func correction(for spread: [FringeCell], on now: [FringeCell]) -> [FringeCell] {
        zip(spread, now).map { spread, now in
            func fix(_ now: Float, _ moved: Float) -> Float {
                let value = ((now - moved) * 20).rounded() / 20
                return min(max(value, ChannelCorrection.sideRange.lowerBound), ChannelCorrection.sideRange.upperBound)
            }
            return FringeCell(blueX: fix(now.blueX, spread.blueX), blueY: fix(now.blueY, spread.blueY),
                              redX: fix(now.redX, spread.redX), redY: fix(now.redY, spread.redY))
        }
    }

    /// The middle value of several readings, so that a shaky one does not count.
    public static func middle(_ readings: [[FringeCell]]) -> [FringeCell] {
        guard let first = readings.first else { return [] }
        return first.indices.map { index in
            func median(_ value: (FringeCell) -> Float) -> Float {
                let sorted = readings.map { value($0[index]) }.sorted()
                let half = sorted.count / 2
                return sorted.count % 2 == 1 ? sorted[half] : (sorted[half - 1] + sorted[half]) / 2
            }
            return FringeCell(blueX: median(\.blueX), blueY: median(\.blueY), redX: median(\.redX), redY: median(\.redY))
        }
    }

    /// The mean distance of blue and of red from green.
    public static func size(_ cells: [FringeCell]) -> (blue: Float, red: Float) {
        guard !cells.isEmpty else { return (0, 0) }
        let blue = cells.reduce(Float(0)) { $0 + ($1.blueX * $1.blueX + $1.blueY * $1.blueY).squareRoot() }
        let red = cells.reduce(Float(0)) { $0 + ($1.redX * $1.redX + $1.redY * $1.redY).squareRoot() }
        return (blue / Float(cells.count), red / Float(cells.count))
    }

    // MARK: Discs

    private static func find(_ green: [UInt8], _ across: Int, _ down: Int, threshold: Int) -> [Blob] {
        var seen = [Bool](repeating: false, count: green.count)
        var blobs: [Blob] = []
        var open: [Int] = []
        for start in green.indices where !seen[start] && Int(green[start]) > threshold {
            var blob = Blob()
            seen[start] = true
            open.append(start)
            while let at = open.popLast() {
                let x = at % across, y = at / across
                blob.area += 1
                blob.x += Double(x)
                blob.y += Double(y)
                blob.left = min(blob.left, x)
                blob.right = max(blob.right, x)
                blob.top = min(blob.top, y)
                blob.bottom = max(blob.bottom, y)
                for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]
                where nx >= 0 && ny >= 0 && nx < across && ny < down {
                    let next = ny * across + nx
                    if !seen[next], Int(green[next]) > threshold {
                        seen[next] = true
                        open.append(next)
                    }
                }
            }
            let wide = blob.right - blob.left + 1, tall = blob.bottom - blob.top + 1
            guard blob.area >= 12, blob.left > 0, blob.top > 0, blob.right < across - 1, blob.bottom < down - 1,
                  wide * 2 > tall, tall * 2 > wide, Double(blob.area) > Double(wide * tall) * 0.5 else { continue }
            blob.x /= Double(blob.area)
            blob.y /= Double(blob.area)
            blobs.append(blob)
        }
        return blobs
    }

    /// Finds which disc belongs to which square.
    private static func arrange(_ blobs: [Blob], _ share: Float) -> [Blob?]? {
        let columns = ChannelCorrection.columns, rows = ChannelCorrection.rows
        let sorted = blobs.sorted { $0.area > $1.area }
        let usual = Double(sorted[sorted.count / 2].area)
        let first = sorted[0], last = sorted[1]
        guard Double(first.area) > usual * 1.9, Double(last.area) > usual * 1.3,
              Double(last.area) < Double(first.area) * 0.85 else { return nil }
        let right: Point = ((last.x - first.x) / Double(columns - 1), (last.y - first.y) / Double(columns - 1))
        let ratio = Double(share) * Double(columns) / Double(rows)
        var below: Point = (-right.y * ratio, right.x * ratio)
        let reach = (right.x * right.x + right.y * right.y).squareRoot() * 0.38
        var places = [Blob?](repeating: nil, count: columns * rows)
        func nearest(_ point: Point) -> Blob? {
            let best = blobs.min { hypot($0.x - point.x, $0.y - point.y) < hypot($1.x - point.x, $1.y - point.y) }
            guard let best, hypot(best.x - point.x, best.y - point.y) < reach else { return nil }
            return best
        }
        var above = (0..<columns).map { Point(first.x + right.x * Double($0), first.y + right.y * Double($0)) }
        for row in 0..<rows {
            var steps: [Point] = []
            for column in 0..<columns {
                let guess: Point = row == 0 ? above[column] : (above[column].x + below.x, above[column].y + below.y)
                let blob = nearest(guess)
                places[row * columns + column] = blob
                let here: Point = blob.map { ($0.x, $0.y) } ?? guess
                if row > 0 { steps.append((here.x - above[column].x, here.y - above[column].y)) }
                above[column] = here
            }
            if !steps.isEmpty {
                below = (steps.reduce(0) { $0 + $1.x } / Double(steps.count), steps.reduce(0) { $0 + $1.y } / Double(steps.count))
            }
        }
        return places
    }

    /// Turns distances in the photo into distances on the glasses.
    private struct Map {
        private var a = 0.0, b = 0.0, c = 0.0, d = 0.0   // photo per display pixel: x = a·u + b·v, y = c·u + d·v

        init?(_ places: [Blob?], displayWidth: Double, share: Float) {
            let columns = ChannelCorrection.columns
            let wide = displayWidth / Double(columns)
            let tall = displayWidth * Double(share) / Double(ChannelCorrection.rows)
            let known = places.enumerated().compactMap { index, blob in
                blob.map { (u: Double(index % columns) * wide, v: Double(index / columns) * tall, x: $0.x, y: $0.y) }
            }
            let n = Double(known.count)
            let u0 = known.reduce(0) { $0 + $1.u } / n, v0 = known.reduce(0) { $0 + $1.v } / n
            let x0 = known.reduce(0) { $0 + $1.x } / n, y0 = known.reduce(0) { $0 + $1.y } / n
            var uu = 0.0, uv = 0.0, vv = 0.0, ux = 0.0, vx = 0.0, uy = 0.0, vy = 0.0
            for k in known {
                let u = k.u - u0, v = k.v - v0, x = k.x - x0, y = k.y - y0
                uu += u * u
                uv += u * v
                vv += v * v
                ux += u * x
                vx += v * x
                uy += u * y
                vy += v * y
            }
            let size = uu * vv - uv * uv
            guard size > 0 else { return nil }
            a = (ux * vv - vx * uv) / size
            b = (vx * uu - ux * uv) / size
            c = (uy * vv - vy * uv) / size
            d = (vy * uu - uy * uv) / size
            guard abs(a * d - b * c) > 1e-9 else { return nil }
        }

        func display(_ x: Double, _ y: Double, scale: Double) -> Point {
            let size = (a * d - b * c) * scale
            return ((d * x - b * y) / size, (a * y - c * x) / size)
        }
    }

    /// The middle of the light of each colour around one disc.
    private static func centres(_ pixels: UnsafePointer<UInt8>, _ width: Int, _ height: Int, _ rowBytes: Int,
                                _ x: Int, _ y: Int, _ radius: Int) -> (blue: Point, green: Point, red: Point)? {
        guard radius >= 3, x - radius >= 0, y - radius >= 0, x + radius < width, y + radius < height else { return nil }
        func centre(_ channel: Int) -> Point? {
            var edge = 0, edges = 0, most = 0
            for t in -radius...radius {
                for (px, py) in [(x + t, y - radius), (x + t, y + radius), (x - radius, y + t), (x + radius, y + t)] {
                    edge += Int(pixels[py * rowBytes + px * 4 + channel])
                    edges += 1
                }
            }
            for py in (y - radius)...(y + radius) {
                for px in (x - radius)...(x + radius) { most = max(most, Int(pixels[py * rowBytes + px * 4 + channel])) }
            }
            let ground = Double(edge) / Double(edges)
            guard Double(most) - ground > 24 else { return nil }
            let floor = ground + (Double(most) - ground) * 0.1
            var total = 0.0, sx = 0.0, sy = 0.0
            for py in (y - radius)...(y + radius) {
                for px in (x - radius)...(x + radius) {
                    let light = Double(pixels[py * rowBytes + px * 4 + channel]) - floor
                    guard light > 0 else { continue }
                    total += light
                    sx += light * Double(px)
                    sy += light * Double(py)
                }
            }
            return total > 0 ? (sx / total, sy / total) : nil
        }
        guard let blue = centre(0), let green = centre(1), let red = centre(2) else { return nil }
        return (blue, green, red)
    }

    /// A square without a reading takes the mean of the ones beside it.
    private static func filled(_ cells: [FringeCell?]) -> [FringeCell] {
        let columns = ChannelCorrection.columns
        return cells.indices.map { index in
            if let cell = cells[index] { return cell }
            let near = cells.indices.filter {
                abs($0 / columns - index / columns) + abs($0 % columns - index % columns) == 1
            }.compactMap { cells[$0] }
            guard !near.isEmpty else { return FringeCell() }
            let n = Float(near.count)
            return FringeCell(blueX: near.reduce(0) { $0 + $1.blueX } / n, blueY: near.reduce(0) { $0 + $1.blueY } / n,
                              redX: near.reduce(0) { $0 + $1.redX } / n, redY: near.reduce(0) { $0 + $1.redY } / n)
        }
    }
}
