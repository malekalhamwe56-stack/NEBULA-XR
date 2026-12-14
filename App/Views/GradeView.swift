import NebulaCore
import SwiftUI
import UniformTypeIdentifiers

private extension ColorGrade.Channel {
    var title: String {
        switch self {
        case .master: return "All channels"
        case .red: return "Red"
        case .green: return "Green"
        case .blue: return "Blue"
        }
    }
}

private extension ColorGrade.HueBand {
    var title: String {
        switch self {
        case .red: return "Red"
        case .orange: return "Orange"
        case .yellow: return "Yellow"
        case .green: return "Green"
        case .aqua: return "Aqua"
        case .blue: return "Blue"
        case .purple: return "Purple"
        case .magenta: return "Magenta"
        }
    }
}

private extension ColorGrade.Wheel {
    var title: String {
        switch self {
        case .lift: return "Lift (shadows)"
        case .gamma: return "Gamma (mid-tones)"
        case .gain: return "Gain (highlights)"
        }
    }
}

private struct LabelledSlider: View {
    let title: String
    @Binding var value: Float
    let range: ClosedRange<Float>

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text(L(title))
                Spacer()
                Text(verbatim: String(format: "%.2f", value)).monospacedDigit()
            }
            Slider(value: $value, in: range)
        }
    }
}

/// Curve graph drawn from the same interpolation the renderer uses.
private struct CurveGraph: View {
    let points: [Float]
    let colour: Color

    var body: some View {
        Canvas { context, size in
            var diagonal = Path()
            diagonal.move(to: CGPoint(x: 0, y: size.height))
            diagonal.addLine(to: CGPoint(x: size.width, y: 0))
            context.stroke(diagonal, with: .color(.gray.opacity(0.4)), lineWidth: 1)
            var line = Path()
            for i in 0...60 {
                let x = Float(i) / 60
                let point = CGPoint(x: CGFloat(x) * size.width,
                                    y: size.height * (1 - CGFloat(ColorGrade.curve(x, points))))
                if i == 0 { line.move(to: point) } else { line.addLine(to: point) }
            }
            context.stroke(line, with: .color(colour), lineWidth: 2)
        }
        .frame(height: 150)
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// RGB curves, per-hue HSL, colour wheels and LUT import.
struct GradeView: View {
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var player = PlayerEngine.shared
    @State private var channel = ColorGrade.Channel.master
    @State private var band = ColorGrade.HueBand.red
    @State private var importing = false
    @State private var failed = false

    private var colour: Color {
        switch channel {
        case .master: return .white
        case .red: return .red
        case .green: return .green
        case .blue: return .blue
        }
    }

    var body: some View {
        List {
            if player.video != nil {
                Section {
                    PlayerSurface()
                    TransportControls()
                }
            }
            curveSection
            hueSection
            ForEach(ColorGrade.Wheel.allCases) { wheel in
                Section(L(wheel.title)) {
                    LabelledSlider(title: "Red", value: $model.grade.wheels[wheel.rawValue][0], range: -1...1)
                    LabelledSlider(title: "Green", value: $model.grade.wheels[wheel.rawValue][1], range: -1...1)
                    LabelledSlider(title: "Blue", value: $model.grade.wheels[wheel.rawValue][2], range: -1...1)
                }
            }
            lutSection
            Section {
                Button("Reset colour grading", role: .destructive) { model.grade = ColorGrade() }
            }
        }
        .nebulaList()
        .navigationTitle("Colour grading")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            guard case .success(let url) = result else { return }
            do {
                try model.importLUT(from: url)
            } catch {
                failed = true
            }
        }
        .alert("That file is not a 3D .cube LUT", isPresented: $failed) {
            Button("OK") {}
        }
    }

    private var curveSection: some View {
        Section("Curves") {
            Picker("Channel", selection: $channel) {
                ForEach(ColorGrade.Channel.allCases) { Text(L($0.title)).tag($0) }
            }
            .pickerStyle(.segmented)
            CurveGraph(points: model.grade.curves[channel.rawValue], colour: colour)
            ForEach(0..<5, id: \.self) { index in
                HStack {
                    Text(verbatim: "\(Int(ColorGrade.inputs[index] * 100))%")
                        .frame(width: 44, alignment: .leading)
                    Slider(value: $model.grade.curves[channel.rawValue][index], in: 0...1)
                        .environment(\.layoutDirection, .leftToRight)
                }
            }
            Button("Reset this curve") { model.grade.curves[channel.rawValue] = ColorGrade.inputs }
        }
    }

    private var hueSection: some View {
        Section("Colour by hue") {
            Picker("Hue band", selection: $band) {
                ForEach(ColorGrade.HueBand.allCases) { Text(L($0.title)).tag($0) }
            }
            LabelledSlider(title: "Hue shift", value: $model.grade.bands[band.rawValue].hue, range: -30...30)
            LabelledSlider(title: "Saturation", value: $model.grade.bands[band.rawValue].saturation, range: -1...1)
            LabelledSlider(title: "Luminance", value: $model.grade.bands[band.rawValue].luminance, range: -1...1)
        }
    }

    private var lutSection: some View {
        Section("LUT") {
            if let name = model.lutName {
                LabeledContent("Loaded") { Text(verbatim: name) }
                LabelledSlider(title: "Strength", value: $model.lutAmount, range: 0...1)
                Button("Remove LUT", role: .destructive) { model.removeLUT() }
            }
            Button("Import a .cube file") { importing = true }
        }
    }
}
