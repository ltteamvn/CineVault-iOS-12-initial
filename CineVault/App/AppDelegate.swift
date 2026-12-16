import UIKit

@UIApplicationMain
final class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.backgroundColor = .cvBackground
        if #available(iOS 13.0, *) {
            window.overrideUserInterfaceStyle = .dark
        }
        window.rootViewController = RootContainerViewController()
        window.makeKeyAndVisible()
        self.window = window
        return true
    }

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        return OrientationManager.currentMask
    }

    func applicationWillResignActive(_ application: UIApplication) {
        WebViewPool.shared.flushAllProgress()
        AppSettingsStore.shared.flushPersistence()
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        WebViewPool.shared.flushAllProgress()
        AppSettingsStore.shared.flushPersistence()
        if AppSettingsStore.shared.autoLockOnBackground {
            AppSettingsStore.shared.lockApp()
        }
    }

    func applicationWillTerminate(_ application: UIApplication) {
        WebViewPool.shared.flushAllProgress()
        AppSettingsStore.shared.flushPersistence()
    }
}
