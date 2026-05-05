import Vision
import Foundation
import CoreGraphics
import ImageIO

struct FOOCRTextLine: Equatable {
    let text: String
    let boundingBox: CGRect

    var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var midY: CGFloat {
        boundingBox.midY
    }

    var minX: CGFloat {
        boundingBox.minX
    }

    var maxX: CGFloat {
        boundingBox.maxX
    }

    var height: CGFloat {
        boundingBox.height
    }
}

actor FOOCRService {
    static let shared = FOOCRService()
    private init() {}

    /// Accepts raw Data (JPEG/PNG)
    func recognize(imageData: Data) async throws -> [FOOCRTextLine] {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw FOOCRError.invalidImage
        }
        return try await performOCR(on: cgImage)
    }

    /// Accepts CGImage directly (e.g. cropped UIImage.cgImage)
    func recognize(cgImage: CGImage) async throws -> [FOOCRTextLine] {
        try await performOCR(on: cgImage)
    }

    private func performOCR(on cgImage: CGImage) async throws -> [FOOCRTextLine] {
        try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                if let error { continuation.resume(throwing: error); return }
                let lines = (request.results as? [VNRecognizedTextObservation] ?? [])
                    .compactMap { obs -> FOOCRTextLine? in
                        guard let candidate = obs.topCandidates(1).first else { return nil }
                        return FOOCRTextLine(text: candidate.string, boundingBox: obs.boundingBox)
                    }
                continuation.resume(returning: lines)
            }
            request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do { try handler.perform([request]) }
            catch { continuation.resume(throwing: error) }
        }
    }
}

enum FOOCRError: LocalizedError {
    case invalidImage
    var errorDescription: String? {
        switch self {
        case .invalidImage: return "无法读取图片数据"
        }
    }
}
