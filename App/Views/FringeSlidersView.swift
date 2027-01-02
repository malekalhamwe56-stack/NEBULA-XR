import NebulaCore
import SwiftUI

/// The colour fringe sliders of BeastPlay: the same values, steps and formula. The radial ones reach further.
struct FringeSlidersView: View {
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var display = DisplayCoordinator.shared
    @State private var side = ChannelCorrection.Side.top

    private func slider(_ title: LocalizedStringKey, _ value: Binding<Float>,
                        _ range: ClosedRange<Float>) -> some View {
        // Whole tenths, so that the middle of a slider is exactly nothing.
        let tenths = Binding<Float>(get: { value.wrappedValue },
                                    set: { value.wrappedValue = ($0 * 10).rounded() / 10 + 0 })
        return VStack(alignment: .leading) {
            LabeledContent(title, value: String(format: "%+.2f", value.wrappedValue)).monospacedDigit()
            Slider(value: tenths, in: range, step: 0.1).environment(\.layoutDirection, .leftToRight)
        }
    }

    var body: some View {
        List {
            Section {
                Toggle("Correct with these sliders", isOn: $model.correction.slidersOn)
            } footer: {
                Text("While this is on, only these sliders correct the colours, in bright and dark places alike, as in BeastPlay. Your squares stay saved and come back when you turn it off.")
            }
            Section {
                Toggle("Calibration lines on the glasses", isOn: Binding(
                    get: { model.testPattern == 7 }, set: { model.testPattern = $0 ? 7 : 0 }))
                    .disabled(display.info == nil)
                Toggle("Show without correction", isOn: $model.fringePaused)
            }
            Group {
                wholeSection
                sideSection
            }
            .disabled(!model.correction.slidersOn)
            Section {
                Button("Back to the values from BeastPlay") { model.correction.sliders = .beastPlay }
                Button("Set all values to zero", role: .destructive) { model.correction.sliders = FringeSliders() }
            } footer: {
                Text("From BeastPlay: radial red +2.80, radial blue -4.00 and the rest zero.")
            }
        }
        .nebulaList()
        .navigationTitle("Colour fringes")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            model.testPattern = 0
            model.fringePaused = false
        }
    }

    private var wholeSection: some View {
        Section {
            slider("Red horizontal", $model.correction.sliders.all.redX, FringeSliders.range)
            slider("Red vertical", $model.correction.sliders.all.redY, FringeSliders.range)
            slider("Blue horizontal", $model.correction.sliders.all.blueX, FringeSliders.range)
            slider("Blue vertical", $model.correction.sliders.all.blueY, FringeSliders.range)
            slider("Radial red", $model.correction.sliders.redRadial, FringeSliders.radialRange)
            slider("Radial blue", $model.correction.sliders.blueRadial, FringeSliders.radialRange)
        } header: {
            Text("The whole screen, in pixels")
        } footer: {
            Text("Look at the lines in the middle and move horizontal and vertical until their coloured borders are gone. Then look at the edges and do the same with the radial values.")
        }
    }

    private var sideSection: some View {
        Section {
            Picker("Side", selection: $side) {
                Text("Top").tag(ChannelCorrection.Side.top)
                Text("Bottom").tag(ChannelCorrection.Side.bottom)
                Text("Right").tag(ChannelCorrection.Side.right)
                Text("Left").tag(ChannelCorrection.Side.left)
            }
            .pickerStyle(.segmented)
            slider("Red horizontal", $model.correction.sliders[side].redX, FringeSliders.sideRange)
            slider("Red vertical", $model.correction.sliders[side].redY, FringeSliders.sideRange)
            slider("Blue horizontal", $model.correction.sliders[side].blueX, FringeSliders.sideRange)
            slider("Blue vertical", $model.correction.sliders[side].blueY, FringeSliders.sideRange)
            Button("Set this side to zero") { model.correction.sliders[side] = FringeCell() }
        } header: {
            Text("One side only, in pixels")
        } footer: {
            Text("If a colour is left at one side, choose it and set it here. The opposite side and the middle stay as they are.")
        }
    }
}
