import AVFoundation
import NebulaCore
import SwiftUI

/// Measures the colour fringes with the iPhone's own camera, held against each lens, and sets the squares.
struct LensMeterView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var model = AppModel.shared
    @ObservedObject private var display = DisplayCoordinator.shared
    @StateObject private var meter = LensMeter()
    @State private var before: ChannelCorrection?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    CameraPreview(session: meter.camera.session)
                        .frame(height: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        .listRowInsets(EdgeInsets())
                    HStack {
                        hint
                        Spacer()
                        if meter.running != nil {
                            Text(verbatim: "\(meter.progress)/\(LensMeter.needed)").monospacedDigit()
                        }
                    }
                    .font(.headline)
                } footer: {
                    Text("Make the room dark. Hold the iPhone sideways with the back camera close to the lens, where your eye would be, until all 20 dots are in the picture. Then press the button and keep still.")
                }
                Section {
                    eye(.left, "Measure the left lens")
                    eye(.right, "Measure the right lens")
                } header: {
                    if meter.checking { Text("What is left over") } else { Text("How far the lens spreads the colours") }
                }
                if let spread = meter.spread {
                    Section {
                        if meter.checking {
                            Button("Improve with this") { apply(spread) }
                        } else {
                            Button("Use this for the squares") { apply(spread) }
                        }
                    } footer: {
                        Text("This replaces the values of the squares and the radial values. You can bring back your own below.")
                    }
                }
                if before != nil, before != model.correction {
                    Section {
                        Button("Bring back my values") {
                            if let before { model.correction = before }
                            start(checking: false)
                        }
                    }
                }
            }
            .nebulaList()
            .navigationTitle("Measure with the camera")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .task {
            before = before ?? model.correction
            UIApplication.shared.isIdleTimerDisabled = true
            model.guideCell = nil
            model.guideRadial = nil
            model.trialOn = false   // the squares are what gets measured and set
            start(checking: false)
            await meter.open()
        }
        .onDisappear {
            meter.close()
            UIApplication.shared.isIdleTimerDisabled = false
            model.testPattern = 0
            model.fringePaused = false
        }
    }

    @ViewBuilder private var hint: some View {
        if display.info == nil {
            Label("Connect the glasses first", systemImage: "eyeglasses")
        } else if meter.refused {
            Label("Allow the camera for this app in the iPhone's settings", systemImage: "camera")
        } else {
            switch meter.hint {
            case .dark: Label("Too dark. Bring the camera closer to the lens.", systemImage: "moon")
            case .bright: Label("Too bright. Wait a moment.", systemImage: "sun.max")
            case .seen(let count):
                HStack(spacing: 6) {
                    Text(verbatim: "\(count)/20")
                    Text("Dots in view")
                }
            case .measured:
                if meter.running != nil {
                    Label("Keep still", systemImage: "hand.raised")
                } else {
                    Label("All dots in view", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                }
            }
        }
    }

    private func eye(_ eye: LensMeter.Eye, _ title: LocalizedStringKey) -> some View {
        HStack {
            Button(title) { meter.measure(eye) }.disabled(meter.running != nil || display.info == nil)
            Spacer()
            if let cells = meter.results[eye] {
                let size = FringeMeter.size(cells)
                HStack(spacing: 10) {
                    Text(verbatim: String(format: "%.2f px", size.blue)).foregroundStyle(.blue)
                    Text(verbatim: String(format: "%.2f px", size.red)).foregroundStyle(.red)
                }
                .font(.footnote.monospacedDigit())
                .environment(\.layoutDirection, .leftToRight)
            }
        }
    }

    private func start(checking: Bool) {
        meter.begin(checking: checking)
        model.fringePaused = !checking
        model.testPattern = 4
    }

    private func apply(_ spread: [FringeCell]) {
        var value = model.correction
        let now = meter.checking ? value.cells : [FringeCell](repeating: FringeCell(), count: spread.count)
        value.cells = FringeMeter.correction(for: spread, on: now)
        value.rounds = value.rounds.map { _ in ChannelCorrection.Round() }
        value.own = value.rounds
        value.redX = 0
        value.redY = 0
        value.blueX = 0
        value.blueY = 0
        value.cellBlend = 1   // the values belong to the middle of each square and change evenly between them
        value.quiet = 0
        value.slidersOn = false   // the squares count only without the sliders
        model.correction = value
        start(checking: true)   // the same picture again, now corrected, shows what is left
    }
}

private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class Preview: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> Preview {
        let view = Preview()
        view.backgroundColor = .black
        view.preview.videoGravity = .resizeAspect
        view.preview.session = session
        return view
    }

    func updateUIView(_ view: Preview, context: Context) {}
}
