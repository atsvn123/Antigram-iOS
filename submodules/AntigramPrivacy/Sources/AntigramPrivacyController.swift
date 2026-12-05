import UIKit
import AsyncDisplayKit
import Display

public final class AntigramPrivacyController: ViewController {
    public var completed: (() -> Void)?

    private let gateView: AntigramPrivacyGateView

    public init() {
        self.gateView = AntigramPrivacyGateView(state: AntigramPrivacyStore.shared.state())
        super.init(navigationBarPresentationData: nil)
        self.displayNavigationBar = false
        self.supportedOrientations = ViewControllerSupportedOrientations(regularSize: .all, compactSize: .allButUpsideDown)
    }

    required public init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override public func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        self.displayNode.backgroundColor = .systemBackground
        self.displayNodeDidLoad()
        self.gateView.translatesAutoresizingMaskIntoConstraints = false
        let nodeView = self.displayNode.view
        nodeView.addSubview(self.gateView)
        NSLayoutConstraint.activate([
            self.gateView.leadingAnchor.constraint(equalTo: nodeView.leadingAnchor),
            self.gateView.trailingAnchor.constraint(equalTo: nodeView.trailingAnchor),
            self.gateView.topAnchor.constraint(equalTo: nodeView.topAnchor),
            self.gateView.bottomAnchor.constraint(equalTo: nodeView.bottomAnchor)
        ])
        self.gateView.unlocked = { [weak self] result in
            guard let self else { return }
            switch result {
            case .real:
                self.completed?()
            case .decoy:
                break
            case .rejected:
                break
            }
        }
    }

    override public func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        self.gateView.focusInput()
    }

    public func clearInput() {
        self.gateView.clearInput()
    }
}
