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
    @State private var side = ChannelCorrection.Side.left
    @State private var before: ChannelCorrection?
    @AppStorage("fringeGuide") private var guide = true

    private var chosen: Binding<FringeSide> {
        Binding(get: { model.correction[side] }, set: { model.correction[side] = $0 })
    }

    private func pixels(_ value: Float) -> String { String(format: "%+.2f px", value) }
    private func percent(_ value: Float) -> String { "\(Int((value * 100).rounded()))%" }

    var body: some View {
        List {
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
                FineSlider(title: "Influence of the neighbours", value: $model.correction.blend, range: 0...1,
                           step: 0.01, tint: Theme.accent, text: percent)
                FineSlider(title: "Middle, left and right", value: $model.correction.centreX,
                           range: ChannelCorrection.centreRange, step: 0.005, tint: Theme.accent, text: percent)
                FineSlider(title: "Middle, up and down", value: $model.correction.centreY,
                           range: ChannelCorrection.centreRange, step: 0.005, tint: Theme.accent, text: percent)
            } header: {
                Text("All four triangles")
            } footer: {
                Text("At 0% each triangle ends sharply at its border. Higher values let it flow over into the ones beside it.")
            }
            Section {
                Toggle("Show the triangles on the glasses", isOn: $guide)
                Toggle("Show a grid on the glasses", isOn: Binding(
                    get: { model.testPattern == 3 }, set: { model.testPattern = $0 ? 3 : 0 }))
                    .disabled(display.info == nil)
                Toggle("Show without correction", isOn: $model.fringePaused)
            }
            Section {
                Button("Reverse all four sides") { model.correction = model.correction.reversed }
                Button("Back to how it was when I came in") { if let before { model.correction = before } }
                    .disabled(before == nil || before == model.correction)
                Button("Use the values measured on The Beast") { model.correction = .beast }
            }
        }
        .nebulaList()
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 8) {
                TrianglePicker(side: $side).frame(maxHeight: 170)
                Text(side.title).font(.headline).foregroundStyle(Theme.accent)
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
        .onChange(of: guide) { showGuide() }
        .onDisappear {
            model.guideSide = nil
            model.fringePaused = false
            model.testPattern = 0
        }
    }

    private func showGuide() { model.guideSide = guide ? side : nil }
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
