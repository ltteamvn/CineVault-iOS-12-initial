import UIKit

final class RootContainerViewController: UIViewController {
    private let store = AppSettingsStore.shared
    private var activeChild: UIViewController?

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override var shouldAutorotate: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        OrientationManager.currentMask
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .cvBackground

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleStateChanged),
            name: .cineVaultStateChanged,
            object: nil
        )
        showLockScreen()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func handleStateChanged() {
        if !store.isUnlocked {
            if !(activeChild is OTPLockViewController) {
                OrientationManager.apply(.portrait)
                showLockScreen()
            }
        }
    }

    private func showLockScreen() {
        let lockVC = OTPLockViewController()
        lockVC.onUnlocked = { [weak self] in
            guard let self = self else { return }
            if self.store.shouldResumePlayerAfterUnlock, self.store.activeTab != nil {
                self.showPlayerScreen()
            } else {
                self.showHomeScreen()
            }
        }
        switchTo(lockVC)
    }

    private func showHomeScreen() {
        let homeVC = HomeHubViewController()
        homeVC.onOpenPlayer = { [weak self] in
            self?.showPlayerScreen()
        }
        switchTo(homeVC)
    }

    private func showPlayerScreen() {
        let playerVC = CinemaPlayerViewController()
        playerVC.onReturnHome = { [weak self] in
            self?.showHomeScreen()
        }
        switchTo(playerVC)
    }

    private func switchTo(_ newVC: UIViewController) {
        if let old = activeChild {
            old.willMove(toParent: nil)
            old.view.removeFromSuperview()
            old.removeFromParent()
        }
        addChild(newVC)
        newVC.view.frame = view.bounds
        newVC.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(newVC.view)
        newVC.didMove(toParent: self)
        activeChild = newVC
    }
}
