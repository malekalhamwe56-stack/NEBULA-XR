import Foundation

public enum FeatureStatus: String, Codable, CaseIterable, Sendable {
    case built, partial, onGlasses, needsServer, notPossible, planned
}

public enum ExecutionCategory: String, Codable, Sendable {
    case realtime, aiAdvanced, cloud, experimental
}

public struct LocalizedPair: Codable, Equatable, Sendable {
    public var en: String
    public var ar: String
    public func text(language: String) -> String { language.hasPrefix("ar") ? ar : en }
}

public struct Feature: Codable, Identifiable, Equatable, Sendable {
    public var id: Int
    public var name: LocalizedPair
    public var status: FeatureStatus
    public var execution: ExecutionCategory
    public var note: LocalizedPair
    public var requires: String
    public var acceptance: String
}

public enum FeatureCatalog {
    public static func decode(_ data: Data) throws -> [Feature] {
        try JSONDecoder().decode([Feature].self, from: data).sorted { $0.id < $1.id }
    }
}
