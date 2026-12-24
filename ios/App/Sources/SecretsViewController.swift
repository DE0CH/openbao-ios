import UIKit

/// Native UIKit KV v2 Secrets Browser & Global Search across paths and custom_metadata descriptions.
final class SecretsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate {
    private let mount: String
    private let prefix: String

    private var availableMounts: [SecretMount] = []
    private var items: [SecretItem] = []
    private var searchIndex: [SecretItem] = []
    private var filteredSearch: [SecretItem] = []
    private var isSearching: Bool = false
    private var isIndexing: Bool = false
    private var errorText: String?

    private let mountBar = UIView()
    private let mountStack = UIStackView()
    private let searchBar = UISearchBar()
    private let statusBar = UILabel()
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let refreshControl = UIRefreshControl()

    init(mount: String = "secret", prefix: String = "") {
        self.mount = mount
        self.prefix = prefix.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = prefix.isEmpty ? "Secrets (\(mount)/)" : prefix.split(separator: "/").last.map(String.init) ?? prefix
        view.backgroundColor = Design.ground

        let addBtn = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(handleAddSecret))
        addBtn.accessibilityIdentifier = "secrets-add-button"
        navigationItem.rightBarButtonItem = addBtn

        setupLayout()
        loadFolder()
        if prefix.isEmpty {
            loadMounts()
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        loadFolder()
    }

    private func setupLayout() {
        let topStack = UIStackView()
        topStack.translatesAutoresizingMaskIntoConstraints = false
        topStack.axis = .vertical
        topStack.spacing = 0
        view.addSubview(topStack)

        // Mount selector bar (root only)
        if prefix.isEmpty {
            mountBar.backgroundColor = Design.panel
            mountStack.translatesAutoresizingMaskIntoConstraints = false
            mountStack.axis = .horizontal
            mountStack.spacing = 6
            mountBar.addSubview(mountStack)
            let r = Design.makeRule()
            mountBar.addSubview(r)
            NSLayoutConstraint.activate([
                mountStack.topAnchor.constraint(equalTo: mountBar.topAnchor, constant: 8),
                mountStack.leadingAnchor.constraint(equalTo: mountBar.safeAreaLayoutGuide.leadingAnchor, constant: 12),
                mountStack.bottomAnchor.constraint(equalTo: mountBar.bottomAnchor, constant: -8),
                r.leadingAnchor.constraint(equalTo: mountBar.leadingAnchor),
                r.trailingAnchor.constraint(equalTo: mountBar.trailingAnchor),
                r.bottomAnchor.constraint(equalTo: mountBar.bottomAnchor),
                r.heightAnchor.constraint(equalToConstant: Design.ruleWidth)
            ])
            mountBar.isHidden = true
            topStack.addArrangedSubview(mountBar)
        } else {
            // Breadcrumb header
            let crumbWrap = UIView()
            crumbWrap.backgroundColor = Design.panel
            let crumbLbl = UILabel()
            crumbLbl.translatesAutoresizingMaskIntoConstraints = false
            crumbLbl.text = "\(mount)/\(prefix)/"
            crumbLbl.font = Design.fontMonoSmall
            crumbLbl.textColor = Design.muted
            crumbWrap.addSubview(crumbLbl)
            let r = Design.makeRule()
            crumbWrap.addSubview(r)
            NSLayoutConstraint.activate([
                crumbLbl.topAnchor.constraint(equalTo: crumbWrap.topAnchor, constant: 8),
                crumbLbl.bottomAnchor.constraint(equalTo: crumbWrap.bottomAnchor, constant: -8),
                crumbLbl.leadingAnchor.constraint(equalTo: crumbWrap.leadingAnchor, constant: 12),
                crumbLbl.trailingAnchor.constraint(equalTo: crumbWrap.trailingAnchor, constant: -12),
                r.leadingAnchor.constraint(equalTo: crumbWrap.leadingAnchor),
                r.trailingAnchor.constraint(equalTo: crumbWrap.trailingAnchor),
                r.bottomAnchor.constraint(equalTo: crumbWrap.bottomAnchor),
                r.heightAnchor.constraint(equalToConstant: Design.ruleWidth)
            ])
            topStack.addArrangedSubview(crumbWrap)
        }

        // Search bar (root allows recursive search across paths & custom_metadata)
        searchBar.delegate = self
        searchBar.placeholder = prefix.isEmpty ? "Search secrets & descriptions…" : "Filter this folder…"
        searchBar.searchBarStyle = .minimal
        searchBar.backgroundColor = Design.panel
        searchBar.tintColor = Design.ink
        searchBar.accessibilityIdentifier = "secrets-search-bar"
        topStack.addArrangedSubview(searchBar)

        let searchRule = Design.makeRule()
        searchRule.heightAnchor.constraint(equalToConstant: Design.ruleWidth).isActive = true
        topStack.addArrangedSubview(searchRule)

        statusBar.font = Design.fontLabel
        statusBar.textColor = Design.muted
        statusBar.backgroundColor = Design.ground
        statusBar.numberOfLines = 0
        statusBar.isHidden = true

        let statusWrap = UIView()
        statusWrap.backgroundColor = Design.ground
        statusBar.translatesAutoresizingMaskIntoConstraints = false
        statusWrap.addSubview(statusBar)
        NSLayoutConstraint.activate([
            statusBar.topAnchor.constraint(equalTo: statusWrap.topAnchor, constant: 6),
            statusBar.bottomAnchor.constraint(equalTo: statusWrap.bottomAnchor, constant: -6),
            statusBar.leadingAnchor.constraint(equalTo: statusWrap.leadingAnchor, constant: 12),
            statusBar.trailingAnchor.constraint(equalTo: statusWrap.trailingAnchor, constant: -12)
        ])
        topStack.addArrangedSubview(statusWrap)

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Design.ground
        tableView.separatorColor = Design.rule
        tableView.separatorInset = .zero
        tableView.dataSource = self
        tableView.delegate = self
        tableView.keyboardDismissMode = .onDrag
        tableView.register(SecretRowCell.self, forCellReuseIdentifier: SecretRowCell.reuseID)
        refreshControl.tintColor = Design.ink
        refreshControl.addTarget(self, action: #selector(handleRefresh), for: .valueChanged)
        tableView.refreshControl = refreshControl
        view.addSubview(tableView)

        NSLayoutConstraint.activate([
            topStack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            topStack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topStack.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            tableView.topAnchor.constraint(equalTo: topStack.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    private func loadMounts() {
        guard let client = SessionManager.shared.client else { return }
        Task {
            if let mounts = try? await client.listKVMounts(), mounts.count > 1 {
                await MainActor.run {
                    self.availableMounts = mounts
                    self.renderMountButtons()
                }
            }
        }
    }

    private func renderMountButtons() {
        for v in mountStack.arrangedSubviews {
            mountStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        mountBar.isHidden = availableMounts.count <= 1
        for m in availableMounts {
            let active = (m.path == mount)
            let btn = UIButton(type: .system)
            btn.setTitle("\(m.path)/", for: .normal)
            btn.titleLabel?.font = Design.fontMonoBold
            btn.backgroundColor = active ? Design.ink : Design.panel
            btn.setTitleColor(active ? Design.onInk : Design.ink, for: .normal)
            btn.layer.borderWidth = Design.ruleWidth
            btn.layer.borderColor = Design.rule.cgColor
            btn.contentEdgeInsets = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
            btn.addAction(UIAction { [weak self] _ in
                guard let self = self, m.path != self.mount else { return }
                let next = SecretsViewController(mount: m.path, prefix: "")
                self.navigationController?.setViewControllers([next], animated: false)
            }, for: .touchUpInside)
            mountStack.addArrangedSubview(btn)
        }
    }

    @objc private func handleRefresh() {
        searchIndex = []
        loadFolder()
    }

    private func loadFolder() {
        guard let client = SessionManager.shared.client else { return }
        Task {
            do {
                var fetched = try await client.listKVKeys(mount: mount, prefix: prefix)
                // Enrich leaf secrets with _description in parallel (metadata-only, zero values read!)
                await withTaskGroup(of: (Int, String?).self) { group in
                    for (idx, item) in fetched.enumerated() where !item.isFolder {
                        group.addTask {
                            let meta = try? await client.fetchKVMetadata(mount: self.mount, path: item.fullPath)
                            return (idx, meta?.entryDescription)
                        }
                    }
                    for await (idx, desc) in group {
                        fetched[idx].descriptionText = desc
                    }
                }
                await MainActor.run {
                    self.items = fetched
                    self.errorText = nil
                    self.statusBar.isHidden = true
                    self.refreshControl.endRefreshing()
                    self.tableView.reloadData()
                }
            } catch let err as OpenBaoError where err.isAuthFailure {
                await SessionManager.shared.signOut()
            } catch {
                await MainActor.run {
                    self.errorText = error.localizedDescription
                    self.statusBar.text = error.localizedDescription
                    self.statusBar.textColor = Design.statusBad
                    self.statusBar.isHidden = false
                    self.refreshControl.endRefreshing()
                }
            }
        }
    }

    private func ensureSearchIndex(query: String) {
        guard prefix.isEmpty, searchIndex.isEmpty, !isIndexing, let client = SessionManager.shared.client else { return }
        isIndexing = true
        statusBar.text = "Indexing \(mount)/ metadata for search…"
        statusBar.textColor = Design.muted
        statusBar.isHidden = false
        Task {
            let indexed = (try? await client.buildSearchIndex(mount: mount)) ?? []
            await MainActor.run {
                self.searchIndex = indexed
                self.isIndexing = false
                self.statusBar.isHidden = true
                if self.isSearching {
                    self.applySearch(query: self.searchBar.text ?? query)
                }
            }
        }
    }

    private func applySearch(query: String) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty {
            isSearching = false
            filteredSearch = []
            statusBar.isHidden = (errorText == nil)
            tableView.reloadData()
            return
        }
        isSearching = true
        let source = (prefix.isEmpty && !searchIndex.isEmpty) ? searchIndex : items
        filteredSearch = source.filter { item in
            if item.fullPath.lowercased().contains(q) { return true }
            if let d = item.descriptionText?.lowercased(), d.contains(q) { return true }
            for (k, v) in item.keyDescriptions {
                if k.lowercased().contains(q) || v.lowercased().contains(q) { return true }
            }
            return false
        }
        if prefix.isEmpty && searchIndex.isEmpty {
            ensureSearchIndex(query: q)
        }
        tableView.reloadData()
    }

    // MARK: - UISearchBarDelegate

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        applySearch(query: searchText)
    }

    func searchBarTextDidBeginEditing(_ searchBar: UISearchBar) {
        if prefix.isEmpty && searchIndex.isEmpty {
            ensureSearchIndex(query: searchBar.text ?? "")
        }
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
    }

    @objc private func handleAddSecret() {
        let defaultPath = prefix.isEmpty ? "open/" : "\(prefix)/"
        let editVC = SecretEditViewController(mount: mount, initialPath: defaultPath, existing: nil) { [weak self] savedPath in
            self?.loadFolder()
            let detail = SecretDetailViewController(mount: self?.mount ?? "secret", path: savedPath)
            self?.navigationController?.pushViewController(detail, animated: true)
        }
        let nav = UINavigationController(rootViewController: editVC)
        Design.styleNavBar(nav.navigationBar)
        present(nav, animated: true)
    }

    // MARK: - UITableViewDataSource / Delegate

    private var activeList: [SecretItem] { isSearching ? filteredSearch : items }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        activeList.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: SecretRowCell.reuseID, for: indexPath) as! SecretRowCell
        let item = activeList[indexPath.row]
        cell.configure(item: item, showFullPath: isSearching)
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = activeList[indexPath.row]
        if item.isFolder {
            let child = SecretsViewController(mount: item.mount, prefix: item.fullPath)
            navigationController?.pushViewController(child, animated: true)
        } else {
            let detail = SecretDetailViewController(mount: item.mount, path: item.fullPath)
            navigationController?.pushViewController(detail, animated: true)
        }
    }
}

private final class SecretRowCell: UITableViewCell {
    static let reuseID = "SecretRowCell"

    private let kindBadge = UILabel()
    private let titleLabel = UILabel()
    private let descLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = Design.panel
        selectedBackgroundView = {
            let v = UIView()
            v.backgroundColor = Design.ground
            return v
        }()

        kindBadge.translatesAutoresizingMaskIntoConstraints = false
        kindBadge.font = UIFont.monospacedSystemFont(ofSize: 11, weight: .bold)
        kindBadge.textAlignment = .center
        kindBadge.layer.borderWidth = 1

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = Design.fontMonoBold
        titleLabel.textColor = Design.ink
        titleLabel.numberOfLines = 2

        descLabel.translatesAutoresizingMaskIntoConstraints = false
        descLabel.font = Design.fontLabel
        descLabel.textColor = Design.muted
        descLabel.numberOfLines = 2

        let textStack = UIStackView(arrangedSubviews: [titleLabel, descLabel])
        textStack.translatesAutoresizingMaskIntoConstraints = false
        textStack.axis = .vertical
        textStack.spacing = 3

        contentView.addSubview(kindBadge)
        contentView.addSubview(textStack)

        NSLayoutConstraint.activate([
            kindBadge.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            kindBadge.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            kindBadge.widthAnchor.constraint(equalToConstant: 36),
            kindBadge.heightAnchor.constraint(equalToConstant: 24),

            textStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            textStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12),
            textStack.leadingAnchor.constraint(equalTo: kindBadge.trailingAnchor, constant: 10),
            textStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    func configure(item: SecretItem, showFullPath: Bool) {
        accessibilityIdentifier = "secret-row-\(item.fullPath)"
        if item.isFolder {
            kindBadge.text = "DIR"
            kindBadge.backgroundColor = Design.ground
            kindBadge.textColor = Design.ink
            kindBadge.layer.borderColor = Design.rule.cgColor
            titleLabel.text = item.name
            descLabel.isHidden = true
            accessoryType = .disclosureIndicator
        } else {
            let isSensitive = item.fullPath.hasPrefix("sensitive/")
            kindBadge.text = isSensitive ? "SEC" : "KEY"
            kindBadge.backgroundColor = isSensitive ? Design.statusWarnBg : Design.statusInfoBg
            kindBadge.textColor = isSensitive ? Design.statusWarnText : Design.statusInfo
            kindBadge.layer.borderColor = (isSensitive ? Design.statusWarn : Design.statusInfo).cgColor
            titleLabel.text = showFullPath ? item.fullPath : item.name
            if let desc = item.descriptionText, !desc.isEmpty {
                descLabel.text = desc
                descLabel.isHidden = false
            } else {
                descLabel.isHidden = true
            }
            accessoryType = .disclosureIndicator
        }
    }
}
