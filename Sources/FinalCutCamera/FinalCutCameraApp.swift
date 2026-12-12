import SwiftUI
import UIKit

/// Owns the supported-orientation mask so the orientation lock
/// setting can restrict rotation. The mask is seeded from
/// UserDefaults at launch (before the first orientation query) and
/// updated live by CameraSession.setOrientationLock.
final class AppDelegate: NSObject, UIApplicationDelegate {
    static var orientationMask: UIInterfaceOrientationMask = .allButUpsideDown

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        if let raw = UserDefaults.standard.string(forKey: "settings.orientationLock"),
           let lock = CameraOrientationLock(rawValue: raw) {
            Self.orientationMask = lock.interfaceOrientationMask
        }
        return true
    }

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        Self.orientationMask
    }
}

@main
struct FinalCutCameraApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            CameraScreen()
                .preferredColorScheme(.dark)
        }
    }
}
