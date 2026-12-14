import Foundation

public struct Profile: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var adjustments: ColorAdjustments
    public var grade: ColorGrade?

    public init(id: String, name: String, adjustments: ColorAdjustments, grade: ColorGrade? = nil) {
        self.id = id
        self.name = name
        self.adjustments = adjustments
        self.grade = grade
    }

    public var isBuiltIn: Bool { id.hasPrefix("builtin.") }
}

public enum BuiltInProfiles {
    private static func make(_ id: String, _ name: String, _ values: [AdjustmentKey: Float]) -> Profile {
        Profile(id: "builtin." + id, name: name, adjustments: ColorAdjustments(values))
    }

    public static let all: [Profile] = [
        make("neutral", "Neutral", [:]),
        make("imax", "IMAX-inspired", [.contrast: 0.08, .saturation: 1.05, .highlights: -0.15, .shadows: 0.1, .sharpness: 0.25, .clarity: 0.2]),
        make("cinema", "Cinema Standard", [.contrast: 0.05, .temperature: 0.08, .gamma: 0.95]),
        make("black", "OLED Black", [.blacks: -0.6, .gamma: 0.92, .contrast: 0.06, .shadows: -0.1]),
        make("natural", "Natural Color", [.saturation: 0.97, .vibrance: 0.05]),
        make("vivid", "Vivid Cinema", [.saturation: 1.15, .vibrance: 0.25, .contrast: 0.1]),
        make("hdrstyle", "HDR-style (SDR)", [.highlights: -0.3, .shadows: 0.35, .contrast: 0.12, .vibrance: 0.2]),
        make("anime", "Anime", [.saturation: 1.18, .sharpness: 0.45, .denoise: 0.35, .deblock: 0.5]),
        make("gaming", "Gaming", [.shadows: 0.3, .sharpness: 0.35, .contrast: 0.05]),
        make("documentary", "Documentary", [.sharpness: 0.2, .vibrance: 0.1]),
        make("night", "Night Cinema", [.exposure: -0.35, .temperature: 0.45, .contrast: -0.05]),
        make("warm", "Warm Cinema", [.temperature: 0.3, .saturation: 1.03]),
        make("film", "Film Look", [.grain: 0.35, .vignette: 0.35, .halation: 0.5, .contrast: 0.06, .temperature: 0.08]),
        make("restore", "Old Video Repair", [.deblock: 0.8, .denoise: 0.5, .sharpness: 0.3, .contrast: 0.05])
    ]
}

public enum ProfileError: Error, Equatable {
    case tooLarge
    case notAProfile
}

public struct ProfileLibrary: Codable, Equatable, Sendable {
    private struct File: Codable {
        var format: String
        var version: Int
        var name: String
        var adjustments: ColorAdjustments
        var grade: ColorGrade?
    }

    private static let format = "nebula-profile"
    private static let maximumBytes = 64 * 1024

    public private(set) var custom: [Profile] = []

    public init() {}

    public var all: [Profile] { BuiltInProfiles.all + custom }

    public func profile(id: String) -> Profile? { all.first { $0.id == id } }

    private static func clean(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Profile" : String(trimmed.prefix(60))
    }

    @discardableResult
    public mutating func add(name: String, adjustments: ColorAdjustments, grade: ColorGrade? = nil) -> Profile {
        let profile = Profile(id: UUID().uuidString, name: Self.clean(name), adjustments: adjustments,
                              grade: grade)
        custom.append(profile)
        return profile
    }

    @discardableResult
    public mutating func duplicate(id: String) -> Profile? {
        guard let source = profile(id: id) else { return nil }
        return add(name: source.name + " 2", adjustments: source.adjustments, grade: source.grade)
    }

    /// Built-in profiles are read-only.
    @discardableResult
    public mutating func update(id: String, adjustments: ColorAdjustments, grade: ColorGrade? = nil) -> Bool {
        guard let index = custom.firstIndex(where: { $0.id == id }) else { return false }
        custom[index].adjustments = adjustments
        custom[index].grade = grade
        return true
    }

    public mutating func delete(id: String) { custom.removeAll { $0.id == id } }

    public func export(id: String) throws -> Data {
        guard let source = profile(id: id) else { throw ProfileError.notAProfile }
        let file = File(format: Self.format, version: 1, name: source.name, adjustments: source.adjustments,
                        grade: source.grade)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(file)
    }

    @discardableResult
    public mutating func importProfile(_ data: Data) throws -> Profile {
        guard data.count <= Self.maximumBytes else { throw ProfileError.tooLarge }
        guard let file = try? JSONDecoder().decode(File.self, from: data),
              file.format == Self.format, file.version == 1 else { throw ProfileError.notAProfile }
        let grade = file.grade.flatMap { $0.isValid ? $0 : nil }
        return add(name: file.name, adjustments: file.adjustments, grade: grade)
    }
}
