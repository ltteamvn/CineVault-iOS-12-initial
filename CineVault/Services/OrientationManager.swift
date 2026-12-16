import UIKit

enum OrientationManager {
    static var currentMask: UIInterfaceOrientationMask = .allButUpsideDown

    static func apply(_ mode: OrientationMode) {
        let mask: UIInterfaceOrientationMask
        let targetOrientation: UIInterfaceOrientation

        switch mode {
        case .auto:
            mask = .allButUpsideDown
            targetOrientation = .unknown
        case .portrait:
            mask = .portrait
            targetOrientation = .portrait
        case .landscape:
            mask = .landscape
            targetOrientation = .landscapeRight
        }

        currentMask = mask

        if #available(iOS 16.0, *) {
            for scene in UIApplication.shared.connectedScenes {
                guard let windowScene = scene as? UIWindowScene else { continue }
                for window in windowScene.windows {
                    window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
                }
                if mode != .auto {
                    let prefs = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: mask)
                    windowScene.requestGeometryUpdate(prefs) { _ in }
                }
            }
        } else {
            if mode != .auto {
                UIDevice.current.setValue(targetOrientation.rawValue, forKey: "orientation")
            }
            UIViewController.attemptRotationToDeviceOrientation()
        }
    }
}
