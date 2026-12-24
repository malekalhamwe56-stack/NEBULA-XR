import NebulaCore
import SwiftUI

extension ChannelCorrection.Side {
    var title: LocalizedStringKey {
        switch self {
        case .top: "Triangle 1: top"
        case .right: "Triangle 2: right"
        case .bottom: "Triangle 3: bottom"
        case .left: "Triangle 4: left"
        }
    }
}

/// Colour fringes, set apart for the four triangles between the middle of the glasses and each side.
struct FringeStudioView: View {
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var display = DisplayCoordinator.shared
    @ObservedObject private var lens = LensCentre.shared
    @State private var side = ChannelCorrection.Side.left
    @State private var cell = 9
    @State private var squares = false
    @State private var edgeMissed = false
    @State private var before: ChannelCorrection?
    @AppStorage("fringeGuide") private var guide = true

    private var chosen: Binding<FringeSide> {
        Binding(get: { model.correction[side] }, set: { model.correction[side] = $0 })
    }

    private func pixels(_ value: Float) -> String { String(format: "%+.2f px", value) }
    private func percent(_ value: Float) -> String { "\(Int((value * 100).rounded()))%" }

    var body: some View {
        List {
            if squares {
                squareSections
            } else {
                triangleSections
            }
            lensSection
            Section {
                FineSlider(title: "Effect on dark colours", value: $model.correction.onDark, range: 0...1,
                           step: 0.01, tint: Theme.accent, text: percent)
                FineSlider(title: "Bright colours start at", value: $model.correction.brightFrom,
                           range: ChannelCorrection.brightRange, step: 0.01, tint: Theme.accent, text: percent)
            } header: {
                Text("Bright and dark colours")
            } footer: {
                Text("White always gets the full effect. Darker colours get less and less, down to the share set here for black.")
            }
            Section {
                Toggle("Show the shapes on the glasses", isOn: $guide)
                Toggle("Show a grid on the glasses", isOn: Binding(
                    get: { model.testPattern == 3 }, set: { model.testPattern = $0 ? 3 : 0 }))
                    .disabled(display.info == nil)
                Toggle("Show without correction", isOn: $model.fringePaused)
            }
            Section {
                Button("Back to how it was when I came in") { if let before { model.correction = before } }
                    .disabled(before == nil || before == model.correction)
                Button("Use the values measured on The Beast") { model.correction.sides = ChannelCorrection.beast.sides }
            }
        }
        .nebulaList()
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 8) {
                Picker("Shape", selection: $squares) {
                    Text("Triangles").tag(false)
                    Text("Squares").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                if squares {
                    SquarePicker(cell: $cell).frame(maxHeight: 170)
                    squareTitle(cell).font(.headline).foregroundStyle(Theme.accent)
                } else {
                    TrianglePicker(side: $side).frame(maxHeight: 170)
                    Text(side.title).font(.headline).foregroundStyle(Theme.accent)
                }
            }
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(Theme.card)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // The pointer is a good thing to judge the colours by.
            Trackpad()
                .frame(height: 110)
                .background(Theme.raised, in: RoundedRectangle(cornerRadius: 18))
                .overlay { Text("Move the pointer here").font(.footnote).foregroundStyle(.tertiary).allowsHitTesting(false) }
                .padding(10)
                .background(Theme.card)
        }
        .navigationTitle("Colour by side")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if before == nil { before = model.correction }
            showGuide()
        }
        .onChange(of: side) { showGuide() }
        .onChange(of: cell) { showGuide() }
        .onChange(of: squares) { showGuide() }
        .onChange(of: guide) { showGuide() }
        .onDisappear {
            model.guideSide = nil
            model.guideCell = nil
            model.fringePaused = false
            model.testPattern = 0
        }
    }

    private func showGuide() {
        model.guideSide = guide && !squares ? side : nil
        model.guideCell = guide && squares ? cell : nil
    }

    @ViewBuilder private var triangleSections: some View {
        Section {
            if model.correction.even {
                FineSlider(title: "Blue", value: chosen.blueEdge, tint: .blue, text: pixels)
                FineSlider(title: "Red", value: chosen.redEdge, tint: .red, text: pixels)
            } else {
                FineSlider(title: "Blue, inner part", value: chosen.blueInner, tint: .blue, text: pixels)
                FineSlider(title: "Blue at edges", value: chosen.blueEdge, tint: .blue, text: pixels)
                FineSlider(title: "Red, inner part", value: chosen.redInner, tint: .red, text: pixels)
                FineSlider(title: "Red at edges", value: chosen.redEdge, tint: .red, text: pixels)
                FineSlider(title: "Where the inner part is", value: chosen.middle, range: ChannelCorrection.middleRange,
                           step: 0.01, tint: Theme.accent, text: percent)
            }
        } header: {
            Text(side.title)
        } footer: {
            Text("Plus moves the colour outwards and minus inwards.")
        }
        Section {
            Button("Copy to the opposite side") { model.correction[side.opposite] = model.correction[side] }
            Button("Copy to all sides") {
                for other in ChannelCorrection.Side.allCases { model.correction[other] = model.correction[side] }
            }
            Button("Reverse this side") { model.correction[side] = model.correction[side].scaled(-1) }
            Button("Set this side to zero", role: .destructive) { model.correction[side] = FringeSide() }
        }
        Section {
            Toggle("Even change from the edge to the middle", isOn: $model.correction.even)
            if model.correction.even {
                FineSlider(title: "Effect at the edge", value: $model.correction.atEdge, range: 0...1,
                           step: 0.01, tint: Theme.accent, text: percent)
                FineSlider(title: "Effect in the middle", value: $model.correction.atMiddle, range: 0...1,
                           step: 0.01, tint: Theme.accent, text: percent)
            }
        } header: {
            Text("From the edge to the middle")
        } footer: {
            Text("The same for all four triangles. Turn it off to set the inner part and the edge of each side yourself.")
        }
        Section {
            FineSlider(title: "Influence of the neighbours", value: $model.correction.blend, range: 0...1,
                       step: 0.01, tint: Theme.accent, text: percent)
            FineSlider(title: "Middle, left and right", value: $model.correction.centreX,
                       range: ChannelCorrection.centreRange, step: 0.005, tint: Theme.accent, text: percent)
            FineSlider(title: "Middle, up and down", value: $model.correction.centreY,
                       range: ChannelCorrection.centreRange, step: 0.005, tint: Theme.accent, text: percent)
            Button("Reverse all four sides") { model.correction = model.correction.reversed }
        } header: {
            Text("All four triangles")
        } footer: {
            Text("At 0% each triangle ends sharply at its border. Higher values let it flow over into the ones beside it.")
        }
    }

    private var square: Binding<FringeCell> {
        Binding(get: { model.correction.cells[cell] }, set: { model.correction.cells[cell] = $0 })
    }

    /// The square at the same height on the other half.
    private var opposite: Int {
        let columns = ChannelCorrection.columns
        return cell / columns * columns + columns - 1 - cell % columns
    }

    @ViewBuilder private var squareSections: some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                ArrowPad(title: "Blue", tint: .blue, x: square.blueX, y: square.blueY)
                ArrowPad(title: "Red", tint: .red, x: square.redX, y: square.redY)
            }
            .environment(\.layoutDirection, .leftToRight)
        } header: {
            squareTitle(cell)
        } footer: {
            Text("Each press moves the colour by 0.05 of a pixel. Hold an arrow to go on. This is added to the triangles.")
        }
        Section {
            Button("Copy mirrored to the other half") { model.correction.cells[opposite] = model.correction.cells[cell].mirrored }
                .disabled(opposite == cell)
            Button("Copy to all squares") {
                model.correction.cells = model.correction.cells.map { _ in model.correction.cells[cell] }
            }
            Button("Set this square to zero", role: .destructive) { model.correction.cells[cell] = FringeCell() }
            Button("Set all squares to zero", role: .destructive) {
                model.correction.cells = model.correction.cells.map { _ in FringeCell() }
            }
        }
        Section {
            FineSlider(title: "Influence of the neighbours", value: $model.correction.cellBlend, range: 0...1,
                       step: 0.01, tint: Theme.accent, text: percent)
            FineSlider(title: "No effect around the middle of the lens", value: $model.correction.quiet, range: 0...0.8,
                       step: 0.01, tint: Theme.accent, text: percent)
        } header: {
            Text("All squares")
        }
    }

    private var lensSection: some View {
        Section {
            Picker("The middle of the lens", selection: $lens.mode) {
                Text("Stays in the middle of the screen").tag(LensCentre.Mode.fixed)
                Text("Follows my head, with AirPods").tag(LensCentre.Mode.head)
                Text("Follows the pointer").tag(LensCentre.Mode.pointer)
            }
            .pickerStyle(.inline)
            .labelsHidden()
            if lens.mode == .head {
                switch lens.status {
                case .working: Label("Following your head", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                case .waiting, .off: Label("Put your AirPods in and connect them", systemImage: "airpods.pro")
                case .refused: Label("Allow Motion for this app in the iPhone's settings", systemImage: "exclamationmark.triangle")
                case .notPossible: Label("This iPhone cannot read the movement of AirPods", systemImage: "exclamationmark.triangle")
                }
                Button("1. I am looking at the middle") {
                    lens.centreHere()
                    edgeMissed = false
                }
                .disabled(lens.status != .working)
                Button("2. I am looking at the right edge") { edgeMissed = !lens.rightEdgeHere() }
                    .disabled(lens.status != .working)
                if edgeMissed {
                    Text("Your head has hardly turned. Press 1 while you look at the middle, turn your head to the right edge, and then press 2.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("The middle of the lens")
        } footer: {
            Text("Where the middle of the lens is, there is no effect. When the glasses hold the screen still in the room and you turn your head to the edge, the effect there goes away and moves with the lens. If the screen moves with your head, leave it in the middle.")
        }
    }
}

/// The screen of the glasses with its four triangles. The one being set is lit.
private struct TrianglePicker: View {
    @ObservedObject private var model = AppModel.shared
    @Binding var side: ChannelCorrection.Side

    private func triangle(_ side: ChannelCorrection.Side, _ size: CGSize) -> Path {
        let corners = [CGPoint.zero, CGPoint(x: size.width, y: 0), CGPoint(x: size.width, y: size.height),
                       CGPoint(x: 0, y: size.height)]
        return Path { path in
            path.move(to: middle(size))
            path.addLine(to: corners[side.rawValue])
            path.addLine(to: corners[(side.rawValue + 1) % 4])
            path.closeSubpath()
        }
    }

    private func middle(_ size: CGSize) -> CGPoint {
        CGPoint(x: size.width / 2 * (1 + CGFloat(model.correction.centreX)),
                y: size.height / 2 + size.width / 2 * CGFloat(model.correction.centreY))
    }

    var body: some View {
        GeometryReader { space in
            let size = space.size
            ZStack {
                ForEach(ChannelCorrection.Side.allCases, id: \.self) { one in
                    let lit = one == side
                    let centre = triangle(one, size).boundingRect
                    triangle(one, size)
                        .fill(lit ? Theme.accent : Theme.raised)
                        .overlay(triangle(one, size).stroke(Color.black, lineWidth: 2))
                        .contentShape(triangle(one, size))
                        .onTapGesture {
                            side = one
                            UISelectionFeedbackGenerator().selectionChanged()
                        }
                        .accessibilityElement()
                        .accessibilityLabel(Text(one.title))
                        .accessibilityAddTraits(lit ? [.isButton, .isSelected] : .isButton)
                    Text(verbatim: "\(one.rawValue + 1)")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(lit ? Color.black : .white)
                        .position(x: one == .left ? centre.width * 0.4 : one == .right ? size.width - centre.width * 0.4 : size.width / 2,
                                  y: one == .top ? centre.height * 0.4 : one == .bottom ? size.height - centre.height * 0.4 : size.height / 2)
                        .allowsHitTesting(false)
                }
            }
        }
        .aspectRatio(1.6, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .environment(\.layoutDirection, .leftToRight)   // left on the glasses is left here
    }
}

private func squareTitle(_ index: Int) -> Text {
    Text("Square") + Text(verbatim: " \(index + 1)")
}

/// The screen of the glasses with its 20 squares. The one being set is lit; others that do something have a dot.
private struct SquarePicker: View {
    @ObservedObject private var model = AppModel.shared
    @Binding var cell: Int

    var body: some View {
        VStack(spacing: 2) {
            ForEach(0..<ChannelCorrection.rows, id: \.self) { row in
                HStack(spacing: 2) {
                    ForEach(0..<ChannelCorrection.columns, id: \.self) { column in
                        square(row * ChannelCorrection.columns + column)
                    }
                }
            }
        }
        .aspectRatio(1.6, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .environment(\.layoutDirection, .leftToRight)
    }

    private func square(_ index: Int) -> some View {
        let lit = index == cell
        return Text(verbatim: "\(index + 1)")
            .font(.subheadline.weight(.bold))
            .foregroundStyle(lit ? Color.black : .white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(lit ? Theme.accent : Theme.raised)
            .overlay(alignment: .topTrailing) {
                if !model.correction.cells[index].isOff {
                    Circle().fill(lit ? Color.black : Theme.accent).frame(width: 6, height: 6).padding(5)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                cell = index
                UISelectionFeedbackGenerator().selectionChanged()
            }
            .accessibilityElement()
            .accessibilityLabel(squareTitle(index))
            .accessibilityAddTraits(lit ? [.isButton, .isSelected] : .isButton)
    }
}

/// Moves one colour up, down, left and right in very small steps.
private struct ArrowPad: View {
    let title: LocalizedStringKey
    let tint: Color
    @Binding var x: Float
    @Binding var y: Float

    private func moved(_ value: Float, _ way: Float) -> Float {
        let next = ((value / 0.05).rounded() + way) * 0.05
        return min(max(next, ChannelCorrection.sideRange.lowerBound), ChannelCorrection.sideRange.upperBound)
    }

    private func arrow(_ symbol: String, _ name: LocalizedStringKey, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.title3.weight(.bold)).foregroundStyle(tint)
                .frame(width: 46, height: 44)
                .background(Theme.raised, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(Text(name))
    }

    private func amount(_ value: Float, _ more: String, _ less: String) -> String {
        "\(value < 0 ? less : more) \(String(format: "%.2f", abs(value)))"
    }

    var body: some View {
        VStack(spacing: 6) {
            Text(title).font(.headline).foregroundStyle(tint)
            arrow("arrow.up", "Up") { y = moved(y, -1) }
            HStack(spacing: 6) {
                arrow("arrow.left", "Left") { x = moved(x, -1) }
                Button {
                    x = 0
                    y = 0
                } label: {
                    Text(verbatim: "0").font(.headline).frame(width: 34, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Set to zero"))
                arrow("arrow.right", "Right") { x = moved(x, 1) }
            }
            arrow("arrow.down", "Down") { y = moved(y, 1) }
            Text(verbatim: "\(amount(x, "→", "←"))   \(amount(y, "↓", "↑"))")
                .font(.footnote).monospacedDigit().foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

/// A slider with buttons for very small steps.
private struct FineSlider: View {
    let title: LocalizedStringKey
    @Binding var value: Float
    var range = ChannelCorrection.sideRange
    var step: Float = 0.05
    let tint: Color
    let text: (Float) -> String

    private func move(_ way: Float) {
        let next = ((value / step).rounded() + way) * step
        value = min(max(next, range.lowerBound), range.upperBound)
    }

    private func key(_ symbol: String, _ way: Float) -> some View {
        Button { move(way) } label: {
            Image(systemName: symbol).font(.body.weight(.bold)).frame(width: 44, height: 40)
                .background(Theme.raised, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(way < 0 ? Text("Less") : Text("More"))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text(verbatim: text(value)).monospacedDigit().foregroundStyle(.secondary)
                    .environment(\.layoutDirection, .leftToRight)
            }
            HStack(spacing: 10) {
                key("minus", -1)
                Slider(value: $value, in: range, step: step).tint(tint)
                key("plus", 1)
            }
            .environment(\.layoutDirection, .leftToRight)
        }
    }
}
