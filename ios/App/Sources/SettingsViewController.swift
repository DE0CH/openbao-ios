import UIKit
import WebKit

/// Settings & Cluster Status: health/seal status, token TTL & manual renewal, Face ID & lock timeout,
/// clipboard auto-clear timeout, APNs push notification registration status, Lock Now, and Sign Out.
final class SettingsViewController: UIViewController {
    private let scrollView = UIScrollView()
    private let refreshControl = UIRefreshControl()
    private let stack = UIStackView()

    private weak var pushStatusLabel: UILabel?
    private var statusTask: Task<Void, Never>?
    private var health: ClusterHealth?
    private var deviceStatus: DeviceRegistryStatus?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Settings"
        navigationItem.largeTitleDisplayMode = .always
        view.backgroundColor = Design.ground
        setupLayout()
        render()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAPNSStatusChanged),
            name: .openBaoAPNSStatusChanged,
            object: nil
        )
    }

    @objc private func handleAPNSStatusChanged() {
        pushStatusLabel?.text = SessionManager.shared.apnsStatusText
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        loadStatus()
    }

    private func setupLayout() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        refreshControl.tintColor = Design.accent
        refreshControl.addTarget(self, action: #selector(handleRefresh), for: .valueChanged)
        scrollView.refreshControl = refreshControl
        view.addSubview(scrollView)

        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.spacing = 12
        scrollView.addSubview(stack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -32),
            stack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -32)
        ])
    }

    @objc private func handleRefresh() {
        loadStatus()
    }

    private func loadStatus() {
        guard statusTask == nil else { return }
        guard let client = SessionManager.shared.client else {
            refreshControl.endRefreshing()
            return
        }
        statusTask = Task { [weak self] in
            async let health = try? client.fetchHealth()
            async let devices = try? client.fetchAPNSDeviceStatus()
            await SessionManager.shared.refreshAndRenewIfNeeded(forceLookup: true)
            let results = await (health, devices)
            guard let self else { return }
            statusTask = nil
            refreshControl.endRefreshing()
            guard client === SessionManager.shared.client else { return }
            (self.health, deviceStatus) = results
            render()
        }
    }

    private func render() {
        for v in stack.arrangedSubviews {
            stack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }

        let session = SessionManager.shared.session
        let store = KeychainStore.shared

        // 1. Session & Cluster
        var sessionRows: [UIView] = [
            makeKVRow(icon: "server.rack", iconColor: Design.statusInfo, label: "Server", value: session?.serverURL ?? store.serverURLString, mono: true),
            makeKVRow(icon: "person.crop.circle.fill", iconColor: Design.accent, label: "Identity", value: session?.displayName ?? "—", mono: false),
            makeKVRow(icon: "shield.lefthalf.filled", iconColor: .systemIndigo, label: "Policies", value: session?.policies.joined(separator: ", ") ?? "—", mono: true),
            makeKVRow(
                icon: "clock.fill",
                iconColor: Design.statusWarn,
                label: "Token TTL",
                value: session.map { ApprovalRequest.formatTTL($0.remainingSeconds) + ($0.renewable ? " · Auto-renewing" : " · Non-renewable") } ?? "—",
                mono: false
            )
        ]
        if let h = health {
            let stateText = h.sealed ? "Sealed" : (h.initialized ? "Unsealed · Ready" : "Uninitialized")
            sessionRows.append(makeKVRow(
                icon: h.sealed ? "lock.fill" : "checkmark.seal.fill",
                iconColor: h.sealed ? Design.statusBad : Design.statusOk,
                label: "Cluster",
                value: "\(stateText) · v\(h.version)",
                mono: false
            ))
        }
        let renewBtn = Design.makeButton(title: "Renew Token Now", systemImage: "arrow.clockwise", style: .tinted)
        renewBtn.accessibilityIdentifier = "settings-renew-button"
        renewBtn.addTarget(self, action: #selector(handleRenew), for: .touchUpInside)

        addGroup(title: "Session & Cluster", rows: sessionRows, footerButton: renewBtn)

        // 2. Security & Privacy
        let bioSwitch = UISwitch()
        bioSwitch.isOn = store.biometricLockEnabled
        bioSwitch.onTintColor = Design.accent
        bioSwitch.accessibilityIdentifier = "settings-biometric-switch"
        bioSwitch.addTarget(self, action: #selector(handleBiometricToggle(_:)), for: .valueChanged)

        let bioRow = UIStackView(arrangedSubviews: [
            Design.makeIconWell(systemName: "faceid", color: Design.accent, size: 30),
            makeBodyLabel("Require Face ID"),
            UIView(),
            bioSwitch
        ])
        bioRow.axis = .horizontal
        bioRow.alignment = .center
        bioRow.spacing = 12

        let graceSeg = makeNativeSegmented(
            options: [("Now", 0), ("30s", 30), ("2m", 120), ("5m", 300)],
            selectedValue: store.lockGraceSeconds
        ) { val in
            KeychainStore.shared.lockGraceSeconds = val
        }
        let graceBlock = makeSegmentedRow(title: "Re-lock after leaving app", control: graceSeg)

        let clipSeg = makeNativeSegmented(
            options: [("30s", 30), ("60s", 60), ("2m", 120), ("Off", 0)],
            selectedValue: store.clipboardClearSeconds
        ) { val in
            KeychainStore.shared.clipboardClearSeconds = val
        }
        let clipBlock = makeSegmentedRow(title: "Auto-clear copied secrets", control: clipSeg)

        let lockNowBtn = Design.makeButton(title: "Lock Now", systemImage: "lock.fill", style: .secondary)
        lockNowBtn.accessibilityIdentifier = "settings-lock-now"
        lockNowBtn.addTarget(self, action: #selector(handleLockNow), for: .touchUpInside)

        addGroup(title: "Security & Privacy", rows: [bioRow, graceBlock, clipBlock], footerButton: lockNowBtn)

        // 3. Push Notifications
        let serverState: String
        let pushOk: Bool
        if let ds = deviceStatus {
            pushOk = ds.apnsEnabled && ds.deviceCount > 0
            serverState = ds.apnsEnabled
                ? "Active · \(ds.deviceCount) device(s) registered"
                : "Server APNs key not configured"
        } else {
            pushOk = false
            serverState = "Server status unavailable"
        }
        let deviceLabel = UILabel()
        deviceLabel.accessibilityIdentifier = "settings-push-status"
        pushStatusLabel = deviceLabel
        let pushNote = makeMutedLabel("Receive instant iOS notifications with Lock Screen Approve & Deny actions whenever an agent requests elevated access.")
        let pushBtn = Design.makeButton(title: "Enable / Re-register Push", systemImage: "bell.badge.fill", style: .tinted)
        pushBtn.accessibilityIdentifier = "settings-push-register"
        pushBtn.addTarget(self, action: #selector(handleRegisterPush), for: .touchUpInside)

        addGroup(
            title: "Approval Push Notifications",
            rows: [
                makeKVRow(icon: "bell.badge.fill", iconColor: pushOk ? Design.statusOk : Design.statusWarn, label: "Status", value: serverState, mono: false),
                makeKVRow(icon: "iphone", iconColor: pushOk ? Design.accent : Design.muted, label: "This Device", value: SessionManager.shared.apnsStatusText, mono: false, valueLabel: deviceLabel),
                pushNote
            ],
            footerButton: pushBtn
        )

        // 4. Sign Out
        let signOutBtn = Design.makeButton(title: "Sign Out", systemImage: "rectangle.portrait.and.arrow.right", style: .dangerTinted)
        signOutBtn.accessibilityIdentifier = "settings-signout-button"
        signOutBtn.addTarget(self, action: #selector(handleSignOut), for: .touchUpInside)
        stack.setCustomSpacing(20, after: stack.arrangedSubviews.last!)
        stack.addArrangedSubview(signOutBtn)
    }

    private func addGroup(title: String, rows: [UIView], footerButton: UIButton? = nil) {
        let hdrWrap = UIView()
        let hdr = Design.makeSectionHeader(title)
        hdrWrap.addSubview(hdr)
        NSLayoutConstraint.activate([
            hdr.topAnchor.constraint(equalTo: hdrWrap.topAnchor, constant: 6),
            hdr.bottomAnchor.constraint(equalTo: hdrWrap.bottomAnchor),
            hdr.leadingAnchor.constraint(equalTo: hdrWrap.leadingAnchor, constant: 12),
            hdr.trailingAnchor.constraint(equalTo: hdrWrap.trailingAnchor, constant: -12)
        ])
        stack.addArrangedSubview(hdrWrap)
        stack.setCustomSpacing(6, after: hdrWrap)

        let card = Design.makeCard()
        let s = UIStackView()
        s.translatesAutoresizingMaskIntoConstraints = false
        s.axis = .vertical
        s.spacing = 12
        card.addSubview(s)
        NSLayoutConstraint.activate([
            s.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            s.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            s.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            s.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14)
        ])

        for (idx, row) in rows.enumerated() {
            s.addArrangedSubview(row)
            if idx < rows.count - 1 || footerButton != nil {
                s.addArrangedSubview(Design.makeSeparator())
            }
        }
        if let btn = footerButton {
            s.addArrangedSubview(btn)
        }
        stack.addArrangedSubview(card)
    }

    private func makeKVRow(icon: String, iconColor: UIColor, label: String, value: String, mono: Bool, valueLabel: UILabel? = nil) -> UIView {
        let outer = UIStackView()
        outer.axis = .horizontal
        outer.alignment = .center
        outer.spacing = 12

        let well = Design.makeIconWell(systemName: icon, color: iconColor, size: 30)

        let textStack = UIStackView()
        textStack.axis = .vertical
        textStack.spacing = 2

        let k = UILabel()
        k.text = label
        k.font = Design.fontCaption
        k.textColor = Design.muted

        let v = valueLabel ?? UILabel()
        v.text = value
        v.font = mono ? Design.fontMono : Design.fontControl
        v.textColor = Design.ink
        v.numberOfLines = 0

        textStack.addArrangedSubview(k)
        textStack.addArrangedSubview(v)

        outer.addArrangedSubview(well)
        outer.addArrangedSubview(textStack)
        return outer
    }

    private func makeSegmentedRow(title: String, control: UISegmentedControl) -> UIView {
        let s = UIStackView()
        s.axis = .vertical
        s.spacing = 8
        let lbl = UILabel()
        lbl.text = title
        lbl.font = Design.fontBody
        lbl.textColor = Design.ink
        s.addArrangedSubview(lbl)
        s.addArrangedSubview(control)
        return s
    }

    private func makeBodyLabel(_ text: String) -> UILabel {
        let l = UILabel()
        l.text = text
        l.font = Design.fontBody
        l.textColor = Design.ink
        return l
    }

    private func makeMutedLabel(_ text: String) -> UILabel {
        let l = UILabel()
        l.text = text
        l.font = Design.fontLabel
        l.textColor = Design.muted
        l.numberOfLines = 0
        return l
    }

    private func makeNativeSegmented(options: [(String, Int)], selectedValue: Int, onChange: @escaping (Int) -> Void) -> UISegmentedControl {
        let seg = UISegmentedControl(items: options.map { $0.0 })
        if let idx = options.firstIndex(where: { $0.1 == selectedValue }) {
            seg.selectedSegmentIndex = idx
        } else {
            seg.selectedSegmentIndex = 0
        }
        seg.addAction(UIAction { [weak seg] _ in
            guard let idx = seg?.selectedSegmentIndex, idx >= 0 && idx < options.count else { return }
            onChange(options[idx].1)
        }, for: .valueChanged)
        return seg
    }

    @objc private func handleBiometricToggle(_ sender: UISwitch) {
        KeychainStore.shared.biometricLockEnabled = sender.isOn
    }

    @objc private func handleRenew() {
        Task {
            do {
                let ttl = try await SessionManager.shared.renewTokenManually()
                await MainActor.run {
                    ToastBanner.show("Token renewed (\(ApprovalRequest.formatTTL(ttl)))")
                    self.render()
                }
            } catch {
                await MainActor.run {
                    ToastBanner.show(error.localizedDescription, isError: true)
                }
            }
        }
    }

    @objc private func handleRegisterPush() {
        SessionManager.shared.requestPushNotifications()
    }

    @objc private func handleLockNow() {
        SessionManager.shared.lockNow()
        if let scene = view.window?.windowScene?.delegate as? SceneDelegate {
            scene.presentLockScreen()
        }
    }

    @objc private func handleSignOut() {
        // Clear WebView localStorage & cookies on sign out
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast) {}
        Task { @MainActor in
            await SessionManager.shared.signOut()
        }
    }
}
