import Metal
import NebulaCore
import UIKit

/// Writing for judging the colours: every one of the 20 squares is filled with the same sizes, from large to tiny.
/// Drawn once in the glasses' own pixels, so that nothing is scaled before the correction.
@MainActor
final class WritingCard {
    static let shared = WritingCard()
    /// White on black and black on white, as values of AppModel.testPattern.
    static let patterns = 5...6

    /// Letter heights in pixels of a 1920 × 1200 screen.
    private static let sizes: [CGFloat] = [56, 40, 30, 22, 17, 13, 10]
    private static let words = "نور Lens وضوح Blue أحمر Focus عدسة Text شاشة Red كتابة 2580"
        .components(separatedBy: " ")

    private var texture: MTLTexture?
    private var drawn = ""

    func texture(width: Int, height: Int, dark: Bool, device: MTLDevice) -> MTLTexture? {
        let state = "\(width) \(height) \(dark)"
        if state == drawn, let texture { return texture }
        guard width > 0, height > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                          | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        // UIKit counts from the top.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(context)
        draw(CGSize(width: width, height: height), ink: dark ? .black : .white, paper: dark ? .white : .black)
        UIGraphicsPopContext()

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height,
                                                                  mipmapped: false)
        descriptor.usage = .shaderRead
        guard let data = context.data, let made = device.makeTexture(descriptor: descriptor) else { return nil }
        made.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: data, bytesPerRow: width * 4)
        texture = made
        drawn = state
        return made
    }

    private func draw(_ size: CGSize, ink: UIColor, paper: UIColor) {
        paper.setFill()
        UIRectFill(CGRect(origin: .zero, size: size))
        let columns = ChannelCorrection.columns, rows = ChannelCorrection.rows
        let square = CGSize(width: size.width / CGFloat(columns), height: size.height / CGFloat(rows))
        let scale = min(size.width / 1920, size.height / 1200)
        let step: CGFloat = 1.42
        let room = square.width - 20 * scale
        let centred = NSMutableParagraphStyle()
        centred.alignment = .center
        centred.baseWritingDirection = .leftToRight
        centred.lineBreakMode = .byClipping

        for index in 0..<columns * rows {
            let left = CGFloat(index % columns) * square.width
            var top = CGFloat(index / columns) * square.height
                + (square.height - Self.sizes.reduce(0, +) * step * scale) / 2
            for (line, height) in Self.sizes.enumerated() {
                let font = UIFont.systemFont(ofSize: height * scale, weight: line == 0 ? .bold : .regular)
                let look: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink, .paragraphStyle: centred]
                // The first line starts with the number of the square, the others with their own size.
                var text = line == 0 ? "\(index + 1)" : "\(Int(height))"
                var next = index + line * 2
                while true {
                    let longer = text + "  " + Self.words[next % Self.words.count]
                    guard (longer as NSString).size(withAttributes: look).width <= room else { break }
                    text = longer
                    next += 1
                }
                let measured = (text as NSString).size(withAttributes: look)
                let slot = height * step * scale
                (text as NSString).draw(in: CGRect(x: left, y: (top + (slot - measured.height) / 2).rounded(),
                                                   width: square.width, height: measured.height), withAttributes: look)
                top += slot
            }
        }
    }
}
