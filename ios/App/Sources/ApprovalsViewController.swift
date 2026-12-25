import UIKit

/// Native UIKit Control Group Approvals Inbox:
/// Pending | All Active segmented filter, ticking TTL countdown, Emergency bypass warning,
/// GitHub & Cloudflare verified scope cards, visually separated untrusted requester note,
/// one-tap Approve (Face ID on emergency) and inline Deny with optional reason.
final class ApprovalsViewController: UIViewController {
    private enum FilterMode: Int { case pending = 0, all = 1 }

    private var filterMode: FilterMode = .pending
    private var allRequests: [ApprovalRequest] = []
    private var highlightedAccessor: String?
    private var denyingAccessor: String?
    private var denyReasonDraft: String = ""
    private var busyAccessor: String?
    private var errorText: String?

    private let filterControl = UISegmentedControl(items: ["Pending (0)", "All Active (0)"])
    private let scrollView = UIScrollView()
    private let refreshControl = UIRefreshControl()
    private let listStack = UIStackView()
    private var countdownTimer: Timer?
    private var ttlLabels: [String: UILabel] = [:]

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Approvals"
        navigationItem.largeTitleDisplayMode = .always
        view.backgroundColor = Design.ground

        let refreshBtn = UIBarButtonItem(
            image: UIImage(systemName: "arrow.clockwise"),
            style: .plain,
            target: self,
            action: #selector(handleManualRefresh)
        )
        refreshBtn.accessibilityLabel = "Refresh"
        refreshBtn.accessibilityIdentifier = "approvals-refresh-button"
        navigationItem.rightBarButtonItem = refreshBtn

        setupLayout()
        NotificationCenter.default.addObserver(self, selector: #selector(handleKeyboardWillShow(_:)), name: UIResponder.keyboardWillShowNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleKeyboardWillHide(_:)), name: UIResponder.keyboardWillHideNotification, object: nil)
    }

    @objc private func handleKeyboardWillShow(_ note: Notification) {
        guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        let inset = max(0, frame.height - view.safeAreaInsets.bottom) + 12
        scrollView.contentInset.bottom = inset
        scrollView.verticalScrollIndicatorInsets.bottom = inset
    }

    @objc private func handleKeyboardWillHide(_ note: Notification) {
        scrollView.contentInset.bottom = 0
        scrollView.verticalScrollIndicatorInsets.bottom = 0
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        startCountdownTimer()
        loadRequests()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        countdownTimer?.invalidate()
        countdownTimer = nil
    }

    func refreshAndHighlight(accessor: String?) {
        highlightedAccessor = accessor
        loadRequests()
    }

    private func setupLayout() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        scrollView.keyboardDismissMode = .interactive
        refreshControl.tintColor = Design.accent
        refreshControl.addTarget(self, action: #selector(handleManualRefresh), for: .valueChanged)
        scrollView.refreshControl = refreshControl
        view.addSubview(scrollView)

        filterControl.translatesAutoresizingMaskIntoConstraints = false
        filterControl.selectedSegmentIndex = 0
        filterControl.accessibilityIdentifier = "approvals-filter-control"
        filterControl.addTarget(self, action: #selector(handleFilterChanged), for: .valueChanged)

        let outerStack = UIStackView()
        outerStack.translatesAutoresizingMaskIntoConstraints = false
        outerStack.axis = .vertical
        outerStack.spacing = 14
        scrollView.addSubview(outerStack)

        listStack.translatesAutoresizingMaskIntoConstraints = false
        listStack.axis = .vertical
        listStack.spacing = 14

        outerStack.addArrangedSubview(filterControl)
        outerStack.addArrangedSubview(listStack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            outerStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 8),
            outerStack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 16),
            outerStack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -16),
            outerStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -28),
            outerStack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -32)
        ])

        updateFilterControl()
    }

    private func startCountdownTimer() {
        countdownTimer?.invalidate()
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.tickCountdowns()
        }
    }

    private func tickCountdowns() {
        guard !ttlLabels.isEmpty else { return }
        let now = Date()
        for req in allRequests {
            if let lbl = ttlLabels[req.accessor] {
                let sec = req.currentTTLSeconds(now: now)
                let formatted = ApprovalRequest.formatTTL(sec)
                if lbl.text != formatted {
                    lbl.text = formatted
                }
                let color = sec <= 120 ? Design.statusBad : Design.ink
                if lbl.textColor != color {
                    lbl.textColor = color
                }
            }
        }
    }

    @objc private func handleFilterChanged() {
        filterMode = FilterMode(rawValue: filterControl.selectedSegmentIndex) ?? .pending
        renderList()
    }

    @objc private func handleManualRefresh() {
        loadRequests()
    }

    private func updateFilterControl() {
        let pendingCount = allRequests.filter { $0.isPending }.count
        let totalCount = allRequests.count
        filterControl.setTitle("Pending (\(pendingCount))", forSegmentAt: 0)
        filterControl.setTitle("All Active (\(totalCount))", forSegmentAt: 1)
    }

    func loadRequests() {
        guard let client = SessionManager.shared.client else { return }
        Task {
            do {
                let list = try await client.listControlGroupRequests(status: "all")
                await MainActor.run {
                    self.allRequests = list
                    self.errorText = nil
                    self.refreshControl.endRefreshing()
                    let pendingCount = list.filter { $0.isPending }.count
                    SessionManager.shared.updatePendingCount(pendingCount)
                    self.updateFilterControl()
                    self.renderList()
                }
            } catch let err as OpenBaoError where err.isAuthFailure {
                await SessionManager.shared.signOut()
            } catch {
                await MainActor.run {
                    self.errorText = error.localizedDescription
                    self.refreshControl.endRefreshing()
                    self.renderList()
                }
            }
        }
    }

    private func renderList() {
        ttlLabels.removeAll()
        for v in listStack.arrangedSubviews {
            listStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }

        if let err = errorText {
            listStack.addArrangedSubview(makeAlertBanner(
                icon: "exclamationmark.triangle.fill",
                text: err,
                bg: Design.statusBadBg,
                fg: Design.statusBad
            ))
        }

        let visible = filterMode == .pending ? allRequests.filter { $0.isPending } : allRequests
        if visible.isEmpty {
            let emptyCard = Design.makeCard()
            let emptyStack = UIStackView()
            emptyStack.translatesAutoresizingMaskIntoConstraints = false
            emptyStack.axis = .vertical
            emptyStack.alignment = .center
            emptyStack.spacing = 10

            let iconWell = Design.makeIconWell(systemName: "checkmark.shield.fill", color: Design.accent, size: 48)
            let headline = UILabel()
            headline.text = filterMode == .pending ? "All Caught Up" : "No Active Requests"
            headline.font = Design.fontCardTitle
            headline.textColor = Design.ink

            let lbl = UILabel()
            lbl.text = filterMode == .pending
                ? "No pending approval requests right now."
                : "No active control-group requests."
            lbl.font = Design.fontBody
            lbl.textColor = Design.muted
            lbl.textAlignment = .center
            lbl.numberOfLines = 0
            lbl.accessibilityIdentifier = "approvals-empty-label"

            emptyStack.addArrangedSubview(iconWell)
            emptyStack.addArrangedSubview(headline)
            emptyStack.addArrangedSubview(lbl)
            emptyCard.addSubview(emptyStack)
            NSLayoutConstraint.activate([
                emptyStack.topAnchor.constraint(equalTo: emptyCard.topAnchor, constant: 28),
                emptyStack.bottomAnchor.constraint(equalTo: emptyCard.bottomAnchor, constant: -28),
                emptyStack.leadingAnchor.constraint(equalTo: emptyCard.leadingAnchor, constant: 20),
                emptyStack.trailingAnchor.constraint(equalTo: emptyCard.trailingAnchor, constant: -20)
            ])
            listStack.addArrangedSubview(emptyCard)
            return
        }

        for req in visible {
            listStack.addArrangedSubview(makeApprovalCard(req))
        }
    }

    private func makeApprovalCard(_ req: ApprovalRequest) -> UIView {
        let card = Design.makeCard()
        if req.isEmergencyGithub {
            card.layer.borderWidth = 1.5
            card.layer.borderColor = Design.statusBad.withAlphaComponent(0.6).cgColor
        } else if highlightedAccessor == req.accessor {
            card.layer.borderWidth = 1.5
            card.layer.borderColor = Design.accent.cgColor
        }
        card.accessibilityIdentifier = "approval-card-\(req.accessor)"

        let stack = UIStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.spacing = 12
        card.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16)
        ])

        // Emergency main bypass alert banner
        if req.isEmergencyGithub {
            stack.addArrangedSubview(
                makeAlertBanner(
                    icon: "exclamationmark.triangle.fill",
                    text: "EMERGENCY MAIN BYPASS — Face ID confirmation required to approve.",
                    bg: Design.statusBad,
                    fg: .white
                )
            )
        }

        // Top row: operation pill + status pill
        let topRow = UIStackView()
        topRow.axis = .horizontal
        topRow.spacing = 8
        topRow.alignment = .center

        let opBadge = PillBadge(text: req.operationUpper, bg: Design.statusInfoBg, fg: Design.statusInfo)
        let statusBadge: PillBadge
        if req.isPending {
            statusBadge = PillBadge(text: "Pending", bg: Design.statusWarnBg, fg: Design.statusWarnText)
        } else if req.isApproved {
            statusBadge = PillBadge(text: "Approved", bg: Design.statusOkBg, fg: Design.statusOk)
        } else {
            statusBadge = PillBadge(text: "Denied", bg: Design.statusBadBg, fg: Design.statusBad)
        }
        topRow.addArrangedSubview(opBadge)
        topRow.addArrangedSubview(UIView())
        topRow.addArrangedSubview(statusBadge)
        stack.addArrangedSubview(topRow)

        // Path headline
        let pathLabel = UILabel()
        pathLabel.text = req.path
        pathLabel.font = Design.fontMonoBold
        pathLabel.textColor = Design.ink
        pathLabel.numberOfLines = 0
        stack.addArrangedSubview(pathLabel)

        stack.addArrangedSubview(Design.makeSeparator())

        // Metadata grid: Requester + TTL
        let metaGrid = UIStackView()
        metaGrid.axis = .horizontal
        metaGrid.distribution = .fillEqually
        metaGrid.spacing = 12

        let reqCol = makeMetaCell(label: "Requester", value: req.requesterLabel)
        let ttlLabel = UILabel()
        ttlLabel.text = ApprovalRequest.formatTTL(req.currentTTLSeconds())
        ttlLabel.font = Design.fontFigure
        ttlLabel.textColor = req.currentTTLSeconds() <= 120 ? Design.statusBad : Design.ink
        ttlLabels[req.accessor] = ttlLabel

        let ttlCol = UIStackView(arrangedSubviews: [makeMutedLabel("Expires in"), ttlLabel])
        ttlCol.axis = .vertical
        ttlCol.spacing = 2
        metaGrid.addArrangedSubview(reqCol)
        metaGrid.addArrangedSubview(ttlCol)
        stack.addArrangedSubview(metaGrid)

        // Copyable Accessor row
        var accCfg = UIButton.Configuration.plain()
        accCfg.contentInsets = NSDirectionalEdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0)
        accCfg.image = UIImage(systemName: "doc.on.doc", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .medium))
        accCfg.imagePadding = 5
        accCfg.baseForegroundColor = Design.muted
        accCfg.title = "Accessor: \(req.accessor)"
        accCfg.titleLineBreakMode = .byTruncatingMiddle
        accCfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var out = incoming
            out.font = Design.fontMonoSmall
            return out
        }
        let accRow = UIButton(configuration: accCfg)
        accRow.contentHorizontalAlignment = .leading
        accRow.addAction(UIAction { _ in
            SessionManager.shared.copySecret(req.accessor, label: "Accessor")
        }, for: .touchUpInside)
        stack.addArrangedSubview(accRow)

        // Verified GitHub Scope plate
        if let gh = req.githubScope {
            var lines: [String] = []
            if let repos = gh.repositories { lines.append("Repositories: \(repos)") }
            if let ids = gh.repositoryIDs { lines.append("Repository IDs: \(ids)") }
            if gh.allReposWarning { lines.append("WARNING: All accessible repositories") }
            if let perms = gh.permissions { lines.append("Permissions: \(perms)") }
            if gh.allPermsWarning { lines.append("WARNING: All app permissions") }
            if let inst = gh.installation { lines.append("Installation: \(inst)") }
            if lines.isEmpty { lines.append("Preset role scope (\(req.path))") }
            stack.addArrangedSubview(makeScopeCard(title: "Verified GitHub Token Scope", lines: lines))
        }

        // Verified Cloudflare Scope plate
        if let cf = req.cloudflareScope {
            var lines: [String] = []
            if let perms = cf.permissions { lines.append("Permissions: \(perms)") }
            if let zones = cf.zones { lines.append("Zones: \(zones)") }
            if cf.allZones { lines.append("WARNING: All zones in account") }
            if let buckets = cf.buckets { lines.append("R2 Buckets: \(buckets)") }
            if let ttl = cf.ttl { lines.append("Token TTL: \(ttl)") }
            if lines.isEmpty { lines.append("Preset role scope (\(req.path))") }
            stack.addArrangedSubview(makeScopeCard(title: "Verified Cloudflare Token Scope", lines: lines))
        }

        // Visually separated untrusted requester note
        if !req.reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let noteBox = UIView()
            noteBox.backgroundColor = Design.fieldBg
            noteBox.layer.cornerRadius = Design.innerRadius
            noteBox.layer.cornerCurve = .continuous

            let noteStack = UIStackView()
            noteStack.translatesAutoresizingMaskIntoConstraints = false
            noteStack.axis = .vertical
            noteStack.spacing = 4

            let header = UILabel()
            header.text = "Requester note (untrusted)"
            header.font = Design.fontCaption
            header.textColor = Design.muted

            let body = UILabel()
            body.text = req.reason
            body.font = Design.fontBody
            body.textColor = Design.ink
            body.numberOfLines = 0

            noteStack.addArrangedSubview(header)
            noteStack.addArrangedSubview(body)
            noteBox.addSubview(noteStack)
            NSLayoutConstraint.activate([
                noteStack.topAnchor.constraint(equalTo: noteBox.topAnchor, constant: 10),
                noteStack.leadingAnchor.constraint(equalTo: noteBox.leadingAnchor, constant: 12),
                noteStack.trailingAnchor.constraint(equalTo: noteBox.trailingAnchor, constant: -12),
                noteStack.bottomAnchor.constraint(equalTo: noteBox.bottomAnchor, constant: -10)
            ])
            stack.addArrangedSubview(noteBox)
        }

        // Authorizations / Denial detail
        if !req.authorizations.isEmpty {
            let names = req.authorizations.map { $0.entityName.isEmpty ? $0.entityID : $0.entityName }.joined(separator: ", ")
            stack.addArrangedSubview(makeMutedLabel("Authorized by: \(names)"))
        }
        if let denial = req.denial {
            let who = denial.entityName.isEmpty ? denial.entityID : denial.entityName
            let msg = denial.reason.isEmpty ? "Denied by \(who)" : "Denied by \(who): \(denial.reason)"
            stack.addArrangedSubview(makeAlertBanner(icon: "xmark.octagon.fill", text: msg, bg: Design.statusBadBg, fg: Design.statusBad))
        }

        // Action row (Approve / Deny)
        if !req.isDenied {
            let isBusy = (busyAccessor == req.accessor)
            let isDenying = (denyingAccessor == req.accessor)

            if isDenying {
                let reasonField = UITextField()
                Design.styleTextField(reasonField, placeholder: "Optional denial reason")
                reasonField.text = denyReasonDraft
                reasonField.returnKeyType = .done
                reasonField.accessibilityIdentifier = "deny-reason-field-\(req.accessor)"
                reasonField.addAction(UIAction { [weak self, weak reasonField] _ in
                    self?.denyReasonDraft = reasonField?.text ?? ""
                }, for: .editingChanged)
                reasonField.addAction(UIAction { [weak reasonField] _ in
                    reasonField?.resignFirstResponder()
                }, for: .editingDidEndOnExit)
                stack.addArrangedSubview(reasonField)

                let row = UIStackView()
                row.axis = .horizontal
                row.distribution = .fillEqually
                row.spacing = 10

                let confirmBtn = Design.makeButton(title: "Confirm Deny", systemImage: "xmark.circle.fill", style: .danger)
                confirmBtn.isEnabled = !isBusy
                confirmBtn.accessibilityIdentifier = "confirm-deny-\(req.accessor)"
                confirmBtn.addAction(UIAction { [weak self] _ in
                    self?.confirmDeny(req)
                }, for: .touchUpInside)

                let cancelBtn = Design.makeButton(title: "Cancel", style: .secondary)
                cancelBtn.isEnabled = !isBusy
                cancelBtn.addAction(UIAction { [weak self] _ in
                    self?.denyingAccessor = nil
                    self?.denyReasonDraft = ""
                    self?.renderList()
                }, for: .touchUpInside)

                row.addArrangedSubview(confirmBtn)
                row.addArrangedSubview(cancelBtn)
                stack.addArrangedSubview(row)
            } else {
                let row = UIStackView()
                row.axis = .horizontal
                row.distribution = .fillEqually
                row.spacing = 10

                if req.isPending {
                    let approveBtn = Design.makeButton(
                        title: isBusy ? "Working…" : "Approve",
                        systemImage: isBusy ? nil : "checkmark",
                        style: .approve
                    )
                    approveBtn.isEnabled = !isBusy
                    approveBtn.accessibilityIdentifier = "approve-button-\(req.accessor)"
                    approveBtn.addAction(UIAction { [weak self] _ in
                        self?.approve(req)
                    }, for: .touchUpInside)
                    row.addArrangedSubview(approveBtn)
                }

                let denyBtn = Design.makeButton(title: "Deny", systemImage: "xmark", style: .dangerTinted)
                denyBtn.isEnabled = !isBusy
                denyBtn.accessibilityIdentifier = "deny-button-\(req.accessor)"
                denyBtn.addAction(UIAction { [weak self] _ in
                    self?.denyingAccessor = req.accessor
                    self?.denyReasonDraft = ""
                    self?.renderList()
                }, for: .touchUpInside)
                row.addArrangedSubview(denyBtn)

                stack.addArrangedSubview(row)
            }
        }

        return card
    }

    private func makeMetaCell(label: String, value: String) -> UIView {
        let s = UIStackView()
        s.axis = .vertical
        s.spacing = 2
        let v = UILabel()
        v.text = value
        v.font = Design.fontControl
        v.textColor = Design.ink
        v.numberOfLines = 2
        s.addArrangedSubview(makeMutedLabel(label))
        s.addArrangedSubview(v)
        return s
    }

    private func makeMutedLabel(_ text: String) -> UILabel {
        let l = UILabel()
        l.text = text
        l.font = Design.fontCaption
        l.textColor = Design.muted
        l.numberOfLines = 0
        return l
    }

    private func makeScopeCard(title: String, lines: [String]) -> UIView {
        let box = UIView()
        box.backgroundColor = Design.statusInfoBg
        box.layer.cornerRadius = Design.innerRadius
        box.layer.cornerCurve = .continuous

        let s = UIStackView()
        s.translatesAutoresizingMaskIntoConstraints = false
        s.axis = .vertical
        s.spacing = 4

        let hdrRow = UIStackView()
        hdrRow.axis = .horizontal
        hdrRow.alignment = .center
        hdrRow.spacing = 6
        let icon = UIImageView(image: UIImage(systemName: "checkmark.seal.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)))
        icon.tintColor = Design.statusInfo
        icon.setContentHuggingPriority(.required, for: .horizontal)
        let hdr = UILabel()
        hdr.text = title
        hdr.font = Design.fontLabelBold
        hdr.textColor = Design.statusInfo
        hdrRow.addArrangedSubview(icon)
        hdrRow.addArrangedSubview(hdr)
        s.addArrangedSubview(hdrRow)

        for line in lines {
            let l = UILabel()
            l.text = line
            l.font = Design.fontMonoSmall
            l.textColor = line.hasPrefix("WARNING:") ? Design.statusBad : Design.ink
            l.numberOfLines = 0
            s.addArrangedSubview(l)
        }
        box.addSubview(s)
        NSLayoutConstraint.activate([
            s.topAnchor.constraint(equalTo: box.topAnchor, constant: 10),
            s.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 12),
            s.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -12),
            s.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -10)
        ])
        return box
    }

    private func makeAlertBanner(icon: String, text: String, bg: UIColor, fg: UIColor) -> UIView {
        let v = UIView()
        v.backgroundColor = bg
        v.layer.cornerRadius = Design.innerRadius
        v.layer.cornerCurve = .continuous

        let row = UIStackView()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = 8

        let iv = UIImageView(image: UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)))
        iv.tintColor = fg
        iv.setContentHuggingPriority(.required, for: .horizontal)

        let l = UILabel()
        l.text = text
        l.font = UIFont.systemFont(ofSize: 13.5, weight: .semibold)
        l.textColor = fg
        l.numberOfLines = 0

        row.addArrangedSubview(iv)
        row.addArrangedSubview(l)
        v.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: v.topAnchor, constant: 11),
            row.bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: -11),
            row.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -12)
        ])
        return v
    }

    private func approve(_ req: ApprovalRequest) {
        guard let client = SessionManager.shared.client else { return }
        busyAccessor = req.accessor
        renderList()

        Task {
            if req.isEmergencyGithub {
                let confirmed = await SessionManager.shared.confirmSensitiveAction(
                    reason: "Confirm EMERGENCY MAIN BYPASS approval for \(req.requesterLabel)"
                )
                if !confirmed {
                    await MainActor.run {
                        self.busyAccessor = nil
                        self.renderList()
                    }
                    return
                }
            }
            do {
                let approved = try await client.authorizeControlGroup(accessor: req.accessor)
                await MainActor.run {
                    self.busyAccessor = nil
                    let haptic = UINotificationFeedbackGenerator()
                    haptic.notificationOccurred(.success)
                    ToastBanner.show(approved ? "Approved \(req.path)" : "Authorization recorded")
                    self.loadRequests()
                }
            } catch {
                await MainActor.run {
                    self.busyAccessor = nil
                    self.errorText = error.localizedDescription
                    ToastBanner.show(error.localizedDescription, isError: true)
                    self.renderList()
                }
            }
        }
    }

    private func confirmDeny(_ req: ApprovalRequest) {
        guard let client = SessionManager.shared.client else { return }
        view.endEditing(true)
        busyAccessor = req.accessor
        let reason = denyReasonDraft
        renderList()

        Task {
            do {
                try await client.denyControlGroup(accessor: req.accessor, reason: reason)
                await MainActor.run {
                    self.busyAccessor = nil
                    self.denyingAccessor = nil
                    self.denyReasonDraft = ""
                    let haptic = UINotificationFeedbackGenerator()
                    haptic.notificationOccurred(.warning)
                    ToastBanner.show("Denied \(req.path)")
                    self.loadRequests()
                }
            } catch {
                await MainActor.run {
                    self.busyAccessor = nil
                    self.errorText = error.localizedDescription
                    ToastBanner.show(error.localizedDescription, isError: true)
                    self.renderList()
                }
            }
        }
    }
}
