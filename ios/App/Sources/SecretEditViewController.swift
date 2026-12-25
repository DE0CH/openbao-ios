import UIKit

/// Native KV v2 Secret + custom_metadata editor.
final class SecretEditViewController: UIViewController {
    private struct FieldRow {
        var key: String
        var value: String
        var desc: String
    }

    private let mount: String
    private let isCreating: Bool
    private let onSaved: (String) -> Void

    private var pathValue: String
    private var entryDescription: String
    private var rows: [FieldRow]

    private let scrollView = UIScrollView()
    private let stack = UIStackView()
    private let pathField = UITextField()
    private let descField = UITextField()
    private let fieldsStack = UIStackView()
    private let errorLabel = UILabel()

    init(mount: String, initialPath: String, existing: SecretDetail?, onSaved: @escaping (String) -> Void) {
        self.mount = mount
        self.isCreating = (existing == nil)
        self.onSaved = onSaved
        self.pathValue = existing?.path ?? initialPath
        self.entryDescription = existing?.metadata.entryDescription ?? ""
        if let existing = existing {
            self.rows = existing.sortedKeys.map { k in
                FieldRow(key: k, value: existing.data[k] ?? "", desc: existing.metadata.customMetadata[k] ?? "")
            }
        } else {
            self.rows = [FieldRow(key: "", value: "", desc: "")]
        }
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = isCreating ? "New Secret" : "Edit Secret"
        view.backgroundColor = Design.ground

        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(handleCancel))
        let saveItem = UIBarButtonItem(barButtonSystemItem: .save, target: self, action: #selector(handleSave))
        saveItem.accessibilityIdentifier = "secret-editor-save"
        navigationItem.rightBarButtonItem = saveItem

        setupLayout()
        renderFieldRows()
    }

    private func setupLayout() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.keyboardDismissMode = .interactive
        view.addSubview(scrollView)

        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.spacing = 14
        scrollView.addSubview(stack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),

            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -28),
            stack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -32)
        ])

        stack.addArrangedSubview(Design.makeSectionHeader("Secret Details"))

        let metaCard = Design.makeCard()
        let ms = UIStackView()
        ms.translatesAutoresizingMaskIntoConstraints = false
        ms.axis = .vertical
        ms.spacing = 10
        metaCard.addSubview(ms)
        NSLayoutConstraint.activate([
            ms.topAnchor.constraint(equalTo: metaCard.topAnchor, constant: 16),
            ms.leadingAnchor.constraint(equalTo: metaCard.leadingAnchor, constant: 16),
            ms.trailingAnchor.constraint(equalTo: metaCard.trailingAnchor, constant: -16),
            ms.bottomAnchor.constraint(equalTo: metaCard.bottomAnchor, constant: -16)
        ])

        ms.addArrangedSubview(makeLabel("Path under \(mount)/"))
        Design.styleTextField(pathField, placeholder: "open/my-service", mono: true)
        pathField.text = pathValue
        pathField.isEnabled = isCreating
        pathField.autocapitalizationType = .none
        pathField.autocorrectionType = .no
        pathField.accessibilityIdentifier = "secret-editor-path"
        ms.addArrangedSubview(pathField)

        ms.addArrangedSubview(makeLabel("Description (_description custom metadata)"))
        Design.styleTextField(descField, placeholder: "What this service / secret is used for")
        descField.text = entryDescription
        descField.accessibilityIdentifier = "secret-editor-description"
        ms.addArrangedSubview(descField)

        stack.addArrangedSubview(metaCard)
        stack.addArrangedSubview(Design.makeSectionHeader("Fields"))

        fieldsStack.axis = .vertical
        fieldsStack.spacing = 12
        stack.addArrangedSubview(fieldsStack)

        let addFieldBtn = Design.makeButton(title: "Add Field", systemImage: "plus.circle.fill", style: .tinted)
        addFieldBtn.accessibilityIdentifier = "secret-editor-add-field"
        addFieldBtn.addTarget(self, action: #selector(handleAddField), for: .touchUpInside)
        stack.addArrangedSubview(addFieldBtn)

        errorLabel.font = Design.fontBody
        errorLabel.textColor = Design.statusBad
        errorLabel.numberOfLines = 0
        errorLabel.isHidden = true
        stack.addArrangedSubview(errorLabel)
    }

    private func renderFieldRows() {
        for v in fieldsStack.arrangedSubviews {
            fieldsStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        for idx in rows.indices {
            let card = Design.makeCard()

            let s = UIStackView()
            s.translatesAutoresizingMaskIntoConstraints = false
            s.axis = .vertical
            s.spacing = 10
            card.addSubview(s)
            NSLayoutConstraint.activate([
                s.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
                s.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
                s.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
                s.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16)
            ])

            let hdrRow = UIStackView()
            hdrRow.axis = .horizontal
            hdrRow.alignment = .center
            let lbl = makeLabel("Field #\(idx + 1)")
            let removeBtn = UIButton(type: .system)
            removeBtn.setTitle("Remove", for: .normal)
            removeBtn.setTitleColor(Design.statusBad, for: .normal)
            removeBtn.titleLabel?.font = Design.fontLabelBold
            removeBtn.isHidden = rows.count <= 1
            removeBtn.addAction(UIAction { [weak self] _ in
                guard let self = self, idx < self.rows.count else { return }
                self.rows.remove(at: idx)
                self.renderFieldRows()
            }, for: .touchUpInside)
            hdrRow.addArrangedSubview(lbl)
            hdrRow.addArrangedSubview(UIView())
            hdrRow.addArrangedSubview(removeBtn)
            s.addArrangedSubview(hdrRow)

            let kField = UITextField()
            Design.styleTextField(kField, placeholder: "KEY_NAME", mono: true)
            kField.text = rows[idx].key
            kField.autocapitalizationType = .none
            kField.autocorrectionType = .no
            kField.accessibilityIdentifier = "secret-editor-key-\(idx)"
            kField.addAction(UIAction { [weak self, weak kField] _ in
                guard let self = self, idx < self.rows.count else { return }
                self.rows[idx].key = kField?.text ?? ""
            }, for: .editingChanged)
            s.addArrangedSubview(kField)

            let vField = UITextField()
            Design.styleTextField(vField, placeholder: "Value", mono: true)
            vField.text = rows[idx].value
            vField.autocapitalizationType = .none
            vField.autocorrectionType = .no
            vField.accessibilityIdentifier = "secret-editor-value-\(idx)"
            vField.addAction(UIAction { [weak self, weak vField] _ in
                guard let self = self, idx < self.rows.count else { return }
                self.rows[idx].value = vField?.text ?? ""
            }, for: .editingChanged)
            s.addArrangedSubview(vField)

            let dField = UITextField()
            Design.styleTextField(dField, placeholder: "Field description (custom_metadata, optional)")
            dField.text = rows[idx].desc
            dField.addAction(UIAction { [weak self, weak dField] _ in
                guard let self = self, idx < self.rows.count else { return }
                self.rows[idx].desc = dField?.text ?? ""
            }, for: .editingChanged)
            s.addArrangedSubview(dField)

            fieldsStack.addArrangedSubview(card)
        }
    }

    private func makeLabel(_ text: String) -> UILabel {
        let l = UILabel()
        l.text = text
        l.font = Design.fontLabelBold
        l.textColor = Design.muted
        return l
    }

    @objc private func handleAddField() {
        rows.append(FieldRow(key: "", value: "", desc: ""))
        renderFieldRows()
    }

    @objc private func handleCancel() {
        dismiss(animated: true)
    }

    @objc private func handleSave() {
        view.endEditing(true)
        errorLabel.isHidden = true
        let cleanPath = (pathField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !cleanPath.isEmpty else {
            errorLabel.text = "Secret path is required."
            errorLabel.isHidden = false
            return
        }
        var dataMap: [String: String] = [:]
        var customMeta: [String: String] = [:]
        let desc = (descField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !desc.isEmpty {
            customMeta["_description"] = desc
        }
        for row in rows {
            let k = row.key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !k.isEmpty else { continue }
            dataMap[k] = row.value
            let kd = row.desc.trimmingCharacters(in: .whitespacesAndNewlines)
            if !kd.isEmpty {
                customMeta[k] = kd
            }
        }
        guard !dataMap.isEmpty else {
            errorLabel.text = "Add at least one non-empty key."
            errorLabel.isHidden = false
            return
        }
        guard let client = SessionManager.shared.client else { return }
        navigationItem.rightBarButtonItem?.isEnabled = false
        Task {
            do {
                try await client.writeKVSecret(
                    mount: mount,
                    path: cleanPath,
                    data: dataMap,
                    customMetadata: customMeta.isEmpty ? nil : customMeta
                )
                await MainActor.run {
                    let haptic = UINotificationFeedbackGenerator()
                    haptic.notificationOccurred(.success)
                    ToastBanner.show("Saved \(mount)/\(cleanPath)")
                    self.dismiss(animated: true) {
                        self.onSaved(cleanPath)
                    }
                }
            } catch {
                await MainActor.run {
                    self.navigationItem.rightBarButtonItem?.isEnabled = true
                    self.errorLabel.text = error.localizedDescription
                    self.errorLabel.isHidden = false
                }
            }
        }
    }
}
