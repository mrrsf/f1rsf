import WebKit
import Vision

/// Inspect only visible captions on device. Never save or transmit the snapshot.
enum CaptionReader {
    @MainActor static func read(_ web: WKWebView) async -> BroadcastCue? {
        guard web.window != nil, web.bounds.width > 0 else { return nil }
        let config = WKSnapshotConfiguration()
        config.snapshotWidth = NSNumber(value: min(640, web.bounds.width))
        guard let image = try? await web.takeSnapshot(configuration: config).cgImage else { return nil }
        return await Task.detached(priority: .utility) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            request.recognitionLanguages = ["en-US"]
            request.minimumTextHeight = 0.014
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            do { try handler.perform([request]) } catch { return nil as BroadcastCue? }
            var lower = [String](), upper = [String]()
            for box in request.results ?? [] {
                guard let candidate = box.topCandidates(1).first, candidate.confidence > 0.65 else { continue }
                let rect = box.boundingBox
                if rect.midY < 0.37 && rect.minX > 0.22 && rect.midX < 0.92 { lower.append(candidate.string) }
                if rect.midY > 0.77 && rect.midX < 0.37 { upper.append(candidate.string) }
            }
            return BroadcastCue(lower: lower.joined(separator: " "), upper: upper.joined(separator: " "))
        }.value
    }
}
