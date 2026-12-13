import Foundation

public enum ThermalLevel: Int, Comparable, Sendable {
    case nominal, fair, serious, critical
    public static func < (lhs: ThermalLevel, rhs: ThermalLevel) -> Bool { lhs.rawValue < rhs.rawValue }
}

public enum QualityTier: Int, Comparable, Sendable {
    case minimal, reduced, full
    public static func < (lhs: QualityTier, rhs: QualityTier) -> Bool { lhs.rawValue < rhs.rawValue }

    /// Drops the expensive neighbourhood filters first. Colour work is always kept.
    public func apply(to adjustments: ColorAdjustments) -> ColorAdjustments {
        var result = adjustments
        if self <= .reduced { result.reset(.denoise) }
        if self == .minimal { result.reset(.sharpness) }
        return result
    }
}

/// Lowers processing when the GPU misses its budget or the phone gets hot.
public struct PerformanceGovernor: Sendable {
    private var loadCeiling: QualityTier = .full
    private var slowFrames = 0
    private var fastFrames = 0
    public private(set) var tier: QualityTier = .full

    public init() {}

    @discardableResult
    public mutating func update(gpuMilliseconds: Double, budgetMilliseconds: Double,
                                thermal: ThermalLevel, lowPower: Bool) -> QualityTier {
        if budgetMilliseconds > 0 {
            if gpuMilliseconds > budgetMilliseconds * 0.75 {
                slowFrames += 1
                fastFrames = 0
                if slowFrames >= 30 {
                    loadCeiling = QualityTier(rawValue: max(loadCeiling.rawValue - 1, 0)) ?? .minimal
                    slowFrames = 0
                }
            } else if gpuMilliseconds < budgetMilliseconds * 0.35 {
                fastFrames += 1
                slowFrames = 0
                if fastFrames >= 600 {
                    loadCeiling = QualityTier(rawValue: min(loadCeiling.rawValue + 1, 2)) ?? .full
                    fastFrames = 0
                }
            } else {
                slowFrames = 0
                fastFrames = 0
            }
        }
        var systemCeiling = QualityTier.full
        if lowPower || thermal == .serious { systemCeiling = .reduced }
        if thermal == .critical { systemCeiling = .minimal }
        tier = min(loadCeiling, systemCeiling)
        return tier
    }
}
