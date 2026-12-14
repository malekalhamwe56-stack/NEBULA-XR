import AVFoundation
import Combine
import Foundation
import GameController
import NebulaCore
import Vision

/// Hand gestures from the front camera and buttons on a paired game controller.
/// The camera runs only while the switch is on, and no image is stored or sent.
@MainActor
final class GestureControl: ObservableObject {
    static let shared = GestureControl()

    @Published private(set) var cameraOn = false
    @Published private(set) var controllerName: String?
    @Published private(set) var lastAction = ""
    @Published private(set) var problem = ""

    private var camera: HandCamera?

    private init() {
        let center = NotificationCenter.default
        for name in [Notification.Name.GCControllerDidConnect, .GCControllerDidDisconnect] {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor in GestureControl.shared.bindController() }
            }
        }
    }

    // MARK: Camera

    func setCamera(_ on: Bool) async {
        problem = ""
        guard on else {
            camera?.stop()
            camera = nil
            cameraOn = false
            return
        }
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            problem = "Allow the camera in Settings"
            return
        }
        let camera = HandCamera { gesture in
            Task { @MainActor in GestureControl.shared.perform(gesture) }
        }
        guard camera.start() else {
            problem = "The camera could not be started"
            return
        }
        self.camera = camera
        cameraOn = true
    }

    private func perform(_ gesture: HandGesture) {
        let player = PlayerEngine.shared
        switch gesture {
        case .playPause:
            player.togglePlay()
            lastAction = "Play or pause"
        case .forward:
            player.seek(to: player.time + 10)
            lastAction = "Forward 10 seconds"
        case .back:
            player.seek(to: player.time - 10)
            lastAction = "Back 10 seconds"
        }
    }

    // MARK: Game controller

    func bindController() {
        let controller = GCController.current ?? GCController.controllers().first
        controllerName = controller?.vendorName ?? (controller == nil ? nil : "Game controller")
        guard let pad = controller?.extendedGamepad else { return }
        func on(_ button: GCControllerButtonInput, _ action: @escaping @MainActor () -> Void) {
            button.pressedChangedHandler = { _, _, pressed in
                if pressed { Task { @MainActor in action() } }
            }
        }
        on(pad.buttonA) { GestureControl.shared.perform(.playPause) }
        on(pad.dpad.right) { GestureControl.shared.perform(.forward) }
        on(pad.dpad.left) { GestureControl.shared.perform(.back) }
        on(pad.buttonY) { AppModel.shared.startMovieExperience() }
        on(pad.buttonX) { MotionLook.shared.recenter() }
        on(pad.leftShoulder) { AppModel.shared.screen.size = max(AppModel.shared.screen.size - 0.1, 0.3) }
        on(pad.rightShoulder) { AppModel.shared.screen.size = min(AppModel.shared.screen.size + 0.1, 1) }
        pad.rightThumbstick.valueChangedHandler = { _, x, y in
            Task { @MainActor in MotionLook.shared.drag(dx: -Double(x) * 0.05, dy: Double(y) * 0.05) }
        }
    }
}

/// Front camera frames to hand poses, about ten times a second.
final class HandCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "nebula.hands", qos: .userInitiated)
    private let handler: @Sendable (HandGesture) -> Void
    // Used only on `queue`.
    private var recognizer = HandGestureRecognizer()
    private var lastLook = 0.0

    init(handler: @escaping @Sendable (HandGesture) -> Void) {
        self.handler = handler
    }

    func start() -> Bool {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
              let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else { return false }
        session.sessionPreset = .vga640x480
        session.addInput(input)
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddOutput(output) else { return false }
        session.addOutput(output)
        if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
        queue.async { self.session.startRunning() }
        return true
    }

    func stop() {
        queue.async { self.session.stopRunning() }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        guard time - lastLook > 0.1, let image = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastLook = time
        let request = VNDetectHumanHandPoseRequest()
        request.maximumHandCount = 1
        try? VNImageRequestHandler(cvPixelBuffer: image).perform([request])
        if let gesture = recognizer.update(request.results?.first.flatMap(Self.pose), time: time) {
            handler(gesture)
        }
    }

    private static func pose(_ hand: VNHumanHandPoseObservation) -> HandPose? {
        guard let points = try? hand.recognizedPoints(.all) else { return nil }
        func point(_ name: VNHumanHandPoseObservation.JointName) -> (x: Double, y: Double)? {
            guard let p = points[name], p.confidence > 0.3 else { return nil }
            return (Double(p.location.x), Double(p.location.y))
        }
        let tips = [point(.indexTip), point(.middleTip), point(.ringTip), point(.littleTip)].compactMap { $0 }
        let joints = [point(.indexPIP), point(.middlePIP), point(.ringPIP), point(.littlePIP)].compactMap { $0 }
        guard let wrist = point(.wrist), tips.count == 4, joints.count == 4 else { return nil }
        return HandPose(wrist: wrist, tips: tips, joints: joints)
    }
}
