import UIKit
import LocalAuthentication

final class OTPLockViewController: UIViewController {
    var onUnlocked: (() -> Void)?

    private var enteredCode: String = ""
    private var dotBoxes: [UIView] = []
    private var dotInners: [UIView] = []
    private let dotsStack = UIStackView()
    private let statusLabel = UILabel()
    private let biometricBtn = UIButton(type: .system)
    private let store = AppSettingsStore.shared
    private var hasAutoPromptedBiometric = false

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .cvBackground
        setupBackgroundGradient()
        setupUI()
        refreshDots(isError: false)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        enteredCode = ""
        refreshDots(isError: false)
        updateBiometricButton()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if store.isBiometricEnabled && !hasAutoPromptedBiometric {
            hasAutoPromptedBiometric = true
            authenticateWithBiometrics()
        }
    }

    private func setupBackgroundGradient() {
        let grad = CAGradientLayer()
        grad.colors = [
            UIColor(red: 0.03, green: 0.04, blue: 0.07, alpha: 1).cgColor,
            UIColor(red: 0.05, green: 0.08, blue: 0.14, alpha: 1).cgColor,
            UIColor(red: 0.02, green: 0.03, blue: 0.05, alpha: 1).cgColor
        ]
        grad.frame = UIScreen.main.bounds
        view.layer.insertSublayer(grad, at: 0)
    }

    private func setupUI() {
        let logoContainer = UIView()
        logoContainer.translatesAutoresizingMaskIntoConstraints = false
        logoContainer.layer.cornerRadius = 46
        logoContainer.layer.borderWidth = 2
        logoContainer.layer.borderColor = UIColor.cvCyan.withAlphaComponent(0.7).cgColor
        logoContainer.layer.shadowColor = UIColor.cvCyan.cgColor
        logoContainer.layer.shadowOpacity = 0.35
        logoContainer.layer.shadowRadius = 14

        let logoImageView = UIImageView(image: UIImage(named: "AppLogo"))
        logoImageView.translatesAutoresizingMaskIntoConstraints = false
        logoImageView.contentMode = .scaleAspectFit
        logoImageView.layer.cornerRadius = 40
        logoImageView.clipsToBounds = true
        logoContainer.addSubview(logoImageView)

        let titleLabel = UILabel()
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.text = "CINEVAULT"
        titleLabel.font = UIFont.systemFont(ofSize: 22, weight: .bold)
        titleLabel.textColor = .white
        titleLabel.textAlignment = .center

        let subtitleLabel = UILabel()
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel.text = "Nhập mã OTP 6 chữ số để truy cập"
        subtitleLabel.font = UIFont.systemFont(ofSize: 14, weight: .medium)
        subtitleLabel.textColor = UIColor.white.withAlphaComponent(0.65)
        subtitleLabel.textAlignment = .center

        dotsStack.translatesAutoresizingMaskIntoConstraints = false
        dotsStack.axis = .horizontal
        dotsStack.spacing = 11
        dotsStack.distribution = .fillEqually

        for _ in 0..<6 {
            let box = UIView()
            box.layer.cornerRadius = 12
            box.layer.borderWidth = 1.2
            box.backgroundColor = UIColor.white.withAlphaComponent(0.06)

            let inner = UIView()
            inner.translatesAutoresizingMaskIntoConstraints = false
            inner.layer.cornerRadius = 6
            inner.backgroundColor = .cvCyan
            inner.isHidden = true
            box.addSubview(inner)

            NSLayoutConstraint.activate([
                box.widthAnchor.constraint(equalToConstant: 42),
                box.heightAnchor.constraint(equalToConstant: 50),
                inner.widthAnchor.constraint(equalToConstant: 12),
                inner.heightAnchor.constraint(equalToConstant: 12),
                inner.centerXAnchor.constraint(equalTo: box.centerXAnchor),
                inner.centerYAnchor.constraint(equalTo: box.centerYAnchor)
            ])
            dotBoxes.append(box)
            dotInners.append(inner)
            dotsStack.addArrangedSubview(box)
        }

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.font = UIFont.systemFont(ofSize: 12, weight: .medium)
        statusLabel.textAlignment = .center

        // Numeric Keypad
        let keypadStack = UIStackView()
        keypadStack.translatesAutoresizingMaskIntoConstraints = false
        keypadStack.axis = .vertical
        keypadStack.spacing = 14

        let rows: [[String]] = [
            ["1", "2", "3"],
            ["4", "5", "6"],
            ["7", "8", "9"],
            ["CLR", "0", "DEL"]
        ]

        for row in rows {
            let rowStack = UIStackView()
            rowStack.axis = .horizontal
            rowStack.spacing = 18
            rowStack.distribution = .fillEqually
            for item in row {
                let btn = makeKeypadButton(title: item)
                rowStack.addArrangedSubview(btn)
            }
            keypadStack.addArrangedSubview(rowStack)
        }

        // Author Credit Footer
        let authorLabel = UILabel()
        authorLabel.translatesAutoresizingMaskIntoConstraints = false
        authorLabel.text = "Tác giả: Lý Trần"
        authorLabel.font = UIFont.systemFont(ofSize: 12, weight: .semibold)
        authorLabel.textColor = UIColor.white.withAlphaComponent(0.55)
        authorLabel.textAlignment = .center

        let zaloBtn = UIButton(type: .system)
        zaloBtn.translatesAutoresizingMaskIntoConstraints = false
        zaloBtn.setTitle("Zalo hỗ trợ: 0398029854", for: .normal)
        zaloBtn.titleLabel?.font = UIFont.systemFont(ofSize: 12, weight: .medium)
        zaloBtn.setTitleColor(.cvCyan, for: .normal)
        zaloBtn.addTarget(self, action: #selector(openZalo), for: .touchUpInside)

        biometricBtn.translatesAutoresizingMaskIntoConstraints = false
        biometricBtn.setTitle("Mở khóa bằng khuôn mặt", for: .normal)
        biometricBtn.setTitleColor(.cvCyan, for: .normal)
        biometricBtn.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .bold)
        biometricBtn.backgroundColor = UIColor.cvCyan.withAlphaComponent(0.14)
        biometricBtn.layer.cornerRadius = 15
        biometricBtn.contentEdgeInsets = UIEdgeInsets(top: 7, left: 16, bottom: 7, right: 16)
        biometricBtn.addTarget(self, action: #selector(biometricTapped), for: .touchUpInside)

        view.addSubview(logoContainer)
        view.addSubview(titleLabel)
        view.addSubview(subtitleLabel)
        view.addSubview(dotsStack)
        view.addSubview(statusLabel)
        view.addSubview(keypadStack)
        view.addSubview(biometricBtn)
        view.addSubview(authorLabel)
        view.addSubview(zaloBtn)

        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            logoContainer.topAnchor.constraint(greaterThanOrEqualTo: guide.topAnchor, constant: 18),
            logoContainer.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            logoContainer.widthAnchor.constraint(equalToConstant: 92),
            logoContainer.heightAnchor.constraint(equalToConstant: 92),

            logoImageView.centerXAnchor.constraint(equalTo: logoContainer.centerXAnchor),
            logoImageView.centerYAnchor.constraint(equalTo: logoContainer.centerYAnchor),
            logoImageView.widthAnchor.constraint(equalToConstant: 80),
            logoImageView.heightAnchor.constraint(equalToConstant: 80),

            titleLabel.topAnchor.constraint(equalTo: logoContainer.bottomAnchor, constant: 14),
            titleLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),

            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 6),
            subtitleLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),

            dotsStack.topAnchor.constraint(equalTo: subtitleLabel.bottomAnchor, constant: 20),
            dotsStack.centerXAnchor.constraint(equalTo: view.centerXAnchor),

            statusLabel.topAnchor.constraint(equalTo: dotsStack.bottomAnchor, constant: 8),
            statusLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),

            keypadStack.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 16),
            keypadStack.centerXAnchor.constraint(equalTo: view.centerXAnchor),

            biometricBtn.topAnchor.constraint(equalTo: keypadStack.bottomAnchor, constant: 12),
            biometricBtn.centerXAnchor.constraint(equalTo: view.centerXAnchor),

            zaloBtn.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -10),
            zaloBtn.centerXAnchor.constraint(equalTo: view.centerXAnchor),

            authorLabel.bottomAnchor.constraint(equalTo: zaloBtn.topAnchor, constant: -2),
            authorLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),

            biometricBtn.bottomAnchor.constraint(lessThanOrEqualTo: authorLabel.topAnchor, constant: -10)
        ])
    }

    private func makeKeypadButton(title: String) -> UIButton {
        let btn = UIButton(type: .system)
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.widthAnchor.constraint(equalToConstant: 70).isActive = true
        btn.heightAnchor.constraint(equalToConstant: 70).isActive = true
        btn.layer.cornerRadius = 35
        btn.backgroundColor = UIColor.white.withAlphaComponent(0.08)
        btn.layer.borderWidth = 1
        btn.layer.borderColor = UIColor.white.withAlphaComponent(0.1).cgColor

        if title == "CLR" {
            btn.setTitle("Xóa", for: .normal)
            btn.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
            btn.setTitleColor(UIColor.white.withAlphaComponent(0.75), for: .normal)
            btn.addTarget(self, action: #selector(clearPressed), for: .touchUpInside)
        } else if title == "DEL" {
            btn.setTitle("⌫", for: .normal)
            btn.titleLabel?.font = UIFont.systemFont(ofSize: 22, weight: .medium)
            btn.setTitleColor(.white, for: .normal)
            btn.addTarget(self, action: #selector(deletePressed), for: .touchUpInside)
        } else {
            btn.setTitle(title, for: .normal)
            btn.titleLabel?.font = UIFont.systemFont(ofSize: 26, weight: .medium)
            btn.setTitleColor(.white, for: .normal)
            btn.tag = Int(title) ?? 0
            btn.addTarget(self, action: #selector(digitPressed(_:)), for: .touchUpInside)
        }
        return btn
    }

    @objc private func digitPressed(_ sender: UIButton) {
        guard enteredCode.count < 6 else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        enteredCode.append("\(sender.tag)")
        refreshDots(isError: false)

        if enteredCode.count == 6 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                guard let self = self else { return }
                if self.store.verifyOTP(self.enteredCode) {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    self.enteredCode = ""
                    self.onUnlocked?()
                } else {
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                    self.triggerShakeError()
                }
            }
        }
    }

    @objc private func clearPressed() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        enteredCode = ""
        refreshDots(isError: false)
    }

    @objc private func deletePressed() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if !enteredCode.isEmpty {
            enteredCode.removeLast()
        }
        refreshDots(isError: false)
    }

    @objc private func openZalo() {
        if let url = URL(string: "https://zalo.me/0398029854") {
            UIApplication.shared.open(url)
        }
    }

    @objc private func biometricTapped() {
        authenticateWithBiometrics()
    }

    private func updateBiometricButton() {
        guard store.isBiometricEnabled else {
            biometricBtn.isHidden = true
            return
        }
        let ctx = LAContext()
        var err: NSError?
        let available = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err)
        biometricBtn.isHidden = !available
        if ctx.biometryType == .touchID {
            biometricBtn.setTitle("Mở khóa bằng Touch ID", for: .normal)
        } else {
            biometricBtn.setTitle("Mở khóa bằng Face ID", for: .normal)
        }
    }

    private func authenticateWithBiometrics() {
        let ctx = LAContext()
        ctx.localizedCancelTitle = "Nhập OTP"
        var authError: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &authError) else {
            return
        }
        ctx.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: "Xác thực khuôn mặt để mở CineVault") { [weak self] success, _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if success {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    self.store.isUnlocked = true
                    self.enteredCode = ""
                    self.onUnlocked?()
                }
            }
        }
    }

    private func refreshDots(isError: Bool) {
        for idx in 0..<6 {
            let filled = idx < enteredCode.count
            dotInners[idx].isHidden = !filled
            dotInners[idx].backgroundColor = isError ? .cvRed : .cvCyan
            dotBoxes[idx].layer.borderColor = (isError ? UIColor.cvRed : (filled ? UIColor.cvCyan : UIColor.white.withAlphaComponent(0.15))).cgColor
            dotBoxes[idx].backgroundColor = UIColor.white.withAlphaComponent(filled ? 0.12 : 0.05)
        }

        if isError {
            statusLabel.text = "Mã OTP không chính xác"
            statusLabel.textColor = .cvRed
        } else {
            statusLabel.text = " "
        }
    }

    private func triggerShakeError() {
        refreshDots(isError: true)
        let anim = CAKeyframeAnimation(keyPath: "transform.translation.x")
        anim.timingFunction = CAMediaTimingFunction(name: .linear)
        anim.duration = 0.35
        anim.values = [-14, 14, -10, 10, -6, 6, 0]
        dotsStack.layer.add(anim, forKey: "shake")

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            self?.enteredCode = ""
            self?.refreshDots(isError: false)
        }
    }
}
