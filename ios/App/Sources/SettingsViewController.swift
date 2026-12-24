import UIKit
import WebKit

/// Settings & Cluster Status: health/seal status, token TTL & manual renewal, Face ID & lock timeout,
/// clipboard auto-clear timeout, APNs push notification registration status, Lock Now, and Sign Out.
final class SettingsViewController: UIViewController {
    private let scrollView = UIScrollView()
    private let refreshControl = UIRefreshControl()
    private let stack = UIStackView()

    private var health: ClusterHealth?
    private var deviceStatus: DeviceRegistryStatus?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Settings"
        view.backgroundColor = Design.ground
        setupLayout()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        loadStatus()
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
        stack.spacing = 12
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

    @objc private func handleRefresh() {
        loadStatus()
    }

    private func loadStatus() {
        guard let client = SessionManager.shared.client else {
            render()
            return
        }
        Task {
            await SessionManager.shared.refreshAndRenewIfNeeded(forceLookup: true)
            async let h = try? client.fetchHealth()
            async let d = try? client.fetchAPNSDeviceStatus()
            let (healthRes, devRes) = await (h, d)
            await MainActor.run {
                self.health = healthRes
                self.deviceStatus = devRes
                self.refreshControl.endRefreshing()
                self.render()
            }
        }
    }

    private func render() {
        for v in stack.arrangedSubviews {
            stack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }

        let session = SessionManager.shared.session
        let store = KeychainStore.shared

        // 1. Cluster & Session sheet
        var sessionRows: [UIView] = [
            makeKVRow(label: "Server", value: session?.serverURL ?? store.serverURLString, mono: true),
            makeKVRow(label: "Identity", value: session?.displayName ?? "—", mono: false),
            makeKVRow(label: "Policies", value: session?.policies.joined(separator: ", ") ?? "—", mono: true),
            makeKVRow(
                label: "Token TTL",
                value: session.map { ApprovalRequest.formatTTL($0.remainingSeconds) + ($0.renewable ? " (auto-renewing)" : " (non-renewable)") } ?? "—",
                mono: false
            )
        ]
        if let h = health {
            let stateText = h.sealed ? "Sealed" : (h.initialized ? "Unsealed · Ready" : "Uninitialized")
            sessionRows.append(makeKVRow(label: "Cluster", value: "\(stateText) · v\(h.version)", mono: false))
        }
        let renewBtn = SwissButton(title: "Renew Token Now", style: .secondary)
        renewBtn.accessibilityIdentifier = "settings-renew-button"
        renewBtn.addTarget(self, action: #selector(handleRenew), for: .touchUpInside)
        sessionRows.append(renewBtn)
        stack.addArrangedSubview(makeSection(title: "Session & Cluster", content: sessionRows))

        // 2. Security (Face ID + Lock Timeout + Clipboard Clear)
        let bioSwitch = UISwitch()
        bioSwitch.isOn = store.biometricLockEnabled
        bioSwitch.onTintColor = Design.ink
        bioSwitch.accessibilityIdentifier = "settings-biometric-switch"
        bioSwitch.addTarget(self, action: #selector(handleBiometricToggle(_:)), for: .valueChanged)

        let bioRow = UIStackView(arrangedSubviews: [makeBodyLabel("Require Face ID / Touch ID"), UIView(), bioSwitch])
        bioRow.axis = .horizontal
        bioRow.alignment = .center

        let graceSeg = makeSwissSegmented(
            options: [("Now", 0), ("30s", 30), ("2m", 120), ("5m", 300)],
            selectedValue: store.lockGraceSeconds
        ) { val in
            KeychainStore.shared.lockGraceSeconds = val
        }

        let clipSeg = makeSwissSegmented(
            options: [("30s", 30), ("60s", 60), ("2m", 120), ("Off", 0)],
            selectedValue: store.clipboardClearSeconds
        ) { val in
            KeychainStore.shared.clipboardClearSeconds = val
        }

        let lockNowBtn = SwissButton(title: "Lock Now", style: .secondary)
        lockNowBtn.accessibilityIdentifier = "settings-lock-now"
        lockNowBtn.addTarget(self, action: #selector(handleLockNow), for: .touchUpInside)

        stack.addArrangedSubview(makeSection(title: "Security & Privacy", content: [
            bioRow,
            makeMutedLabel("Re-lock after leaving app"),
            graceSeg,
            makeMutedLabel("Auto-clear copied secrets from clipboard"),
            clipSeg,
            lockNowBtn
        ]))

        // 3. Push Notifications (APNs for Control Group Approvals)
        let serverState: String
        if let ds = deviceStatus {
            serverState = ds.apnsEnabled
                ? "Active · \(ds.deviceCount) device(s) registered"
                : "Server APNs key not yet configured"
        } else {
            serverState = SessionManager.shared.apnsStatusText
        }
        let pushBtn = SwissButton(title: "Enable / Re-register Push Notifications", style: .secondary)
        pushBtn.accessibilityIdentifier = "settings-push-register"
        pushBtn.addTarget(self, action: #selector(handleRegisterPush), for: .touchUpInside)

        stack.addArrangedSubview(makeSection(title: "Approval Push Notifications", content: [
            makeKVRow(label: "Status", value: serverState, mono: false),
            makeMutedLabel("Receive instant iOS notifications with quick Approve / Deny actions whenever an agent requests a sensitive secret, GitHub token, or Cloudflare token."),
            pushBtn
        ]))

        // 4. Sign Out
        let signOutBtn = SwissButton(title: "Sign Out", style: .danger)
        signOutBtn.accessibilityIdentifier = "settings-signout-button"
        signOutBtn.addTarget(self, action: #selector(handleSignOut), for: .touchUpInside)
        stack.addArrangedSubview(signOutBtn)
    }

    private func makeSection(title: String, content: [UIView]) -> UIView {
        let box = UIView()
        box.backgroundColor = Design.panel
        box.layer.borderWidth = Design.ruleWidth
        box.layer.borderColor = Design.rule.cgColor

        let s = UIStackView()
        s.translatesAutoresizingMaskIntoConstraints = false
        s.axis = .vertical
        s.spacing = 10
        box.addSubview(s)
        NSLayoutConstraint.activate([
            s.topAnchor.constraint(equalTo: box.topAnchor, constant: 14),
            s.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 14),
            s.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -14),
            s.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -14)
        ])

        let hdr = UILabel()
        hdr.text = title
        hdr.font = Design.fontHeadline
        hdr.textColor = Design.ink
        s.addArrangedSubview(hdr)

        let rule = Design.makeRule()
        rule.heightAnchor.constraint(equalToConstant: Design.ruleWidth).isActive = true
        s.addArrangedSubview(rule)

        for v in content {
            s.addArrangedSubview(v)
        }
        return box
    }

    private func makeKVRow(label: String, value: String, mono: Bool) -> UIView {
        let s = UIStackView()
        s.axis = .vertical
        s.spacing = 2
        let v = UILabel()
        v.text = value
        v.font = mono ? Design.fontMono : Design.fontControl
        v.textColor = Design.ink
        v.numberOfLines = 0
        s.addArrangedSubview(makeMutedLabel(label))
        s.addArrangedSubview(v)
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

    private func makeSwissSegmented(options: [(String, Int)], selectedValue: Int, onChange: @escaping (Int) -> Void) -> UIView {
        let row = UIStackView()
        row.axis = .horizontal
        row.distribution = .fillEqually
        row.spacing = 1
        row.backgroundColor = Design.rule
        row.layer.borderWidth = Design.ruleWidth
        row.layer.borderColor = Design.rule.cgColor
        row.heightAnchor.constraint(equalToConstant: Design.minTouch).isActive = true

        for (title, val) in options {
            let active = (val == selectedValue)
            let b = UIButton(type: .system)
            b.setTitle(title, for: .normal)
            b.titleLabel?.font = Design.fontControl
            b.backgroundColor = active ? Design.ink : Design.panel
            b.setTitleColor(active ? Design.onInk : Design.ink, for: .normal)
            b.addAction(UIAction { [weak self] _ in
                onChange(val)
                self?.render()
            }, for: .touchUpInside)
            row.addArrangedSubview(b)
        }
        return row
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
        Task {
            await SessionManager.shared.syncAPNSDeviceIfPossible()
            await MainActor.run {
                ToastBanner.show("Push notification sync requested")
                self.loadStatus()
            }
        }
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
