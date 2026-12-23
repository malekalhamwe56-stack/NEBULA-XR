import NebulaCore
import SwiftUI

struct LensPresetPicker: View {
    @ObservedObject private var model = AppModel.shared

    var body: some View {
        Picker("Straighten the edges", selection: $model.lens.edge) {
            Text("Off").tag(Float(0))
            Text("Light").tag(Float(0.04))
            Text("Medium").tag(Float(0.08))
            Text("Strong").tag(Float(0.13))
        }
        .pickerStyle(.segmented)
    }
}

/// Fits the picture to the person's own lenses and face, with a grid on the glasses to judge by.
struct LensFitView: View {
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var display = DisplayCoordinator.shared

    private func slider(_ title: LocalizedStringKey, _ value: Binding<Float>, _ range: ClosedRange<Float>,
                        _ text: String) -> some View {
        VStack(alignment: .leading) {
            HStack {
                Text(title)
                Spacer()
                Text(verbatim: text).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: value, in: range).environment(\.layoutDirection, .leftToRight)
        }
    }

    private func percent(_ value: Float) -> String { "\(Int((value * 100).rounded()))%" }

    var body: some View {
        List {
            Section {
                Toggle("Show a grid on the glasses", isOn: Binding(
                    get: { model.testPattern == 3 }, set: { model.testPattern = $0 ? 3 : 0 }))
                    .disabled(display.info == nil)
            } footer: {
                Text("First move the glasses on your nose until the edges are as sharp as they get. Then change the settings until the grid lines look straight.")
            }
            Section {
                LensPresetPicker()
                slider("Correction strength", $model.lens.edge, LensFit.edgeRange, percent(model.lens.edge))
                slider("Starts at", $model.lens.start, LensFit.startRange, percent(model.lens.start))
            } header: {
                Text("Straighten the edges")
            } footer: {
                Text("The middle stays as it is. This works in the cinema and for web videos in full screen (F). iOS does not let apps bend whole web pages or protected videos.")
            }
            Section {
                slider("Red at edges", $model.correction.redRadial, ChannelCorrection.range,
                       String(format: "%.1f px", model.correction.redRadial))
                slider("Blue at edges", $model.correction.blueRadial, ChannelCorrection.range,
                       String(format: "%.1f px", model.correction.blueRadial))
            } header: {
                Text("Colour fringes at the edges")
            }
            Section {
                slider("Soft edges", $model.lens.fade, 0...0.2, percent(model.lens.fade))
                VStack(alignment: .leading) {
                    Text("Screen size")
                    Slider(value: $model.screen.size, in: 0.3...1).environment(\.layoutDirection, .leftToRight)
                }
                Button("Keep everything in the sharp middle") { model.screen.size = 0.85 }
            } header: {
                Text("For everything, web pages too")
            }
            Button("Reset the lens edges", role: .destructive) {
                model.lens = LensFit()
                model.correction.redRadial = 0
                model.correction.blueRadial = 0
            }
        }
        .nebulaList()
        .navigationTitle("Lens edges")
        .onDisappear { model.testPattern = 0 }
    }
}
