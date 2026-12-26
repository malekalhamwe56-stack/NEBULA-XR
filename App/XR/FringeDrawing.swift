import UIKit

/// Draws something with red and blue a little beside the rest, so that the lens brings them together again.
/// For small things that lie over a picture: the pointer, subtitles and short notes.
enum FringeDrawing {
    /// 1: no red, 2: no blue, while the other one is being set.
    static var hide = 0

    static func draw(in bounds: CGRect, scale: CGFloat, red: CGPoint, green: CGPoint, blue: CGPoint, shape: () -> Void) {
        guard hide != 0 || red != .zero || green != .zero || blue != .zero, bounds.width > 0, bounds.height > 0 else {
            shape()
            return
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        let renderer = UIGraphicsImageRenderer(size: bounds.size, format: format)
        let whole = renderer.image { _ in shape() }
        for (tint, move) in [(UIColor(red: hide == 1 ? 0 : 1, green: 0, blue: 0, alpha: 1), red),
                             (UIColor(red: 0, green: 1, blue: 0, alpha: 1), green),
                             (UIColor(red: 0, green: 0, blue: hide == 2 ? 0 : 1, alpha: 1), blue)] {
            let part = renderer.image { _ in
                whole.draw(at: .zero)
                tint.setFill()
                UIRectFillUsingBlendMode(bounds, .multiply)
                whole.draw(at: .zero, blendMode: .destinationIn, alpha: 1)
            }
            part.draw(at: move, blendMode: .plusLighter, alpha: 1)
        }
    }

    /// Below this nobody sees a difference, and drawing again would be for nothing.
    static func differ(_ a: CGPoint, _ b: CGPoint) -> Bool { hypot(a.x - b.x, a.y - b.y) > 0.03 }
}

/// A label with corrected colours.
final class FringeLabel: UILabel {
    private var red = CGPoint.zero
    private var green = CGPoint.zero
    private var blue = CGPoint.zero

    func spread(red: CGPoint, green: CGPoint, blue: CGPoint) {
        guard FringeDrawing.differ(red, self.red) || FringeDrawing.differ(green, self.green) || FringeDrawing.differ(blue, self.blue) else { return }
        self.red = red
        self.green = green
        self.blue = blue
        setNeedsDisplay()
    }

    override func drawText(in rect: CGRect) {
        FringeDrawing.draw(in: bounds, scale: contentScaleFactor, red: red, green: green, blue: blue) { plain(rect) }
    }

    private func plain(_ rect: CGRect) { super.drawText(in: rect) }
}
