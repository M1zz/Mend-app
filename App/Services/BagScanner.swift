import UIKit
import Vision

/// On-device text recognition for a photo of a medicine bag. Nothing leaves the iPhone.
enum BagScanner {
    static func scan(_ image: UIImage) async -> ScannedPrescription {
        let rows = (try? await rows(in: image)) ?? []
        return PrescriptionParser.parse(rows: rows)
    }

    static func rows(in image: UIImage) async throws -> [String] {
        guard let cgImage = image.cgImage else { return [] }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        return try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["ko-KR", "en-US"]
            request.usesLanguageCorrection = true
            try VNImageRequestHandler(cgImage: cgImage, orientation: orientation).perform([request])
            let cells = (request.results ?? []).compactMap { observation -> TextCell? in
                guard let text = observation.topCandidates(1).first?.string else { return nil }
                let box = observation.boundingBox
                return TextCell(text: text, minX: box.minX, midY: box.midY, height: box.height)
            }
            return TextRowGrouper.rows(cells)
        }.value
    }
}

private extension CGImagePropertyOrientation {
    init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
