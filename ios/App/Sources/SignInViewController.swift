import AuthenticationServices
import CryptoKit
import UIKit

final class SignInViewController: UIViewController, ASWebAuthenticationPresentationContextProviding {
    private let scrollView = UIScrollView()
    private let stack = UIStackView()
    private let serverField = UITextField()
    private let oidcButton = SwissButton(title: "Sign in with Google (OIDC)", style: .primary)
    private let tokenToggleButton = SwissButton(title: "Use Token Instead", style: .secondary)
    private let tokenContainer = UIStackView()
    private let tokenField = UITextField()
    private let tokenSignInButton = SwissButton(title: "Sign in with Token", style: .primary)
    private let statusLabel = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)

    private var authSession: ASWebAuthenticationSession?
    private var activeClientNonce: String = ""

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Design.ground
        setupUI()
    }

    private func setupUI() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.keyboardDismissMode = .interactive
        view.addSubview(scrollView)

        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.spacing = 0
        scrollView.addSubview(stack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),

            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 24),
            stack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -32)
        ])

        // Header sheet
        let headerSheet = makeSheet()
        let mark = UIView()
        mark.translatesAutoresizingMaskIntoConstraints = false
        mark.backgroundColor = Design.ink
        let innerMark = UIView()
        innerMark.translatesAutoresizingMaskIntoConstraints = false
        innerMark.backgroundColor = Design.statusOk
        mark.addSubview(innerMark)

        let titleLabel = UILabel()
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.text = "OpenBao"
        titleLabel.font = Design.fontBig
        titleLabel.textColor = Design.ink

        let subtitleLabel = UILabel()
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel.text = "Secrets manager and Control Group approvals."
        subtitleLabel.font = Design.fontBody
        subtitleLabel.textColor = Design.muted
        subtitleLabel.numberOfLines = 0

        headerSheet.addSubview(mark)
        headerSheet.addSubview(titleLabel)
        headerSheet.addSubview(subtitleLabel)

        NSLayoutConstraint.activate([
            mark.topAnchor.constraint(equalTo: headerSheet.topAnchor, constant: 20),
            mark.leadingAnchor.constraint(equalTo: headerSheet.leadingAnchor, constant: 16),
            mark.widthAnchor.constraint(equalToConstant: 28),
            mark.heightAnchor.constraint(equalToConstant: 28),
            innerMark.centerXAnchor.constraint(equalTo: mark.centerXAnchor),
            innerMark.centerYAnchor.constraint(equalTo: mark.centerYAnchor),
            innerMark.widthAnchor.constraint(equalToConstant: 10),
            innerMark.heightAnchor.constraint(equalToConstant: 10),

            titleLabel.centerYAnchor.constraint(equalTo: mark.centerYAnchor),
            titleLabel.leadingAnchor.constraint(equalTo: mark.trailingAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(equalTo: headerSheet.trailingAnchor, constant: -16),

            subtitleLabel.topAnchor.constraint(equalTo: mark.bottomAnchor, constant: 12),
            subtitleLabel.leadingAnchor.constraint(equalTo: headerSheet.leadingAnchor, constant: 16),
            subtitleLabel.trailingAnchor.constraint(equalTo: headerSheet.trailingAnchor, constant: -16),
            subtitleLabel.bottomAnchor.constraint(equalTo: headerSheet.bottomAnchor, constant: -20)
        ])

        stack.addArrangedSubview(headerSheet)
        stack.setCustomSpacing(12, after: headerSheet)

        // Form sheet
        let formSheet = makeSheet()
        let formStack = UIStackView()
        formStack.translatesAutoresizingMaskIntoConstraints = false
        formStack.axis = .vertical
        formStack.spacing = 12
        formSheet.addSubview(formStack)
        NSLayoutConstraint.activate([
            formStack.topAnchor.constraint(equalTo: formSheet.topAnchor, constant: 16),
            formStack.leadingAnchor.constraint(equalTo: formSheet.leadingAnchor, constant: 16),
            formStack.trailingAnchor.constraint(equalTo: formSheet.trailingAnchor, constant: -16),
            formStack.bottomAnchor.constraint(equalTo: formSheet.bottomAnchor, constant: -16)
        ])

        let serverTitle = UILabel()
        serverTitle.text = "Server URL"
        serverTitle.font = Design.fontLabel
        serverTitle.textColor = Design.muted

        styleField(serverField, placeholder: "https://vault.deyaochen.com")
        serverField.text = KeychainStore.shared.serverURLString
        serverField.keyboardType = .URL
        serverField.textContentType = .URL
        serverField.autocapitalizationType = .none
        serverField.autocorrectionType = .no
        serverField.accessibilityIdentifier = "signin-server-field"

        oidcButton.accessibilityIdentifier = "signin-oidc-button"
        oidcButton.addTarget(self, action: #selector(startOIDCLogin), for: .touchUpInside)

        tokenToggleButton.accessibilityIdentifier = "signin-token-toggle"
        tokenToggleButton.addTarget(self, action: #selector(toggleTokenSection), for: .touchUpInside)

        tokenContainer.axis = .vertical
        tokenContainer.spacing = 10
        tokenContainer.isHidden = true

        let tokenTitle = UILabel()
        tokenTitle.text = "OpenBao Token"
        tokenTitle.font = Design.fontLabel
        tokenTitle.textColor = Design.muted

        styleField(tokenField, placeholder: "s.xxxxx or hvs.xxxxx")
        tokenField.isSecureTextEntry = true
        tokenField.textContentType = .oneTimeCode
        tokenField.autocapitalizationType = .none
        tokenField.autocorrectionType = .no
        tokenField.spellCheckingType = .no
        tokenField.smartQuotesType = .no
        tokenField.smartDashesType = .no
        tokenField.accessibilityIdentifier = "signin-token-field"

        tokenSignInButton.accessibilityIdentifier = "signin-token-submit"
        tokenSignInButton.addTarget(self, action: #selector(signInWithToken), for: .touchUpInside)

        tokenContainer.addArrangedSubview(Design.makeRule())
        tokenContainer.addArrangedSubview(tokenTitle)
        tokenContainer.addArrangedSubview(tokenField)
        tokenContainer.addArrangedSubview(tokenSignInButton)

        statusLabel.font = Design.fontBody
        statusLabel.textColor = Design.statusBad
        statusLabel.numberOfLines = 0
        statusLabel.isHidden = true
        statusLabel.accessibilityIdentifier = "signin-error-label"

        spinner.hidesWhenStopped = true
        spinner.color = Design.ink

        formStack.addArrangedSubview(serverTitle)
        formStack.addArrangedSubview(serverField)
        formStack.addArrangedSubview(oidcButton)
        formStack.addArrangedSubview(tokenToggleButton)
        formStack.addArrangedSubview(tokenContainer)
        formStack.addArrangedSubview(spinner)
        formStack.addArrangedSubview(statusLabel)

        stack.addArrangedSubview(formSheet)

        let note = UILabel()
        note.text = "Tokens are stored device-only in iOS Keychain, renewed automatically, and protected by Face ID."
        note.font = Design.fontLabel
        note.textColor = Design.muted
        note.numberOfLines = 0
        stack.setCustomSpacing(12, after: formSheet)
        stack.addArrangedSubview(note)
    }

    private func makeSheet() -> UIView {
        let v = UIView()
        v.translatesAutoresizingMaskIntoConstraints = false
        v.backgroundColor = Design.panel
        v.layer.borderWidth = Design.ruleWidth
        v.layer.borderColor = Design.rule.cgColor
        return v
    }

    private func styleField(_ tf: UITextField, placeholder: String) {
        tf.translatesAutoresizingMaskIntoConstraints = false
        tf.placeholder = placeholder
        tf.font = Design.fontMono
        tf.textColor = Design.ink
        tf.backgroundColor = Design.ground
        tf.layer.borderWidth = Design.ruleWidth
        tf.layer.borderColor = Design.rule.cgColor
        tf.layer.cornerRadius = 0
        let pad = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 44))
        tf.leftView = pad
        tf.leftViewMode = .always
        tf.clearButtonMode = .whileEditing
        tf.heightAnchor.constraint(greaterThanOrEqualToConstant: Design.minTouch).isActive = true
    }

    private func setBusy(_ busy: Bool) {
        oidcButton.isEnabled = !busy
        tokenToggleButton.isEnabled = !busy
        tokenSignInButton.isEnabled = !busy
        if busy { spinner.startAnimating() } else { spinner.stopAnimating() }
    }

    private func showError(_ msg: String) {
        statusLabel.text = msg
        statusLabel.isHidden = false
    }

    @objc private func toggleTokenSection() {
        tokenContainer.isHidden.toggle()
        if !tokenContainer.isHidden {
            tokenField.becomeFirstResponder()
        }
    }

    @objc private func startOIDCLogin() {
        view.endEditing(true)
        statusLabel.isHidden = true
        let baseURL = (serverField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !baseURL.isEmpty else {
            showError("Enter an OpenBao server URL.")
            return
        }
        KeychainStore.shared.serverURLString = baseURL
        setBusy(true)

        let nonceBytes = (0..<16).map { _ in UInt8.random(in: 0...255) }
        activeClientNonce = nonceBytes.map { String(format: "%02x", $0) }.joined()
        let client = OpenBaoClient(baseURLString: baseURL)

        Task {
            do {
                let authURL = try await client.fetchOIDCAuthURL(clientNonce: activeClientNonce)
                await MainActor.run {
                    self.launchASWebAuth(url: authURL, client: client)
                }
            } catch {
                await MainActor.run {
                    self.setBusy(false)
                    self.showError(error.localizedDescription)
                }
            }
        }
    }

    private func launchASWebAuth(url: URL, client: OpenBaoClient) {
        let session = ASWebAuthenticationSession(url: url, callbackURLScheme: "dev.de0ch.openbao") { [weak self] callbackURL, error in
            guard let self = self else { return }
            Task { @MainActor in
                if let error = error {
                    self.setBusy(false)
                    if (error as? ASWebAuthenticationSessionError)?.code != .canceledLogin {
                        self.showError(error.localizedDescription)
                    }
                    return
                }
                guard let callbackURL = callbackURL,
                      let comps = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false) else {
                    self.setBusy(false)
                    self.showError("Invalid OIDC callback URL.")
                    return
                }
                let items = comps.queryItems ?? []
                let state = items.first(where: { $0.name == "state" })?.value ?? ""
                let code = items.first(where: { $0.name == "code" })?.value ?? ""
                let mount = items.first(where: { $0.name == "path" })?.value ?? "oidc"
                guard !state.isEmpty, !code.isEmpty else {
                    self.setBusy(false)
                    self.showError("OIDC callback missing state or code.")
                    return
                }
                do {
                    let stored = try await client.completeOIDCCallback(
                        mount: mount.isEmpty ? "oidc" : mount,
                        state: state,
                        code: code,
                        clientNonce: self.activeClientNonce
                    )
                    self.setBusy(false)
                    SessionManager.shared.activateSession(stored, persist: true, locked: false)
                } catch {
                    self.setBusy(false)
                    self.showError(error.localizedDescription)
                }
            }
        }
        session.presentationContextProvider = self
        session.prefersEphemeralWebBrowserSession = false
        self.authSession = session
        session.start()
    }

    @objc private func signInWithToken() {
        view.endEditing(true)
        statusLabel.isHidden = true
        let baseURL = (serverField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let rawToken = (tokenField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !baseURL.isEmpty, !rawToken.isEmpty else {
            showError("Enter both server URL and token.")
            return
        }
        KeychainStore.shared.serverURLString = baseURL
        setBusy(true)

        let client = OpenBaoClient(baseURLString: baseURL, token: rawToken)
        Task {
            do {
                let info = try await client.lookupSelf()
                let stored = StoredSession(
                    serverURL: baseURL,
                    token: rawToken,
                    authMethod: "token",
                    displayName: info.displayName,
                    entityID: info.entityID,
                    policies: info.policies,
                    renewable: info.renewable,
                    ttlSeconds: info.ttl,
                    updatedAt: Date()
                )
                await MainActor.run {
                    self.setBusy(false)
                    SessionManager.shared.activateSession(stored, persist: true, locked: false)
                }
            } catch {
                await MainActor.run {
                    self.setBusy(false)
                    self.showError(error.localizedDescription)
                }
            }
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        view.window ?? ASPresentationAnchor()
    }
}
