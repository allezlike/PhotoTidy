import Foundation

/// Persistent on-device analysis record keyed by PHAsset.localIdentifier so repeated scans are incremental.
struct CachedAssetAnalysis: Codable {
    static let currentSchemaVersion = 1

    let schemaVersion: Int
    let assetID: String
    let modificationTimestamp: TimeInterval
    let sharpnessScore: Double
    let exposureScore: Double
    let aestheticsScore: Double?
    let isUtilityImage: Bool
    let dHash: UInt64?
    let smartCategory: SmartCategory
    let smartCategoryConfidence: Double
    let visionLabels: [String]
    let detectedTextSnippet: String
    let faceCount: Int
    let animalCount: Int
    let hasCameraEXIF: Bool
    let isAnimatedOrGIF: Bool
    let originalFilename: String
    let uniformTypeIdentifier: String
    let fileSizeBytes: Int64
    let featurePrintRevision: Int?
}

struct CacheEnvelope: Codable {
    let schemaVersion: Int
    var items: [String: CachedAssetAnalysis]
}
