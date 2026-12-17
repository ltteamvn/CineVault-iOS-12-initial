import UIKit
import WebKit

final class CinemaPlayerViewController: UIViewController {
    var onReturnHome: (() -> Void)?

    private let store = AppSettingsStore.shared
    private let webPool = WebViewPool.shared
    private var currentInstance: TabWebInstance?

    private let webContainer = UIView()
    private let topBar = UIView()
    private let bottomBar = UIView()
    private let progressBar = UIProgressView(progressViewStyle: .bar)
    private let skeletonOverlay = UIView()
    private let skeletonTitleLabel = UILabel()
    private let skeletonStatusLabel = UILabel()

    private let titleLabel = UILabel()
    private let searchBtn = UIButton(type: .system)
    private let saveFavBtn = UIButton(type: .system)
    private let proxyPillBtn = UIButton(type: .system)
    private let tabsBtn = UIButton(type: .system)
    private let orientSegment = UISegmentedControl(items: OrientationMode.allCases.map { $0.rawValue })
    private let volumeTriggerBtn = UIButton(type: .system)
    private let backBtn = UIButton(type: .system)

    private let volumeCard = UIView()
    private let muteBtn = UIButton(type: .system)
    private let volumeSlider = UISlider()
    private let volumePctLabel = UILabel()

    private let floatingShowHUDBtn = UIButton(type: .system)
    private let toastBanner = UILabel()
    private let errorOverlay = UIView()
    private let errorDetailLabel = UILabel()

    private var isHUDVisible = true
    private var isVolumeOpen = false

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .cvBackground
        setupLayout()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleProxyConfigChanged),
            name: .cineVaultProxyConfigChanged,
            object: nil
        )
        loadActiveTab()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func loadActiveTab() {
        guard let tab = store.activeTab else {
            onReturnHome?()
            return
        }

        let instance = webPool.instance(for: tab)
        if currentInstance !== instance {
            currentInstance?.onStateChange = nil
            currentInstance = instance

            webContainer.subviews.forEach { $0.removeFromSuperview() }
            let wv = instance.webView
            wv.translatesAutoresizingMaskIntoConstraints = false
            webContainer.addSubview(wv)
            NSLayoutConstraint.activate([
                wv.topAnchor.constraint(equalTo: webContainer.topAnchor),
                wv.bottomAnchor.constraint(equalTo: webContainer.bottomAnchor),
                wv.leadingAnchor.constraint(equalTo: webContainer.leadingAnchor),
                wv.trailingAnchor.constraint(equalTo: webContainer.trailingAnchor)
            ])

            instance.onStateChange = { [weak self, weak instance] in
                guard let self = self, let instance = instance else { return }
                self.syncUI(with: instance)
            }
            instance.onSeekRestored = { [weak self] seconds in
                self?.showToast("Đã khôi phục đoạn xem dở tại \(TimeFormatter.format(seconds: seconds))")
            }
        }

        titleLabel.text = tab.title
        skeletonTitleLabel.text = tab.title
        refreshControls()
        syncUI(with: instance)
    }

    @objc private func handleProxyConfigChanged() {
        loadActiveTab()
    }

    private func setupLayout() {
        webContainer.translatesAutoresizingMaskIntoConstraints = false
        webContainer.backgroundColor = .cvBackground
        view.addSubview(webContainer)

        // Native Enterprise Loading Skeleton
        skeletonOverlay.translatesAutoresizingMaskIntoConstraints = false
        skeletonOverlay.backgroundColor = .cvBackground
        let skelLogo = UIImageView(image: UIImage(named: "AppLogo"))
        skelLogo.translatesAutoresizingMaskIntoConstraints = false
        skelLogo.contentMode = .scaleAspectFit
        skelLogo.layer.cornerRadius = 36
        skelLogo.clipsToBounds = true

        skeletonTitleLabel.translatesAutoresizingMaskIntoConstraints = false
        skeletonTitleLabel.font = UIFont.systemFont(ofSize: 18, weight: .bold)
        skeletonTitleLabel.textColor = .white
        skeletonTitleLabel.textAlignment = .center

        skeletonStatusLabel.translatesAutoresizingMaskIntoConstraints = false
        skeletonStatusLabel.font = UIFont.systemFont(ofSize: 13, weight: .medium)
        skeletonStatusLabel.textColor = UIColor.white.withAlphaComponent(0.65)
        skeletonStatusLabel.textAlignment = .center

        let spinner = UIActivityIndicatorView(style: .white)
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.color = .cvCyan
        spinner.startAnimating()

        let skelCard1 = UIView()
        skelCard1.translatesAutoresizingMaskIntoConstraints = false
        skelCard1.backgroundColor = UIColor.white.withAlphaComponent(0.05)
        skelCard1.layer.cornerRadius = 14

        skeletonOverlay.addSubview(skelLogo)
        skeletonOverlay.addSubview(skeletonTitleLabel)
        skeletonOverlay.addSubview(spinner)
        skeletonOverlay.addSubview(skeletonStatusLabel)
        skeletonOverlay.addSubview(skelCard1)
        view.addSubview(skeletonOverlay)

        // Error Overlay
        errorOverlay.translatesAutoresizingMaskIntoConstraints = false
        errorOverlay.backgroundColor = UIColor.cvCard.withAlphaComponent(0.96)
        errorOverlay.layer.cornerRadius = 18
        errorOverlay.layer.borderWidth = 1
        errorOverlay.layer.borderColor = UIColor.white.withAlphaComponent(0.1).cgColor
        errorOverlay.isHidden = true

        let errTitle = UILabel()
        errTitle.translatesAutoresizingMaskIntoConstraints = false
        errTitle.text = "Không thể tải kênh phát"
        errTitle.font = UIFont.systemFont(ofSize: 16, weight: .bold)
        errTitle.textColor = .white
        errTitle.textAlignment = .center

        errorDetailLabel.translatesAutoresizingMaskIntoConstraints = false
        errorDetailLabel.font = UIFont.systemFont(ofSize: 12)
        errorDetailLabel.textColor = UIColor.white.withAlphaComponent(0.65)
        errorDetailLabel.numberOfLines = 0
        errorDetailLabel.textAlignment = .center

        let retryBtn = UIButton(type: .system)
        retryBtn.translatesAutoresizingMaskIntoConstraints = false
        retryBtn.setTitle("Thử lại", for: .normal)
        retryBtn.setTitleColor(.black, for: .normal)
        retryBtn.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .bold)
        retryBtn.backgroundColor = .cvCyan
        retryBtn.layer.cornerRadius = 10
        retryBtn.addTarget(self, action: #selector(reloadTapped), for: .touchUpInside)

        errorOverlay.addSubview(errTitle)
        errorOverlay.addSubview(errorDetailLabel)
        errorOverlay.addSubview(retryBtn)
        view.addSubview(errorOverlay)

        // Top Bar (NO URL!)
        topBar.translatesAutoresizingMaskIntoConstraints = false
        topBar.backgroundColor = UIColor.cvBackground.withAlphaComponent(0.92)
        view.addSubview(topBar)

        let homeBtn = UIButton(type: .system)
        homeBtn.translatesAutoresizingMaskIntoConstraints = false
        homeBtn.setImage(IconHelper.icon("chevron.left", pointSize: 13, color: .white), for: .normal)
        homeBtn.setTitle(" Trang chủ", for: .normal)
        homeBtn.setTitleColor(.white, for: .normal)
        homeBtn.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
        homeBtn.backgroundColor = UIColor.white.withAlphaComponent(0.1)
        homeBtn.layer.cornerRadius = 15
        homeBtn.contentEdgeInsets = UIEdgeInsets(top: 6, left: 8, bottom: 6, right: 10)
        homeBtn.addTarget(self, action: #selector(homeTapped), for: .touchUpInside)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = UIFont.systemFont(ofSize: 13, weight: .bold)
        titleLabel.textColor = .white

        searchBtn.translatesAutoresizingMaskIntoConstraints = false
        searchBtn.setImage(IconHelper.icon("magnifyingglass", pointSize: 12, color: .white), for: .normal)
        searchBtn.backgroundColor = UIColor.white.withAlphaComponent(0.1)
        searchBtn.layer.cornerRadius = 14
        searchBtn.addTarget(self, action: #selector(searchInPlayerTapped), for: .touchUpInside)

        saveFavBtn.translatesAutoresizingMaskIntoConstraints = false
        saveFavBtn.setImage(IconHelper.icon("star", pointSize: 12, color: .cvCyan), for: .normal)
        saveFavBtn.backgroundColor = UIColor.cvCyan.withAlphaComponent(0.15)
        saveFavBtn.layer.cornerRadius = 14
        saveFavBtn.addTarget(self, action: #selector(saveFavoriteTapped), for: .touchUpInside)

        proxyPillBtn.translatesAutoresizingMaskIntoConstraints = false
        proxyPillBtn.titleLabel?.font = UIFont.systemFont(ofSize: 11, weight: .bold)
        proxyPillBtn.backgroundColor = UIColor.white.withAlphaComponent(0.1)
        proxyPillBtn.layer.cornerRadius = 13
        proxyPillBtn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 8, bottom: 5, right: 8)
        proxyPillBtn.addTarget(self, action: #selector(toggleProxyTapped), for: .touchUpInside)

        tabsBtn.translatesAutoresizingMaskIntoConstraints = false
        tabsBtn.setImage(IconHelper.icon("square.on.square", pointSize: 12, color: .white), for: .normal)
        tabsBtn.setTitleColor(.white, for: .normal)
        tabsBtn.titleLabel?.font = UIFont.systemFont(ofSize: 12, weight: .bold)
        tabsBtn.backgroundColor = UIColor.white.withAlphaComponent(0.1)
        tabsBtn.layer.cornerRadius = 13
        tabsBtn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 9, bottom: 5, right: 9)
        tabsBtn.addTarget(self, action: #selector(openTabsTapped), for: .touchUpInside)

        let closeTabBtn = UIButton(type: .system)
        closeTabBtn.translatesAutoresizingMaskIntoConstraints = false
        closeTabBtn.setImage(IconHelper.icon("xmark", pointSize: 12, color: .white), for: .normal)
        closeTabBtn.backgroundColor = UIColor.cvRed.withAlphaComponent(0.38)
        closeTabBtn.layer.cornerRadius = 14
        closeTabBtn.addTarget(self, action: #selector(closeCurrentTabTapped), for: .touchUpInside)

        progressBar.translatesAutoresizingMaskIntoConstraints = false
        progressBar.progressTintColor = .cvCyan
        progressBar.trackTintColor = .clear

        topBar.addSubview(homeBtn)
        topBar.addSubview(titleLabel)
        topBar.addSubview(searchBtn)
        topBar.addSubview(saveFavBtn)
        topBar.addSubview(proxyPillBtn)
        topBar.addSubview(tabsBtn)
        topBar.addSubview(closeTabBtn)
        topBar.addSubview(progressBar)

        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        [homeBtn, searchBtn, saveFavBtn, proxyPillBtn, tabsBtn, closeTabBtn].forEach {
            $0.setContentCompressionResistancePriority(.required, for: .horizontal)
            $0.setContentHuggingPriority(.required, for: .horizontal)
        }

        // Volume Popover Card
        volumeCard.translatesAutoresizingMaskIntoConstraints = false
        volumeCard.backgroundColor = UIColor.cvElevated.withAlphaComponent(0.96)
        volumeCard.layer.cornerRadius = 16
        volumeCard.layer.borderWidth = 1
        volumeCard.layer.borderColor = UIColor.cvCyan.withAlphaComponent(0.35).cgColor
        volumeCard.isHidden = true

        muteBtn.translatesAutoresizingMaskIntoConstraints = false
        muteBtn.layer.cornerRadius = 17
        muteBtn.backgroundColor = UIColor.white.withAlphaComponent(0.08)
        muteBtn.addTarget(self, action: #selector(toggleMuteTapped), for: .touchUpInside)

        volumeSlider.translatesAutoresizingMaskIntoConstraints = false
        volumeSlider.minimumValue = 0
        volumeSlider.maximumValue = 1
        volumeSlider.minimumTrackTintColor = .cvCyan
        volumeSlider.addTarget(self, action: #selector(volumeSliderChanged), for: .valueChanged)

        volumePctLabel.translatesAutoresizingMaskIntoConstraints = false
        volumePctLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .bold)
        volumePctLabel.textColor = .white
        volumePctLabel.textAlignment = .right

        volumeCard.addSubview(muteBtn)
        volumeCard.addSubview(volumeSlider)
        volumeCard.addSubview(volumePctLabel)
        view.addSubview(volumeCard)

        // Bottom Control Dock
        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.backgroundColor = UIColor.cvBackground.withAlphaComponent(0.92)
        view.addSubview(bottomBar)

        backBtn.translatesAutoresizingMaskIntoConstraints = false
        backBtn.setImage(IconHelper.icon("chevron.left", pointSize: 14, color: .white), for: .normal)
        backBtn.addTarget(self, action: #selector(goBackTapped), for: .touchUpInside)

        let reloadBtn = UIButton(type: .system)
        reloadBtn.translatesAutoresizingMaskIntoConstraints = false
        reloadBtn.setImage(IconHelper.icon("arrow.clockwise", pointSize: 13, color: .white), for: .normal)
        reloadBtn.addTarget(self, action: #selector(reloadTapped), for: .touchUpInside)

        orientSegment.translatesAutoresizingMaskIntoConstraints = false
        orientSegment.selectedSegmentIndex = OrientationMode.allCases.firstIndex(of: store.orientationMode) ?? 0
        if #available(iOS 13.0, *) {
            orientSegment.selectedSegmentTintColor = .cvCyan
        } else {
            orientSegment.tintColor = .cvCyan
        }
        orientSegment.setTitleTextAttributes([.foregroundColor: UIColor.white.withAlphaComponent(0.85), .font: UIFont.systemFont(ofSize: 11, weight: .semibold)], for: .normal)
        orientSegment.setTitleTextAttributes([.foregroundColor: UIColor.black, .font: UIFont.systemFont(ofSize: 11, weight: .bold)], for: .selected)
        orientSegment.addTarget(self, action: #selector(orientationChanged), for: .valueChanged)

        volumeTriggerBtn.translatesAutoresizingMaskIntoConstraints = false
        volumeTriggerBtn.titleLabel?.font = UIFont.systemFont(ofSize: 11, weight: .bold)
        volumeTriggerBtn.backgroundColor = UIColor.white.withAlphaComponent(0.1)
        volumeTriggerBtn.layer.cornerRadius = 14
        volumeTriggerBtn.contentEdgeInsets = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        volumeTriggerBtn.addTarget(self, action: #selector(toggleVolumeCard), for: .touchUpInside)

        let hideHUDBtn = UIButton(type: .system)
        hideHUDBtn.translatesAutoresizingMaskIntoConstraints = false
        hideHUDBtn.setTitle("Ẩn", for: .normal)
        hideHUDBtn.setTitleColor(UIColor.white.withAlphaComponent(0.8), for: .normal)
        hideHUDBtn.titleLabel?.font = UIFont.systemFont(ofSize: 11, weight: .semibold)
        hideHUDBtn.backgroundColor = UIColor.white.withAlphaComponent(0.08)
        hideHUDBtn.layer.cornerRadius = 14
        hideHUDBtn.contentEdgeInsets = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        hideHUDBtn.addTarget(self, action: #selector(toggleHUDTapped), for: .touchUpInside)

        bottomBar.addSubview(backBtn)
        bottomBar.addSubview(reloadBtn)
        bottomBar.addSubview(orientSegment)
        bottomBar.addSubview(volumeTriggerBtn)
        bottomBar.addSubview(hideHUDBtn)

        // Floating Show HUD Pill
        floatingShowHUDBtn.translatesAutoresizingMaskIntoConstraints = false
        floatingShowHUDBtn.setTitle("Điều khiển", for: .normal)
        floatingShowHUDBtn.setTitleColor(.white, for: .normal)
        floatingShowHUDBtn.titleLabel?.font = UIFont.systemFont(ofSize: 12, weight: .semibold)
        floatingShowHUDBtn.backgroundColor = UIColor.black.withAlphaComponent(0.75)
        floatingShowHUDBtn.layer.cornerRadius = 15
        floatingShowHUDBtn.layer.borderWidth = 1
        floatingShowHUDBtn.layer.borderColor = UIColor.white.withAlphaComponent(0.22).cgColor
        floatingShowHUDBtn.contentEdgeInsets = UIEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
        floatingShowHUDBtn.isHidden = true
        floatingShowHUDBtn.addTarget(self, action: #selector(toggleHUDTapped), for: .touchUpInside)
        view.addSubview(floatingShowHUDBtn)

        // Toast Banner
        toastBanner.translatesAutoresizingMaskIntoConstraints = false
        toastBanner.font = UIFont.systemFont(ofSize: 12, weight: .semibold)
        toastBanner.textColor = .white
        toastBanner.backgroundColor = UIColor.black.withAlphaComponent(0.86)
        toastBanner.layer.cornerRadius = 16
        toastBanner.layer.borderWidth = 1
        toastBanner.layer.borderColor = UIColor.cvCyan.withAlphaComponent(0.45).cgColor
        toastBanner.clipsToBounds = true
        toastBanner.textAlignment = .center
        toastBanner.isHidden = true
        view.addSubview(toastBanner)

        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: guide.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            homeBtn.topAnchor.constraint(equalTo: topBar.topAnchor, constant: 8),
            homeBtn.bottomAnchor.constraint(equalTo: topBar.bottomAnchor, constant: -8),
            homeBtn.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 10),

            titleLabel.centerYAnchor.constraint(equalTo: homeBtn.centerYAnchor),
            titleLabel.leadingAnchor.constraint(equalTo: homeBtn.trailingAnchor, constant: 6),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: searchBtn.leadingAnchor, constant: -6),

            closeTabBtn.centerYAnchor.constraint(equalTo: homeBtn.centerYAnchor),
            closeTabBtn.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -8),
            closeTabBtn.widthAnchor.constraint(equalToConstant: 28),
            closeTabBtn.heightAnchor.constraint(equalToConstant: 28),

            tabsBtn.centerYAnchor.constraint(equalTo: homeBtn.centerYAnchor),
            tabsBtn.trailingAnchor.constraint(equalTo: closeTabBtn.leadingAnchor, constant: -5),

            proxyPillBtn.centerYAnchor.constraint(equalTo: homeBtn.centerYAnchor),
            proxyPillBtn.trailingAnchor.constraint(equalTo: tabsBtn.leadingAnchor, constant: -5),

            saveFavBtn.centerYAnchor.constraint(equalTo: homeBtn.centerYAnchor),
            saveFavBtn.trailingAnchor.constraint(equalTo: proxyPillBtn.leadingAnchor, constant: -5),
            saveFavBtn.widthAnchor.constraint(equalToConstant: 28),
            saveFavBtn.heightAnchor.constraint(equalToConstant: 28),

            searchBtn.centerYAnchor.constraint(equalTo: homeBtn.centerYAnchor),
            searchBtn.trailingAnchor.constraint(equalTo: saveFavBtn.leadingAnchor, constant: -5),
            searchBtn.widthAnchor.constraint(equalToConstant: 28),
            searchBtn.heightAnchor.constraint(equalToConstant: 28),

            progressBar.leadingAnchor.constraint(equalTo: topBar.leadingAnchor),
            progressBar.trailingAnchor.constraint(equalTo: topBar.trailingAnchor),
            progressBar.bottomAnchor.constraint(equalTo: topBar.bottomAnchor),
            progressBar.heightAnchor.constraint(equalToConstant: 2),

            bottomBar.bottomAnchor.constraint(equalTo: guide.bottomAnchor),
            bottomBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            backBtn.topAnchor.constraint(equalTo: bottomBar.topAnchor, constant: 8),
            backBtn.bottomAnchor.constraint(equalTo: bottomBar.bottomAnchor, constant: -8),
            backBtn.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 10),
            backBtn.widthAnchor.constraint(equalToConstant: 30),
            backBtn.heightAnchor.constraint(equalToConstant: 30),

            reloadBtn.centerYAnchor.constraint(equalTo: backBtn.centerYAnchor),
            reloadBtn.leadingAnchor.constraint(equalTo: backBtn.trailingAnchor, constant: 4),
            reloadBtn.widthAnchor.constraint(equalToConstant: 30),
            reloadBtn.heightAnchor.constraint(equalToConstant: 30),

            orientSegment.centerYAnchor.constraint(equalTo: backBtn.centerYAnchor),
            orientSegment.leadingAnchor.constraint(equalTo: reloadBtn.trailingAnchor, constant: 6),

            hideHUDBtn.centerYAnchor.constraint(equalTo: backBtn.centerYAnchor),
            hideHUDBtn.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -10),

            volumeTriggerBtn.centerYAnchor.constraint(equalTo: backBtn.centerYAnchor),
            volumeTriggerBtn.trailingAnchor.constraint(equalTo: hideHUDBtn.leadingAnchor, constant: -6),
            volumeTriggerBtn.leadingAnchor.constraint(greaterThanOrEqualTo: orientSegment.trailingAnchor, constant: 6),

            volumeCard.bottomAnchor.constraint(equalTo: bottomBar.topAnchor, constant: -8),
            volumeCard.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
            volumeCard.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16),

            muteBtn.topAnchor.constraint(equalTo: volumeCard.topAnchor, constant: 10),
            muteBtn.bottomAnchor.constraint(equalTo: volumeCard.bottomAnchor, constant: -10),
            muteBtn.leadingAnchor.constraint(equalTo: volumeCard.leadingAnchor, constant: 12),
            muteBtn.widthAnchor.constraint(equalToConstant: 34),
            muteBtn.heightAnchor.constraint(equalToConstant: 34),

            volumeSlider.centerYAnchor.constraint(equalTo: muteBtn.centerYAnchor),
            volumeSlider.leadingAnchor.constraint(equalTo: muteBtn.trailingAnchor, constant: 12),

            volumePctLabel.centerYAnchor.constraint(equalTo: muteBtn.centerYAnchor),
            volumePctLabel.leadingAnchor.constraint(equalTo: volumeSlider.trailingAnchor, constant: 10),
            volumePctLabel.trailingAnchor.constraint(equalTo: volumeCard.trailingAnchor, constant: -14),
            volumePctLabel.widthAnchor.constraint(equalToConstant: 44),

            webContainer.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            webContainer.bottomAnchor.constraint(equalTo: bottomBar.topAnchor),
            webContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            skeletonOverlay.topAnchor.constraint(equalTo: webContainer.topAnchor),
            skeletonOverlay.bottomAnchor.constraint(equalTo: webContainer.bottomAnchor),
            skeletonOverlay.leadingAnchor.constraint(equalTo: webContainer.leadingAnchor),
            skeletonOverlay.trailingAnchor.constraint(equalTo: webContainer.trailingAnchor),

            skelLogo.centerXAnchor.constraint(equalTo: skeletonOverlay.centerXAnchor),
            skelLogo.centerYAnchor.constraint(equalTo: skeletonOverlay.centerYAnchor, constant: -80),
            skelLogo.widthAnchor.constraint(equalToConstant: 72),
            skelLogo.heightAnchor.constraint(equalToConstant: 72),

            skeletonTitleLabel.topAnchor.constraint(equalTo: skelLogo.bottomAnchor, constant: 14),
            skeletonTitleLabel.centerXAnchor.constraint(equalTo: skeletonOverlay.centerXAnchor),

            spinner.topAnchor.constraint(equalTo: skeletonTitleLabel.bottomAnchor, constant: 12),
            spinner.centerXAnchor.constraint(equalTo: skeletonOverlay.centerXAnchor, constant: -90),

            skeletonStatusLabel.centerYAnchor.constraint(equalTo: spinner.centerYAnchor),
            skeletonStatusLabel.leadingAnchor.constraint(equalTo: spinner.trailingAnchor, constant: 8),

            skelCard1.topAnchor.constraint(equalTo: spinner.bottomAnchor, constant: 24),
            skelCard1.leadingAnchor.constraint(equalTo: skeletonOverlay.leadingAnchor, constant: 24),
            skelCard1.trailingAnchor.constraint(equalTo: skeletonOverlay.trailingAnchor, constant: -24),
            skelCard1.heightAnchor.constraint(equalToConstant: 120),

            errorOverlay.centerXAnchor.constraint(equalTo: webContainer.centerXAnchor),
            errorOverlay.centerYAnchor.constraint(equalTo: webContainer.centerYAnchor),
            errorOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 28),
            errorOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -28),

            errTitle.topAnchor.constraint(equalTo: errorOverlay.topAnchor, constant: 20),
            errTitle.leadingAnchor.constraint(equalTo: errorOverlay.leadingAnchor, constant: 16),
            errTitle.trailingAnchor.constraint(equalTo: errorOverlay.trailingAnchor, constant: -16),

            errorDetailLabel.topAnchor.constraint(equalTo: errTitle.bottomAnchor, constant: 8),
            errorDetailLabel.leadingAnchor.constraint(equalTo: errorOverlay.leadingAnchor, constant: 16),
            errorDetailLabel.trailingAnchor.constraint(equalTo: errorOverlay.trailingAnchor, constant: -16),

            retryBtn.topAnchor.constraint(equalTo: errorDetailLabel.bottomAnchor, constant: 16),
            retryBtn.bottomAnchor.constraint(equalTo: errorOverlay.bottomAnchor, constant: -20),
            retryBtn.centerXAnchor.constraint(equalTo: errorOverlay.centerXAnchor),
            retryBtn.widthAnchor.constraint(equalToConstant: 120),
            retryBtn.heightAnchor.constraint(equalToConstant: 36),

            floatingShowHUDBtn.topAnchor.constraint(equalTo: guide.topAnchor, constant: 12),
            floatingShowHUDBtn.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -14),

            toastBanner.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 14),
            toastBanner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            toastBanner.heightAnchor.constraint(equalToConstant: 32)
        ])
    }

    private func refreshControls() {
        let proxyOn = store.isProxyEnabled && (store.activeProxyProfile?.isValid ?? false)
        proxyPillBtn.setTitle(proxyOn ? "● ON" : "● OFF", for: .normal)
        proxyPillBtn.setTitleColor(proxyOn ? .cvEmerald : .cvOrange, for: .normal)

        tabsBtn.setTitle(" \(store.openTabs.count)", for: .normal)
        skeletonStatusLabel.text = proxyOn ? "Đang kết nối qua Proxy In-App..." : "Đang khởi tạo kênh phát..."

        if let idx = OrientationMode.allCases.firstIndex(of: store.orientationMode) {
            orientSegment.selectedSegmentIndex = idx
        }

        let muted = store.isMuted
        let vol = store.customVolume
        volumeSlider.value = Float(muted ? 0 : vol)
        volumePctLabel.text = muted ? "0%" : "\(Int(vol * 100))%"
        let speakerImg = IconHelper.icon(muted ? "speaker.slash.fill" : "speaker.wave.2.fill", pointSize: 13, color: muted ? .cvOrange : .cvCyan)
        volumeTriggerBtn.setImage(speakerImg, for: .normal)
        volumeTriggerBtn.setTitle(muted ? " Tắt tiếng" : " \(Int(vol * 100))%", for: .normal)
        volumeTriggerBtn.setTitleColor(muted ? .cvOrange : .cvCyan, for: .normal)
        muteBtn.setImage(IconHelper.icon(muted ? "speaker.slash.fill" : "speaker.wave.2.fill", pointSize: 16, color: muted ? .cvOrange : .cvCyan), for: .normal)
    }

    private func syncUI(with instance: TabWebInstance) {
        if let updatedTitle = store.activeTab?.title {
            titleLabel.text = updatedTitle
        }
        let showSkeleton = instance.isLoading && instance.estimatedProgress < 0.82
        skeletonOverlay.isHidden = !showSkeleton
        progressBar.isHidden = !instance.isLoading
        progressBar.setProgress(Float(max(0.08, instance.estimatedProgress)), animated: true)
        backBtn.isEnabled = instance.canGoBack
        backBtn.alpha = instance.canGoBack ? 1.0 : 0.35

        if let err = instance.errorMessage, !instance.isLoading {
            errorDetailLabel.text = err
            errorOverlay.isHidden = false
        } else {
            errorOverlay.isHidden = true
        }
    }

    private func showToast(_ text: String) {
        toastBanner.text = "  \(text)  "
        toastBanner.isHidden = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
            self?.toastBanner.isHidden = true
        }
    }

    // MARK: - Actions
    @objc private func homeTapped() {
        currentInstance?.flushProgressNow()
        OrientationManager.apply(.auto)
        onReturnHome?()
    }

    @objc private func toggleProxyTapped() {
        currentInstance?.flushProgressNow()
        store.toggleProxyEnabled()
        refreshControls()
    }

    @objc private func searchInPlayerTapped() {
        let alert = UIAlertController(
            title: "Tìm kiếm (\(store.searchEngine.rawValue)) hoặc tên miền",
            message: "Nhập từ khóa cần tìm hoặc tên trang web:",
            preferredStyle: .alert
        )
        alert.addTextField { tf in
            tf.placeholder = "Ví dụ: phim mới 2026 hoặc example.com"
            tf.autocapitalizationType = .none
            tf.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "Hủy", style: .cancel))
        alert.addAction(UIAlertAction(title: "Tìm ngay", style: .default) { [weak self] _ in
            guard let text = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else { return }
            self?.currentInstance?.loadURLString(text)
        })
        present(alert, animated: true)
    }

    @objc private func saveFavoriteTapped() {
        guard let tab = store.activeTab else { return }
        let alert = UIAlertController(
            title: "Lưu vào Mục ưa thích",
            message: "Đặt tên ngắn cho lối tắt này trên trang chủ:",
            preferredStyle: .alert
        )
        alert.addTextField { tf in
            tf.text = tab.title
            tf.placeholder = "Tên hiển thị trên trang chủ"
        }
        alert.addAction(UIAlertAction(title: "Hủy", style: .cancel))
        alert.addAction(UIAlertAction(title: "Lưu lại", style: .default) { [weak self] _ in
            let name = alert.textFields?.first?.text ?? tab.title
            self?.store.saveTabAsFavorite(tabID: tab.id, customTitle: name)
            self?.refreshControls()
            self?.showToast("Đã lưu \"\(name)\" vào Mục ưa thích")
        })
        present(alert, animated: true)
    }

    @objc private func openTabsTapped() {
        currentInstance?.flushProgressNow()
        let vc = TabSwitcherViewController()
        vc.onSelectTab = { [weak self] id in
            self?.store.selectTab(id)
            self?.loadActiveTab()
        }
        vc.onCloseTab = { [weak self] id in
            self?.webPool.removeInstance(for: id)
            self?.store.closeTab(id)
            if self?.store.openTabs.isEmpty == true {
                self?.onReturnHome?()
            } else {
                self?.loadActiveTab()
            }
        }
        vc.onCloseAllTabs = { [weak self] in
            self?.webPool.removeAll()
            self?.store.closeAllTabs()
            self?.onReturnHome?()
        }
        let nav = UINavigationController(rootViewController: vc)
        present(nav, animated: true)
    }

    @objc private func closeCurrentTabTapped() {
        guard let id = store.activeTabID else { return }
        webPool.removeInstance(for: id)
        store.closeTab(id)
        if store.openTabs.isEmpty {
            OrientationManager.apply(.auto)
            onReturnHome?()
        } else {
            loadActiveTab()
        }
    }

    @objc private func goBackTapped() {
        currentInstance?.webView.goBack()
    }

    @objc private func reloadTapped() {
        currentInstance?.errorMessage = nil
        currentInstance?.webView.reload()
    }

    @objc private func orientationChanged() {
        let idx = orientSegment.selectedSegmentIndex
        if idx >= 0 && idx < OrientationMode.allCases.count {
            store.orientationMode = OrientationMode.allCases[idx]
        }
    }

    @objc private func toggleVolumeCard() {
        isVolumeOpen.toggle()
        volumeCard.isHidden = !isVolumeOpen
    }

    @objc private func toggleMuteTapped() {
        store.isMuted.toggle()
        webPool.syncAudioAcrossAll(muted: store.isMuted, volume: store.customVolume)
        refreshControls()
    }

    @objc private func volumeSliderChanged() {
        let val = Double(volumeSlider.value)
        store.customVolume = val
        if val > 0.01 && store.isMuted {
            store.isMuted = false
        } else if val <= 0.01 {
            store.isMuted = true
        }
        webPool.syncAudioAcrossAll(muted: store.isMuted, volume: store.customVolume)
        refreshControls()
    }

    @objc private func toggleHUDTapped() {
        isHUDVisible.toggle()
        topBar.isHidden = !isHUDVisible
        bottomBar.isHidden = !isHUDVisible
        if !isHUDVisible {
            volumeCard.isHidden = true
            isVolumeOpen = false
        }
        floatingShowHUDBtn.isHidden = isHUDVisible
    }
}
