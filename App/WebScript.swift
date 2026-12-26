import Foundation

/// The scripts added to web pages; see Resources/page.js and Resources/input.js.
enum WebScript {
    struct State: Encodable, Equatable {
        var external = false
        var fill = false
        /// Simple filter for videos the page is not allowed to read.
        var css = ""
        /// Colour table, base64. Empty when colours are unchanged.
        var look = ""
        var upscale = false
        var maxEdge = 1920
        var sharpness: Float = 0
        var denoise: Float = 0
        var deblock: Float = 0
        var clarity: Float = 0
        var vignette: Float = 0
        var grain: Float = 0
        var halation: Float = 0
        var compare = 0
        var divider = 0.5
        var original = false
        /// Rim correction for full-screen videos; see LensFit. Positions are in half screen widths.
        var lensEdge: Float = 0
        var lensStart: Float = 0.55
        /// Colour correction per side, as ChannelCorrection.numbers gives it.
        var fringe: [Float] = []
        var cells: [Float] = []
        /// 1: no red, 2: no blue, while the other one is being set.
        var hide = 0
        var lensSpan = 1.0
        var lensX = 0.0
        var lensY = 0.0
        /// Depth strength while the glasses are in 3D mode; 0 draws one ordinary picture.
        var stereo: Float = 0
        var stereoSize = 1.0
        var screenW = 1920
        var screenH = 1200
    }

    static let page = load("page")
    static let input = load("input")

    private static func load(_ name: String) -> String {
        Bundle.main.url(forResource: name, withExtension: "js")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }

    private static func json(_ state: State) -> String {
        (try? JSONEncoder().encode(state)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }

    /// Runs before the page's own scripts, so they see the right full-screen support.
    static func initial(_ state: State) -> String { "window.__nxInitial = \(json(state));" }
    static func apply(_ state: State) -> String { "window.__nx && window.__nx.set(\(json(state)));" }
}
