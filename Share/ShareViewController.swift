import UIKit
import SwiftUI
import UniformTypeIdentifiers

/// Paylaş menüsündeki "Ajan": seçilen metni ya da bağlantıyı göreve çevirir.
final class ShareViewController: UIViewController {
    private let draft = ShareDraft()

    override func viewDidLoad() {
        super.viewDidLoad()
        let form = ShareForm(draft: draft) { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
        } onCancel: { [weak self] in
            self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
        }
        let host = UIHostingController(rootView: form)
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
        Task { draft.load(await sharedText()) }
    }

    private func sharedText() async -> String {
        var parts: [String] = []
        for case let item as NSExtensionItem in extensionContext?.inputItems ?? [] {
            var found: [String] = []
            for provider in item.attachments ?? [] {
                if let text = await Self.text(from: provider), !found.contains(text) { found.append(text) }
            }
            // Bağlantı paylaşımında sayfa başlığı burada gelir
            if let title = item.attributedContentText?.string, !title.isEmpty,
               !found.contains(where: { $0.contains(title) }) {
                found.insert(title, at: 0)
            }
            parts += found
        }
        return parts.joined(separator: "\n")
    }

    private static func text(from provider: NSItemProvider) async -> String? {
        guard let type = [UTType.plainText, .url].first(where: { provider.hasItemConformingToTypeIdentifier($0.identifier) })
        else { return nil }
        return await withCheckedContinuation { continuation in
            // Sistem bu bloğu arka planda çağırır; ana iş parçacığına bağlı olmamalı
            provider.loadItem(forTypeIdentifier: type.identifier, options: nil) { @Sendable item, _ in
                let text: String? = switch item {
                case let s as NSString: s as String
                case let a as NSAttributedString: a.string
                case let u as NSURL: (u as URL).isFileURL ? try? String(contentsOf: u as URL, encoding: .utf8) : u.absoluteString
                case let d as NSData: String(data: d as Data, encoding: .utf8)
                default: nil
                }
                continuation.resume(returning: text)
            }
        }
    }
}
