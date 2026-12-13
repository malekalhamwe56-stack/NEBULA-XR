import AVFoundation
import SwiftUI
import UIKit

/// Scene configurations are declared in Support/Info.plist.
@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        UIDevice.current.isBatteryMonitoringEnabled = true
        return true
    }
}

final class MainSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        window.overrideUserInterfaceStyle = .dark
        window.rootViewController = MainViewController(rootView: RootView())
        window.makeKeyAndVisible()
        self.window = window
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        PlayerEngine.shared.savePosition()
        AppModel.shared.saveNow()
        BrowserModel.shared.saveNow()
    }
}

final class MainViewController: UIHostingController<RootView> {
    /// `UISceneAccessoryRegistration` on iOS 27; typed as Any so iOS 18 can load the class.
    private var displayRegistration: Any?

    override func viewDidLoad() {
        super.viewDidLoad()
        // Apps built with the iOS 27 SDK only get an external display scene after registering.
        // iOS 18-26 connect it from the Info.plist entry.
        if #available(iOS 27.0, *) {
            let configuration = UISceneConfiguration()
            configuration.delegateClass = ExternalSceneDelegate.self
            let accessory = UISceneAccessory.externalNonInteractive(sceneConfiguration: configuration)
            displayRegistration = registerSceneAccessory(accessory)
        }
    }
}
