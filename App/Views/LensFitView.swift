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
            // Plain buttons: they can never write over values that were set by hand.
            HStack(spacing: 6) {
                ForEach(EdgeLevel.blue, id: \.self) { level in
                    let active = model.blueLevel == level.value
                    Button { model.removeBlueEdge(level.value) } label: {
                        Text(L(level.title)).font(.subheadline.weight(active ? .bold : .regular))
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .foregroundStyle(active ? Color.black : .white)
                            .background(active ? Theme.accent : Theme.raised, in: RoundedRectangle(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct PageCorrectionToggle: View {
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var display = DisplayCoordinator.shared

    var body: some View {
        Toggle("Correct web pages and the home screen too", isOn: $model.correctPages)
        if display.pagesRefused {
            Text("iOS gives no picture of this page. Trying again in a moment.")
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
                NavigationLink("Fringe sliders from BeastPlay") { FringeSlidersView() }
                NavigationLink("Colour by square") { FringeStudioView() }
            } header: {
                Text("Colour fringes at the edges")
            } footer: {
                Text("20 squares, each with its own blue and red. Put the pointer on a square and move the colours until they come together.")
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
                model.removeBlueEdge(0)
                model.correction.rounds = model.correction.rounds.map { _ in ChannelCorrection.Round() }
                model.correction.own = model.correction.rounds
            }
            Button("Use the values measured on The Beast") {
                var value = ChannelCorrection.beast
                value.sliders = model.correction.sliders
                model.correction = value
            }
        }
        .nebulaList()
        .navigationTitle("Lens edges")
        .onDisappear { model.testPattern = 0 }
    }
}
