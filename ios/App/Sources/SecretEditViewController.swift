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
        stack.spacing = 12
        scrollView.addSubview(stack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),

            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -12),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -24)
        ])

        // Path & description sheet
        let metaSheet = UIView()
        metaSheet.backgroundColor = Design.panel
        metaSheet.layer.borderWidth = Design.ruleWidth
        metaSheet.layer.borderColor = Design.rule.cgColor
        let ms = UIStackView()
        ms.translatesAutoresizingMaskIntoConstraints = false
        ms.axis = .vertical
        ms.spacing = 8
        metaSheet.addSubview(ms)
        NSLayoutConstraint.activate([
            ms.topAnchor.constraint(equalTo: metaSheet.topAnchor, constant: 12),
            ms.leadingAnchor.constraint(equalTo: metaSheet.leadingAnchor, constant: 12),
            ms.trailingAnchor.constraint(equalTo: metaSheet.trailingAnchor, constant: -12),
            ms.bottomAnchor.constraint(equalTo: metaSheet.bottomAnchor, constant: -12)
        ])

        ms.addArrangedSubview(makeLabel("Path under \(mount)/"))
        styleInput(pathField, placeholder: "open/my-service")
        pathField.text = pathValue
        pathField.isEnabled = isCreating
        pathField.autocapitalizationType = .none
        pathField.autocorrectionType = .no
        pathField.accessibilityIdentifier = "secret-editor-path"
        ms.addArrangedSubview(pathField)

        ms.addArrangedSubview(makeLabel("Description (_description custom metadata)"))
        styleInput(descField, placeholder: "What this service / secret is used for")
        descField.text = entryDescription
        descField.accessibilityIdentifier = "secret-editor-description"
        ms.addArrangedSubview(descField)

        stack.addArrangedSubview(metaSheet)

        fieldsStack.axis = .vertical
        fieldsStack.spacing = 10
        stack.addArrangedSubview(fieldsStack)

        let addFieldBtn = SwissButton(title: "+ Add Field", style: .secondary)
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
            let box = UIView()
            box.backgroundColor = Design.panel
            box.layer.borderWidth = Design.ruleWidth
            box.layer.borderColor = Design.rule.cgColor

            let s = UIStackView()
            s.translatesAutoresizingMaskIntoConstraints = false
            s.axis = .vertical
            s.spacing = 8
            box.addSubview(s)
            NSLayoutConstraint.activate([
                s.topAnchor.constraint(equalTo: box.topAnchor, constant: 12),
                s.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 12),
                s.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -12),
                s.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -12)
            ])

            let hdrRow = UIStackView()
            hdrRow.axis = .horizontal
            let lbl = makeLabel("Field #\(idx + 1)")
            let removeBtn = UIButton(type: .system)
            removeBtn.setTitle("Remove", for: .normal)
            removeBtn.setTitleColor(Design.statusBad, for: .normal)
            removeBtn.titleLabel?.font = Design.fontLabel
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
            styleInput(kField, placeholder: "KEY_NAME")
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
            styleInput(vField, placeholder: "Value")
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
            styleInput(dField, placeholder: "Field description (custom_metadata, optional)")
            dField.text = rows[idx].desc
            dField.addAction(UIAction { [weak self, weak dField] _ in
                guard let self = self, idx < self.rows.count else { return }
                self.rows[idx].desc = dField?.text ?? ""
            }, for: .editingChanged)
            s.addArrangedSubview(dField)

            fieldsStack.addArrangedSubview(box)
        }
    }

    private func makeLabel(_ text: String) -> UILabel {
        let l = UILabel()
        l.text = text
        l.font = Design.fontLabel
        l.textColor = Design.muted
        return l
    }

    private func styleInput(_ tf: UITextField, placeholder: String) {
        tf.translatesAutoresizingMaskIntoConstraints = false
        tf.placeholder = placeholder
        tf.font = Design.fontMono
        tf.textColor = Design.ink
        tf.backgroundColor = Design.ground
        tf.layer.borderWidth = Design.ruleWidth
        tf.layer.borderColor = Design.rule.cgColor
        tf.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 10, height: 44))
        tf.leftViewMode = .always
        tf.heightAnchor.constraint(greaterThanOrEqualToConstant: Design.minTouch).isActive = true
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
