import UIKit

/// Native UIKit Control Group Approvals Inbox matching (and improving on) OpenBao's web Approvals UI:
/// Pending | All Active filter, ticking TTL countdown, Emergency bypass warning, GitHub & Cloudflare
/// verified scope plates, visually separated untrusted requester note, one-tap Approve (Face ID on emergency)
/// and inline Deny with optional reason.
final class ApprovalsViewController: UIViewController {
    private enum FilterMode { case pending, all }

    private var filterMode: FilterMode = .pending
    private var allRequests: [ApprovalRequest] = []
    private var highlightedAccessor: String?
    private var denyingAccessor: String?
    private var denyReasonDraft: String = ""
    private var busyAccessor: String?
    private var errorText: String?

    private let filterBar = UIView()
    private let pendingTabBtn = UIButton(type: .system)
    private let allTabBtn = UIButton(type: .system)
    private let scrollView = UIScrollView()
    private let refreshControl = UIRefreshControl()
    private let listStack = UIStackView()
    private let statusHeader = UILabel()
    private var countdownTimer: Timer?
    private var ttlLabels: [String: UILabel] = [:]

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Approvals"
        view.backgroundColor = Design.ground
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "Refresh",
            style: .plain,
            target: self,
            action: #selector(handleManualRefresh)
        )
        navigationItem.rightBarButtonItem?.accessibilityIdentifier = "approvals-refresh-button"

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
        // Swiss segmented filter bar (flush left, shared 1px rule)
        filterBar.translatesAutoresizingMaskIntoConstraints = false
        filterBar.backgroundColor = Design.panel
        view.addSubview(filterBar)

        let bottomRule = Design.makeRule()
        filterBar.addSubview(bottomRule)

        let segStack = UIStackView(arrangedSubviews: [pendingTabBtn, allTabBtn])
        segStack.translatesAutoresizingMaskIntoConstraints = false
        segStack.axis = .horizontal
        segStack.distribution = .fillEqually
        segStack.spacing = 1
        segStack.backgroundColor = Design.rule
        segStack.layer.borderWidth = Design.ruleWidth
        segStack.layer.borderColor = Design.rule.cgColor
        filterBar.addSubview(segStack)

        pendingTabBtn.titleLabel?.font = Design.fontControl
        pendingTabBtn.accessibilityIdentifier = "approvals-filter-pending"
        pendingTabBtn.addTarget(self, action: #selector(selectPendingFilter), for: .touchUpInside)

        allTabBtn.titleLabel?.font = Design.fontControl
        allTabBtn.accessibilityIdentifier = "approvals-filter-all"
        allTabBtn.addTarget(self, action: #selector(selectAllFilter), for: .touchUpInside)

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        scrollView.keyboardDismissMode = .interactive
        refreshControl.tintColor = Design.ink
        refreshControl.addTarget(self, action: #selector(handleManualRefresh), for: .valueChanged)
        scrollView.refreshControl = refreshControl
        view.addSubview(scrollView)

        listStack.translatesAutoresizingMaskIntoConstraints = false
        listStack.axis = .vertical
        listStack.spacing = 10
        scrollView.addSubview(listStack)

        statusHeader.font = Design.fontLabel
        statusHeader.textColor = Design.muted
        statusHeader.numberOfLines = 0

        NSLayoutConstraint.activate([
            filterBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            filterBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            filterBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            segStack.topAnchor.constraint(equalTo: filterBar.topAnchor, constant: 10),
            segStack.leadingAnchor.constraint(equalTo: filterBar.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            segStack.trailingAnchor.constraint(equalTo: filterBar.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            segStack.bottomAnchor.constraint(equalTo: filterBar.bottomAnchor, constant: -10),
            segStack.heightAnchor.constraint(equalToConstant: Design.minTouch),

            bottomRule.leadingAnchor.constraint(equalTo: filterBar.leadingAnchor),
            bottomRule.trailingAnchor.constraint(equalTo: filterBar.trailingAnchor),
            bottomRule.bottomAnchor.constraint(equalTo: filterBar.bottomAnchor),
            bottomRule.heightAnchor.constraint(equalToConstant: Design.ruleWidth),

            scrollView.topAnchor.constraint(equalTo: filterBar.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            listStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 12),
            listStack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 12),
            listStack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -12),
            listStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24),
            listStack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -24)
        ])

        updateFilterButtons()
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

    @objc private func selectPendingFilter() {
        filterMode = .pending
        updateFilterButtons()
        renderList()
    }

    @objc private func selectAllFilter() {
        filterMode = .all
        updateFilterButtons()
        renderList()
    }

    @objc private func handleManualRefresh() {
        loadRequests()
    }

    private func updateFilterButtons() {
        let pendingCount = allRequests.filter { $0.isPending }.count
        let totalCount = allRequests.count

        pendingTabBtn.setTitle("Pending (\(pendingCount))", for: .normal)
        allTabBtn.setTitle("All Active (\(totalCount))", for: .normal)

        let pActive = (filterMode == .pending)
        pendingTabBtn.backgroundColor = pActive ? Design.ink : Design.panel
        pendingTabBtn.setTitleColor(pActive ? Design.onInk : Design.ink, for: .normal)
        allTabBtn.backgroundColor = !pActive ? Design.ink : Design.panel
        allTabBtn.setTitleColor(!pActive ? Design.onInk : Design.ink, for: .normal)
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
                    self.updateFilterButtons()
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
            listStack.addArrangedSubview(makeBanner(text: err, bg: Design.statusBadBg, border: Design.statusBad, fg: Design.statusBad))
        }

        let visible = filterMode == .pending ? allRequests.filter { $0.isPending } : allRequests
        if visible.isEmpty {
            let empty = UIView()
            empty.backgroundColor = Design.panel
            empty.layer.borderWidth = Design.ruleWidth
            empty.layer.borderColor = Design.rule.cgColor
            let lbl = UILabel()
            lbl.translatesAutoresizingMaskIntoConstraints = false
            lbl.text = filterMode == .pending
                ? "No pending approval requests."
                : "No active control-group requests."
            lbl.font = Design.fontBody
            lbl.textColor = Design.muted
            lbl.numberOfLines = 0
            lbl.accessibilityIdentifier = "approvals-empty-label"
            empty.addSubview(lbl)
            NSLayoutConstraint.activate([
                lbl.topAnchor.constraint(equalTo: empty.topAnchor, constant: 20),
                lbl.bottomAnchor.constraint(equalTo: empty.bottomAnchor, constant: -20),
                lbl.leadingAnchor.constraint(equalTo: empty.leadingAnchor, constant: 16),
                lbl.trailingAnchor.constraint(equalTo: empty.trailingAnchor, constant: -16)
            ])
            listStack.addArrangedSubview(empty)
            return
        }

        for req in visible {
            listStack.addArrangedSubview(makeApprovalCard(req))
        }
    }

    private func makeApprovalCard(_ req: ApprovalRequest) -> UIView {
        let card = UIView()
        card.translatesAutoresizingMaskIntoConstraints = false
        card.backgroundColor = Design.panel
        card.layer.borderWidth = (highlightedAccessor == req.accessor || req.isEmergencyGithub) ? 2.0 : Design.ruleWidth
        card.layer.borderColor = req.isEmergencyGithub
            ? Design.statusBad.cgColor
            : (highlightedAccessor == req.accessor ? Design.ink.cgColor : Design.rule.cgColor)
        card.accessibilityIdentifier = "approval-card-\(req.accessor)"

        let stack = UIStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.spacing = 10
        card.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14)
        ])

        // Emergency main bypass red strip
        if req.isEmergencyGithub {
            stack.addArrangedSubview(
                makeBanner(
                    text: "EMERGENCY MAIN BYPASS — Face ID confirmation required to approve.",
                    bg: Design.statusBad,
                    border: Design.statusBad,
                    fg: .white
                )
            )
        }

        // Top row: operation badge + status badge
        let topRow = UIStackView()
        topRow.axis = .horizontal
        topRow.spacing = 8
        topRow.alignment = .center

        let opBadge = SwissBadge(text: req.operationUpper, bg: Design.statusInfoBg, fg: Design.statusInfo, border: Design.statusInfo)
        let statusBadge: SwissBadge
        if req.isPending {
            statusBadge = SwissBadge(text: "PENDING", bg: Design.statusWarnBg, fg: Design.statusWarnText, border: Design.statusWarn)
        } else if req.isApproved {
            statusBadge = SwissBadge(text: "APPROVED", bg: Design.statusOkBg, fg: Design.statusOk, border: Design.statusOk)
        } else {
            statusBadge = SwissBadge(text: "DENIED", bg: Design.statusBadBg, fg: Design.statusBad, border: Design.statusBad)
        }
        let spacer = UIView()
        topRow.addArrangedSubview(opBadge)
        topRow.addArrangedSubview(spacer)
        topRow.addArrangedSubview(statusBadge)
        stack.addArrangedSubview(topRow)

        // Path headline
        let pathLabel = UILabel()
        pathLabel.text = req.path
        pathLabel.font = Design.fontMonoBold
        pathLabel.textColor = Design.ink
        pathLabel.numberOfLines = 0
        stack.addArrangedSubview(pathLabel)

        // Metadata grid: Requester + TTL + Accessor
        let metaGrid = UIStackView()
        metaGrid.axis = .horizontal
        metaGrid.distribution = .fillEqually
        metaGrid.spacing = 10

        let reqCol = makeMetaCell(label: "Requester", value: req.requesterLabel, mono: false)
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

        // Accessor (tap to copy)
        let accRow = UIButton(type: .system)
        accRow.contentHorizontalAlignment = .left
        accRow.setTitle("Accessor: \(req.accessor)", for: .normal)
        accRow.setTitleColor(Design.muted, for: .normal)
        accRow.titleLabel?.font = Design.fontMonoSmall
        accRow.titleLabel?.lineBreakMode = .byTruncatingMiddle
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
            stack.addArrangedSubview(makeScopePlate(title: "Verified GitHub Token Scope", lines: lines))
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
            stack.addArrangedSubview(makeScopePlate(title: "Verified Cloudflare Token Scope", lines: lines))
        }

        // Visually separated untrusted requester note
        if !req.reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let noteBox = UIView()
            noteBox.backgroundColor = Design.ground
            noteBox.layer.borderWidth = Design.ruleWidth
            noteBox.layer.borderColor = Design.rule.cgColor
            let noteStack = UIStackView()
            noteStack.translatesAutoresizingMaskIntoConstraints = false
            noteStack.axis = .vertical
            noteStack.spacing = 4
            let header = makeMutedLabel("Requester note (untrusted)")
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
                noteStack.leadingAnchor.constraint(equalTo: noteBox.leadingAnchor, constant: 10),
                noteStack.trailingAnchor.constraint(equalTo: noteBox.trailingAnchor, constant: -10),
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
            stack.addArrangedSubview(makeBanner(text: msg, bg: Design.statusBadBg, border: Design.statusBad, fg: Design.statusBad))
        }

        // Action row (Approve / Deny)
        if !req.isDenied {
            let isBusy = (busyAccessor == req.accessor)
            let isDenying = (denyingAccessor == req.accessor)

            if isDenying {
                let reasonField = UITextField()
                reasonField.translatesAutoresizingMaskIntoConstraints = false
                reasonField.placeholder = "Optional denial reason"
                reasonField.text = denyReasonDraft
                reasonField.font = Design.fontBody
                reasonField.textColor = Design.ink
                reasonField.backgroundColor = Design.ground
                reasonField.layer.borderWidth = Design.ruleWidth
                reasonField.layer.borderColor = Design.rule.cgColor
                reasonField.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 10, height: 44))
                reasonField.leftViewMode = .always
                reasonField.returnKeyType = .done
                reasonField.heightAnchor.constraint(equalToConstant: Design.minTouch).isActive = true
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
                row.spacing = 8

                let confirmBtn = SwissButton(title: "Confirm Deny", style: .danger)
                confirmBtn.isEnabled = !isBusy
                confirmBtn.accessibilityIdentifier = "confirm-deny-\(req.accessor)"
                confirmBtn.addAction(UIAction { [weak self] _ in
                    self?.confirmDeny(req)
                }, for: .touchUpInside)

                let cancelBtn = SwissButton(title: "Cancel", style: .secondary)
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
                row.spacing = 8

                if req.isPending {
                    let approveBtn = SwissButton(title: isBusy ? "Working…" : "Approve", style: .approve)
                    approveBtn.isEnabled = !isBusy
                    approveBtn.accessibilityIdentifier = "approve-button-\(req.accessor)"
                    approveBtn.addAction(UIAction { [weak self] _ in
                        self?.approve(req)
                    }, for: .touchUpInside)
                    row.addArrangedSubview(approveBtn)
                }

                let denyBtn = SwissButton(title: "Deny", style: .dangerOutline)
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

    private func makeMetaCell(label: String, value: String, mono: Bool) -> UIView {
        let s = UIStackView()
        s.axis = .vertical
        s.spacing = 2
        let v = UILabel()
        v.text = value
        v.font = mono ? Design.fontMonoBold : Design.fontControl
        v.textColor = Design.ink
        v.numberOfLines = 2
        s.addArrangedSubview(makeMutedLabel(label))
        s.addArrangedSubview(v)
        return s
    }

    private func makeMutedLabel(_ text: String) -> UILabel {
        let l = UILabel()
        l.text = text
        l.font = Design.fontLabel
        l.textColor = Design.muted
        l.numberOfLines = 0
        return l
    }

    private func makeScopePlate(title: String, lines: [String]) -> UIView {
        let box = UIView()
        box.backgroundColor = Design.statusInfoBg
        box.layer.borderWidth = Design.ruleWidth
        box.layer.borderColor = Design.statusInfo.cgColor

        let s = UIStackView()
        s.translatesAutoresizingMaskIntoConstraints = false
        s.axis = .vertical
        s.spacing = 4
        let hdr = UILabel()
        hdr.text = title
        hdr.font = Design.fontLabel
        hdr.textColor = Design.statusInfo
        s.addArrangedSubview(hdr)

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
            s.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 10),
            s.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -10),
            s.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -10)
        ])
        return box
    }

    private func makeBanner(text: String, bg: UIColor, border: UIColor, fg: UIColor) -> UIView {
        let v = UIView()
        v.backgroundColor = bg
        v.layer.borderWidth = Design.ruleWidth
        v.layer.borderColor = border.cgColor
        let l = UILabel()
        l.translatesAutoresizingMaskIntoConstraints = false
        l.text = text
        l.font = Design.fontControl
        l.textColor = fg
        l.numberOfLines = 0
        v.addSubview(l)
        NSLayoutConstraint.activate([
            l.topAnchor.constraint(equalTo: v.topAnchor, constant: 10),
            l.bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: -10),
            l.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 12),
            l.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -12)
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
