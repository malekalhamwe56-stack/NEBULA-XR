import Foundation

/// Colour correction given by nine points, three across and three down at 10%, 50% and 90% of the screen, as the
/// user's own mpv shader writes it down.
public enum FringePoints {
    /// The first set tried on a VITURE Beast.
    public static let first = parse("""
        R[9] = vec2[9](vec2(-4.00, 0.25), vec2(-1.50, 0.50), vec2(3.50, 0.75), vec2(-3.75, 2.25), vec2(0.00, 1.50), \
        vec2(3.00, 2.50), vec2(-4.25, 4.00), vec2(0.00, 2.75), vec2(3.25, 2.25));
        B[9] = vec2[9](vec2(4.50, -1.75), vec2(-1.00, 0.00), vec2(-5.75, -2.00), vec2(5.75, -2.00), vec2(0.00, -1.25), \
        vec2(-6.50, -0.50), vec2(5.50, -5.25), vec2(0.00, -5.00), vec2(-7.50, -3.75));
        """) ?? []

    /// Reads "R[9] = ... vec2(x, y) ..." and the same for B out of a shader's text. Nil when they are not there.
    public static func parse(_ text: String) -> [FringeCell]? {
        func points(_ name: String) -> [(Float, Float)]? {
            guard let start = text.range(of: name + "\\s*\\[\\s*9\\s*\\]\\s*=", options: .regularExpression) else { return nil }
            let rest = text[start.upperBound...]
            let part = rest[..<(rest.firstIndex(of: ";") ?? rest.endIndex)]
            let number = "\\s*([-+]?[0-9]*\\.?[0-9]+)f?\\s*"
            guard let pattern = try? NSRegularExpression(pattern: "vec2\\(" + number + "," + number + "\\)") else { return nil }
            let line = String(part)
            let found = pattern.matches(in: line, range: NSRange(line.startIndex..., in: line)).compactMap { match -> (Float, Float)? in
                guard let x = Range(match.range(at: 1), in: line), let y = Range(match.range(at: 2), in: line),
                      let a = Float(line[x]), let b = Float(line[y]), abs(a) <= 40, abs(b) <= 40 else { return nil }
                return (a, b)
            }
            return found.count == 9 ? found : nil
        }
        guard let red = points("R"), let blue = points("B") else { return nil }
        return zip(red, blue).map { FringeCell(blueX: $1.0, blueY: $1.1, redX: $0.0, redY: $0.1) }
    }

    /// The squares that lie where the shader has its points: the first, third and fifth column. The points at
    /// half height lie on the border of the second and third row, so both get them. All others stay out of it.
    public static let places: [(square: Int, point: Int)] = [
        (0, 0), (2, 1), (4, 2), (5, 3), (7, 4), (9, 5), (10, 3), (12, 4), (14, 5), (15, 6), (17, 7), (19, 8)
    ]

    /// Puts the points into their squares and leaves everything else as it is.
    public static func put(_ points: [FringeCell], into value: ChannelCorrection) -> ChannelCorrection {
        guard points.count == 9 else { return value }
        var next = value
        for place in places { next.cells[place.square] = points[place.point] }
        return next
    }
}
