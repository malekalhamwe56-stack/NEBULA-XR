import NebulaCore
import UIKit

/// Thin lines on the glasses that show the 20 squares, with the one being set in colour.
final class SquareGuide: UIView {
    private let lines = CAShapeLayer()
    private let chosen = CAShapeLayer()
    private var shown = ""
    private let labels = (1...20).map { number in
        let label = UILabel()
        label.text = "\(number)"
        label.textAlignment = .center
        return label
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        for line in [lines, chosen] {
            line.fillColor = nil
            layer.addSublayer(line)
        }
        lines.strokeColor = UIColor(white: 0.45, alpha: 1).cgColor
        chosen.strokeColor = Self.accent.cgColor
        labels.forEach(addSubview)
    }

    required init?(coder: NSCoder) { nil }

    private static let accent = UIColor(red: 1, green: 0.74, blue: 0.36, alpha: 1)

    /// The 20 squares, and the circles if there are any, with the one being set in colour.
    func show(_ cell: Int?, columns: Int, rows: Int, circles: [CGFloat] = [], numbers: Bool = true) {
        guard let cell, bounds.width > 0 else { return }
        let state = "\(columns) \(circles.count) \(cell) \(bounds) \(circles) \(numbers)"
        guard state != shown else { return }
        shown = state
        let size = CGSize(width: bounds.width / CGFloat(columns), height: bounds.height / CGFloat(rows))
        func place(_ index: Int) -> CGRect {
            CGRect(x: CGFloat(index % columns) * size.width, y: CGFloat(index / columns) * size.height,
                   width: size.width, height: size.height)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let grid = UIBezierPath()
        for index in 0..<columns * rows { grid.append(UIBezierPath(rect: place(index))) }
        let half = bounds.width / 2
        for circle in circles {
            let middle = CGPoint(x: half, y: bounds.midY)
            grid.move(to: CGPoint(x: middle.x + circle * half, y: middle.y))
            grid.addArc(withCenter: middle, radius: circle * half, startAngle: 0, endAngle: 2 * .pi, clockwise: true)
        }
        lines.path = grid.cgPath
        lines.lineWidth = max(bounds.height / 900, 1)
        chosen.path = UIBezierPath(rect: place(cell).insetBy(dx: 2, dy: 2)).cgPath
        chosen.lineWidth = max(bounds.height / 400, 2)
        CATransaction.commit()
        for (index, label) in labels.enumerated() {
            label.isHidden = !numbers || index >= columns * rows
            label.frame = place(index)
            label.font = .systemFont(ofSize: bounds.height * 0.035, weight: .bold)
            label.textColor = index == cell ? Self.accent : UIColor(white: 0.45, alpha: 1)
        }
    }
}
