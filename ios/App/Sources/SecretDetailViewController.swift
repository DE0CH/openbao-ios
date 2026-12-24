import UIKit

/// Native UIKit KV v2 Secret Viewer:
/// - Shows _description & version switcher
/// - Masks values by default with per-key & global reveal toggle
/// - One-tap local-only auto-expiring clipboard copy with haptic feedback
/// - Live CryptoKit RFC 6238 TOTP code & 30s countdown bar for otpauth:// or TOTP secrets
/// - Native Edit Secret & Open in Web UI buttons
final class SecretDetailViewController: UIViewController {
    private let mount: String
    private let secretPath: String
    private var selectedVersion: Int?
    private var detail: SecretDetail?
    private var revealedKeys: Set<String> = []
    private var revealAll: Bool = false

    private let scrollView = UIScrollView()
    private let refreshControl = UIRefreshControl()
    private let stack = UIStackView()
    private var totpTimer: Timer?
    private var totpUpdaters: [() -> Void] = []

    init(mount: String, path: String) {
        self.mount = mount
        self.secretPath = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = secretPath.split(separator: "/").last.map(String.init) ?? secretPath
        view.backgroundColor = Design.ground

        let editBtn = UIBarButtonItem(title: "Edit", style: .plain, target: self, action: #selector(openEdit))
        editBtn.accessibilityIdentifier = "secret-edit-button"
        let webBtn = UIBarButtonItem(title: "Web", style: .plain, target: self, action: #selector(openInWeb))
        webBtn.accessibilityIdentifier = "secret-open-web-button"
        navigationItem.rightBarButtonItems = [editBtn, webBtn]

        setupLayout()
        loadSecret()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        startTOTPTimer()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        totpTimer?.invalidate()
        totpTimer = nil
    }

    private func setupLayout() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        refreshControl.tintColor = Design.ink
        refreshControl.addTarget(self, action: #selector(handleRefresh), for: .valueChanged)
        scrollView.refreshControl = refreshControl
        view.addSubview(scrollView)

        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.spacing = 10
        scrollView.addSubview(stack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -12),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -24)
        ])
    }

    private func startTOTPTimer() {
        totpTimer?.invalidate()
        totpTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.totpUpdaters.forEach { $0() }
        }
    }

    @objc private func handleRefresh() {
        loadSecret()
    }

    private func loadSecret() {
        guard let client = SessionManager.shared.client else { return }
        Task {
            do {
                let fetched = try await client.fetchKVSecret(mount: mount, path: secretPath, version: selectedVersion)
                await MainActor.run {
                    self.detail = fetched
                    self.refreshControl.endRefreshing()
                    self.render()
                }
            } catch let err as OpenBaoError where err.isAuthFailure {
                await SessionManager.shared.signOut()
            } catch {
                await MainActor.run {
                    self.refreshControl.endRefreshing()
                    self.renderError(error.localizedDescription)
                }
            }
        }
    }

    private func clearStack() {
        totpUpdaters.removeAll()
        for v in stack.arrangedSubviews {
            stack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
    }

    private func renderError(_ message: String) {
        clearStack()
        let box = UIView()
        box.backgroundColor = Design.statusBadBg
        box.layer.borderWidth = Design.ruleWidth
        box.layer.borderColor = Design.statusBad.cgColor
        let l = UILabel()
        l.translatesAutoresizingMaskIntoConstraints = false
        l.text = message
        l.font = Design.fontBody
        l.textColor = Design.statusBad
        l.numberOfLines = 0
        box.addSubview(l)
        NSLayoutConstraint.activate([
            l.topAnchor.constraint(equalTo: box.topAnchor, constant: 14),
            l.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -14),
            l.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 14),
            l.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -14)
        ])
        stack.addArrangedSubview(box)
    }

    private func render() {
        clearStack()
        guard let d = detail else { return }

        // Header plate: path, description, version + Reveal All toggle
        let header = UIView()
        header.backgroundColor = Design.panel
        header.layer.borderWidth = Design.ruleWidth
        header.layer.borderColor = Design.rule.cgColor
        let hStack = UIStackView()
        hStack.translatesAutoresizingMaskIntoConstraints = false
        hStack.axis = .vertical
        hStack.spacing = 8
        header.addSubview(hStack)
        NSLayoutConstraint.activate([
            hStack.topAnchor.constraint(equalTo: header.topAnchor, constant: 14),
            hStack.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 14),
            hStack.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -14),
            hStack.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -14)
        ])

        let pathLbl = UILabel()
        pathLbl.text = "\(d.mount)/\(d.path)"
        pathLbl.font = Design.fontMonoBold
        pathLbl.textColor = Design.ink
        pathLbl.numberOfLines = 0
        hStack.addArrangedSubview(pathLbl)

        if let desc = d.metadata.entryDescription {
            let descLbl = UILabel()
            descLbl.text = desc
            descLbl.font = Design.fontBody
            descLbl.textColor = Design.muted
            descLbl.numberOfLines = 0
            descLbl.accessibilityIdentifier = "secret-description-label"
            hStack.addArrangedSubview(descLbl)
        }

        let controlsRow = UIStackView()
        controlsRow.axis = .horizontal
        controlsRow.spacing = 8

        let verBtn = SwissButton(title: "v\(d.version) of \(max(d.metadata.currentVersion, d.version))", style: .secondary)
        verBtn.accessibilityIdentifier = "secret-version-button"
        verBtn.addTarget(self, action: #selector(pickVersion), for: .touchUpInside)

        let revealBtn = SwissButton(title: revealAll ? "Mask All" : "Reveal All", style: revealAll ? .primary : .secondary)
        revealBtn.accessibilityIdentifier = "secret-reveal-all-button"
        revealBtn.addTarget(self, action: #selector(toggleRevealAll), for: .touchUpInside)

        controlsRow.addArrangedSubview(verBtn)
        controlsRow.addArrangedSubview(revealBtn)
        controlsRow.distribution = .fillEqually
        hStack.addArrangedSubview(controlsRow)

        stack.addArrangedSubview(header)

        // Fields list
        for key in d.sortedKeys {
            let value = d.data[key] ?? ""
            let fieldDesc = d.metadata.customMetadata[key]
            stack.addArrangedSubview(makeFieldCard(key: key, value: value, description: fieldDesc))
        }
    }

    private func makeFieldCard(key: String, value: String, description: String?) -> UIView {
        let card = UIView()
        card.backgroundColor = Design.panel
        card.layer.borderWidth = Design.ruleWidth
        card.layer.borderColor = Design.rule.cgColor
        card.accessibilityIdentifier = "secret-field-\(key)"

        let s = UIStackView()
        s.translatesAutoresizingMaskIntoConstraints = false
        s.axis = .vertical
        s.spacing = 8
        card.addSubview(s)
        NSLayoutConstraint.activate([
            s.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            s.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            s.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            s.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12)
        ])

        let keyLabel = UILabel()
        keyLabel.text = key
        keyLabel.font = Design.fontMonoBold
        keyLabel.textColor = Design.ink
        keyLabel.numberOfLines = 0
        s.addArrangedSubview(keyLabel)

        if let desc = description, !desc.isEmpty {
            let dl = UILabel()
            dl.text = desc
            dl.font = Design.fontLabel
            dl.textColor = Design.muted
            dl.numberOfLines = 0
            s.addArrangedSubview(dl)
        }

        // Live TOTP code block if applicable
        if let totp = TOTPConfig.parse(keyName: key, value: value) {
            let totpBox = UIView()
            totpBox.backgroundColor = Design.statusOkBg
            totpBox.layer.borderWidth = Design.ruleWidth
            totpBox.layer.borderColor = Design.statusOk.cgColor

            let codeLabel = UILabel()
            codeLabel.font = Design.fontBig
            codeLabel.textColor = Design.ink
            codeLabel.accessibilityIdentifier = "totp-code-\(key)"

            let remLabel = UILabel()
            remLabel.font = Design.fontMonoSmall
            remLabel.textColor = Design.statusOk
            remLabel.textAlignment = .right

            let copyOTPBtn = SwissButton(title: "Copy Code", style: .primary)
            copyOTPBtn.accessibilityIdentifier = "totp-copy-\(key)"
            copyOTPBtn.addAction(UIAction { _ in
                let code = totp.generateCode().code
                SessionManager.shared.copySecret(code, label: "TOTP")
            }, for: .touchUpInside)

            let progressBg = UIView()
            progressBg.backgroundColor = Design.rule
            progressBg.translatesAutoresizingMaskIntoConstraints = false
            let progressFill = UIView()
            progressFill.backgroundColor = Design.statusOk
            progressFill.translatesAutoresizingMaskIntoConstraints = false
            progressBg.addSubview(progressFill)
            let fillWidth = progressFill.widthAnchor.constraint(equalTo: progressBg.widthAnchor, multiplier: 1.0)
            NSLayoutConstraint.activate([
                progressBg.heightAnchor.constraint(equalToConstant: 4),
                progressFill.topAnchor.constraint(equalTo: progressBg.topAnchor),
                progressFill.bottomAnchor.constraint(equalTo: progressBg.bottomAnchor),
                progressFill.leadingAnchor.constraint(equalTo: progressBg.leadingAnchor),
                fillWidth
            ])

            let updateTOTP = {
                let res = totp.generateCode()
                let formatted = res.code.count == 6
                    ? "\(res.code.prefix(3)) \(res.code.suffix(3))"
                    : res.code
                codeLabel.text = formatted
                remLabel.text = "\(res.secondsRemaining)s"
                progressFill.backgroundColor = res.secondsRemaining <= 5 ? Design.statusBad : Design.statusOk
            }
            updateTOTP()
            totpUpdaters.append(updateTOTP)

            let top = UIStackView(arrangedSubviews: [codeLabel, remLabel])
            top.axis = .horizontal
            top.alignment = .center

            let inner = UIStackView(arrangedSubviews: [top, progressBg, copyOTPBtn])
            inner.translatesAutoresizingMaskIntoConstraints = false
            inner.axis = .vertical
            inner.spacing = 8
            totpBox.addSubview(inner)
            NSLayoutConstraint.activate([
                inner.topAnchor.constraint(equalTo: totpBox.topAnchor, constant: 10),
                inner.leadingAnchor.constraint(equalTo: totpBox.leadingAnchor, constant: 12),
                inner.trailingAnchor.constraint(equalTo: totpBox.trailingAnchor, constant: -12),
                inner.bottomAnchor.constraint(equalTo: totpBox.bottomAnchor, constant: -10)
            ])
            s.addArrangedSubview(totpBox)
        }

        let isShown = revealAll || revealedKeys.contains(key)
        let valBox = UIView()
        valBox.backgroundColor = Design.ground
        valBox.layer.borderWidth = Design.ruleWidth
        valBox.layer.borderColor = Design.rule.cgColor

        let valLabel = UILabel()
        valLabel.translatesAutoresizingMaskIntoConstraints = false
        valLabel.font = Design.fontMono
        valLabel.textColor = Design.ink
        valLabel.numberOfLines = 0
        valLabel.text = isShown ? (value.isEmpty ? "(empty)" : value) : String(repeating: "•", count: min(max(value.count, 8), 24))
        valLabel.accessibilityIdentifier = "secret-value-\(key)"
        valBox.addSubview(valLabel)
        NSLayoutConstraint.activate([
            valLabel.topAnchor.constraint(equalTo: valBox.topAnchor, constant: 10),
            valLabel.bottomAnchor.constraint(equalTo: valBox.bottomAnchor, constant: -10),
            valLabel.leadingAnchor.constraint(equalTo: valBox.leadingAnchor, constant: 10),
            valLabel.trailingAnchor.constraint(equalTo: valBox.trailingAnchor, constant: -10)
        ])
        s.addArrangedSubview(valBox)

        let btnRow = UIStackView()
        btnRow.axis = .horizontal
        btnRow.distribution = .fillEqually
        btnRow.spacing = 8

        let copyBtn = SwissButton(title: "Copy", style: .primary)
        copyBtn.accessibilityIdentifier = "secret-copy-\(key)"
        copyBtn.addAction(UIAction { _ in
            SessionManager.shared.copySecret(value, label: key)
        }, for: .touchUpInside)

        let toggleBtn = SwissButton(title: isShown ? "Hide" : "Reveal", style: .secondary)
        toggleBtn.accessibilityIdentifier = "secret-reveal-\(key)"
        toggleBtn.addAction(UIAction { [weak self] _ in
            guard let self = self else { return }
            if self.revealedKeys.contains(key) {
                self.revealedKeys.remove(key)
            } else {
                self.revealedKeys.insert(key)
            }
            self.render()
        }, for: .touchUpInside)

        btnRow.addArrangedSubview(copyBtn)
        btnRow.addArrangedSubview(toggleBtn)
        s.addArrangedSubview(btnRow)

        return card
    }

    @objc private func toggleRevealAll() {
        revealAll.toggle()
        if !revealAll { revealedKeys.removeAll() }
        render()
    }

    @objc private func pickVersion() {
        guard let versions = detail?.metadata.versions, !versions.isEmpty else { return }
        let sheet = UIAlertController(title: "Secret Versions", message: nil, preferredStyle: .actionSheet)
        for v in versions {
            let status = v.destroyed ? " (destroyed)" : (!v.deletionTime.isEmpty ? " (deleted)" : "")
            sheet.addAction(UIAlertAction(title: "Version \(v.version)\(status)", style: .default) { [weak self] _ in
                self?.selectedVersion = v.version
                self?.loadSecret()
            })
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(sheet, animated: true)
    }

    @objc private func openEdit() {
        guard let d = detail else { return }
        let editVC = SecretEditViewController(mount: mount, initialPath: secretPath, existing: d) { [weak self] _ in
            self?.selectedVersion = nil
            self?.loadSecret()
        }
        let nav = UINavigationController(rootViewController: editVC)
        Design.styleNavBar(nav.navigationBar)
        present(nav, animated: true)
    }

    @objc private func openInWeb() {
        let encoded = secretPath.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? secretPath
        NotificationCenter.default.post(
            name: .openBaoOpenWebPath,
            object: nil,
            userInfo: ["path": "/ui/vault/secrets/\(mount)/kv/\(encoded)/details"]
        )
    }
}
