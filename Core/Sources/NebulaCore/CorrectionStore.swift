import Foundation

/// Keeps the colour correction in a file of its own, so that no other setting can stop it from being saved.
/// The version before the last one stays as a spare in case the file cannot be read.
public struct CorrectionStore: Sendable {
    private let file: URL
    private let spare: URL
    private let copy: URL

    public init(folder: URL) {
        file = folder.appendingPathComponent("lens-colours.json")
        spare = folder.appendingPathComponent("lens-colours-spare.json")
        copy = folder.appendingPathComponent("lens-colours-copy.json")
    }

    /// Writes the values and reads them back. True only when the file really holds them.
    @discardableResult
    public func save(_ value: ChannelCorrection) -> Bool {
        if let old = read(file), old != value.finite { write(old, to: spare) }
        write(value.finite, to: file)
        return read(file) == value.finite
    }

    public func load() -> ChannelCorrection? { read(file) ?? read(spare) }

    /// A copy that only changes when the person asks for it.
    @discardableResult
    public func keepCopy(_ value: ChannelCorrection) -> Bool {
        write(value.finite, to: copy)
        return read(copy) == value.finite
    }

    public func loadCopy() -> ChannelCorrection? { read(copy) }

    private func write(_ value: ChannelCorrection, to url: URL) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private func read(_ url: URL) -> ChannelCorrection? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(ChannelCorrection.self, from: data)
    }
}
