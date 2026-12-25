import AuthenticationServices
import CryptoKit
import UIKit

final class SignInViewController: UIViewController, ASWebAuthenticationPresentationContextProviding {
    private let scrollView = UIScrollView()
    private let stack = UIStackView()
    private let serverField = UITextField()
    private let oidcButton = Design.makeButton(title: "Sign in with Google", systemImage: "person.badge.key.fill", style: .primary)
    private let tokenToggleButton = Design.makeButton(title: "Use Token Instead", systemImage: "key.horizontal", style: .secondary)
    private let tokenContainer = UIStackView()
    private let tokenField = UITextField()
    private let tokenSignInButton = Design.makeButton(title: "Sign in with Token", systemImage: "arrow.right.circle.fill", style: .primary)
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
        stack.spacing = 18
        scrollView.addSubview(stack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),

            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 36),
            stack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -20),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -28),
            stack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -40)
        ])

        // Centered native iOS hero header with real app icon
        let heroStack = UIStackView()
        heroStack.axis = .vertical
        heroStack.alignment = .center
        heroStack.spacing = 10

        let iconView = Design.makeAppIconView(size: 80)

        let titleLabel = UILabel()
        titleLabel.text = "OpenBao"
        titleLabel.font = UIFont.systemFont(ofSize: 30, weight: .bold)
        titleLabel.textColor = Design.ink
        titleLabel.textAlignment = .center

        let subtitleLabel = UILabel()
        subtitleLabel.text = "Secrets manager & Control Group approvals"
        subtitleLabel.font = Design.fontBody
        subtitleLabel.textColor = Design.muted
        subtitleLabel.textAlignment = .center
        subtitleLabel.numberOfLines = 0

        heroStack.addArrangedSubview(iconView)
        heroStack.setCustomSpacing(16, after: iconView)
        heroStack.addArrangedSubview(titleLabel)
        heroStack.setCustomSpacing(4, after: titleLabel)
        heroStack.addArrangedSubview(subtitleLabel)
        stack.addArrangedSubview(heroStack)
        stack.setCustomSpacing(24, after: heroStack)

        // Rounded sign-in card
        let formCard = Design.makeCard()
        let formStack = UIStackView()
        formStack.translatesAutoresizingMaskIntoConstraints = false
        formStack.axis = .vertical
        formStack.spacing = 12
        formCard.addSubview(formStack)
        NSLayoutConstraint.activate([
            formStack.topAnchor.constraint(equalTo: formCard.topAnchor, constant: 18),
            formStack.leadingAnchor.constraint(equalTo: formCard.leadingAnchor, constant: 16),
            formStack.trailingAnchor.constraint(equalTo: formCard.trailingAnchor, constant: -16),
            formStack.bottomAnchor.constraint(equalTo: formCard.bottomAnchor, constant: -18)
        ])

        let serverTitle = UILabel()
        serverTitle.text = "Server URL"
        serverTitle.font = Design.fontLabelBold
        serverTitle.textColor = Design.muted

        Design.styleTextField(serverField, placeholder: "https://vault.deyaochen.com", mono: true)
        serverField.text = KeychainStore.shared.serverURLString
        serverField.keyboardType = .URL
        serverField.textContentType = .URL
        serverField.autocapitalizationType = .none
        serverField.autocorrectionType = .no
        serverField.returnKeyType = .done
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
        tokenTitle.font = Design.fontLabelBold
        tokenTitle.textColor = Design.muted

        Design.styleTextField(tokenField, placeholder: "s.xxxxx or hvs.xxxxx", mono: true)
        tokenField.isSecureTextEntry = true
        tokenField.textContentType = .oneTimeCode
        tokenField.autocapitalizationType = .none
        tokenField.autocorrectionType = .no
        tokenField.spellCheckingType = .no
        tokenField.smartQuotesType = .no
        tokenField.smartDashesType = .no
        tokenField.returnKeyType = .go
        tokenField.accessibilityIdentifier = "signin-token-field"

        tokenSignInButton.accessibilityIdentifier = "signin-token-submit"
        tokenSignInButton.addTarget(self, action: #selector(signInWithToken), for: .touchUpInside)

        tokenContainer.addArrangedSubview(Design.makeSeparator())
        tokenContainer.addArrangedSubview(tokenTitle)
        tokenContainer.addArrangedSubview(tokenField)
        tokenContainer.addArrangedSubview(tokenSignInButton)

        statusLabel.font = Design.fontBody
        statusLabel.textColor = Design.statusBad
        statusLabel.numberOfLines = 0
        statusLabel.isHidden = true
        statusLabel.accessibilityIdentifier = "signin-error-label"

        spinner.hidesWhenStopped = true
        spinner.color = Design.accent

        formStack.addArrangedSubview(serverTitle)
        formStack.setCustomSpacing(6, after: serverTitle)
        formStack.addArrangedSubview(serverField)
        formStack.setCustomSpacing(16, after: serverField)
        formStack.addArrangedSubview(oidcButton)
        formStack.addArrangedSubview(tokenToggleButton)
        formStack.addArrangedSubview(tokenContainer)
        formStack.addArrangedSubview(spinner)
        formStack.addArrangedSubview(statusLabel)

        stack.addArrangedSubview(formCard)

        // Security footnote
        let noteRow = UIStackView()
        noteRow.axis = .horizontal
        noteRow.alignment = .top
        noteRow.spacing = 8

        let lockCfg = UIImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        let lockIcon = UIImageView(image: UIImage(systemName: "lock.shield.fill", withConfiguration: lockCfg))
        lockIcon.tintColor = Design.muted
        lockIcon.setContentHuggingPriority(.required, for: .horizontal)

        let note = UILabel()
        note.text = "Tokens are stored device-only in iOS Keychain, renewed automatically, and protected by Face ID."
        note.font = Design.fontCaption
        note.textColor = Design.muted
        note.numberOfLines = 0

        noteRow.addArrangedSubview(lockIcon)
        noteRow.addArrangedSubview(note)
        stack.addArrangedSubview(noteRow)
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
