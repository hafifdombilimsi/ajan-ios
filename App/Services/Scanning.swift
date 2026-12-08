import SwiftUI
import UIKit
import VisionKit
import Vision

/// VisionKit belge tarayıcı: kenarları bulur, kırpar, düzeltir.
struct DocumentScanner: UIViewControllerRepresentable {
    static var isSupported: Bool { VNDocumentCameraViewController.isSupported }

    let onFinish: ([UIImage]) -> Void
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let vc = VNDocumentCameraViewController()
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish, onCancel: onCancel) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onFinish: ([UIImage]) -> Void
        let onCancel: () -> Void

        init(onFinish: @escaping ([UIImage]) -> Void, onCancel: @escaping () -> Void) {
            self.onFinish = onFinish
            self.onCancel = onCancel
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController,
                                          didFinishWith scan: VNDocumentCameraScan) {
            onFinish((0..<scan.pageCount).map { scan.imageOfPage(at: $0) })
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            onCancel()
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            onCancel()
        }
    }
}

/// Vision ile el yazısı / basılı metin tanıma (Türkçe öncelikli).
enum TextRecognizer {
    static func recognize(_ image: UIImage, customWords: [String]) async -> String {
        guard let cg = image.cgImage else { return "" }
        return await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { request, _ in
                let lines = (request.results as? [VNRecognizedTextObservation] ?? [])
                    .sorted { a, b in
                        // Önce sütun (soldan sağa), sonra yukarıdan aşağı
                        let ax = (a.boundingBox.minX * 4).rounded(.down), bx = (b.boundingBox.minX * 4).rounded(.down)
                        return ax == bx ? a.boundingBox.maxY > b.boundingBox.maxY : ax < bx
                    }
                    .compactMap { $0.topCandidates(1).first?.string }
                continuation.resume(returning: lines.joined(separator: "\n"))
            }
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["tr-TR", "en-US"]
            request.usesLanguageCorrection = true
            request.customWords = customWords
            let handler = VNImageRequestHandler(cgImage: cg, orientation: .up)
            DispatchQueue.global(qos: .userInitiated).async {
                do { try handler.perform([request]) } catch { continuation.resume(returning: "") }
            }
        }
    }

    /// OCR satırlarını görev adayına çevirir: tik/çizgi işaretlerini temizler, kısa gürültüyü atar.
    static func candidates(from text: String) -> [String] {
        text.split(whereSeparator: \.isNewline)
            .map { line in
                var s = String(line).trimmingCharacters(in: .whitespaces)
                while let f = s.first, "✓✔√-–•*□☐☑>→".contains(f) || f == "V" && s.dropFirst().first == " " {
                    s.removeFirst()
                    s = s.trimmingCharacters(in: .whitespaces)
                }
                return s
            }
            .filter { $0.count >= 3 && $0.contains(where: \.isLetter) }
    }
}
