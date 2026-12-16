import UIKit

final class FavoriteEditorViewController: UIViewController {
    var existingSite: FavoriteSite?
    var onSave: ((FavoriteSite) -> Void)?

    private let scrollView = UIScrollView()
    private let stack = UIStackView()

    private let titleField = UITextField()
    private let subtitleField = UITextField()
    private let urlField = UITextField()

    private var selectedSymbol = "play.tv.fill"
    private var selectedHex = "#0EA5E9"
    private var symbolButtons: [UIButton] = []
    private var colorButtons: [UIButton] = []

    private let symbolOptions = [
        "play.tv.fill", "film.stack.fill", "sparkles.tv.fill", "video.fill",
        "tv.fill", "globe.americas.fill", "bolt.shield.fill", "star.circle.fill"
    ]
    private let colorHexOptions = [
        "#0EA5E9", "#6366F1", "#10B981", "#EF4444", "#F59E0B", "#EC4899", "#8B5CF6", "#14B8A6"
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .cvBackground
        title = existingSite == nil ? "Thêm trang yêu thích" : "Sửa trang yêu thích"
        navigationController?.navigationBar.barStyle = .black
        navigationController?.navigationBar.tintColor = .cvCyan

        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "Hủy", style: .plain, target: self, action: #selector(cancelTapped))
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Lưu", style: .done, target: self, action: #selector(saveTapped))

        setupUI()
        populateExisting()
    }

    private func setupUI() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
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

            stack.topAnchor.constraint(equalTo: scrollView.topAnchor, constant: 18),
            stack.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: -30),
            stack.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor, constant: -18),
            stack.widthAnchor.constraint(equalTo: scrollView.widthAnchor, constant: -36)
        ])

        configureField(titleField, placeholder: "Tên hiển thị (ví dụ: Rạp Phim Mỹ)")
        configureField(subtitleField, placeholder: "Mô tả ngắn (ví dụ: 4K • Phim bộ)")
        configureField(urlField, placeholder: "Nhập tên miền (ví dụ: example.com)")
        urlField.keyboardType = .URL
        urlField.autocapitalizationType = .none
        urlField.autocorrectionType = .no

        stack.addArrangedSubview(makeSectionLabel("THÔNG TIN LỐI TẮT (HIỂN THỊ TRÊN TRANG CHỦ)"))
        stack.addArrangedSubview(titleField)
        stack.addArrangedSubview(subtitleField)

        stack.addArrangedSubview(makeSectionLabel("TÊN MIỀN HOẶC LINK WEB (KHÔNG CẦN NHẬP HTTPS://)"))
        stack.addArrangedSubview(urlField)

        stack.addArrangedSubview(makeSectionLabel("BIỂU TƯỢNG"))
        let symRow = UIStackView()
        symRow.axis = .horizontal
        symRow.spacing = 8
        symRow.distribution = .fillEqually
        for (idx, sym) in symbolOptions.enumerated() {
            let btn = UIButton(type: .system)
            btn.tag = idx
            btn.layer.cornerRadius = 10
            btn.heightAnchor.constraint(equalToConstant: 42).isActive = true
            btn.setImage(IconHelper.icon(sym, pointSize: 16, color: .white), for: .normal)
            btn.addTarget(self, action: #selector(symbolTapped(_:)), for: .touchUpInside)
            symbolButtons.append(btn)
            symRow.addArrangedSubview(btn)
        }
        stack.addArrangedSubview(symRow)

        stack.addArrangedSubview(makeSectionLabel("MÀU SẮC CHỦ ĐẠO"))
        let colorRow = UIStackView()
        colorRow.axis = .horizontal
        colorRow.spacing = 10
        colorRow.distribution = .fillEqually
        for (idx, hex) in colorHexOptions.enumerated() {
            let btn = UIButton(type: .custom)
            btn.tag = idx
            btn.backgroundColor = UIColor(hex: hex)
            btn.layer.cornerRadius = 16
            btn.heightAnchor.constraint(equalToConstant: 32).isActive = true
            btn.addTarget(self, action: #selector(colorTapped(_:)), for: .touchUpInside)
            colorButtons.append(btn)
            colorRow.addArrangedSubview(btn)
        }
        stack.addArrangedSubview(colorRow)
    }

    private func populateExisting() {
        if let site = existingSite {
            titleField.text = site.title
            subtitleField.text = site.subtitle
            urlField.text = site.urlString
            selectedSymbol = site.iconSymbol
            selectedHex = site.accentHex
        }
        refreshSelectionStates()
    }

    private func refreshSelectionStates() {
        for (idx, btn) in symbolButtons.enumerated() {
            let sym = symbolOptions[idx]
            let isSel = (sym == selectedSymbol)
            btn.backgroundColor = isSel ? .cvCyan : UIColor.white.withAlphaComponent(0.08)
            btn.setImage(IconHelper.icon(sym, pointSize: 16, color: isSel ? .black : .white), for: .normal)
        }
        for (idx, btn) in colorButtons.enumerated() {
            let hex = colorHexOptions[idx]
            let isSel = (hex == selectedHex)
            btn.layer.borderWidth = isSel ? 3 : 0
            btn.layer.borderColor = UIColor.white.cgColor
        }
    }

    private func configureField(_ field: UITextField, placeholder: String) {
        field.backgroundColor = .cvCard
        field.textColor = .white
        field.layer.cornerRadius = 12
        field.layer.borderWidth = 1
        field.layer.borderColor = UIColor.white.withAlphaComponent(0.1).cgColor
        field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 44))
        field.leftViewMode = .always
        field.heightAnchor.constraint(equalToConstant: 44).isActive = true
        field.attributedPlaceholder = NSAttributedString(
            string: placeholder,
            attributes: [.foregroundColor: UIColor.white.withAlphaComponent(0.38)]
        )
    }

    private func makeSectionLabel(_ text: String) -> UILabel {
        let lbl = UILabel()
        lbl.text = text
        lbl.font = UIFont.systemFont(ofSize: 11, weight: .bold)
        lbl.textColor = UIColor.white.withAlphaComponent(0.55)
        return lbl
    }

    @objc private func symbolTapped(_ sender: UIButton) {
        selectedSymbol = symbolOptions[sender.tag]
        refreshSelectionStates()
    }

    @objc private func colorTapped(_ sender: UIButton) {
        selectedHex = colorHexOptions[sender.tag]
        refreshSelectionStates()
    }

    @objc private func cancelTapped() {
        dismiss(animated: true)
    }

    @objc private func saveTapped() {
        let rawURL = (urlField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawURL.isEmpty else {
            let alert = UIAlertController(title: "Thiếu đường dẫn", message: "Vui lòng nhập link trang web.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
            return
        }
        let cleanedTitle = (titleField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedSub = (subtitleField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let site = FavoriteSite(
            id: existingSite?.id ?? UUID(),
            title: cleanedTitle.isEmpty ? "Kênh Phim" : cleanedTitle,
            subtitle: cleanedSub,
            urlString: rawURL,
            iconSymbol: selectedSymbol,
            accentHex: selectedHex
        )
        onSave?(site)
        dismiss(animated: true)
    }
}
