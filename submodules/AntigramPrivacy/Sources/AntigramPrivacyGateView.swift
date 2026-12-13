import UIKit

public final class AntigramPrivacyGateView: UIView {
    public var unlocked: ((AntigramPrivacyUnlockResult) -> Void)?

    private let codeField = UITextField()
    private let errorLabel = UILabel()
    private let inputStack = UIStackView()
    private var decoyView: UIView?

    public init(state: AntigramPrivacyState) {
        super.init(frame: .zero)
        self.backgroundColor = .systemBackground
        self.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.accessibilityIdentifier = "AntigramPrivacyGate"

        let title = UILabel()
        title.text = "Unlock Antigram"
        title.font = .systemFont(ofSize: 32.0, weight: .bold)
        title.textAlignment = .center

        let subtitle = UILabel()
        subtitle.text = "Enter your local unlock code to continue. Telegram sign-in comes next."
        subtitle.textColor = .secondaryLabel
        subtitle.numberOfLines = 0
        subtitle.textAlignment = .center

        self.codeField.placeholder = "Unlock code"
        self.codeField.borderStyle = .roundedRect
        self.codeField.keyboardType = .asciiCapable
        self.codeField.returnKeyType = .done
        self.codeField.isSecureTextEntry = true
        self.codeField.autocorrectionType = .no
        self.codeField.autocapitalizationType = .none
        self.codeField.accessibilityIdentifier = "AntigramPrivacyUnlockCodeField"
        self.codeField.delegate = self

        let continueButton = UIButton(type: .system)
        continueButton.setTitle("Continue", for: .normal)
        continueButton.titleLabel?.font = .systemFont(ofSize: 17.0, weight: .semibold)
        continueButton.addTarget(self, action: #selector(self.continuePressed), for: .touchUpInside)
        continueButton.accessibilityIdentifier = "AntigramPrivacyContinue"

        self.errorLabel.text = ""
        self.errorLabel.textColor = .systemRed
        self.errorLabel.textAlignment = .center
        self.errorLabel.numberOfLines = 0

        let stack = self.inputStack
        for view in [title, subtitle, self.codeField, continueButton, self.errorLabel] {
            stack.addArrangedSubview(view)
        }
        stack.axis = .vertical
        stack.spacing = 16.0
        stack.alignment = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        self.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: 28.0),
            stack.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -28.0),
            stack.centerYAnchor.constraint(equalTo: self.centerYAnchor),
            self.codeField.heightAnchor.constraint(equalToConstant: 48.0)
        ])
        _ = state
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func clearInput() {
        self.codeField.text = ""
        self.codeField.resignFirstResponder()
    }

    public func focusInput() {
        guard !self.inputStack.isHidden else { return }
        self.codeField.becomeFirstResponder()
    }

    public func showDecoy() {
        self.codeField.resignFirstResponder()
        self.inputStack.isHidden = true
        let decoy = UIView()
        decoy.backgroundColor = .systemGroupedBackground
        decoy.layer.cornerRadius = 12.0
        let label = UILabel()
        let names = AntigramPrivacyStore.shared.state().decoyAccountNames
        label.text = names.isEmpty ? "No accounts" : names.joined(separator: "\n")
        label.textColor = .secondaryLabel
        label.textAlignment = .center
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        decoy.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: decoy.leadingAnchor, constant: 20.0),
            label.trailingAnchor.constraint(equalTo: decoy.trailingAnchor, constant: -20.0),
            label.topAnchor.constraint(equalTo: decoy.topAnchor, constant: 20.0),
            label.bottomAnchor.constraint(equalTo: decoy.bottomAnchor, constant: -20.0)
        ])
        self.addSubview(decoy)
        decoy.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            decoy.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: 28.0),
            decoy.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -28.0),
            decoy.centerYAnchor.constraint(equalTo: self.centerYAnchor)
        ])
        self.decoyView = decoy
        self.errorLabel.text = ""
    }

    @objc private func continuePressed() {
        let code = self.codeField.text ?? ""
        switch AntigramPrivacyStore.shared.verify(code) {
        case .real:
            self.unlocked?(.real)
        case .decoy:
            self.codeField.text = ""
            self.errorLabel.text = ""
            self.showDecoy()
            self.unlocked?(.decoy)
        case .rejected:
            self.errorLabel.text = "Incorrect unlock code. Please try again."
            self.codeField.text = ""
            self.codeField.becomeFirstResponder()
        }
    }
}

extension AntigramPrivacyGateView: UITextFieldDelegate {
    public func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        self.continuePressed()
        return false
    }
}
