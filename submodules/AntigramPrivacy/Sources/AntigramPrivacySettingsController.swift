import UIKit
import AsyncDisplayKit
import Display

public final class AntigramPrivacySettingsController: ViewController {
    public var settingsUpdated: (() -> Void)?
    private let fakeNoAccountSwitch = UISwitch()
    private let duressPinField = UITextField()
    private let unlockCodeField = UITextField()
    private let removeDuressPinSwitch = UISwitch()
    private let removeUnlockCodeSwitch = UISwitch()
    private let decoyNamesField = UITextField()
    private let appPasscodeSwitch = UISwitch()
    private let statusLabel = UILabel()

    public init(navigationBarPresentationData: NavigationBarPresentationData) {
        super.init(navigationBarPresentationData: navigationBarPresentationData)
        self.title = "Antigram Privacy"
    }

    required public init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override public func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        self.displayNode.backgroundColor = .systemGroupedBackground
        self.displayNodeDidLoad()

        let state = AntigramPrivacyStore.shared.state()
        if !state.storageAvailable {
            self.statusLabel.text = "Privacy settings are unavailable. Telegram sign-in is still available; check this device's Keychain access before enabling privacy protection."
            self.statusLabel.textColor = .systemRed
        }
        self.fakeNoAccountSwitch.isOn = state.fakeNoAccountEnabled
        self.duressPinField.placeholder = state.hasDuressPin ? "New Duress PIN (optional)" : "Duress PIN"
        self.unlockCodeField.placeholder = state.hasUnlockCode ? "New unlock code (optional)" : "Unlock code"
        self.appPasscodeSwitch.isOn = state.usesAppPasscode
        self.decoyNamesField.placeholder = "Decoy account names, comma separated"
        self.decoyNamesField.text = state.decoyAccountNames.joined(separator: ", ")
        for field in [self.duressPinField, self.unlockCodeField, self.decoyNamesField] {
            field.borderStyle = .roundedRect
            field.autocorrectionType = .no
            field.autocapitalizationType = .none
        }
        self.duressPinField.isSecureTextEntry = true
        self.unlockCodeField.isSecureTextEntry = true

        let fakeLabel = UILabel()
        fakeLabel.text = "Fake NoAccount Screen"
        fakeLabel.font = .systemFont(ofSize: 17.0, weight: .medium)
        let fakeRow = UIStackView(arrangedSubviews: [fakeLabel, self.fakeNoAccountSwitch])
        fakeRow.axis = .horizontal
        fakeRow.alignment = .center
        fakeRow.distribution = .equalSpacing

        let appPasscodeLabel = UILabel()
        appPasscodeLabel.text = "Use Telegram app passcode"
        appPasscodeLabel.font = .systemFont(ofSize: 17.0, weight: .medium)
        let appPasscodeRow = UIStackView(arrangedSubviews: [appPasscodeLabel, self.appPasscodeSwitch])
        appPasscodeRow.axis = .horizontal
        appPasscodeRow.alignment = .center
        appPasscodeRow.distribution = .equalSpacing

        let removeDuressPinLabel = UILabel()
        removeDuressPinLabel.text = "Remove saved Duress PIN"
        removeDuressPinLabel.font = .systemFont(ofSize: 17.0, weight: .medium)
        let removeDuressPinRow = UIStackView(arrangedSubviews: [removeDuressPinLabel, self.removeDuressPinSwitch])
        removeDuressPinRow.axis = .horizontal
        removeDuressPinRow.alignment = .center
        removeDuressPinRow.distribution = .equalSpacing
        removeDuressPinRow.isHidden = !state.hasDuressPin

        let removeUnlockCodeLabel = UILabel()
        removeUnlockCodeLabel.text = "Remove saved unlock code"
        removeUnlockCodeLabel.font = .systemFont(ofSize: 17.0, weight: .medium)
        let removeUnlockCodeRow = UIStackView(arrangedSubviews: [removeUnlockCodeLabel, self.removeUnlockCodeSwitch])
        removeUnlockCodeRow.axis = .horizontal
        removeUnlockCodeRow.alignment = .center
        removeUnlockCodeRow.distribution = .equalSpacing
        removeUnlockCodeRow.isHidden = !state.hasUnlockCode

        let explanation = UILabel()
        explanation.text = "The fake login screen stays local. The unlock code is never sent as a phone number."
        explanation.textColor = .secondaryLabel
        explanation.numberOfLines = 0

        let saveButton = UIButton(type: .system)
        saveButton.setTitle("Save", for: .normal)
        saveButton.titleLabel?.font = .systemFont(ofSize: 17.0, weight: .semibold)
        saveButton.addTarget(self, action: #selector(self.savePressed), for: .touchUpInside)

        self.statusLabel.textColor = .secondaryLabel
        self.statusLabel.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [fakeRow, appPasscodeRow, explanation, self.duressPinField, removeDuressPinRow, self.unlockCodeField, removeUnlockCodeRow, self.decoyNamesField, saveButton, self.statusLabel])
        stack.axis = .vertical
        stack.spacing = 14.0
        stack.translatesAutoresizingMaskIntoConstraints = false
        let nodeView = self.displayNode.view
        nodeView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: nodeView.leadingAnchor, constant: 20.0),
            stack.trailingAnchor.constraint(equalTo: nodeView.trailingAnchor, constant: -20.0),
            stack.topAnchor.constraint(equalTo: nodeView.safeAreaLayoutGuide.topAnchor, constant: 20.0),
            self.duressPinField.heightAnchor.constraint(equalToConstant: 48.0),
            self.unlockCodeField.heightAnchor.constraint(equalToConstant: 48.0),
            self.decoyNamesField.heightAnchor.constraint(equalToConstant: 48.0)
        ])
    }

    @objc private func savePressed() {
        do {
            try AntigramPrivacyStore.shared.updateSettings(
                fakeNoAccountEnabled: self.fakeNoAccountSwitch.isOn,
                duressPin: self.removeDuressPinSwitch.isOn ? nil : self.duressPinField.text,
                unlockCode: self.removeUnlockCodeSwitch.isOn ? nil : self.unlockCodeField.text,
                usesAppPasscode: self.appPasscodeSwitch.isOn,
                decoyAccountNames: (self.decoyNamesField.text ?? "").split(separator: ",").map(String.init),
                replaceDuressPin: self.removeDuressPinSwitch.isOn || !(self.duressPinField.text ?? "").isEmpty,
                replaceUnlockCode: self.removeUnlockCodeSwitch.isOn || !(self.unlockCodeField.text ?? "").isEmpty
            )
            self.duressPinField.text = ""
            self.unlockCodeField.text = ""
            self.removeDuressPinSwitch.isOn = false
            self.removeUnlockCodeSwitch.isOn = false
            self.settingsUpdated?()
            self.statusLabel.text = "Saved. The new codes take effect on the next lock screen."
        } catch {
            if (error as NSError).code == 5 {
                self.statusLabel.text = "Enable the Telegram app passcode before using it to unlock Antigram."
            } else if (error as NSError).code == 2 || (error as NSError).code == 4 {
                self.statusLabel.text = "Keep an unlock code or enabled Telegram app passcode to unlock Antigram."
            } else if (error as NSError).code == 3 {
                self.statusLabel.text = "The Duress PIN and unlock code must be different."
            } else {
                self.statusLabel.text = "Could not save privacy settings. Check the code length and try again."
            }
        }
    }
}
