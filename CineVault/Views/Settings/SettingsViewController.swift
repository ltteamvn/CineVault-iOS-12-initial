import UIKit
import LocalAuthentication

final class SettingsViewController: UIViewController {
    private let store = AppSettingsStore.shared
    private let webPool = WebViewPool.shared

    private let scrollView = UIScrollView()
    private let stack = UIStackView()

    // Proxy fields
    private let proxyToggle = UISwitch()
    private let proxyNameField = UITextField()
    private let proxyProtoSegment = UISegmentedControl(items: ProxyProtocolType.allCases.map { $0.rawValue })
    private let proxyHostField = UITextField()
    private let proxyPortField = UITextField()
    private let proxyUserField = UITextField()
    private let proxyPassField = UITextField()
    private let proxyStatusLabel = UILabel()
    private let testProxyBtn = UIButton(type: .system)
    private let savedProxiesStack = UIStackView()
    private var editingProxyID: UUID?

    // OTP fields
    private let currentOTPField = UITextField()
    private let newOTPField = UITextField()
    private let confirmOTPField = UITextField()
    private let otpStatusLabel = UILabel()
    private let biometricToggle = UISwitch()
    private let autoLockToggle = UISwitch()

    // Favorites stack
    private let favoritesStack = UIStackView()

    // History label
    private let historyStatusLabel = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .cvBackground
        title = "Cài đặt hệ thống"
        navigationController?.navigationBar.barStyle = .black
        navigationController?.navigationBar.tintColor = .cvCyan

        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Xong", style: .done, target: self, action: #selector(doneTapped))

        let tap = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)

        setupLayout()
        loadActiveProxyIntoFields()
        rebuildSavedProxiesList()
        rebuildFavoritesList()
    }

    @objc private func dismissKeyboard() {
        view.endEditing(true)
    }

    @objc private func doneTapped() {
        dismiss(animated: true)
    }

    private func setupLayout() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.keyboardDismissMode = .onDrag
        view.addSubview(scrollView)

        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.spacing = 16
        scrollView.addSubview(stack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            stack.topAnchor.constraint(equalTo: scrollView.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: -36),
            stack.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor, constant: -16),
            stack.widthAnchor.constraint(equalTo: scrollView.widthAnchor, constant: -32)
        ])

        buildProxySection()
        buildOTPSection()
        buildFavoritesSection()
        buildHistorySection()
        buildAuthorSection()
    }

    // MARK: - 1. Proxy Section
    private func buildProxySection() {
        stack.addArrangedSubview(makeHeader("PROXY TĨNH TRONG ỨNG DỤNG (IPV4 / IPV6)"))
        let card = makeCard()
        let vStack = makeCardStack(inside: card)

        // Toggle row
        proxyToggle.isOn = store.isProxyEnabled
        proxyToggle.onTintColor = .cvEmerald
        proxyToggle.addTarget(self, action: #selector(proxyToggleChanged), for: .valueChanged)

        let toggleTitle = UILabel()
        toggleTitle.text = "Bật Proxy riêng cho ứng dụng"
        toggleTitle.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        toggleTitle.textColor = .white

        let toggleSub = UILabel()
        toggleSub.text = "Không đổi VPN/Proxy hệ thống điện thoại"
        toggleSub.font = UIFont.systemFont(ofSize: 11)
        toggleSub.textColor = UIColor.white.withAlphaComponent(0.55)

        let toggleTextCol = UIStackView(arrangedSubviews: [toggleTitle, toggleSub])
        toggleTextCol.axis = .vertical
        toggleTextCol.spacing = 2

        let toggleRow = UIStackView(arrangedSubviews: [toggleTextCol, proxyToggle])
        toggleRow.alignment = .center
        vStack.addArrangedSubview(toggleRow)

        let pasteBtn = makeActionButton(
            title: "Dán nhanh Proxy (IP:Port:User:Pass)",
            bg: UIColor.cvCyan.withAlphaComponent(0.18),
            fg: .cvCyan,
            target: self,
            action: #selector(smartPasteProxyTapped)
        )
        vStack.addArrangedSubview(pasteBtn)

        configureField(proxyNameField, placeholder: "Tên gợi nhớ (ví dụ: Proxy US 01)")
        vStack.addArrangedSubview(proxyNameField)

        if #available(iOS 13.0, *) {
            proxyProtoSegment.selectedSegmentTintColor = .cvCyan
        } else {
            proxyProtoSegment.tintColor = .cvCyan
        }
        proxyProtoSegment.setTitleTextAttributes([.foregroundColor: UIColor.white.withAlphaComponent(0.85), .font: UIFont.systemFont(ofSize: 11, weight: .semibold)], for: .normal)
        proxyProtoSegment.setTitleTextAttributes([.foregroundColor: UIColor.black, .font: UIFont.systemFont(ofSize: 11, weight: .bold)], for: .selected)
        vStack.addArrangedSubview(proxyProtoSegment)

        configureField(proxyHostField, placeholder: "Dán IP:Port:User:Pass hoặc nhập IPv4/IPv6")
        proxyHostField.keyboardType = .asciiCapable
        proxyHostField.autocapitalizationType = .none
        proxyHostField.autocorrectionType = .no
        proxyHostField.addTarget(self, action: #selector(proxyHostDidChange), for: .editingChanged)
        vStack.addArrangedSubview(proxyHostField)

        configureField(proxyPortField, placeholder: "Port (ví dụ: 8080)")
        proxyPortField.keyboardType = .numberPad
        vStack.addArrangedSubview(proxyPortField)

        configureField(proxyUserField, placeholder: "Username (không bắt buộc)")
        proxyUserField.autocapitalizationType = .none
        proxyUserField.autocorrectionType = .no
        vStack.addArrangedSubview(proxyUserField)

        configureField(proxyPassField, placeholder: "Password (không bắt buộc)")
        proxyPassField.isSecureTextEntry = true
        vStack.addArrangedSubview(proxyPassField)

        let saveBtn = makeActionButton(title: "Lưu Proxy", bg: .cvCyan, fg: .black, target: self, action: #selector(saveProxyTapped))
        let addBtn = makeActionButton(title: "Thêm mới", bg: UIColor.cvEmerald.withAlphaComponent(0.22), fg: .cvEmerald, target: self, action: #selector(addNewProxyTapped))
        let btnRow = UIStackView(arrangedSubviews: [saveBtn, addBtn])
        btnRow.spacing = 10
        btnRow.distribution = .fillEqually
        vStack.addArrangedSubview(btnRow)

        testProxyBtn.setTitle("Kiểm tra kết nối Proxy (Check IP)", for: .normal)
        testProxyBtn.setTitleColor(.cvCyan, for: .normal)
        testProxyBtn.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        testProxyBtn.backgroundColor = UIColor.cvCyan.withAlphaComponent(0.14)
        testProxyBtn.layer.cornerRadius = 11
        testProxyBtn.heightAnchor.constraint(equalToConstant: 42).isActive = true
        testProxyBtn.addTarget(self, action: #selector(testProxyTapped), for: .touchUpInside)
        vStack.addArrangedSubview(testProxyBtn)

        proxyStatusLabel.font = UIFont.systemFont(ofSize: 12, weight: .medium)
        proxyStatusLabel.numberOfLines = 0
        proxyStatusLabel.isHidden = true
        vStack.addArrangedSubview(proxyStatusLabel)

        savedProxiesStack.axis = .vertical
        savedProxiesStack.spacing = 8
        vStack.addArrangedSubview(savedProxiesStack)

        stack.addArrangedSubview(card)
    }

    // MARK: - 2. OTP Section
    private func buildOTPSection() {
        stack.addArrangedSubview(makeHeader("MẬT KHẨU OTP 6 CHỮ SỐ"))
        let card = makeCard()
        let vStack = makeCardStack(inside: card)

        configureField(currentOTPField, placeholder: "OTP hiện tại")
        configureField(newOTPField, placeholder: "OTP mới (6 chữ số)")
        configureField(confirmOTPField, placeholder: "Xác nhận OTP mới")
        [currentOTPField, newOTPField, confirmOTPField].forEach {
            $0.keyboardType = .numberPad
            $0.isSecureTextEntry = true
            vStack.addArrangedSubview($0)
        }

        let changeBtn = makeActionButton(title: "Đổi mã OTP", bg: .cvCyan, fg: .black, target: self, action: #selector(changeOTPTapped))
        vStack.addArrangedSubview(changeBtn)

        otpStatusLabel.font = UIFont.systemFont(ofSize: 12, weight: .medium)
        otpStatusLabel.numberOfLines = 0
        otpStatusLabel.isHidden = true
        vStack.addArrangedSubview(otpStatusLabel)

        let bioCtx = LAContext()
        var bioErr: NSError?
        let bioAvail = bioCtx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &bioErr)
        biometricToggle.isOn = store.isBiometricEnabled
        biometricToggle.onTintColor = .cvEmerald
        biometricToggle.isEnabled = bioAvail
        biometricToggle.addTarget(self, action: #selector(biometricChanged), for: .valueChanged)

        let bioLbl = UILabel()
        if bioCtx.biometryType == .touchID {
            bioLbl.text = "Mở khóa nhanh bằng Touch ID"
        } else {
            bioLbl.text = "Mở khóa nhanh bằng Khuôn mặt (Face ID)"
        }
        bioLbl.font = UIFont.systemFont(ofSize: 14, weight: .medium)
        bioLbl.textColor = bioAvail ? .white : UIColor.white.withAlphaComponent(0.45)
        let bioRow = UIStackView(arrangedSubviews: [bioLbl, biometricToggle])
        bioRow.alignment = .center
        vStack.addArrangedSubview(bioRow)

        autoLockToggle.isOn = store.autoLockOnBackground
        autoLockToggle.onTintColor = .cvCyan
        autoLockToggle.addTarget(self, action: #selector(autoLockChanged), for: .valueChanged)

        let lockLbl = UILabel()
        lockLbl.text = "Tự khóa lại khi ẩn ứng dụng"
        lockLbl.font = UIFont.systemFont(ofSize: 14, weight: .medium)
        lockLbl.textColor = .white
        let lockRow = UIStackView(arrangedSubviews: [lockLbl, autoLockToggle])
        lockRow.alignment = .center
        vStack.addArrangedSubview(lockRow)

        stack.addArrangedSubview(card)
    }

    // MARK: - 3. Favorites Section
    private func buildFavoritesSection() {
        stack.addArrangedSubview(makeHeader("QUẢN LÝ LINK TRANG WEB TRUY CẬP NHANH"))
        let card = makeCard()
        let vStack = makeCardStack(inside: card)

        favoritesStack.axis = .vertical
        favoritesStack.spacing = 8
        vStack.addArrangedSubview(favoritesStack)

        let addFavBtn = makeActionButton(title: "+ Thêm link trang web mới", bg: UIColor.cvCyan.withAlphaComponent(0.16), fg: .cvCyan, target: self, action: #selector(addFavoriteTapped))
        vStack.addArrangedSubview(addFavBtn)

        stack.addArrangedSubview(card)
    }

    // MARK: - 4. History Section
    private func buildHistorySection() {
        stack.addArrangedSubview(makeHeader("QUYỀN RIÊNG TƯ & LỊCH SỬ"))
        let card = makeCard()
        let vStack = makeCardStack(inside: card)

        let clearBtn = makeActionButton(title: "Xóa lịch sử trình duyệt", bg: UIColor.cvRed.withAlphaComponent(0.22), fg: .cvRed, target: self, action: #selector(clearHistoryTapped))
        vStack.addArrangedSubview(clearBtn)

        historyStatusLabel.font = UIFont.systemFont(ofSize: 12, weight: .medium)
        historyStatusLabel.textColor = .cvEmerald
        historyStatusLabel.numberOfLines = 0
        historyStatusLabel.isHidden = true
        vStack.addArrangedSubview(historyStatusLabel)

        stack.addArrangedSubview(card)
    }

    // MARK: - 5. Author Section
    private func buildAuthorSection() {
        stack.addArrangedSubview(makeHeader("THÔNG TIN ỨNG DỤNG"))
        let card = makeCard()
        let vStack = makeCardStack(inside: card)

        let logo = UIImageView(image: UIImage(named: "AppLogo"))
        logo.translatesAutoresizingMaskIntoConstraints = false
        logo.widthAnchor.constraint(equalToConstant: 44).isActive = true
        logo.heightAnchor.constraint(equalToConstant: 44).isActive = true
        logo.layer.cornerRadius = 22
        logo.clipsToBounds = true

        let appName = UILabel()
        appName.text = "CineVault Enterprise (iOS 12 – 18+)"
        appName.font = UIFont.systemFont(ofSize: 15, weight: .bold)
        appName.textColor = .white

        let author = UILabel()
        author.text = "Tác giả: Lý Trần"
        author.font = UIFont.systemFont(ofSize: 13)
        author.textColor = UIColor.white.withAlphaComponent(0.65)

        let infoCol = UIStackView(arrangedSubviews: [appName, author])
        infoCol.axis = .vertical
        infoCol.spacing = 2

        let topRow = UIStackView(arrangedSubviews: [logo, infoCol])
        topRow.spacing = 12
        topRow.alignment = .center
        vStack.addArrangedSubview(topRow)

        let zaloBtn = makeActionButton(title: "Liên hệ Zalo: https://zalo.me/0398029854", bg: UIColor.cvCyan.withAlphaComponent(0.14), fg: .cvCyan, target: self, action: #selector(openZaloTapped))
        vStack.addArrangedSubview(zaloBtn)

        stack.addArrangedSubview(card)
    }

    // MARK: - Helpers
    private func makeHeader(_ text: String) -> UILabel {
        let lbl = UILabel()
        lbl.text = text
        lbl.font = UIFont.systemFont(ofSize: 11, weight: .bold)
        lbl.textColor = UIColor.white.withAlphaComponent(0.55)
        return lbl
    }

    private func makeCard() -> UIView {
        let v = UIView()
        v.backgroundColor = .cvCard
        v.layer.cornerRadius = 16
        v.layer.borderWidth = 1
        v.layer.borderColor = UIColor.white.withAlphaComponent(0.08).cgColor
        return v
    }

    private func makeCardStack(inside card: UIView) -> UIStackView {
        let s = UIStackView()
        s.translatesAutoresizingMaskIntoConstraints = false
        s.axis = .vertical
        s.spacing = 12
        card.addSubview(s)
        NSLayoutConstraint.activate([
            s.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            s.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14),
            s.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            s.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14)
        ])
        return s
    }

    private func configureField(_ field: UITextField, placeholder: String) {
        field.backgroundColor = .cvElevated
        field.textColor = .white
        field.layer.cornerRadius = 10
        field.layer.borderWidth = 1
        field.layer.borderColor = UIColor.white.withAlphaComponent(0.08).cgColor
        field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 42))
        field.leftViewMode = .always
        field.heightAnchor.constraint(equalToConstant: 42).isActive = true
        field.attributedPlaceholder = NSAttributedString(
            string: placeholder,
            attributes: [.foregroundColor: UIColor.white.withAlphaComponent(0.38)]
        )
    }

    private func makeActionButton(title: String, bg: UIColor, fg: UIColor, target: Any, action: Selector) -> UIButton {
        let btn = UIButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.setTitleColor(fg, for: .normal)
        btn.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .bold)
        btn.backgroundColor = bg
        btn.layer.cornerRadius = 11
        btn.heightAnchor.constraint(equalToConstant: 42).isActive = true
        btn.addTarget(target, action: action, for: .touchUpInside)
        return btn
    }

    private func loadActiveProxyIntoFields() {
        guard let active = store.activeProxyProfile else { return }
        loadProxyIntoFields(active)
    }

    private func loadProxyIntoFields(_ profile: ProxyProfile) {
        editingProxyID = profile.id
        proxyNameField.text = profile.name
        proxyHostField.text = profile.host
        proxyPortField.text = "\(profile.port)"
        proxyProtoSegment.selectedSegmentIndex = ProxyProtocolType.allCases.firstIndex(of: profile.protocolType) ?? 0
        proxyUserField.text = profile.username
        proxyPassField.text = profile.password
    }

    private func buildProfileFromFields(asNew: Bool) -> ProxyProfile {
        let rawHost = proxyHostField.text ?? ""
        let parsed = ProxyManager.parseHostInput(rawHost)
        let port = Int((proxyPortField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)) ?? parsed.port ?? 8080
        let validPort = (1...65535).contains(port) ? port : 8080
        let protoIdx = max(0, min(proxyProtoSegment.selectedSegmentIndex, ProxyProtocolType.allCases.count - 1))
        let name = (proxyNameField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        let userFieldText = (proxyUserField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let passFieldText = proxyPassField.text ?? ""
        return ProxyProfile(
            id: asNew ? UUID() : (editingProxyID ?? store.selectedProxyID ?? UUID()),
            name: name.isEmpty ? "Proxy \(parsed.host)" : name,
            host: parsed.host,
            port: validPort,
            protocolType: ProxyProtocolType.allCases[protoIdx],
            username: userFieldText.isEmpty ? (parsed.username ?? "") : userFieldText,
            password: passFieldText.isEmpty ? (parsed.password ?? "") : passFieldText
        )
    }

    private func rebuildSavedProxiesList() {
        savedProxiesStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard !store.proxyProfiles.isEmpty else { return }

        let header = makeHeader("DANH SÁCH PROXY ĐÃ LƯU")
        savedProxiesStack.addArrangedSubview(header)

        for (idx, profile) in store.proxyProfiles.enumerated() {
            let isSel = (profile.id == store.selectedProxyID)
            let row = UIView()
            row.backgroundColor = UIColor.white.withAlphaComponent(isSel ? 0.1 : 0.04)
            row.layer.cornerRadius = 10
            row.layer.borderWidth = 1
            row.layer.borderColor = (isSel ? UIColor.cvCyan.withAlphaComponent(0.6) : UIColor.white.withAlphaComponent(0.06)).cgColor

            let selectBtn = UIButton(type: .system)
            selectBtn.translatesAutoresizingMaskIntoConstraints = false
            let sub = profile.isValid ? "\(profile.sanitizedHost):\(profile.port) (\(profile.ipVersionLabel))" : "Chưa nhập địa chỉ"
            selectBtn.setTitle("\(isSel ? "✓ " : "")\(profile.name) — \(sub)", for: .normal)
            selectBtn.setTitleColor(isSel ? .cvCyan : .white, for: .normal)
            selectBtn.titleLabel?.font = UIFont.systemFont(ofSize: 12, weight: .semibold)
            selectBtn.contentHorizontalAlignment = .left
            selectBtn.tag = idx
            selectBtn.addTarget(self, action: #selector(selectSavedProxyTapped(_:)), for: .touchUpInside)

            let delBtn = UIButton(type: .system)
            delBtn.translatesAutoresizingMaskIntoConstraints = false
            delBtn.setImage(IconHelper.icon("xmark", pointSize: 12, color: .cvRed), for: .normal)
            delBtn.tag = idx
            delBtn.addTarget(self, action: #selector(deleteSavedProxyTapped(_:)), for: .touchUpInside)

            row.addSubview(selectBtn)
            row.addSubview(delBtn)
            NSLayoutConstraint.activate([
                row.heightAnchor.constraint(equalToConstant: 38),
                selectBtn.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 10),
                selectBtn.trailingAnchor.constraint(equalTo: delBtn.leadingAnchor, constant: -6),
                selectBtn.topAnchor.constraint(equalTo: row.topAnchor),
                selectBtn.bottomAnchor.constraint(equalTo: row.bottomAnchor),
                delBtn.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -8),
                delBtn.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                delBtn.widthAnchor.constraint(equalToConstant: 28),
                delBtn.heightAnchor.constraint(equalToConstant: 28)
            ])
            savedProxiesStack.addArrangedSubview(row)
        }
    }

    private func rebuildFavoritesList() {
        favoritesStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (idx, site) in store.favoriteSites.enumerated() {
            let row = UIView()
            row.backgroundColor = UIColor.white.withAlphaComponent(0.05)
            row.layer.cornerRadius = 11

            let editBtn = UIButton(type: .system)
            editBtn.translatesAutoresizingMaskIntoConstraints = false
            editBtn.setTitle("\(site.title)  •  \(site.urlString)", for: .normal)
            editBtn.setTitleColor(.white, for: .normal)
            editBtn.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .medium)
            editBtn.titleLabel?.lineBreakMode = .byTruncatingTail
            editBtn.contentHorizontalAlignment = .left
            editBtn.tag = idx
            editBtn.addTarget(self, action: #selector(editFavoriteTapped(_:)), for: .touchUpInside)

            let delBtn = UIButton(type: .system)
            delBtn.translatesAutoresizingMaskIntoConstraints = false
            delBtn.setImage(IconHelper.icon("xmark", pointSize: 12, color: .cvRed), for: .normal)
            delBtn.tag = idx
            delBtn.addTarget(self, action: #selector(deleteFavoriteTapped(_:)), for: .touchUpInside)

            row.addSubview(editBtn)
            row.addSubview(delBtn)
            NSLayoutConstraint.activate([
                row.heightAnchor.constraint(equalToConstant: 42),
                editBtn.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 12),
                editBtn.trailingAnchor.constraint(equalTo: delBtn.leadingAnchor, constant: -8),
                editBtn.topAnchor.constraint(equalTo: row.topAnchor),
                editBtn.bottomAnchor.constraint(equalTo: row.bottomAnchor),
                delBtn.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -8),
                delBtn.centerYAnchor.constraint(equalTo: row.centerYAnchor),
                delBtn.widthAnchor.constraint(equalToConstant: 28),
                delBtn.heightAnchor.constraint(equalToConstant: 28)
            ])
            favoritesStack.addArrangedSubview(row)
        }
    }

    // MARK: - Actions
    @objc private func proxyToggleChanged() {
        store.isProxyEnabled = proxyToggle.isOn
    }

    @objc private func smartPasteProxyTapped() {
        guard let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !clip.isEmpty else {
            proxyStatusLabel.text = "Khay nhớ tạm đang trống. Hãy copy chuỗi proxy trước (ví dụ: 89.106.0.223:29742:lytran:lytran)."
            proxyStatusLabel.textColor = .cvOrange
            proxyStatusLabel.isHidden = false
            return
        }
        applyParsedProxyString(clip, forceOverwriteCreds: true)
        saveProxy(asNew: false)
        proxyStatusLabel.text = "✓ Đã nhận dạng & lưu Proxy: \(proxyHostField.text ?? ""):\(proxyPortField.text ?? "")"
        proxyStatusLabel.textColor = .cvEmerald
        proxyStatusLabel.isHidden = false
    }

    @objc private func proxyHostDidChange() {
        let raw = proxyHostField.text ?? ""
        applyParsedProxyString(raw, forceOverwriteCreds: false)
    }

    private func applyParsedProxyString(_ raw: String, forceOverwriteCreds: Bool) {
        let parsed = ProxyManager.parseHostInput(raw)
        if parsed.host != raw || parsed.port != nil || parsed.username != nil || parsed.protocolType != nil {
            proxyHostField.text = parsed.host
        }
        if let p = parsed.port {
            proxyPortField.text = "\(p)"
        }
        if let u = parsed.username, (forceOverwriteCreds || (proxyUserField.text ?? "").isEmpty) {
            proxyUserField.text = u
        }
        if let pw = parsed.password, (forceOverwriteCreds || (proxyPassField.text ?? "").isEmpty) {
            proxyPassField.text = pw
        }
        if let proto = parsed.protocolType,
           let idx = ProxyProtocolType.allCases.firstIndex(of: proto) {
            proxyProtoSegment.selectedSegmentIndex = idx
        }
    }

    @objc private func saveProxyTapped() {
        saveProxy(asNew: false)
    }

    @objc private func addNewProxyTapped() {
        saveProxy(asNew: true)
    }

    private func saveProxy(asNew: Bool) {
        let profile = buildProfileFromFields(asNew: asNew)
        editingProxyID = profile.id
        store.saveProxyProfile(profile)
        if profile.isValid {
            store.isProxyEnabled = true
            proxyToggle.isOn = true
        }
        rebuildSavedProxiesList()
        proxyStatusLabel.text = "✓ Đã lưu cấu hình Proxy In-App"
        proxyStatusLabel.textColor = .cvEmerald
        proxyStatusLabel.isHidden = false
    }

    @objc private func testProxyTapped() {
        let profile = buildProfileFromFields(asNew: false)
        store.saveProxyProfile(profile)
        testProxyBtn.isEnabled = false
        proxyStatusLabel.text = "Đang kiểm tra IP qua Proxy..."
        proxyStatusLabel.textColor = .cvCyan
        proxyStatusLabel.isHidden = false

        ProxyManager.testProxyConnection(profile: profile, enabled: store.isProxyEnabled) { [weak self] res in
            guard let self = self else { return }
            self.testProxyBtn.isEnabled = true
            self.proxyStatusLabel.textColor = res.success ? .cvEmerald : .cvOrange
            if let ip = res.ipAddress {
                let country = res.country.map { " • \($0)" } ?? ""
                let ms = res.latencyMs.map { " • \($0)ms" } ?? ""
                self.proxyStatusLabel.text = "\(res.message)\nIP: \(ip)\(country)\(ms)"
            } else {
                self.proxyStatusLabel.text = res.message
            }
            self.proxyStatusLabel.isHidden = false
        }
    }

    @objc private func selectSavedProxyTapped(_ sender: UIButton) {
        let idx = sender.tag
        guard idx >= 0 && idx < store.proxyProfiles.count else { return }
        let profile = store.proxyProfiles[idx]
        store.selectedProxyID = profile.id
        loadProxyIntoFields(profile)
        rebuildSavedProxiesList()
    }

    @objc private func deleteSavedProxyTapped(_ sender: UIButton) {
        let idx = sender.tag
        guard idx >= 0 && idx < store.proxyProfiles.count else { return }
        store.deleteProxyProfile(store.proxyProfiles[idx].id)
        loadActiveProxyIntoFields()
        rebuildSavedProxiesList()
    }

    @objc private func changeOTPTapped() {
        let cur = (currentOTPField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let new = (newOTPField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let conf = (confirmOTPField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        otpStatusLabel.isHidden = false
        guard new.count == 6, new.allSatisfy({ $0 >= "0" && $0 <= "9" }) else {
            otpStatusLabel.text = "OTP mới phải gồm đúng 6 chữ số."
            otpStatusLabel.textColor = .cvRed
            return
        }
        guard new == conf else {
            otpStatusLabel.text = "Xác nhận OTP mới không khớp."
            otpStatusLabel.textColor = .cvRed
            return
        }
        if store.updateOTP(current: cur, new: new) {
            otpStatusLabel.text = "✓ Đã cập nhật mã OTP mới."
            otpStatusLabel.textColor = .cvEmerald
            currentOTPField.text = ""
            newOTPField.text = ""
            confirmOTPField.text = ""
        } else {
            otpStatusLabel.text = "OTP hiện tại không đúng."
            otpStatusLabel.textColor = .cvRed
        }
    }

    @objc private func biometricChanged() {
        store.isBiometricEnabled = biometricToggle.isOn
    }

    @objc private func autoLockChanged() {
        store.autoLockOnBackground = autoLockToggle.isOn
    }

    @objc private func addFavoriteTapped() {
        let vc = FavoriteEditorViewController()
        vc.onSave = { [weak self] site in
            self?.store.addOrUpdateFavorite(site)
            self?.rebuildFavoritesList()
        }
        present(UINavigationController(rootViewController: vc), animated: true)
    }

    @objc private func editFavoriteTapped(_ sender: UIButton) {
        let idx = sender.tag
        guard idx >= 0 && idx < store.favoriteSites.count else { return }
        let vc = FavoriteEditorViewController()
        vc.existingSite = store.favoriteSites[idx]
        vc.onSave = { [weak self] site in
            self?.store.addOrUpdateFavorite(site)
            self?.rebuildFavoritesList()
        }
        present(UINavigationController(rootViewController: vc), animated: true)
    }

    @objc private func deleteFavoriteTapped(_ sender: UIButton) {
        let idx = sender.tag
        guard idx >= 0 && idx < store.favoriteSites.count else { return }
        store.deleteFavorite(store.favoriteSites[idx].id)
        rebuildFavoritesList()
    }

    @objc private func clearHistoryTapped() {
        let sheet = UIAlertController(
            title: "Xóa lịch sử trình duyệt",
            message: "Chọn phạm vi dữ liệu cần xóa trong CineVault:",
            preferredStyle: .actionSheet
        )
        sheet.addAction(UIAlertAction(title: "Chỉ xóa lịch sử, cache & cookie web", style: .destructive) { [weak self] _ in
            self?.store.clearBrowsingHistory(includeTabsAndResume: false) {
                self?.historyStatusLabel.text = "✓ Đã xóa sạch lịch sử, cookie và bộ nhớ đệm web."
                self?.historyStatusLabel.isHidden = false
            }
        })
        sheet.addAction(UIAlertAction(title: "Xóa tất cả (gồm tab & phim xem dở)", style: .destructive) { [weak self] _ in
            self?.webPool.removeAll()
            self?.store.clearBrowsingHistory(includeTabsAndResume: true) {
                self?.historyStatusLabel.text = "✓ Đã xóa toàn bộ lịch sử web, tab và tiến trình xem dở."
                self?.historyStatusLabel.isHidden = false
            }
        })
        sheet.addAction(UIAlertAction(title: "Hủy", style: .cancel))

        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(sheet, animated: true)
    }

    @objc private func openZaloTapped() {
        if let url = URL(string: "https://zalo.me/0398029854") {
            UIApplication.shared.open(url)
        }
    }
}
