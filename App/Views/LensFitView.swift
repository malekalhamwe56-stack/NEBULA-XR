import NebulaCore
import SwiftUI

/// Ready-made strengths, shared by the iPhone's settings and the home screen on the glasses.
struct EdgeLevel: Hashable {
    let title: String
    let value: Float

    static let straighten = [EdgeLevel(title: "Off", value: 0), EdgeLevel(title: "Light", value: 0.04),
                             EdgeLevel(title: "Medium", value: 0.08), EdgeLevel(title: "Strong", value: 0.13)]
    static let blue = [EdgeLevel(title: "Off", value: 0), EdgeLevel(title: "Light", value: -2),
                       EdgeLevel(title: "Medium", value: -4), EdgeLevel(title: "Strong", value: -7)]
}

struct BlueEdgePicker: View {
    @ObservedObject private var model = AppModel.shared

    var body: some View {
        VStack(alignment: .leading) {
            Text("Remove the blue edge")
            Picker("Remove the blue edge", selection: Binding(get: { model.correction.blueRadial },
                                                              set: { model.removeBlueEdge($0) })) {
                ForEach(EdgeLevel.blue, id: \.self) { Text(L($0.title)).tag($0.value) }
            }
            .pickerStyle(.segmented)
        }
    }
}

struct PageCorrectionToggle: View {
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var display = DisplayCoordinator.shared

    var body: some View {
        Toggle("Correct web pages and the home screen too", isOn: $model.correctPages)
        if display.pagesRefused {
            Text("Whole pages could not be corrected smoothly on this iPhone, so they are shown as they are.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

struct LensPresetPicker: View {
    @ObservedObject private var model = AppModel.shared

    var body: some View {
        Picker("Straighten the edges", selection: $model.lens.edge) {
            ForEach(EdgeLevel.straighten, id: \.self) { Text(L($0.title)).tag($0.value) }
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
                PageCorrectionToggle()
            }
            Section {
                LensPresetPicker()
                slider("Correction strength", $model.lens.edge, LensFit.edgeRange, percent(model.lens.edge))
                slider("Starts at", $model.lens.start, LensFit.startRange, percent(model.lens.start))
            } header: {
                Text("Straighten the edges")
            } footer: {
                Text("The middle stays as it is. This works in the cinema, on web pages, on the home screen and for full-screen web videos (F). Protected videos stay as they are.")
            }
            Section {
                BlueEdgePicker()
                slider("Blue, inner part", $model.correction.blueInner, ChannelCorrection.range,
                       String(format: "%.1f px", model.correction.blueInner))
                slider("Blue at edges", $model.correction.blueRadial, ChannelCorrection.range,
                       String(format: "%.1f px", model.correction.blueRadial))
                slider("Red, inner part", $model.correction.redInner, ChannelCorrection.range,
                       String(format: "%.1f px", model.correction.redInner))
                slider("Red at edges", $model.correction.redRadial, ChannelCorrection.range,
                       String(format: "%.1f px", model.correction.redRadial))
                slider("Less at the top", $model.correction.top, 0...1, percent(model.correction.top))
            } header: {
                Text("Colour fringes at the edges")
            } footer: {
                Text("Put the pointer at the edge of the glasses and change the sliders until its colours come together. If a line gets wider, move that slider the other way.")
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
                model.correction.redInner = 0
                model.correction.blueInner = 0
            }
            Button("Use the values measured on The Beast") { model.correction = .beast }
        }
        .nebulaList()
        .navigationTitle("Lens edges")
        .onDisappear { model.testPattern = 0 }
    }
}
