import Foundation
import Vision
import ImageIO

/// Reads the printed text on a product label, on the device.
enum LabelReader {
    struct Line {
        var text: String
        /// Height of the line as a share of the picture (taller = bigger print).
        var height: CGFloat
        /// Distance from the top of the picture (0 = top).
        var top: CGFloat
    }

    /// Every line of text found in the picture, top to bottom.
    static func lines(in imageData: Data) async -> [Line] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: read(imageData))
            }
        }
    }

    private static func read(_ data: Data) -> [Line] {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return [] }
        var orientation = CGImagePropertyOrientation.up
        if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let raw = props[kCGImagePropertyOrientation] as? UInt32,
           let parsed = CGImagePropertyOrientation(rawValue: raw) {
            orientation = parsed
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let handler = VNImageRequestHandler(cgImage: image, orientation: orientation, options: [:])
        do { try handler.perform([request]) } catch { return [] }
        let found = (request.results ?? []).compactMap { observation -> Line? in
            guard let best = observation.topCandidates(1).first else { return nil }
            let text = best.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            let box = observation.boundingBox
            return Line(text: text, height: box.height, top: 1 - box.maxY)
        }
        return found.sorted { $0.top < $1.top }
    }

    /// A first guess at the product's name: the two lines in the biggest print, in the order they appear.
    /// She sees it in the name box and fixes it if it's wrong.
    static func suggestedName(from lines: [Line]) -> String {
        let candidates = lines.filter { $0.text.count >= 2 }
        let biggest = candidates.sorted { $0.height > $1.height }.prefix(2)
        return biggest.sorted { $0.top < $1.top }.map(\.text).joined(separator: " ")
    }
}
