import Foundation
import SwiftUI

// MARK: - Scan Configuration

enum ScanScope: String, CaseIterable, Codable, Identifiable {
    case last30Days
    case last6Months
    case last1Year
    case allPhotos

    var id: String { rawValue }

    var title: String {
        switch self {
        case .last30Days: return "最近 30 天"
        case .last6Months: return "最近 6 个月"
        case .last1Year: return "最近 1 年"
        case .allPhotos: return "全部相册"
        }
    }

    var subtitle: String {
        switch self {
        case .last30Days: return "快速体验，几十秒完成"
        case .last6Months: return "适合常规月度/季度整理"
        case .last1Year: return "整理近一年照片与视频"
        case .allPhotos: return "完整扫描整个系统相册（支持断点缓存）"
        }
    }

    func cutoffDate(relativeTo now: Date = Date()) -> Date? {
        let calendar = Calendar.current
        switch self {
        case .last30Days:
            return calendar.date(byAdding: .day, value: -30, to: now)
        case .last6Months:
            return calendar.date(byAdding: .month, value: -6, to: now)
        case .last1Year:
            return calendar.date(byAdding: .year, value: -1, to: now)
        case .allPhotos:
            return nil
        }
    }
}

enum SimilaritySensitivity: String, CaseIterable, Codable, Identifiable {
    case strict
    case balanced
    case loose

    var id: String { rawValue }

    var title: String {
        switch self {
        case .strict: return "严格（几乎完全一致）"
        case .balanced: return "平衡（推荐：连拍与相似构图）"
        case .loose: return "宽松（同场景相近照片）"
        }
    }

    /// Distance threshold for Vision VNGenerateImageFeaturePrintRequestRevision2 (normalized 768-dim vector, range 0...2).
    var revision2DistanceThreshold: Float {
        switch self {
        case .strict: return 0.36
        case .balanced: return 0.50
        case .loose: return 0.64
        }
    }

    /// Fallback distance threshold for Revision1 (unnormalized 2048-dim vector).
    var revision1DistanceThreshold: Float {
        switch self {
        case .strict: return 8.5
        case .balanced: return 13.5
        case .loose: return 18.0
        }
    }

    /// Coarse 64-bit dHash Hamming distance threshold for cross-date duplicate candidate pre-filtering.
    var dHashHammingThreshold: Int {
        switch self {
        case .strict: return 6
        case .balanced: return 11
        case .loose: return 15
        }
    }
}

enum TimeGroupingMode: String, CaseIterable, Identifiable {
    case byMonth
    case byYear
    case byLocation

    var id: String { rawValue }

    var title: String {
        switch self {
        case .byMonth: return "按年月"
        case .byYear: return "按年份"
        case .byLocation: return "按地点"
        }
    }

    var systemImage: String {
        switch self {
        case .byMonth: return "calendar"
        case .byYear: return "calendar.badge.clock"
        case .byLocation: return "mappin.and.ellipse"
        }
    }
}

struct ScanSettings: Codable, Equatable {
    var scope: ScanScope = .last6Months
    var similaritySensitivity: SimilaritySensitivity = .balanced
    var blurThreshold: Double = 22.0
    var albumPrefix: String = "智理 · "
    var allowICloudThumbnailDownload: Bool = true
    var enableOCRForDocuments: Bool = true
    var enableReverseGeocoding: Bool = true
}

// MARK: - Media & Categories

enum MediaKind: String, Codable {
    case photo
    case video

    var displayName: String {
        switch self {
        case .photo: return "照片"
        case .video: return "视频"
        }
    }
}

enum SmartCategory: String, CaseIterable, Codable, Identifiable {
    case people
    case pets
    case food
    case scenery
    case documents
    case architecture
    case plants
    case vehicles
    case indoor
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .people: return "人物人像"
        case .pets: return "宠物动物"
        case .food: return "美食餐饮"
        case .scenery: return "风景旅行"
        case .documents: return "文档票据"
        case .architecture: return "建筑城市"
        case .plants: return "花卉植物"
        case .vehicles: return "交通车辆"
        case .indoor: return "日常室内"
        case .other: return "其他画面"
        }
    }

    var systemImage: String {
        switch self {
        case .people: return "person.2.fill"
        case .pets: return "pawprint.fill"
        case .food: return "fork.knife"
        case .scenery: return "mountain.2.fill"
        case .documents: return "doc.text.viewfinder"
        case .architecture: return "building.2.fill"
        case .plants: return "leaf.fill"
        case .vehicles: return "car.fill"
        case .indoor: return "sofa.fill"
        case .other: return "photo.on.rectangle"
        }
    }

    var tintColor: Color {
        switch self {
        case .people: return .pink
        case .pets: return .orange
        case .food: return .red
        case .scenery: return .green
        case .documents: return .blue
        case .architecture: return .indigo
        case .plants: return .mint
        case .vehicles: return .teal
        case .indoor: return .brown
        case .other: return .gray
        }
    }
}

enum ClutterCategory: String, CaseIterable, Codable, Identifiable {
    case screenshot
    case screenRecording
    case socialSaved
    case stickerOrMeme

    var id: String { rawValue }

    var title: String {
        switch self {
        case .screenshot: return "系统截图"
        case .screenRecording: return "屏幕录制"
        case .socialSaved: return "微信与社交杂图"
        case .stickerOrMeme: return "表情包与小图"
        }
    }

    var subtitle: String {
        switch self {
        case .screenshot: return "iPhone 截屏生成的图片"
        case .screenRecording: return "系统录屏保存的视频"
        case .socialSaved: return "微信、QQ、小红书、微博等保存的图片或长截图"
        case .stickerOrMeme: return "低分辨率方图、GIF 动图或表情包"
        }
    }

    var systemImage: String {
        switch self {
        case .screenshot: return "iphone.gen3"
        case .screenRecording: return "record.circle"
        case .socialSaved: return "bubble.left.and.bubble.right.fill"
        case .stickerOrMeme: return "face.smiling.fill"
        }
    }

    var tintColor: Color {
        switch self {
        case .screenshot: return .purple
        case .screenRecording: return .red
        case .socialSaved: return .green
        case .stickerOrMeme: return .orange
        }
    }
}

// MARK: - Photo Item

struct PhotoItem: Identifiable, Hashable {
    let id: String
    let mediaType: MediaKind
    let creationDate: Date?
    let modificationDate: Date?
    let pixelWidth: Int
    let pixelHeight: Int
    let duration: TimeInterval
    let fileSizeBytes: Int64
    let originalFilename: String
    let isFavorite: Bool
    let isScreenshot: Bool
    let isBurst: Bool
    let burstIdentifier: String?
    let latitude: Double?
    let longitude: Double?
    var locationCity: String?
    let sourceAlbumHints: [String]
    let hasCameraEXIF: Bool

    var sharpnessScore: Double
    var exposureScore: Double
    var aestheticsScore: Double?
    var isUtilityImage: Bool
    var dHash: UInt64?
    var smartCategory: SmartCategory
    var smartCategoryConfidence: Double
    var visionLabels: [String]
    var detectedTextSnippet: String
    var faceCount: Int
    var animalCount: Int
    var clutterCategory: ClutterCategory?
    var clutterReason: String?

    var qualityScore: Double {
        BestShotScorer.compositeScore(for: self)
    }

    var resolutionText: String {
        "\(pixelWidth) × \(pixelHeight)"
    }

    var formattedFileSize: String {
        ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }

    var formattedDate: String {
        guard let date = creationDate else { return "未知日期" }
        return DateFormatters.fullDateTime.string(from: date)
    }

    var yearMonthKey: String {
        guard let date = creationDate else { return "未知日期" }
        return DateFormatters.yearMonth.string(from: date)
    }

    var yearKey: String {
        guard let date = creationDate else { return "未知日期" }
        return DateFormatters.yearOnly.string(from: date)
    }

    var hasLocation: Bool {
        latitude != nil && longitude != nil
    }
}

enum DateFormatters {
    static let yearMonth: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年MM月"
        return formatter
    }()

    static let yearOnly: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年"
        return formatter
    }()

    static let fullDateTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()
}

// MARK: - Analysis Output Models

struct SimilarityGroup: Identifiable, Hashable {
    let id: String
    let reason: String
    let photoIDs: [String]
    let recommendedKeepID: String
    let averageDistance: Float

    var defaultDeleteCandidateIDs: [String] {
        photoIDs.filter { $0 != recommendedKeepID }
    }
}

struct ArchiveBucket: Identifiable, Hashable {
    let id: String
    let title: String
    let suggestedAlbumName: String
    let subtitle: String
    let systemImage: String
    let photoIDs: [String]
    let estimatedBytes: Int64
}

// MARK: - Preview-First Action Plans & History

struct AlbumCreationPlan: Identifiable, Hashable {
    var id: String { albumName }
    let albumName: String
    let subtitle: String
    let photoIDs: [String]
}

enum PendingActionPlan: Identifiable {
    case createAlbums(title: String, plans: [AlbumCreationPlan])
    case deleteAssets(title: String, reason: String, photoIDs: [String], estimatedReclaimBytes: Int64)

    var id: String {
        switch self {
        case .createAlbums(let title, let plans):
            return "create_\(title)_\(plans.count)"
        case .deleteAssets(let title, _, let photoIDs, _):
            return "delete_\(title)_\(photoIDs.count)"
        }
    }
}

enum OperationActionType: String, Codable {
    case createdAlbums
    case movedToRecentlyDeleted

    var title: String {
        switch self {
        case .createdAlbums: return "创建并归类相簿"
        case .movedToRecentlyDeleted: return "移入「最近删除」"
        }
    }

    var systemImage: String {
        switch self {
        case .createdAlbums: return "folder.badge.plus"
        case .movedToRecentlyDeleted: return "trash"
        }
    }
}

struct OperationRecord: Identifiable, Codable, Hashable {
    let id: UUID
    let timestamp: Date
    let actionType: OperationActionType
    let summary: String
    let affectedCount: Int
    let details: [String]

    init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        actionType: OperationActionType,
        summary: String,
        affectedCount: Int,
        details: [String]
    ) {
        self.id = id
        self.timestamp = timestamp
        self.actionType = actionType
        self.summary = summary
        self.affectedCount = affectedCount
        self.details = details
    }
}

struct ScanProgressState: Equatable {
    var isScanning: Bool = false
    var phaseTitle: String = "准备就绪"
    var processedCount: Int = 0
    var totalCount: Int = 0
    var currentHint: String = ""

    var fractionCompleted: Double {
        guard totalCount > 0 else { return 0 }
        return min(1.0, max(0.0, Double(processedCount) / Double(totalCount)))
    }
}
