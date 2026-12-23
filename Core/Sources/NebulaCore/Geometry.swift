import CoreGraphics
import Foundation

public enum AspectChoice: String, CaseIterable, Codable, Identifiable, Sendable {
    case source, standard, wide, cinema, ultrawide, custom

    public var id: String { rawValue }

    public var ratio: Double? {
        switch self {
        case .source, .custom: return nil
        case .standard: return 4.0 / 3.0
        case .wide: return 16.0 / 9.0
        case .cinema: return 21.0 / 9.0
        case .ultrawide: return 32.0 / 9.0
        }
    }
}

/// The virtual screen inside the connected display's picture.
public struct ScreenSettings: Codable, Equatable, Sendable {
    public var size: Double = 1          // 0.3 ... 1 of the largest fit
    public var offsetX: Double = 0       // fraction of the surface width
    public var offsetY: Double = 0
    public var aspect: AspectChoice = .source
    public var fill = false              // true crops the picture to fill the screen
    public var customRatio: Double = 2   // used when aspect is .custom
    public var curvature: Double = 0     // 0 flat ... 1 most curved
    public var ambient: Double = 0       // glow around the screen, 0...1

    public init() {}

    private enum Key: String, CodingKey { case size, offsetX, offsetY, aspect, fill, customRatio, curvature, ambient }

    /// Settings saved by an earlier build have fewer keys.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        size = try c.decodeIfPresent(Double.self, forKey: .size) ?? 1
        offsetX = try c.decodeIfPresent(Double.self, forKey: .offsetX) ?? 0
        offsetY = try c.decodeIfPresent(Double.self, forKey: .offsetY) ?? 0
        aspect = try c.decodeIfPresent(AspectChoice.self, forKey: .aspect) ?? .source
        fill = try c.decodeIfPresent(Bool.self, forKey: .fill) ?? false
        customRatio = try c.decodeIfPresent(Double.self, forKey: .customRatio) ?? 2
        curvature = try c.decodeIfPresent(Double.self, forKey: .curvature) ?? 0
        ambient = try c.decodeIfPresent(Double.self, forKey: .ambient) ?? 0
    }

    public var effectiveRatio: Double? {
        aspect == .custom ? min(max(customRatio, 1), 4) : aspect.ratio
    }
}

public struct ScreenLayout: Equatable, Sendable {
    public var screen: CGRect    // visible area (clip to this)
    public var picture: CGRect   // where the whole video frame is drawn
}

public enum ScreenGeometry {
    private static func fitted(ratio: Double, in size: CGSize) -> CGSize {
        let width = Double(size.width), height = Double(size.height)
        if width / height > ratio { return CGSize(width: height * ratio, height: height) }
        return CGSize(width: width, height: width / ratio)
    }

    private static func covering(ratio: Double, _ size: CGSize) -> CGSize {
        let width = Double(size.width), height = Double(size.height)
        if width / height > ratio { return CGSize(width: width, height: width / ratio) }
        return CGSize(width: height * ratio, height: height)
    }

    private static func centred(_ size: CGSize, on rect: CGRect) -> CGRect {
        CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2,
               width: size.width, height: size.height)
    }

    public static func layout(content: CGSize, surface: CGSize, settings: ScreenSettings) -> ScreenLayout {
        guard content.width > 0, content.height > 0, surface.width > 0, surface.height > 0 else {
            return ScreenLayout(screen: .zero, picture: .zero)
        }
        let contentRatio = Double(content.width / content.height)
        let surfaceRatio = Double(surface.width / surface.height)
        let screenRatio = settings.effectiveRatio ?? (settings.fill ? surfaceRatio : contentRatio)
        let scale = min(max(settings.size, 0.3), 1)
        let largest = fitted(ratio: screenRatio, in: surface)
        let size = CGSize(width: Double(largest.width) * scale, height: Double(largest.height) * scale)
        let centre = CGRect(x: settings.offsetX * Double(surface.width),
                            y: settings.offsetY * Double(surface.height),
                            width: Double(surface.width), height: Double(surface.height))
        let screen = centred(size, on: centre)
        let pictureSize = settings.fill ? covering(ratio: contentRatio, size) : fitted(ratio: contentRatio, in: size)
        return ScreenLayout(screen: screen, picture: centred(pictureSize, on: screen))
    }
}

public enum VideoOrientation {
    /// Clockwise quarter turns needed to show a frame upright, from the track's preferred transform.
    public static func quarterTurns(a: Double, b: Double) -> Int {
        let turns = Int((atan2(b, a) / (Double.pi / 2)).rounded())
        return ((turns % 4) + 4) % 4
    }
}

public enum StereoFormat: Int, CaseIterable, Codable, Identifiable, Sendable {
    case mono = 0, sideBySide = 1, topBottom = 2

    public var id: Int { rawValue }

    /// The shape one eye should see. Squeezed ("half") files keep the full frame's shape.
    public func eyeSize(frame: CGSize) -> CGSize {
        guard frame.height > 0 else { return frame }
        let ratio = Double(frame.width / frame.height)
        switch self {
        case .mono: return frame
        case .sideBySide:
            return ratio > 3 ? CGSize(width: frame.width / 2, height: frame.height) : frame
        case .topBottom:
            return ratio < 1.2 ? CGSize(width: frame.width, height: frame.height / 2) : frame
        }
    }
}

/// Arrangements of several views on the single external-display surface.
public enum PaneLayout: String, CaseIterable, Codable, Identifiable, Sendable {
    case single, columns, mainAndSide, focus, grid, six

    public var id: String { rawValue }

    public var count: Int {
        switch self {
        case .single: return 1
        case .columns: return 2
        case .mainAndSide: return 3
        case .focus, .grid: return 4
        case .six: return 6
        }
    }

    public func frames(in area: CGRect) -> [CGRect] {
        let x = area.minX, y = area.minY, w = area.width, h = area.height
        switch self {
        case .single:
            return [area]
        case .columns:
            return [CGRect(x: x, y: y, width: w / 2, height: h),
                    CGRect(x: x + w / 2, y: y, width: w / 2, height: h)]
        case .mainAndSide:
            return [CGRect(x: x, y: y, width: w * 2 / 3, height: h),
                    CGRect(x: x + w * 2 / 3, y: y, width: w / 3, height: h / 2),
                    CGRect(x: x + w * 2 / 3, y: y + h / 2, width: w / 3, height: h / 2)]
        case .focus:
            return [CGRect(x: x, y: y, width: w * 0.72, height: h)]
                + (0..<3).map { CGRect(x: x + w * 0.72, y: y + h * CGFloat($0) / 3, width: w * 0.28, height: h / 3) }
        case .six:
            return (0..<6).map { CGRect(x: x + w * CGFloat($0 % 3) / 3, y: y + h * CGFloat($0 / 3) / 2,
                                        width: w / 3, height: h / 2) }
        case .grid:
            return [CGRect(x: x, y: y, width: w / 2, height: h / 2),
                    CGRect(x: x + w / 2, y: y, width: w / 2, height: h / 2),
                    CGRect(x: x, y: y + h / 2, width: w / 2, height: h / 2),
                    CGRect(x: x + w / 2, y: y + h / 2, width: w / 2, height: h / 2)]
        }
    }
}
