import NebulaCore
import SwiftUI

/// Colour fringes, set apart for the 20 squares of the glasses.
struct FringeStudioView: View {
    /// What is being set: a move of the whole square, radial around its own middle, or radial around the lens.
    enum Shape { case square, own, lens }

    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var display = DisplayCoordinator.shared
    @ObservedObject private var lens = LensCentre.shared
    @State private var cell = 9
    @State private var edgeMissed = false
    @State private var measuring = false
    @State private var shape = Shape.own
    private var values: WritableKeyPath<ChannelCorrection, [ChannelCorrection.Round]> { shape == .own ? \.own : \.rounds }
    @State private var pasted: Bool?
    @State private var asking = false
    @State private var hasCopy = AppModel.shared.hasCorrectionCopy
    @State private var before: ChannelCorrection?
    @AppStorage(PixelStep.key) private var step = PixelStep.first
    @AppStorage("fringeGuide") private var guide = true

    private func pixels(_ value: Float) -> String { String(format: "%+.2f px", value) }
    private func percent(_ value: Float) -> String { "\(Int((value * 100).rounded()))%" }

    var body: some View {
        List {
            if model.correction.slidersOn {
                Section {
                    Label("The sliders from BeastPlay are on, so the squares do nothing now.", systemImage: "pause.circle")
                    Button("Use the squares again") { model.correction.slidersOn = false }
                }
            }
            Section {
                Button { measuring = true } label: { Label("Measure with the camera", systemImage: "camera.viewfinder") }
                    .disabled(display.info == nil)
            } footer: {
                Text("The iPhone's camera looks through each lens and sets all 20 squares by itself.")
            }
            trialSection
            savedSection
            Section {
                Picker("Picture for setting the colours", selection: $model.testPattern) {
                    Text("None").tag(0)
                    Text("Writing, white on black").tag(5)
                    Text("Writing, black on white").tag(6)
                    Text("Grid").tag(3)
                }
                .disabled(display.info == nil)
            } footer: {
                Text("The writing fills all 20 squares with the same sizes, from large to tiny. The first line starts with the number of the square, the others with their size.")
            }
            coloursSection
            Section {
                Picker("Each press moves by", selection: $step) {
                    ForEach([0.01, 0.05, 0.1], id: \.self) { size in
                        Text(verbatim: "\(size) px").tag(size)
                    }
                }
                .pickerStyle(.segmented)
                .environment(\.layoutDirection, .leftToRight)
            } header: {
                Text("Each press moves by")
            }
            if shape == .square { squareSections } else { radialSections }
            reportSection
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
                Toggle("Show without correction", isOn: $model.fringePaused)
            } footer: {
                Text("On the iPhone or in a screenshot the corrected lines have coloured borders. Judge them only through the lens. If they are green there, the values are too large.")
            }
            Section {
                Button("Back to how it was when I came in") { if let before { model.correction = before } }
                    .disabled(before == nil || before == model.correction)
                Button("Use the values measured on The Beast") { model.correction.cells = ChannelCorrection.beast.cells }
            }
        }
        .nebulaList()
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 8) {
                Picker("Shape", selection: $shape) {
                    Text("Move").tag(Shape.square)
                    Text("Radial, square").tag(Shape.own)
                    Text("Radial, lens").tag(Shape.lens)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                SquarePicker(cell: $cell, shape: shape).frame(maxHeight: 150)
                HStack(spacing: 10) {
                    squareTitle(cell).font(.headline).foregroundStyle(Theme.accent)
                    switch model.hiddenColour {
                    case .nothing: EmptyView()
                    case .red: Text("Red is hidden now").font(.footnote.weight(.semibold)).foregroundStyle(.red)
                    case .blue: Text("Blue is hidden now").font(.footnote.weight(.semibold)).foregroundStyle(.blue)
                    }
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
        .navigationTitle("Colour by square")
        .fullScreenCover(isPresented: $measuring, onDismiss: showGuide) { LensMeterView() }
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if before == nil { before = model.correction }
            showGuide()
        }
        .onChange(of: cell) { showGuide() }
        .onChange(of: shape) { showGuide() }
        .onChange(of: guide) { showGuide() }
        .onChange(of: model.trialOn) { showGuide() }
        .onDisappear {
            model.guideCell = nil
            model.guideRadial = nil
            model.colourView = .automatic
            model.fringePaused = false
            model.testPattern = 0
        }
    }

    private func showGuide() {
        model.guideCell = guide && shape != .lens ? cell : nil
        model.guideRadial = guide && shape == .lens ? cell : nil
    }

    /// Tells the glasses which colour is being moved, so that the other one can go away meanwhile.
    private func watched(_ value: Binding<Float>, _ colour: AppModel.FringeColour) -> Binding<Float> {
        Binding(get: { value.wrappedValue }, set: { next in
            value.wrappedValue = next
            model.setting(colour)
        })
    }

    private var round: Binding<ChannelCorrection.Round> {
        Binding(get: { model.correction[keyPath: values][cell] }, set: { model.correction[keyPath: values][cell] = $0 })
    }

    private var coloursSection: some View {
        Section {
            Picker("Colours on the glasses", selection: $model.colourView) {
                Text("By itself, while I set one").tag(AppModel.ColourView.automatic)
                Text("Blue and green").tag(AppModel.ColourView.blue)
                Text("Red and green").tag(AppModel.ColourView.red)
                Text("All colours").tag(AppModel.ColourView.all)
            }
        } footer: {
            Text("While you move blue, red goes away, and the other way round. Green stays to compare with. All colours come back after 6 seconds without a change.")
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

    /// The trial has the say in this square.
    private var held: Bool { model.trialOn && FringePoints.places.contains { $0.square == cell } }

    @ViewBuilder private var squareSections: some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                ArrowPad(title: "Blue", tint: .blue, x: watched(square.blueX, .blue), y: watched(square.blueY, .blue))
                ArrowPad(title: "Red", tint: .red, x: watched(square.redX, .red), y: watched(square.redY, .red))
            }
            .environment(\.layoutDirection, .leftToRight)
            .disabled(held)
            .opacity(held ? 0.4 : 1)
            if held {
                Text("The trial sets this square. Turn it off, or keep its numbers, to change it here.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            squareTitle(cell)
        } footer: {
            Text("Hold an arrow to go on.")
        }
        Section {
            Button("Copy mirrored to the other half") { model.correction.cells[opposite] = model.correction.cells[cell].mirrored }
                .disabled(opposite == cell)
            Button("Copy to all squares") {
                model.correction.cells = model.correction.cells.map { _ in model.correction.cells[cell] }
            }
            Button("Reverse this square") { model.correction.cells[cell] = model.correction.cells[cell].scaled(-1) }
            Button("Reverse all squares") { model.correction.cells = model.correction.cells.map { $0.scaled(-1) } }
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

    private var trialSection: some View {
        Section {
            Toggle("Try the shader's numbers", isOn: $model.trialOn)
            // iOS asks before an app may read the clipboard; this button is that question.
            PasteButton(payloadType: String.self) { texts in
                let text = texts.joined(separator: "\n")
                Task { @MainActor in pasted = model.pasteTrial(text) }
            }
            if pasted == false {
                Text("No R[9] and B[9] in the copied text.").font(.footnote).foregroundStyle(.red)
            } else if pasted == true {
                Label("New numbers are on", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            }
            if model.trialOn {
                Button("Keep these numbers in the squares") { asking = true }
                    .confirmationDialog("This replaces your values in the 12 squares of the shader.", isPresented: $asking,
                                        titleVisibility: .visible) {
                        Button("Keep these numbers in the squares", role: .destructive) { model.trialIntoSquares() }
                    }
            }
        } header: {
            Text("Trial")
        } footer: {
            Text("The numbers go only into the squares at the shader's places: 1, 3, 5, 6, 8, 10, 11, 13, 15, 16, 18 and 20. The others and all other settings stay as they are. Your own values come back when you turn it off. To try others, copy the whole shader text and press Paste.")
        }
    }

    private var savedSection: some View {
        Section {
            if model.correctionSaved {
                Label("Saved", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Label("Not saved. Is the iPhone's storage full?", systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
            Button("Keep a copy of these values") { hasCopy = model.keepCorrectionCopy() }
            Button("Bring back the copy") { model.restoreCorrectionCopy() }.disabled(!hasCopy)
        } footer: {
            Text("Every change is saved by itself. The copy stays as it is until you make a new one.")
        }
    }

    /// A circle never becomes smaller than the one inside it, or larger than the one around it.
    private func border(_ index: Int) -> Binding<Float> {
        Binding(get: { model.correction.ringBorders[index] }, set: { wanted in
            let all = model.correction.ringBorders
            let low = index > 0 ? all[index - 1] + 0.03 : 0.05, high = index < 2 ? all[index + 1] - 0.03 : 1.1
            model.correction.ringBorders[index] = min(max(wanted, low), max(low, high))
        })
    }

    @ViewBuilder private var radialSections: some View {
        Section {
            Label("Left and right", systemImage: "arrow.left.and.right").font(.headline)
            FineSlider(title: "Radial blue", value: watched(round.blue, .blue), tint: .blue, text: pixels)
            FineSlider(title: "Radial red", value: watched(round.red, .red), tint: .red, text: pixels)
            FineSlider(title: "Radial green", value: watched(round.green, .green), tint: .green, text: pixels)
        } header: {
            squareTitle(cell)
        } footer: {
            if shape == .own {
                Text("Plus moves the colour to the left and to the right by the same amount, away from the middle of this square. Minus brings it in from both sides.")
            } else {
                Text("The circles below set how much of this counts where. Plus moves the colour outwards and minus inwards. This is added to the squares.")
            }
        }
        Section {
            Label("Up and down", systemImage: "arrow.up.and.down").font(.headline)
            FineSlider(title: "Radial blue", value: watched(round.blueTall, .blue), tint: .blue, text: pixels)
            FineSlider(title: "Radial red", value: watched(round.redTall, .red), tint: .red, text: pixels)
            FineSlider(title: "Radial green", value: watched(round.greenTall, .green), tint: .green, text: pixels)
            Button("Same as left and right") {
                let one = model.correction[keyPath: values][cell]
                model.correction[keyPath: values][cell] = .init(blue: one.blue, red: one.red, green: one.green)
            }
        } header: {
            squareTitle(cell)
        } footer: {
            if shape == .own {
                Text("Plus moves the colour up and down by the same amount, away from the middle of this square. Minus brings it in from both sides.")
            }
        }
        if shape == .own, model.correction.hasRounds {
            Section {
                Button("Set the radial values around the lens to zero", role: .destructive) {
                    model.correction.rounds = model.correction.rounds.map { _ in ChannelCorrection.Round() }
                }
            } footer: {
                Text("Your earlier radial values around the lens still count and are added to these. Set them to zero to start afresh.")
            }
        }
        Section {
            // Outwards is outwards on both halves, so the values stay as they are.
            Button("Copy to the opposite side") { model.correction[keyPath: values][opposite] = model.correction[keyPath: values][cell] }
                .disabled(opposite == cell)
            Button("Copy to all squares") {
                let one = model.correction[keyPath: values][cell]
                model.correction[keyPath: values] = model.correction[keyPath: values].map { _ in one }
            }
            Button("Set this square to zero", role: .destructive) { model.correction[keyPath: values][cell] = ChannelCorrection.Round() }
            Button("Set all squares to zero", role: .destructive) {
                model.correction[keyPath: values] = model.correction[keyPath: values].map { _ in ChannelCorrection.Round() }
            }
        }
        if shape == .lens { circleSections }
    }

    @ViewBuilder private var circleSections: some View {
        Section {
            FineSlider(title: "Circle 1, in the middle", value: $model.correction.rings[0], range: 0...1,
                       step: 0.01, tint: Theme.accent, text: percent)
            FineSlider(title: "Circle 2", value: $model.correction.rings[1], range: 0...1,
                       step: 0.01, tint: Theme.accent, text: percent)
            FineSlider(title: "Circle 3", value: $model.correction.rings[2], range: 0...1,
                       step: 0.01, tint: Theme.accent, text: percent)
            FineSlider(title: "Outside the circles", value: $model.correction.rings[3], range: 0...1,
                       step: 0.01, tint: Theme.accent, text: percent)
        } header: {
            Text("Strength by circle")
        } footer: {
            Text("How much of the radial values counts in each circle. The same circles hold for all squares.")
        }
        Section {
            FineSlider(title: "Size of circle 1", value: border(0), range: 0.05...1.1, step: 0.01, tint: Theme.accent, text: percent)
            FineSlider(title: "Size of circle 2", value: border(1), range: 0.05...1.1, step: 0.01, tint: Theme.accent, text: percent)
            FineSlider(title: "Size of circle 3", value: border(2), range: 0.05...1.1, step: 0.01, tint: Theme.accent, text: percent)
            FineSlider(title: "Softness between the circles", value: $model.correction.ringSoftness, range: 0...1,
                       step: 0.01, tint: Theme.accent, text: percent)
            Button("Circles as they were at first") {
                let first = ChannelCorrection()
                model.correction.rings = first.rings
                model.correction.ringBorders = first.ringBorders
                model.correction.ringSoftness = first.ringSoftness
            }
        } header: {
            Text("Size of the circles")
        } footer: {
            Text("100% reaches the left and right edges of the screen.")
        }
        Section {
            FineSlider(title: "Influence of the neighbours", value: $model.correction.roundBlend, range: 0...1,
                       step: 0.01, tint: Theme.accent, text: percent)
        } footer: {
            Text("At 0% each square keeps its radial values to itself. If you see a line where two squares meet, raise it a little.")
        }
    }

    /// What the correction does on the glasses at this moment.
    private var reportSection: some View {
        Section {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let report = display.correctionReport
                Label {
                    HStack {
                        words(for: report)
                        Spacer()
                        switch report {
                        case .running(let time), .resting(let time):
                            Text(verbatim: "\(time) ms").monospacedDigit().foregroundStyle(.secondary)
                        default: EmptyView()
                        }
                    }
                } icon: {
                    Image(systemName: works(report) ? "checkmark.circle.fill" : "exclamationmark.triangle")
                        .foregroundStyle(works(report) ? .green : Theme.accent)
                }
            }
            Toggle("Correct web pages and the home screen too", isOn: $model.correctPages)
        } header: {
            Text("On the glasses now")
        }
    }

    private func works(_ report: CorrectionReport) -> Bool {
        switch report {
        case .direct, .running, .resting: true
        default: false
        }
    }

    private func words(for report: CorrectionReport) -> Text {
        switch report {
        case .noGlasses: Text("No glasses connected")
        case .nothingSet: Text("All values are zero")
        case .pagesOff: Text("Turned off for pages and the home screen")
        case .starting: Text("Starting")
        case .refused: Text("iOS gives no picture of this page. Trying again in a moment.")
        case .mirror: Text("iOS mirrors the iPhone here, and apps cannot change that")
        case .systemVideo: Text("iOS plays this film itself, so its colours cannot be corrected")
        case .protectedVideo: Text("This video is protected, so its colours cannot be corrected")
        case .direct: Text("Working at the full frame rate")
        case .running: Text("Working on the whole page")
        case .resting: Text("Working while the page rests")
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

private func squareTitle(_ index: Int) -> Text {
    Text("Square") + Text(verbatim: " \(index + 1)")
}

/// The screen of the glasses with its 20 squares. The one being set is lit; others that do something have a dot.
private struct SquarePicker: View {
    @ObservedObject private var model = AppModel.shared
    @Binding var cell: Int
    /// Decides which squares have a dot, and shows the circles for the lens.
    let shape: FringeStudioView.Shape

    private func isSet(_ index: Int) -> Bool {
        switch shape {
        case .square: !model.correction.cells[index].isOff
        case .own: model.correction.own[index] != ChannelCorrection.Round()
        case .lens: model.correction.rounds[index] != ChannelCorrection.Round()
        }
    }

    private var circles: some View {
        GeometryReader { space in
            let half = space.size.width / 2
            ForEach(0..<3, id: \.self) { index in
                let radius = CGFloat(model.correction.ringBorders[index]) * half
                Circle().stroke(Color.white.opacity(0.75), lineWidth: 1.5)
                    .frame(width: radius * 2, height: radius * 2)
                    .position(x: half, y: space.size.height / 2)
            }
            // The share of each circle, along the line from the middle to the right.
            ForEach(0..<4, id: \.self) { index in
                let all = [0] + model.correction.ringBorders.map { CGFloat($0) } + [1.0]
                let at = index == 0 ? 0 : (all[index] + max(all[index + 1], all[index] + 0.1)) / 2
                Text(verbatim: "\(Int((model.correction.rings[index] * 100).rounded()))")
                    .font(.caption2.weight(.bold)).foregroundStyle(.white)
                    .padding(.horizontal, 3).background(Color.black.opacity(0.65), in: Capsule())
                    .position(x: half + at * half, y: space.size.height / 2)
            }
        }
        .allowsHitTesting(false)
    }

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
        .overlay { if shape == .lens { circles } }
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
                if isSet(index) {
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

/// How far one press moves a colour, in pixels of the glasses. Chosen on the page and kept.
private enum PixelStep {
    static let key = "fringePixelStep"
    static let first = 0.1

    /// Goes on from where the value is, also when it was set in other steps before.
    static func moved(_ value: Float, by step: Float, in range: ClosedRange<Float>) -> Float {
        let next = ((value + step) * 100).rounded() / 100
        return min(max(next, range.lowerBound), range.upperBound)
    }
}

/// Moves one colour up, down, left and right in very small steps.
private struct ArrowPad: View {
    @AppStorage(PixelStep.key) private var step = PixelStep.first
    let title: LocalizedStringKey
    let tint: Color
    @Binding var x: Float
    @Binding var y: Float

    private func moved(_ value: Float, _ way: Float) -> Float {
        PixelStep.moved(value, by: way * Float(step), in: ChannelCorrection.sideRange)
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
    @AppStorage(PixelStep.key) private var pixelStep = PixelStep.first
    let title: LocalizedStringKey
    @Binding var value: Float
    var range = ChannelCorrection.sideRange
    /// Nothing for pixels, which have the step chosen on the page.
    var step: Float?
    let tint: Color
    let text: (Float) -> String

    private var size: Float { step ?? Float(pixelStep) }

    private func move(_ way: Float) {
        value = PixelStep.moved(value, by: way * size, in: range)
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
                Slider(value: $value, in: range, step: size).tint(tint)
                key("plus", 1)
            }
            .environment(\.layoutDirection, .leftToRight)
        }
    }
}
