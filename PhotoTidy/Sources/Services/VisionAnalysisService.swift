import CoreGraphics
import Foundation
import Vision

struct VisionPhotoAnalysis {
    let featurePrint: VNFeaturePrintObservation?
    let smartCategory: SmartCategory
    let smartCategoryConfidence: Double
    let topLabels: [String]
    let faceCount: Int
    let animalCount: Int
    let recognizedTextSnippet: String
    let recognizedTextLength: Int
    let aestheticsScore: Double?
    let isUtilityImage: Bool
}

/// 100% on-device Apple Vision pipeline for classification, feature prints, faces, pets, OCR, and iOS 18 aesthetics.
enum VisionAnalysisService {
    static func analyze(cgImage: CGImage, enableOCR: Bool) -> VisionPhotoAnalysis {
        autoreleasepool {
            let classifyRequest = VNClassifyImageRequest()
            let featurePrintRequest = VNGenerateImageFeaturePrintRequest()
            featurePrintRequest.revision = VNGenerateImageFeaturePrintRequestRevision2
            let faceRequest = VNDetectFaceRectanglesRequest()
            let animalRequest = VNRecognizeAnimalsRequest()

            var requests: [VNRequest] = [
                classifyRequest,
                featurePrintRequest,
                faceRequest,
                animalRequest
            ]

            var textRequest: VNRecognizeTextRequest?
            if enableOCR {
                let ocr = VNRecognizeTextRequest()
                ocr.recognitionLevel = .fast
                ocr.usesLanguageCorrection = false
                ocr.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
                textRequest = ocr
                requests.append(ocr)
            }

            var aestheticsRequestStorage: VNRequest?
            if #available(iOS 18.0, *) {
                let aesthetics = VNCalculateImageAestheticsScoresRequest()
                aestheticsRequestStorage = aesthetics
                requests.append(aesthetics)
            }

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform(requests)
            } catch {
                // Fallback gracefully if one request fails (e.g., on unusual image formats) by running core requests individually
                try? handler.perform([classifyRequest, featurePrintRequest])
            }

            let classifications: [(identifier: String, confidence: Double)] = (classifyRequest.results ?? [])
                .filter { $0.confidence >= 0.12 }
                .prefix(20)
                .map { ($0.identifier, Double($0.confidence)) }

            let topLabels = classifications.prefix(5).map(\.identifier)
            let featurePrint = featurePrintRequest.results?.first
            let faceCount = faceRequest.results?.count ?? 0
            let animalCount = (animalRequest.results ?? []).filter { observation in
                (observation.labels.first?.confidence ?? 0) >= 0.55
            }.count

            let recognizedLines: [String] = (textRequest?.results ?? []).compactMap { observation in
                observation.topCandidates(1).first?.string
            }
            let fullText = recognizedLines.joined(separator: " ")
            let textSnippet = String(fullText.prefix(160))

            var aestheticsScore: Double?
            var isUtility = false
            if #available(iOS 18.0, *),
               let aestheticsReq = aestheticsRequestStorage as? VNCalculateImageAestheticsScoresRequest,
               let observation = aestheticsReq.results?.first {
                // overallScore ranges from -1.0 to 1.0 -> normalize to 0.0...1.0
                aestheticsScore = min(1.0, max(0.0, Double(observation.overallScore + 1.0) / 2.0))
                isUtility = observation.isUtility
            }

            let categoryResult = VisionTaxonomy.classify(
                VisionSignalInput(
                    classifications: classifications,
                    faceCount: faceCount,
                    animalCount: animalCount,
                    recognizedText: fullText,
                    textBlockCount: recognizedLines.count
                )
            )

            return VisionPhotoAnalysis(
                featurePrint: featurePrint,
                smartCategory: categoryResult.category,
                smartCategoryConfidence: categoryResult.confidence,
                topLabels: topLabels,
                faceCount: faceCount,
                animalCount: animalCount,
                recognizedTextSnippet: textSnippet,
                recognizedTextLength: fullText.count,
                aestheticsScore: aestheticsScore,
                isUtilityImage: isUtility
            )
        }
    }
}
