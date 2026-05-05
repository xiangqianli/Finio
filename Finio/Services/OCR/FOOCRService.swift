import Vision
import Foundation
import CoreGraphics
import ImageIO
import os.log

private let ocrLog = Logger(subsystem: "com.finio", category: "OCR")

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
        ocrLog.info("[OCR] image size: \(cgImage.width)x\(cgImage.height)px, colorSpace: \(cgImage.colorSpace.debugDescription)")
        return try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                if let error {
                    ocrLog.error("[OCR] VNRecognizeTextRequest error: \(error.localizedDescription)")
                    continuation.resume(throwing: error); return
                }
                let observations = request.results as? [VNRecognizedTextObservation] ?? []
                ocrLog.info("[OCR] raw observations: \(observations.count)")
                let lines = observations.compactMap { obs -> FOOCRTextLine? in
                    guard let candidate = obs.topCandidates(1).first else { return nil }
                    let line = FOOCRTextLine(text: candidate.string, boundingBox: obs.boundingBox)
                    ocrLog.debug("[OCR] line conf=\(String(format: "%.2f", candidate.confidence)) bbox=\(obs.boundingBox.debugDescription) text='\(candidate.string)'")
                    return line
                }
                ocrLog.info("[OCR] total lines returned: \(lines.count)")
                continuation.resume(returning: lines)
            }
            request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            request.minimumTextHeight = 0.01
            ocrLog.info("[OCR] starting VN request: langs=\(request.recognitionLanguages) minH=\(request.minimumTextHeight) langCorrection=\(request.usesLanguageCorrection)")

            // Run the blocking Vision call off the cooperative thread pool to avoid
            // blocking Swift concurrency threads and causing gesture gate timeouts.
            DispatchQueue.global(qos: .userInitiated).async {
                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do { try handler.perform([request]) }
                catch {
                    ocrLog.error("[OCR] handler.perform error: \(error.localizedDescription)")
                    continuation.resume(throwing: error)
                }
            }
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
