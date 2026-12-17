import UIKit

final class HomeHubViewController: UIViewController, UITextFieldDelegate {
    var onOpenPlayer: (() -> Void)?

    private let store = AppSettingsStore.shared
    private let webPool = WebViewPool.shared

    private let scrollView = UIScrollView()
    private let mainStack = UIStackView()
    private let searchField = UITextField()
    private let searchEngineSegment = UISegmentedControl(items: SearchEngineType.allCases.map { $0.rawValue })

    // Header & Proxy Card
    private let tabsHeaderBtn = UIButton(type: .system)
    private let proxyStatusTitle = UILabel()
    private let proxyStatusSub = UILabel()
    private let proxySwitch = UISwitch()
    private let proxyCard = UIView()

    // Continue Watching Card
    private let resumeCard = UIView()
    private let resumeProgressLabel = UILabel()
    private let resumeTitleLabel = UILabel()
    private let resumeSubLabel = UILabel()
    private let resumeBar = UIProgressView(progressViewStyle: .bar)

    // Open Tabs Strip
    private let openTabsSection = UIView()
    private let openTabsTitle = UILabel()
    private let openTabsScroll = UIScrollView()
    private let openTabsStack = UIStackView()

    // Favorites Grid
    private let favoritesGridStack = UIStackView()

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .cvBackground
        setupBackground()
        setupUI()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(reloadAllUI),
            name: .cineVaultStateChanged,
            object: nil
        )
        reloadAllUI()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func setupBackground() {
        let grad = CAGradientLayer()
        grad.colors = [
            UIColor(red: 0.03, green: 0.04, blue: 0.07, alpha: 1).cgColor,
            UIColor(red: 0.05, green: 0.07, blue: 0.12, alpha: 1).cgColor,
            UIColor(red: 0.03, green: 0.04, blue: 0.06, alpha: 1).cgColor
        ]
        grad.frame = UIScreen.main.bounds
        view.layer.insertSublayer(grad, at: 0)
    }

    private func setupUI() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.showsVerticalScrollIndicator = false
        view.addSubview(scrollView)

        mainStack.translatesAutoresizingMaskIntoConstraints = false
        mainStack.axis = .vertical
        mainStack.spacing = 20
        scrollView.addSubview(mainStack)

        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: guide.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: guide.trailingAnchor),

            mainStack.topAnchor.constraint(equalTo: scrollView.topAnchor, constant: 12),
            mainStack.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: -28),
            mainStack.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor, constant: 18),
            mainStack.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor, constant: -18),
            mainStack.widthAnchor.constraint(equalTo: scrollView.widthAnchor, constant: -36)
        ])

        let tap = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)

        buildHeader()
        buildGoogleSearchBar()
        buildProxyCard()
        buildContinueWatchingCard()
        buildOpenTabsStrip()
        buildFavoritesGridSection()
        buildAuthorFooter()
    }

    private func buildHeader() {
        let logo = UIImageView(image: UIImage(named: "AppLogo"))
        logo.translatesAutoresizingMaskIntoConstraints = false
        logo.widthAnchor.constraint(equalToConstant: 42).isActive = true
        logo.heightAnchor.constraint(equalToConstant: 42).isActive = true
        logo.layer.cornerRadius = 21
        logo.layer.borderWidth = 1.2
        logo.layer.borderColor = UIColor.cvCyan.withAlphaComponent(0.6).cgColor
        logo.clipsToBounds = true

        let appName = UILabel()
        appName.text = "CineVault"
        appName.font = UIFont.systemFont(ofSize: 20, weight: .bold)
        appName.textColor = .white

        let sub = UILabel()
        sub.text = "Enterprise Media Proxy"
        sub.font = UIFont.systemFont(ofSize: 11, weight: .medium)
        sub.textColor = UIColor.cvCyan.withAlphaComponent(0.85)

        let titleCol = UIStackView(arrangedSubviews: [appName, sub])
        titleCol.axis = .vertical
        titleCol.spacing = 1

        tabsHeaderBtn.setImage(IconHelper.icon("square.on.square", pointSize: 13, color: .white), for: .normal)
        tabsHeaderBtn.setTitleColor(.white, for: .normal)
        tabsHeaderBtn.titleLabel?.font = UIFont.systemFont(ofSize: 12, weight: .bold)
        tabsHeaderBtn.backgroundColor = UIColor.white.withAlphaComponent(0.08)
        tabsHeaderBtn.layer.cornerRadius = 15
        tabsHeaderBtn.contentEdgeInsets = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        tabsHeaderBtn.addTarget(self, action: #selector(openTabSwitcher), for: .touchUpInside)

        let lockBtn = UIButton(type: .system)
        lockBtn.setImage(IconHelper.icon("lock.fill", pointSize: 14, color: .white), for: .normal)
        lockBtn.backgroundColor = UIColor.white.withAlphaComponent(0.08)
        lockBtn.layer.cornerRadius = 18
        lockBtn.widthAnchor.constraint(equalToConstant: 36).isActive = true
        lockBtn.heightAnchor.constraint(equalToConstant: 36).isActive = true
        lockBtn.addTarget(self, action: #selector(lockTapped), for: .touchUpInside)

        let settingsBtn = UIButton(type: .system)
        settingsBtn.setImage(IconHelper.icon("gearshape.fill", pointSize: 15, color: .cvCyan), for: .normal)
        settingsBtn.backgroundColor = UIColor.cvCyan.withAlphaComponent(0.15)
        settingsBtn.layer.cornerRadius = 18
        settingsBtn.widthAnchor.constraint(equalToConstant: 36).isActive = true
        settingsBtn.heightAnchor.constraint(equalToConstant: 36).isActive = true
        settingsBtn.addTarget(self, action: #selector(openSettings), for: .touchUpInside)

        let row = UIStackView(arrangedSubviews: [logo, titleCol, UIView(), tabsHeaderBtn, lockBtn, settingsBtn])
        row.spacing = 8
        row.alignment = .center
        mainStack.addArrangedSubview(row)
    }

    private func buildGoogleSearchBar() {
        let container = UIView()
        container.backgroundColor = .cvCard
        container.layer.cornerRadius = 16
        container.layer.borderWidth = 1
        container.layer.borderColor = UIColor.cvCyan.withAlphaComponent(0.28).cgColor

        let iconView = UIImageView(image: IconHelper.icon("magnifyingglass", pointSize: 16, color: .cvCyan))
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.contentMode = .scaleAspectFit
        iconView.widthAnchor.constraint(equalToConstant: 20).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 20).isActive = true

        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.textColor = .white
        searchField.font = UIFont.systemFont(ofSize: 14, weight: .medium)
        searchField.returnKeyType = .search
        searchField.autocapitalizationType = .none
        searchField.autocorrectionType = .no
        searchField.clearButtonMode = .whileEditing
        searchField.delegate = self
        searchField.attributedPlaceholder = NSAttributedString(
            string: "Tìm kiếm web hoặc nhập tên miền...",
            attributes: [.foregroundColor: UIColor.white.withAlphaComponent(0.45)]
        )

        let goBtn = UIButton(type: .system)
        goBtn.translatesAutoresizingMaskIntoConstraints = false
        goBtn.setTitle("Tìm", for: .normal)
        goBtn.setTitleColor(.black, for: .normal)
        goBtn.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .bold)
        goBtn.backgroundColor = .cvCyan
        goBtn.layer.cornerRadius = 11
        goBtn.contentEdgeInsets = UIEdgeInsets(top: 7, left: 14, bottom: 7, right: 14)
        goBtn.addTarget(self, action: #selector(searchSubmitted), for: .touchUpInside)

        let row = UIStackView(arrangedSubviews: [iconView, searchField, goBtn])
        row.translatesAutoresizingMaskIntoConstraints = false
        row.spacing = 10
        row.alignment = .center
        container.addSubview(row)

        NSLayoutConstraint.activate([
            container.heightAnchor.constraint(equalToConstant: 48),
            row.topAnchor.constraint(equalTo: container.topAnchor, constant: 6),
            row.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -6),
            row.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8)
        ])

        mainStack.addArrangedSubview(container)

        if #available(iOS 13.0, *) {
            searchEngineSegment.selectedSegmentTintColor = .cvCyan
        } else {
            searchEngineSegment.tintColor = .cvCyan
        }
        searchEngineSegment.backgroundColor = .cvCard
        searchEngineSegment.setTitleTextAttributes([.foregroundColor: UIColor.white.withAlphaComponent(0.75), .font: UIFont.systemFont(ofSize: 11, weight: .semibold)], for: .normal)
        searchEngineSegment.setTitleTextAttributes([.foregroundColor: UIColor.black, .font: UIFont.systemFont(ofSize: 11, weight: .bold)], for: .selected)
        searchEngineSegment.selectedSegmentIndex = SearchEngineType.allCases.firstIndex(of: store.searchEngine) ?? 0
        searchEngineSegment.addTarget(self, action: #selector(searchEngineChanged), for: .valueChanged)
        mainStack.addArrangedSubview(searchEngineSegment)
    }

    @objc private func searchEngineChanged() {
        let idx = searchEngineSegment.selectedSegmentIndex
        if idx >= 0 && idx < SearchEngineType.allCases.count {
            store.searchEngine = SearchEngineType.allCases[idx]
        }
    }

    private func buildProxyCard() {
        proxyCard.backgroundColor = UIColor.white.withAlphaComponent(0.05)
        proxyCard.layer.cornerRadius = 18
        proxyCard.layer.borderWidth = 1

        let shield = UIImageView(image: IconHelper.icon("shield.lefthalf.filled", pointSize: 20, color: .cvEmerald))
        shield.translatesAutoresizingMaskIntoConstraints = false
        shield.widthAnchor.constraint(equalToConstant: 26).isActive = true
        shield.heightAnchor.constraint(equalToConstant: 26).isActive = true

        proxyStatusTitle.font = UIFont.systemFont(ofSize: 15, weight: .bold)
        proxyStatusTitle.textColor = .white
        proxyStatusSub.font = UIFont.systemFont(ofSize: 12)
        proxyStatusSub.numberOfLines = 1

        let textCol = UIStackView(arrangedSubviews: [proxyStatusTitle, proxyStatusSub])
        textCol.axis = .vertical
        textCol.spacing = 2

        proxySwitch.onTintColor = .cvEmerald
        proxySwitch.addTarget(self, action: #selector(proxySwitchChanged), for: .valueChanged)

        let topRow = UIStackView(arrangedSubviews: [shield, textCol, proxySwitch])
        topRow.spacing = 12
        topRow.alignment = .center

        let noteLbl = UILabel()
        noteLbl.text = "Chỉ đổi Proxy trong ứng dụng • Không ảnh hưởng máy"
        noteLbl.font = UIFont.systemFont(ofSize: 11)
        noteLbl.textColor = UIColor.white.withAlphaComponent(0.5)

        let cfgBtn = UIButton(type: .system)
        cfgBtn.setTitle("Cấu hình", for: .normal)
        cfgBtn.setTitleColor(.cvCyan, for: .normal)
        cfgBtn.titleLabel?.font = UIFont.systemFont(ofSize: 11, weight: .bold)
        cfgBtn.addTarget(self, action: #selector(openSettings), for: .touchUpInside)

        let bottomRow = UIStackView(arrangedSubviews: [noteLbl, UIView(), cfgBtn])
        bottomRow.alignment = .center

        let cardStack = UIStackView(arrangedSubviews: [topRow, bottomRow])
        cardStack.translatesAutoresizingMaskIntoConstraints = false
        cardStack.axis = .vertical
        cardStack.spacing = 10
        proxyCard.addSubview(cardStack)

        NSLayoutConstraint.activate([
            cardStack.topAnchor.constraint(equalTo: proxyCard.topAnchor, constant: 14),
            cardStack.bottomAnchor.constraint(equalTo: proxyCard.bottomAnchor, constant: -14),
            cardStack.leadingAnchor.constraint(equalTo: proxyCard.leadingAnchor, constant: 14),
            cardStack.trailingAnchor.constraint(equalTo: proxyCard.trailingAnchor, constant: -14)
        ])

        mainStack.addArrangedSubview(proxyCard)
    }

    private func buildContinueWatchingCard() {
        resumeCard.backgroundColor = UIColor(red: 0.07, green: 0.13, blue: 0.21, alpha: 1.0)
        resumeCard.layer.cornerRadius = 20
        resumeCard.layer.borderWidth = 1
        resumeCard.layer.borderColor = UIColor.cvCyan.withAlphaComponent(0.35).cgColor

        let badge = UILabel()
        badge.text = "▶ ĐANG XEM DỞ"
        badge.font = UIFont.systemFont(ofSize: 12, weight: .bold)
        badge.textColor = .cvCyan

        resumeProgressLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        resumeProgressLabel.textColor = UIColor.white.withAlphaComponent(0.75)

        let topRow = UIStackView(arrangedSubviews: [badge, UIView(), resumeProgressLabel])

        resumeTitleLabel.font = UIFont.systemFont(ofSize: 17, weight: .bold)
        resumeTitleLabel.textColor = .white

        resumeSubLabel.font = UIFont.systemFont(ofSize: 12)
        resumeSubLabel.textColor = UIColor.white.withAlphaComponent(0.62)

        resumeBar.progressTintColor = .cvCyan
        resumeBar.trackTintColor = UIColor.white.withAlphaComponent(0.12)

        let playBtn = UIButton(type: .system)
        playBtn.setTitle("▶  Tiếp tục xem ngay", for: .normal)
        playBtn.setTitleColor(.black, for: .normal)
        playBtn.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .bold)
        playBtn.backgroundColor = .cvCyan
        playBtn.layer.cornerRadius = 12
        playBtn.heightAnchor.constraint(equalToConstant: 42).isActive = true
        playBtn.addTarget(self, action: #selector(resumeTapped), for: .touchUpInside)

        let s = UIStackView(arrangedSubviews: [topRow, resumeTitleLabel, resumeSubLabel, resumeBar, playBtn])
        s.translatesAutoresizingMaskIntoConstraints = false
        s.axis = .vertical
        s.spacing = 10
        resumeCard.addSubview(s)

        NSLayoutConstraint.activate([
            s.topAnchor.constraint(equalTo: resumeCard.topAnchor, constant: 16),
            s.bottomAnchor.constraint(equalTo: resumeCard.bottomAnchor, constant: -16),
            s.leadingAnchor.constraint(equalTo: resumeCard.leadingAnchor, constant: 16),
            s.trailingAnchor.constraint(equalTo: resumeCard.trailingAnchor, constant: -16)
        ])

        mainStack.addArrangedSubview(resumeCard)
    }

    private func buildOpenTabsStrip() {
        openTabsTitle.font = UIFont.systemFont(ofSize: 16, weight: .bold)
        openTabsTitle.textColor = .white

        let closeAllBtn = UIButton(type: .system)
        closeAllBtn.setTitle("Đóng tất cả", for: .normal)
        closeAllBtn.setTitleColor(.cvRed, for: .normal)
        closeAllBtn.titleLabel?.font = UIFont.systemFont(ofSize: 12, weight: .bold)
        closeAllBtn.backgroundColor = UIColor.cvRed.withAlphaComponent(0.15)
        closeAllBtn.layer.cornerRadius = 12
        closeAllBtn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
        closeAllBtn.addTarget(self, action: #selector(closeAllTabsTapped), for: .touchUpInside)

        let headerRow = UIStackView(arrangedSubviews: [openTabsTitle, UIView(), closeAllBtn])
        headerRow.alignment = .center

        openTabsScroll.showsHorizontalScrollIndicator = false
        openTabsStack.translatesAutoresizingMaskIntoConstraints = false
        openTabsStack.axis = .horizontal
        openTabsStack.spacing = 10
        openTabsScroll.addSubview(openTabsStack)

        NSLayoutConstraint.activate([
            openTabsStack.topAnchor.constraint(equalTo: openTabsScroll.topAnchor),
            openTabsStack.bottomAnchor.constraint(equalTo: openTabsScroll.bottomAnchor),
            openTabsStack.leadingAnchor.constraint(equalTo: openTabsScroll.leadingAnchor),
            openTabsStack.trailingAnchor.constraint(equalTo: openTabsScroll.trailingAnchor),
            openTabsStack.heightAnchor.constraint(equalTo: openTabsScroll.heightAnchor),
            openTabsScroll.heightAnchor.constraint(equalToConstant: 52)
        ])

        let sectionStack = UIStackView(arrangedSubviews: [headerRow, openTabsScroll])
        sectionStack.translatesAutoresizingMaskIntoConstraints = false
        sectionStack.axis = .vertical
        sectionStack.spacing = 10
        openTabsSection.addSubview(sectionStack)
        NSLayoutConstraint.activate([
            sectionStack.topAnchor.constraint(equalTo: openTabsSection.topAnchor),
            sectionStack.bottomAnchor.constraint(equalTo: openTabsSection.bottomAnchor),
            sectionStack.leadingAnchor.constraint(equalTo: openTabsSection.leadingAnchor),
            sectionStack.trailingAnchor.constraint(equalTo: openTabsSection.trailingAnchor)
        ])

        mainStack.addArrangedSubview(openTabsSection)
    }

    private func buildFavoritesGridSection() {
        let titleLbl = UILabel()
        titleLbl.text = "Mục ưa thích"
        titleLbl.font = UIFont.systemFont(ofSize: 18, weight: .bold)
        titleLbl.textColor = .white

        let addBtn = UIButton(type: .system)
        addBtn.setImage(IconHelper.icon("plus", pointSize: 12, color: .cvCyan), for: .normal)
        addBtn.setTitle(" Thêm kênh", for: .normal)
        addBtn.setTitleColor(.cvCyan, for: .normal)
        addBtn.titleLabel?.font = UIFont.systemFont(ofSize: 12, weight: .bold)
        addBtn.backgroundColor = UIColor.cvCyan.withAlphaComponent(0.15)
        addBtn.layer.cornerRadius = 13
        addBtn.contentEdgeInsets = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 12)
        addBtn.addTarget(self, action: #selector(addFavoriteTapped), for: .touchUpInside)

        let row = UIStackView(arrangedSubviews: [titleLbl, UIView(), addBtn])
        row.alignment = .center
        mainStack.addArrangedSubview(row)

        favoritesGridStack.axis = .vertical
        favoritesGridStack.spacing = 12
        mainStack.addArrangedSubview(favoritesGridStack)
    }

    private func buildAuthorFooter() {
        let lbl = UILabel()
        lbl.text = "CineVault • Tác giả: Lý Trần"
        lbl.font = UIFont.systemFont(ofSize: 11, weight: .semibold)
        lbl.textColor = UIColor.white.withAlphaComponent(0.4)
        lbl.textAlignment = .center

        let zaloBtn = UIButton(type: .system)
        zaloBtn.setTitle("Zalo hỗ trợ: https://zalo.me/0398029854", for: .normal)
        zaloBtn.setTitleColor(UIColor.cvCyan.withAlphaComponent(0.75), for: .normal)
        zaloBtn.titleLabel?.font = UIFont.systemFont(ofSize: 11)
        zaloBtn.addTarget(self, action: #selector(openZaloTapped), for: .touchUpInside)

        let col = UIStackView(arrangedSubviews: [lbl, zaloBtn])
        col.axis = .vertical
        col.spacing = 2
        col.alignment = .center
        mainStack.addArrangedSubview(col)
    }

    // MARK: - Reload UI
    @objc private func reloadAllUI() {
        tabsHeaderBtn.isHidden = store.openTabs.isEmpty
        tabsHeaderBtn.setTitle(" \(store.openTabs.count)", for: .normal)

        let profile = store.activeProxyProfile
        let isValid = profile?.isValid ?? false
        let isOn = store.isProxyEnabled && isValid
        proxySwitch.isOn = store.isProxyEnabled
        proxyCard.layer.borderColor = (isOn ? UIColor.cvEmerald.withAlphaComponent(0.45) : UIColor.white.withAlphaComponent(0.1)).cgColor
        proxyStatusTitle.text = isOn ? "Proxy riêng • ĐANG BẬT" : "Proxy riêng trong ứng dụng"
        if let profile = profile, profile.isValid {
            proxyStatusSub.text = "\(profile.name) • \(profile.maskedEndpointSummary)"
            proxyStatusSub.textColor = UIColor.white.withAlphaComponent(0.68)
        } else {
            proxyStatusSub.text = "Chưa nhập Proxy IPv4 / IPv6 — Nhấn Cấu hình"
            proxyStatusSub.textColor = .cvOrange
        }

        if let snap = store.lastPlayback {
            resumeCard.isHidden = false
            resumeProgressLabel.text = snap.formattedProgress
            resumeTitleLabel.text = snap.shortcutTitle.isEmpty ? "Phim đang phát" : snap.shortcutTitle
            resumeSubLabel.text = (!snap.pageTitle.isEmpty && snap.pageTitle != snap.shortcutTitle) ? snap.pageTitle : "Chạm để khôi phục đúng đoạn video đang xem"
            resumeBar.isHidden = snap.progressRatio <= 0
            resumeBar.progress = snap.progressRatio
        } else {
            resumeCard.isHidden = true
        }

        openTabsSection.isHidden = store.openTabs.isEmpty
        openTabsTitle.text = "Tab đang mở (\(store.openTabs.count))"
        openTabsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (idx, tab) in store.openTabs.enumerated() {
            openTabsStack.addArrangedSubview(makeOpenTabChip(tab: tab, index: idx))
        }

        rebuildFavoritesGrid()
    }

    private func makeOpenTabChip(tab: BrowserTab, index: Int) -> UIView {
        let chip = UIView()
        chip.backgroundColor = UIColor.white.withAlphaComponent(0.06)
        chip.layer.cornerRadius = 14
        chip.layer.borderWidth = 1
        chip.layer.borderColor = (tab.id == store.activeTabID ? UIColor.cvCyan.withAlphaComponent(0.65) : UIColor.white.withAlphaComponent(0.08)).cgColor

        let openBtn = UIButton(type: .system)
        openBtn.translatesAutoresizingMaskIntoConstraints = false
        let sub = tab.formattedResumeTime.map { " (\($0))" } ?? ""
        openBtn.setTitle("\(tab.title)\(sub)", for: .normal)
        openBtn.setTitleColor(.white, for: .normal)
        openBtn.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
        openBtn.tag = index
        openBtn.addTarget(self, action: #selector(selectTabChipTapped(_:)), for: .touchUpInside)

        let closeBtn = UIButton(type: .system)
        closeBtn.translatesAutoresizingMaskIntoConstraints = false
        closeBtn.setImage(IconHelper.icon("xmark", pointSize: 11, color: UIColor.white.withAlphaComponent(0.6)), for: .normal)
        closeBtn.tag = index
        closeBtn.addTarget(self, action: #selector(closeTabChipTapped(_:)), for: .touchUpInside)

        chip.addSubview(openBtn)
        chip.addSubview(closeBtn)
        NSLayoutConstraint.activate([
            openBtn.topAnchor.constraint(equalTo: chip.topAnchor),
            openBtn.bottomAnchor.constraint(equalTo: chip.bottomAnchor),
            openBtn.leadingAnchor.constraint(equalTo: chip.leadingAnchor, constant: 12),
            openBtn.trailingAnchor.constraint(equalTo: closeBtn.leadingAnchor, constant: -6),
            closeBtn.trailingAnchor.constraint(equalTo: chip.trailingAnchor, constant: -8),
            closeBtn.centerYAnchor.constraint(equalTo: chip.centerYAnchor),
            closeBtn.widthAnchor.constraint(equalToConstant: 24),
            closeBtn.heightAnchor.constraint(equalToConstant: 24)
        ])
        return chip
    }

    private func rebuildFavoritesGrid() {
        favoritesGridStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let sites = store.favoriteSites
        var idx = 0
        while idx < sites.count {
            let row = UIStackView()
            row.axis = .horizontal
            row.spacing = 12
            row.distribution = .fillEqually
            row.addArrangedSubview(makeShortcutCard(site: sites[idx], index: idx))
            if idx + 1 < sites.count {
                row.addArrangedSubview(makeShortcutCard(site: sites[idx + 1], index: idx + 1))
            } else {
                row.addArrangedSubview(UIView())
            }
            favoritesGridStack.addArrangedSubview(row)
            idx += 2
        }
    }

    private func makeShortcutCard(site: FavoriteSite, index: Int) -> UIView {
        let isRunning = store.openTabs.contains(where: { $0.shortcutID == site.id })
        let card = UIButton(type: .custom)
        card.tag = index
        card.backgroundColor = site.accentColor.withAlphaComponent(0.11)
        card.layer.cornerRadius = 18
        card.layer.borderWidth = 1
        card.layer.borderColor = (isRunning ? UIColor.cvCyan.withAlphaComponent(0.6) : UIColor.white.withAlphaComponent(0.08)).cgColor
        card.addTarget(self, action: #selector(shortcutTapped(_:)), for: .touchUpInside)

        let iconBox = UIView()
        iconBox.isUserInteractionEnabled = false
        iconBox.translatesAutoresizingMaskIntoConstraints = false
        iconBox.backgroundColor = site.accentColor.withAlphaComponent(0.22)
        iconBox.layer.cornerRadius = 12

        let iconImg = UIImageView(image: IconHelper.icon(site.iconSymbol, pointSize: 19, color: site.accentColor))
        iconImg.translatesAutoresizingMaskIntoConstraints = false
        iconImg.contentMode = .scaleAspectFit
        iconBox.addSubview(iconImg)

        let titleLbl = UILabel()
        titleLbl.isUserInteractionEnabled = false
        titleLbl.translatesAutoresizingMaskIntoConstraints = false
        titleLbl.text = site.title
        titleLbl.font = UIFont.systemFont(ofSize: 15, weight: .bold)
        titleLbl.textColor = .white

        // Strictly hides raw website URL!
        let subLbl = UILabel()
        subLbl.isUserInteractionEnabled = false
        subLbl.translatesAutoresizingMaskIntoConstraints = false
        subLbl.text = site.subtitle.isEmpty ? "Lối tắt truy cập nhanh" : site.subtitle
        subLbl.font = UIFont.systemFont(ofSize: 12)
        subLbl.textColor = UIColor.white.withAlphaComponent(0.58)

        card.addSubview(iconBox)
        card.addSubview(titleLbl)
        card.addSubview(subLbl)

        NSLayoutConstraint.activate([
            card.heightAnchor.constraint(equalToConstant: 122),
            iconBox.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            iconBox.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            iconBox.widthAnchor.constraint(equalToConstant: 42),
            iconBox.heightAnchor.constraint(equalToConstant: 42),

            iconImg.centerXAnchor.constraint(equalTo: iconBox.centerXAnchor),
            iconImg.centerYAnchor.constraint(equalTo: iconBox.centerYAnchor),
            iconImg.widthAnchor.constraint(equalToConstant: 22),
            iconImg.heightAnchor.constraint(equalToConstant: 22),

            titleLbl.topAnchor.constraint(equalTo: iconBox.bottomAnchor, constant: 12),
            titleLbl.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            titleLbl.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),

            subLbl.topAnchor.constraint(equalTo: titleLbl.bottomAnchor, constant: 3),
            subLbl.leadingAnchor.constraint(equalTo: titleLbl.leadingAnchor),
            subLbl.trailingAnchor.constraint(equalTo: titleLbl.trailingAnchor)
        ])

        return card
    }

    // MARK: - Actions
    @objc private func proxySwitchChanged() {
        let isValid = store.activeProxyProfile?.isValid ?? false
        if proxySwitch.isOn && !isValid {
            proxySwitch.isOn = false
            openSettings()
        } else {
            store.isProxyEnabled = proxySwitch.isOn
        }
    }

    @objc private func resumeTapped() {
        if store.resumeLastPlayback() != nil {
            onOpenPlayer?()
        }
    }

    @objc private func shortcutTapped(_ sender: UIButton) {
        let idx = sender.tag
        guard idx >= 0 && idx < store.favoriteSites.count else { return }
        _ = store.openShortcut(store.favoriteSites[idx])
        onOpenPlayer?()
    }

    @objc private func selectTabChipTapped(_ sender: UIButton) {
        let idx = sender.tag
        guard idx >= 0 && idx < store.openTabs.count else { return }
        store.selectTab(store.openTabs[idx].id)
        onOpenPlayer?()
    }

    @objc private func closeTabChipTapped(_ sender: UIButton) {
        let idx = sender.tag
        guard idx >= 0 && idx < store.openTabs.count else { return }
        let id = store.openTabs[idx].id
        webPool.removeInstance(for: id)
        store.closeTab(id)
    }

    @objc private func closeAllTabsTapped() {
        webPool.removeAll()
        store.closeAllTabs()
    }

    @objc private func openTabSwitcher() {
        let vc = TabSwitcherViewController()
        vc.onSelectTab = { [weak self] id in
            self?.store.selectTab(id)
            self?.onOpenPlayer?()
        }
        vc.onCloseTab = { [weak self] id in
            self?.webPool.removeInstance(for: id)
            self?.store.closeTab(id)
        }
        vc.onCloseAllTabs = { [weak self] in
            self?.webPool.removeAll()
            self?.store.closeAllTabs()
        }
        present(UINavigationController(rootViewController: vc), animated: true)
    }

    @objc private func addFavoriteTapped() {
        let vc = FavoriteEditorViewController()
        vc.onSave = { [weak self] site in
            self?.store.addOrUpdateFavorite(site)
        }
        present(UINavigationController(rootViewController: vc), animated: true)
    }

    @objc private func openSettings() {
        let vc = SettingsViewController()
        present(UINavigationController(rootViewController: vc), animated: true)
    }

    @objc private func lockTapped() {
        store.lockApp()
    }

    @objc private func dismissKeyboard() {
        view.endEditing(true)
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        searchSubmitted()
        return true
    }

    @objc private func searchSubmitted() {
        let raw = (searchField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        view.endEditing(true)
        searchField.text = ""
        _ = store.openSearchOrDomain(raw)
        onOpenPlayer?()
    }

    @objc private func openZaloTapped() {
        if let url = URL(string: "https://zalo.me/0398029854") {
            UIApplication.shared.open(url)
        }
    }
}
