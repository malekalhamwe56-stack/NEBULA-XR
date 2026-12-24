import NebulaCore
import UIKit

/// Thin lines on the glasses that show the four triangles, with the one being set in colour.
final class TriangleGuide: UIView {
    private let lines = CAShapeLayer()
    private let chosen = CAShapeLayer()
    private let labels = (1...4).map { number in
        let label = UILabel()
        label.text = "\(number)"
        label.textAlignment = .center
        return label
    }
    private var shown = ""
    private let squareLabels = (1...20).map { number in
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
        squareLabels.forEach(addSubview)
    }

    required init?(coder: NSCoder) { nil }

    private static let accent = UIColor(red: 1, green: 0.74, blue: 0.36, alpha: 1)

    /// The 20 squares, with the one being set in colour.
    func show(cell: Int?) {
        labels.forEach { $0.isHidden = cell != nil }
        squareLabels.forEach { $0.isHidden = cell == nil }
        guard let cell, bounds.width > 0 else { return }
        let state = "cell \(cell) \(bounds)"
        guard state != shown else { return }
        shown = state
        let columns = ChannelCorrection.columns, rows = ChannelCorrection.rows
        let size = CGSize(width: bounds.width / CGFloat(columns), height: bounds.height / CGFloat(rows))
        func place(_ index: Int) -> CGRect {
            CGRect(x: CGFloat(index % columns) * size.width, y: CGFloat(index / columns) * size.height,
                   width: size.width, height: size.height)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let grid = UIBezierPath()
        for index in 0..<columns * rows { grid.append(UIBezierPath(rect: place(index))) }
        lines.path = grid.cgPath
        lines.lineWidth = max(bounds.height / 900, 1)
        chosen.path = UIBezierPath(rect: place(cell).insetBy(dx: 2, dy: 2)).cgPath
        chosen.lineWidth = max(bounds.height / 400, 2)
        CATransaction.commit()
        for (index, label) in squareLabels.enumerated() {
            label.frame = place(index)
            label.font = .systemFont(ofSize: bounds.height * 0.035, weight: .bold)
            label.textColor = index == cell ? Self.accent : UIColor(white: 0.45, alpha: 1)
        }
    }

    func show(_ side: ChannelCorrection.Side?, centre: CGPoint) {
        guard let side, bounds.width > 0 else { return }
        let state = "\(side) \(centre) \(bounds)"
        guard state != shown else { return }
        shown = state
        let half = bounds.width / 2
        let middle = CGPoint(x: half + centre.x * half, y: bounds.midY + centre.y * half)
        let corners = [CGPoint(x: 1, y: 1), CGPoint(x: bounds.maxX - 1, y: 1),
                       CGPoint(x: bounds.maxX - 1, y: bounds.maxY - 1), CGPoint(x: 1, y: bounds.maxY - 1)]
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let cross = UIBezierPath()
        for corner in corners {
            cross.move(to: middle)
            cross.addLine(to: corner)
        }
        lines.path = cross.cgPath
        lines.lineWidth = max(bounds.height / 900, 1)
        let triangle = UIBezierPath()
        triangle.move(to: middle)
        triangle.addLine(to: corners[side.rawValue])
        triangle.addLine(to: corners[(side.rawValue + 1) % 4])
        triangle.close()
        chosen.path = triangle.cgPath
        chosen.lineWidth = max(bounds.height / 400, 2)
        CATransaction.commit()
        let size = bounds.height * 0.06
        for (index, label) in labels.enumerated() {
            let a = corners[index], b = corners[(index + 1) % 4]
            label.bounds = CGRect(x: 0, y: 0, width: size * 1.5, height: size)
            label.center = CGPoint(x: (a.x + b.x) / 4 + middle.x / 2, y: (a.y + b.y) / 4 + middle.y / 2)
            label.font = .systemFont(ofSize: size * 0.8, weight: .bold)
            label.textColor = index == side.rawValue ? Self.accent : UIColor(white: 0.45, alpha: 1)
        }
    }
}
