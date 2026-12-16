import UIKit

final class TabSwitcherViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    var onSelectTab: ((UUID) -> Void)?
    var onCloseTab: ((UUID) -> Void)?
    var onCloseAllTabs: (() -> Void)?

    private let tableView = UITableView(frame: .zero, style: .plain)
    private let emptyLabel = UILabel()
    private let store = AppSettingsStore.shared

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .cvBackground
        title = "Tab đang mở (\(store.openTabs.count))"

        navigationController?.navigationBar.barStyle = .black
        navigationController?.navigationBar.tintColor = .cvCyan

        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "Đóng",
            style: .plain,
            target: self,
            action: #selector(dismissSelf)
        )

        if !store.openTabs.isEmpty {
            navigationItem.rightBarButtonItem = UIBarButtonItem(
                title: "Đóng tất cả",
                style: .plain,
                target: self,
                action: #selector(closeAllTapped)
            )
            navigationItem.rightBarButtonItem?.tintColor = .cvRed
        }

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = .clear
        tableView.separatorStyle = .none
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(TabRowCell.self, forCellReuseIdentifier: TabRowCell.reuseID)
        view.addSubview(tableView)

        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.text = "Chưa có tab nào đang mở.\nChọn một lối tắt ở màn hình chính để xem phim."
        emptyLabel.numberOfLines = 0
        emptyLabel.textAlignment = .center
        emptyLabel.font = UIFont.systemFont(ofSize: 15, weight: .medium)
        emptyLabel.textColor = UIColor.white.withAlphaComponent(0.55)
        emptyLabel.isHidden = !store.openTabs.isEmpty
        view.addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            emptyLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),
            emptyLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -32)
        ])
    }

    @objc private func dismissSelf() {
        dismiss(animated: true)
    }

    @objc private func closeAllTapped() {
        onCloseAllTabs?()
        dismiss(animated: true)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        store.openTabs.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: TabRowCell.reuseID, for: indexPath) as! TabRowCell
        let tab = store.openTabs[indexPath.row]
        let isActive = tab.id == store.activeTabID
        cell.configure(with: tab, isActive: isActive)
        cell.onClose = { [weak self] in
            guard let self = self else { return }
            self.onCloseTab?(tab.id)
            self.title = "Tab đang mở (\(self.store.openTabs.count))"
            self.emptyLabel.isHidden = !self.store.openTabs.isEmpty
            self.tableView.reloadData()
            if self.store.openTabs.isEmpty {
                self.dismiss(animated: true)
            }
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let tab = store.openTabs[indexPath.row]
        onSelectTab?(tab.id)
        dismiss(animated: true)
    }
}

private final class TabRowCell: UITableViewCell {
    static let reuseID = "TabRowCell"
    var onClose: (() -> Void)?

    private let card = UIView()
    private let iconBox = UIView()
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let subLabel = UILabel()
    private let closeBtn = UIButton(type: .system)

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none

        card.translatesAutoresizingMaskIntoConstraints = false
        card.layer.cornerRadius = 16
        card.layer.borderWidth = 1
        contentView.addSubview(card)

        iconBox.translatesAutoresizingMaskIntoConstraints = false
        iconBox.layer.cornerRadius = 12
        card.addSubview(iconBox)

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.contentMode = .scaleAspectFit
        iconBox.addSubview(iconView)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
        titleLabel.textColor = .white
        card.addSubview(titleLabel)

        subLabel.translatesAutoresizingMaskIntoConstraints = false
        subLabel.font = UIFont.systemFont(ofSize: 12, weight: .medium)
        card.addSubview(subLabel)

        closeBtn.translatesAutoresizingMaskIntoConstraints = false
        closeBtn.setImage(IconHelper.icon("xmark", pointSize: 14, color: UIColor.white.withAlphaComponent(0.7)), for: .normal)
        closeBtn.backgroundColor = UIColor.white.withAlphaComponent(0.08)
        closeBtn.layer.cornerRadius = 15
        closeBtn.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        card.addSubview(closeBtn)

        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 6),
            card.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -6),
            card.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            card.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),

            iconBox.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            iconBox.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            iconBox.widthAnchor.constraint(equalToConstant: 44),
            iconBox.heightAnchor.constraint(equalToConstant: 44),

            iconView.centerXAnchor.constraint(equalTo: iconBox.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconBox.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 22),
            iconView.heightAnchor.constraint(equalToConstant: 22),

            titleLabel.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            titleLabel.leadingAnchor.constraint(equalTo: iconBox.trailingAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(equalTo: closeBtn.leadingAnchor, constant: -10),

            subLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            subLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
            subLabel.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14),

            closeBtn.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            closeBtn.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            closeBtn.widthAnchor.constraint(equalToConstant: 30),
            closeBtn.heightAnchor.constraint(equalToConstant: 30)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(with tab: BrowserTab, isActive: Bool) {
        titleLabel.text = tab.title
        iconBox.backgroundColor = tab.accentColor.withAlphaComponent(0.22)
        iconView.image = IconHelper.icon(tab.iconSymbol, pointSize: 18, color: tab.accentColor)
        card.backgroundColor = UIColor.white.withAlphaComponent(isActive ? 0.11 : 0.05)
        card.layer.borderColor = (isActive ? UIColor.cvCyan.withAlphaComponent(0.75) : UIColor.white.withAlphaComponent(0.08)).cgColor

        if let resume = tab.formattedResumeTime {
            subLabel.text = (isActive ? "Đang xem • " : "") + "Dừng tại \(resume)"
            subLabel.textColor = .cvCyan
        } else {
            subLabel.text = isActive ? "Đang mở" : "Sẵn sàng phát"
            subLabel.textColor = UIColor.white.withAlphaComponent(0.55)
        }
    }

    @objc private func closeTapped() {
        onClose?()
    }
}
