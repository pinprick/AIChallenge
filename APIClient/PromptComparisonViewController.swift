import SwiftUI
import UIKit

final class PromptInspectorViewController: UIViewController {
    private let renderedTextView = UITextView()
    private let metaLabel = UILabel()
    private let contentModeControl = UISegmentedControl(items: ["Rendered", "Raw JSON"])

    var snapshot: PromptSnapshot {
        didSet { reload() }
    }

    init(snapshot: PromptSnapshot) {
        self.snapshot = snapshot
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        metaLabel.font = .preferredFont(forTextStyle: .footnote)
        metaLabel.textColor = .secondaryLabel
        metaLabel.numberOfLines = 0

        contentModeControl.selectedSegmentIndex = 0
        contentModeControl.addTarget(self, action: #selector(reload), for: .valueChanged)

        renderedTextView.font = UIFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        renderedTextView.isEditable = false
        renderedTextView.isSelectable = true

        let stack = UIStackView(arrangedSubviews: [metaLabel, contentModeControl, renderedTextView])
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -12)
        ])

        navigationItem.rightBarButtonItems = [
            UIBarButtonItem(title: "Share", style: .plain, target: self, action: #selector(shareTapped)),
            UIBarButtonItem(title: "Copy", style: .plain, target: self, action: #selector(copyTapped))
        ]

        reload()
    }

    @objc private func reload() {
        metaLabel.text = "model: \(snapshot.model) | mode: \(snapshot.mode.rawValue) | keepLastN: \(snapshot.stats.keepLastN) | chunkSize: \(snapshot.stats.chunkSize) | summaries: \(snapshot.stats.summaryBlocksCount) | payload messages: \(snapshot.stats.messagesCount) | input tokens: \(snapshot.stats.estimatedInputTokens.map(String.init) ?? "unknown")"
        renderedTextView.text = contentModeControl.selectedSegmentIndex == 0 ? snapshot.renderedText : snapshot.rawJSON
    }

    @objc private func copyTapped() {
        UIPasteboard.general.string = contentModeControl.selectedSegmentIndex == 0 ? snapshot.renderedText : snapshot.rawJSON
    }

    @objc private func shareTapped() {
        let text = contentModeControl.selectedSegmentIndex == 0 ? snapshot.renderedText : snapshot.rawJSON
        let controller = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        present(controller, animated: true)
    }
}

final class PromptComparisonViewController: UIViewController {
    private let modeControl = UISegmentedControl(items: ["Full", "Compressed"])
    private let fullSnapshot: PromptSnapshot
    private let compressedSnapshot: PromptSnapshot
    private let inspector: PromptInspectorViewController

    init(fullSnapshot: PromptSnapshot, compressedSnapshot: PromptSnapshot) {
        self.fullSnapshot = fullSnapshot
        self.compressedSnapshot = compressedSnapshot
        self.inspector = PromptInspectorViewController(snapshot: fullSnapshot)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        title = "Prompt Comparison"

        modeControl.selectedSegmentIndex = 0
        modeControl.addTarget(self, action: #selector(modeChanged), for: .valueChanged)
        modeControl.translatesAutoresizingMaskIntoConstraints = false

        addChild(inspector)
        inspector.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(modeControl)
        view.addSubview(inspector.view)
        inspector.didMove(toParent: self)

        NSLayoutConstraint.activate([
            modeControl.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            modeControl.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            modeControl.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),

            inspector.view.topAnchor.constraint(equalTo: modeControl.bottomAnchor, constant: 12),
            inspector.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            inspector.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            inspector.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    @objc private func modeChanged() {
        inspector.snapshot = modeControl.selectedSegmentIndex == 0 ? fullSnapshot : compressedSnapshot
    }
}

struct PromptComparisonScreen: UIViewControllerRepresentable {
    let fullSnapshot: PromptSnapshot
    let compressedSnapshot: PromptSnapshot
    let chatId: UUID
    let requestId: UUID

    func makeUIViewController(context: Context) -> UINavigationController {
        print("🧠 Inspect Prompt chatId=\(chatId.uuidString) requestId=\(requestId.uuidString) full_messages=\(fullSnapshot.stats.messagesCount) full_tokens=\(fullSnapshot.stats.estimatedInputTokens.map(String.init) ?? "unknown") compressed_summaries=\(compressedSnapshot.stats.summaryBlocksCount) compressed_messages=\(compressedSnapshot.stats.messagesCount) compressed_tokens=\(compressedSnapshot.stats.estimatedInputTokens.map(String.init) ?? "unknown")")
        let controller = PromptComparisonViewController(fullSnapshot: fullSnapshot, compressedSnapshot: compressedSnapshot)
        return UINavigationController(rootViewController: controller)
    }

    func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {}
}
