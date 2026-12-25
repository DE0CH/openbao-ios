import UIKit
import WebKit

/// Embedded OpenBao Web UI sharing the native session token via localStorage ("vault-token☃1"),
/// with mobile viewport CSS polish and one-tap quick jumps (Console >_, Policies, Access, Tools).
final class WebVaultViewController: UIViewController, WKNavigationDelegate {
    private var webView: WKWebView!
    private let quickBar = UIView()
    private let progressBar = UIProgressView(progressViewStyle: .bar)
    private var progressObs: NSKeyValueObservation?
    private var pendingPath: String = "/ui/vault/secrets"
    private var hasLoadedOnce = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Web UI"
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = Design.ground

        let backBtn = UIBarButtonItem(image: UIImage(systemName: "chevron.left"), style: .plain, target: self, action: #selector(goBack))
        let reloadBtn = UIBarButtonItem(image: UIImage(systemName: "arrow.clockwise"), style: .plain, target: self, action: #selector(reloadPage))
        reloadBtn.accessibilityIdentifier = "web-reload-button"
        navigationItem.leftBarButtonItem = backBtn
        navigationItem.rightBarButtonItem = reloadBtn

        setupQuickBar()
        setupWebView()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleTokenRenewed),
            name: .openBaoTokenRenewed,
            object: nil
        )
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if !hasLoadedOnce {
            hasLoadedOnce = true
            navigate(toUIPath: pendingPath)
        } else {
            syncTokenIntoRunningWebView()
        }
    }

    private func setupQuickBar() {
        quickBar.translatesAutoresizingMaskIntoConstraints = false
        quickBar.backgroundColor = Design.ground
        view.addSubview(quickBar)

        let stack = UIStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.spacing = 8
        quickBar.addSubview(stack)

        let actions: [(String, String, String, () -> Void)] = [
            ("CLI", "terminal", "web-quick-console", { [weak self] in self?.toggleWebConsole() }),
            ("Policies", "doc.text", "web-quick-policies", { [weak self] in self?.navigate(toUIPath: "/ui/vault/policies/acl") }),
            ("Access", "person.2", "web-quick-access", { [weak self] in self?.navigate(toUIPath: "/ui/vault/access") }),
            ("Tools", "wrench", "web-quick-tools", { [weak self] in self?.navigate(toUIPath: "/ui/vault/tools/wrap") })
        ]
        for (title, icon, id, handler) in actions {
            var cfg = UIButton.Configuration.tinted()
            cfg.cornerStyle = .capsule
            cfg.baseBackgroundColor = Design.accent
            cfg.baseForegroundColor = Design.accent
            cfg.title = title
            cfg.image = UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
            cfg.imagePadding = 4
            cfg.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6)
            cfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var out = incoming
                out.font = UIFont.systemFont(ofSize: 12.5, weight: .semibold)
                return out
            }
            let b = UIButton(configuration: cfg)
            b.accessibilityIdentifier = id
            b.addAction(UIAction { _ in handler() }, for: .touchUpInside)
            stack.addArrangedSubview(b)
        }

        let sep = Design.makeSeparator()
        quickBar.addSubview(sep)

        progressBar.translatesAutoresizingMaskIntoConstraints = false
        progressBar.trackTintColor = .clear
        progressBar.progressTintColor = Design.accent
        progressBar.isHidden = true
        view.addSubview(progressBar)

        NSLayoutConstraint.activate([
            quickBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            quickBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            quickBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            stack.topAnchor.constraint(equalTo: quickBar.topAnchor, constant: 8),
            stack.leadingAnchor.constraint(equalTo: quickBar.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: quickBar.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            stack.bottomAnchor.constraint(equalTo: quickBar.bottomAnchor, constant: -8),
            stack.heightAnchor.constraint(equalToConstant: 34),

            sep.leadingAnchor.constraint(equalTo: quickBar.leadingAnchor),
            sep.trailingAnchor.constraint(equalTo: quickBar.trailingAnchor),
            sep.bottomAnchor.constraint(equalTo: quickBar.bottomAnchor),

            progressBar.topAnchor.constraint(equalTo: quickBar.bottomAnchor),
            progressBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progressBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progressBar.heightAnchor.constraint(equalToConstant: 2)
        ])
    }

    private func setupWebView() {
        let ucc = WKUserContentController()
        // Inject shared OpenBao session into Ember's localStorage before Ember boots!
        ucc.addUserScript(WKUserScript(source: Self.buildTokenSeedScript(), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        // Inject mobile ergonomic CSS tweaks so Ember UI fits iPhone screens cleanly.
        ucc.addUserScript(WKUserScript(source: Self.mobilePolishScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))

        let cfg = WKWebViewConfiguration()
        cfg.userContentController = ucc
        cfg.websiteDataStore = .default()
        cfg.allowsInlineMediaPlayback = true

        webView = WKWebView(frame: .zero, configuration: cfg)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.backgroundColor = Design.ground
        webView.scrollView.backgroundColor = Design.ground
        webView.accessibilityIdentifier = "openbao-webview"
        view.addSubview(webView)

        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: progressBar.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        progressObs = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                let p = Float(wv.estimatedProgress)
                self.progressBar.setProgress(p, animated: true)
                self.progressBar.isHidden = p >= 1.0
            }
        }
    }

    func navigate(toUIPath path: String) {
        pendingPath = path
        guard isViewLoaded, let session = SessionManager.shared.session else { return }
        // Refresh user script with latest token before loading
        webView.configuration.userContentController.removeAllUserScripts()
        webView.configuration.userContentController.addUserScript(
            WKUserScript(source: Self.buildTokenSeedScript(), injectionTime: .atDocumentStart, forMainFrameOnly: true)
        )
        webView.configuration.userContentController.addUserScript(
            WKUserScript(source: Self.mobilePolishScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        )

        let cleanPath = path.hasPrefix("/") ? path : "/\(path)"
        let full = session.serverURL + cleanPath
        if let url = URL(string: full) {
            webView.load(URLRequest(url: url))
        }
    }

    private func toggleWebConsole() {
        // Click OpenBao's >_ console button in the Ember navbar if present
        let js = """
        (function() {
          var btn = document.querySelector('[data-test-console-toggle]') ||
                    document.querySelector('button[aria-label*="console" i]') ||
                    document.querySelector('.console-toggle');
          if (btn) { btn.click(); return true; }
          return false;
        })();
        """
        webView.evaluateJavaScript(js) { [weak self] result, _ in
            if (result as? Bool) != true {
                self?.navigate(toUIPath: "/ui/vault/secrets")
            }
        }
    }

    @objc private func goBack() {
        if webView.canGoBack { webView.goBack() }
    }

    @objc private func reloadPage() {
        syncTokenIntoRunningWebView()
        webView.reload()
    }

    @objc private func handleTokenRenewed() {
        syncTokenIntoRunningWebView()
    }

    private func syncTokenIntoRunningWebView() {
        guard isViewLoaded, webView != nil else { return }
        webView.evaluateJavaScript(Self.buildTokenSeedScript(), completionHandler: nil)
    }

    /// Generates JS that seeds OpenBao Ember UI's `localStorage` (`vault-token☃1`) with our Keychain token.
    /// OpenBao hardcodes single-cluster id `'1'` in `ui/app/routes/vault.js` and `TOKEN_SEPARATOR = '☃'` (`\u2603`).
    private static func buildTokenSeedScript() -> String {
        guard let session = SessionManager.shared.session else { return "" }
        let expMs = Int64((session.estimatedExpiry ?? Date().addingTimeInterval(3600)).timeIntervalSince1970 * 1000)
        let payload: [String: Any] = [
            "userRootNamespace": "",
            "displayName": session.displayName,
            "backend": [
                "type": "token",
                "typeDisplay": "Token",
                "description": "Token authentication.",
                "tokenPath": "id",
                "displayNamePath": "display_name",
                "formAttributes": ["token"]
            ],
            "token": session.token,
            "policies": session.policies,
            "renewable": session.renewable,
            "entity_id": session.entityID,
            "ttl": max(session.remainingSeconds, 60),
            "tokenExpirationEpoch": expMs
        ]
        guard let jsonData = try? JSONSerialization.data(withJSONObject: payload),
              let jsonStr = String(data: jsonData, encoding: .utf8) else {
            return ""
        }
        // Escape safely for JS string literal
        let escaped = jsonStr
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: "\n", with: "\\n")
        return """
        (function() {
          try {
            var key = 'vault-token\\u26031';
            for (var i = localStorage.length - 1; i >= 0; i--) {
              var k = localStorage.key(i);
              if (k && k.indexOf('vault-') === 0 && k !== key) {
                localStorage.removeItem(k);
              }
            }
            localStorage.setItem(key, '\(escaped)');
          } catch (e) {}
        })();
        """
    }

    private static let mobilePolishScript = """
    (function() {
      if (document.getElementById('openbao-ios-mobile-css')) return;
      var style = document.createElement('style');
      style.id = 'openbao-ios-mobile-css';
      style.textContent = `
        html, body { max-width: 100vw !important; overflow-x: hidden !important; -webkit-text-size-adjust: 100% !important; }
        .page-container, .section { padding-left: 12px !important; padding-right: 12px !important; }
        .console-ui-panel { max-height: 55vh !important; }
        pre, code { word-break: break-word !important; white-space: pre-wrap !important; }
        input, textarea, select { font-size: 16px !important; }
      `;
      (document.head || document.documentElement).appendChild(style);
    })();
    """

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        navigationItem.leftBarButtonItem?.isEnabled = webView.canGoBack
    }
}
