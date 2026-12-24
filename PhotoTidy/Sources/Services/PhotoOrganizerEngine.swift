import Foundation
import Photos
import SwiftUI
import Vision

/// Central MainActor coordinator driving incremental on-device photo scanning, live previews, and confirmed PhotoKit actions.
@MainActor
final class PhotoOrganizerEngine: ObservableObject {
    @Published var authorizationStatus: PHAuthorizationStatus
    @Published var settings: ScanSettings = ScanSettings()
    @Published var progress: ScanProgressState = ScanProgressState()

    @Published var allItems: [PhotoItem] = []
    @Published var itemsByID: [String: PhotoItem] = [:]
    @Published var similarityGroups: [SimilarityGroup] = []
    @Published var operationHistory: [OperationRecord] = []

    @Published var lastScanDate: Date?
    @Published var cacheSizeBytes: Int64 = 0
    @Published var activeActionPlan: PendingActionPlan?
    @Published var isExecutingAction: Bool = false
    @Published var bannerMessage: String?
    @Published var errorMessage: String?

    private let photoService = PhotoLibraryService.shared
    private let cacheStore = AnalysisCacheStore()
    private let locationResolver = LocationResolverService()

    private var loadedFeaturePrints: [String: VNFeaturePrintObservation] = [:]
    private var scanTask: Task<Void, Never>?

    init() {
        self.authorizationStatus = PhotoLibraryService.shared.currentAuthorizationStatus()
        Task {
            await bootstrapPersistentState()
        }
    }

    // MARK: - Derived Preview Collections

    var hasScannedData: Bool {
        !allItems.isEmpty
    }

    var totalScannedBytes: Int64 {
        allItems.reduce(0) { $0 + $1.fileSizeBytes }
    }

    var blurryItems: [PhotoItem] {
        allItems
            .filter { item in
                item.mediaType == .photo &&
                item.clutterCategory == nil &&
                item.sharpnessScore < settings.blurThreshold
            }
            .sorted { $0.sharpnessScore < $1.sharpnessScore }
    }

    var clutterByCategory: [ClutterCategory: [PhotoItem]] {
        var result: [ClutterCategory: [PhotoItem]] = [:]
        for category in ClutterCategory.allCases {
            let matching = allItems.filter { $0.clutterCategory == category }
            if !matching.isEmpty {
                result[category] = matching
            }
        }
        return result
    }

    var totalClutterCount: Int {
        allItems.filter { $0.clutterCategory != nil }.count
    }

    var totalDuplicateCandidateIDs: [String] {
        similarityGroups.flatMap(\.defaultDeleteCandidateIDs)
    }

    var totalDuplicateReclaimBytes: Int64 {
        totalDuplicateCandidateIDs.reduce(0) { $0 + (itemsByID[$1]?.fileSizeBytes ?? 0) }
    }

    var totalBlurryBytes: Int64 {
        blurryItems.reduce(0) { $0 + $1.fileSizeBytes }
    }

    var totalClutterBytes: Int64 {
        allItems.filter { $0.clutterCategory != nil }.reduce(0) { $0 + $1.fileSizeBytes }
    }

    func archiveBuckets(for mode: TimeGroupingMode) -> [ArchiveBucket] {
        BestShotScorer.buildTimeOrLocationBuckets(
            items: allItems,
            mode: mode,
            albumPrefix: settings.albumPrefix
        )
    }

    var aiCategoryBuckets: [(category: SmartCategory, bucket: ArchiveBucket)] {
        BestShotScorer.buildAICategoryBuckets(
            items: allItems,
            albumPrefix: settings.albumPrefix
        )
    }

    func item(for id: String) -> PhotoItem? {
        itemsByID[id]
    }

    // MARK: - Authorization & Settings

    func refreshAuthorizationStatus() {
        authorizationStatus = photoService.currentAuthorizationStatus()
    }

    func requestPhotoPermission() async {
        let status = await photoService.requestAuthorization()
        authorizationStatus = status
    }

    func updateSettings(_ mutate: (inout ScanSettings) -> Void) {
        let oldSensitivity = settings.similaritySensitivity
        mutate(&settings)
        let newSettings = settings
        Task {
            await cacheStore.saveSettings(newSettings)
        }
        if oldSensitivity != settings.similaritySensitivity && !loadedFeaturePrints.isEmpty {
            recomputeSimilarityGroups()
        }
    }

    // MARK: - Scanning Pipeline

    func startScan() {
        guard !progress.isScanning else { return }
        errorMessage = nil
        bannerMessage = nil

        scanTask?.cancel()
        scanTask = Task {
            await performFullScan()
        }
    }

    func cancelScan() {
        scanTask?.cancel()
        scanTask = nil
        progress.isScanning = false
        progress.phaseTitle = "已停止扫描"
    }

    func recomputeSimilarityGroups() {
        let itemsSnapshot = allItems
        let printsSnapshot = loadedFeaturePrints
        let sensitivity = settings.similaritySensitivity
        Task.detached(priority: .userInitiated) {
            let clusters = SimilarityClusterer.cluster(
                items: itemsSnapshot,
                featurePrints: printsSnapshot,
                sensitivity: sensitivity
            )
            await MainActor.run { [weak self] in
                self?.similarityGroups = clusters
            }
        }
    }

    // MARK: - Preview-Confirmed Execution

    func executePendingAction(_ plan: PendingActionPlan) async -> Bool {
        guard !isExecutingAction else { return false }
        isExecutingAction = true
        errorMessage = nil
        defer { isExecutingAction = false }

        do {
            switch plan {
            case .createAlbums(let title, let albumPlans):
                let details = try await photoService.createAlbumsAndAddAssets(albumPlans)
                let totalPhotos = Set(albumPlans.flatMap(\.photoIDs)).count
                let record = OperationRecord(
                    actionType: .createdAlbums,
                    summary: "\(title)：共处理 \(albumPlans.count) 个相簿（\(totalPhotos) 项）",
                    affectedCount: totalPhotos,
                    details: details
                )
                operationHistory = await cacheStore.appendHistory(record)
                bannerMessage = "已完成归类：\(albumPlans.count) 个相簿已写入系统相册"
                activeActionPlan = nil
                return true

            case .deleteAssets(let title, let reason, let photoIDs, let reclaimBytes):
                let deletedCount = try await photoService.moveAssetsToRecentlyDeleted(ids: photoIDs)
                let deletedSet = Set(photoIDs)

                // Immediately reflect removals in memory and local cache
                allItems.removeAll { deletedSet.contains($0.id) }
                for id in deletedSet {
                    itemsByID.removeValue(forKey: id)
                    loadedFeaturePrints.removeValue(forKey: id)
                }
                similarityGroups = similarityGroups.compactMap { group in
                    let remaining = group.photoIDs.filter { !deletedSet.contains($0) }
                    guard remaining.count >= 2 else { return nil }
                    let newBest = remaining.contains(group.recommendedKeepID) ? group.recommendedKeepID : remaining[0]
                    return SimilarityGroup(
                        id: group.id,
                        reason: group.reason,
                        photoIDs: remaining,
                        recommendedKeepID: newBest,
                        averageDistance: group.averageDistance
                    )
                }

                await cacheStore.removeAssets(ids: photoIDs)
                cacheSizeBytes = await cacheStore.calculateDiskSizeBytes()

                let sizeText = ByteCountFormatter.string(fromByteCount: reclaimBytes, countStyle: .file)
                let record = OperationRecord(
                    actionType: .movedToRecentlyDeleted,
                    summary: "\(title)：已移入「最近删除」\(deletedCount) 项（约 \(sizeText)）",
                    affectedCount: deletedCount,
                    details: ["原因：\(reason)", "可在系统相册「最近删除」中 30 天内随时恢复"]
                )
                operationHistory = await cacheStore.appendHistory(record)
                bannerMessage = "已将 \(deletedCount) 项安全移入系统「最近删除」（30 天内可恢复）"
                activeActionPlan = nil
                return true
            }
        } catch {
            // Treat user tapping "Don't Allow" on Apple's delete sheet as a gentle cancellation
            if let phError = error as? PHPhotosError, phError.code == .userCancelled {
                bannerMessage = "已取消本次操作，未对相册做任何更改"
            } else {
                errorMessage = error.localizedDescription
            }
            return false
        }
    }

    func clearCache() async {
        await cacheStore.clearAnalysisCache()
        await locationResolver.clearCache()
        loadedFeaturePrints.removeAll()
        cacheSizeBytes = await cacheStore.calculateDiskSizeBytes()
        bannerMessage = "已清理本地分析缓存，下次扫描将重新分析"
    }

    // MARK: - Private Pipeline Implementation

    private func bootstrapPersistentState() async {
        let loadedSettings = await cacheStore.loadSettings()
        let loadedHistory = await cacheStore.loadHistory()
        let size = await cacheStore.calculateDiskSizeBytes()
        self.settings = loadedSettings
        self.operationHistory = loadedHistory
        self.cacheSizeBytes = size
    }

    private func performFullScan() async {
        let status = photoService.currentAuthorizationStatus()
        authorizationStatus = status
        guard status == .authorized || status == .limited else {
            errorMessage = PhotoLibraryError.unauthorized.errorDescription
            return
        }

        progress = ScanProgressState(
            isScanning: true,
            phaseTitle: "正在读取相册索引...",
            processedCount: 0,
            totalCount: 0,
            currentHint: "仅在本地读取照片元数据与相簿结构"
        )

        let currentSettings = settings
        let assets = photoService.fetchAssets(scope: currentSettings.scope)
        let albumMap = photoService.buildAlbumMembershipMap()

        guard !assets.isEmpty else {
            allItems = []
            itemsByID = [:]
            similarityGroups = []
            progress = ScanProgressState(isScanning: false, phaseTitle: "所选时间范围内暂无照片", processedCount: 0, totalCount: 0)
            return
        }

        progress.totalCount = assets.count
        progress.phaseTitle = "正在本地 AI 分析画面与质量..."

        var scannedItems: [PhotoItem] = []
        scannedItems.reserveCapacity(assets.count)
        var featurePrints: [String: VNFeaturePrintObservation] = [:]
        featurePrints.reserveCapacity(assets.count)
        var coordinatesToResolve: [(Double, Double)] = []

        for (idx, asset) in assets.enumerated() {
            if Task.isCancelled {
                progress.isScanning = false
                return
            }

            let assetID = asset.localIdentifier
            let mediaKind: MediaKind = (asset.mediaType == .video) ? .video : .photo
            let albumHints = albumMap[assetID] ?? []
            let lat = asset.location?.coordinate.latitude
            let lon = asset.location?.coordinate.longitude
            if let lat, let lon {
                coordinatesToResolve.append((lat, lon))
            }

            let cachedCity: String?
            if let lat, let lon {
                cachedCity = await locationResolver.cachedCity(latitude: lat, longitude: lon)
            } else {
                cachedCity = nil
            }

            // Try incremental cache hit first
            if let cached = await cacheStore.cachedAnalysis(for: assetID, modificationDate: asset.modificationDate) {
                let cachedFP = await cacheStore.loadFeaturePrint(for: assetID)
                if let cachedFP {
                    featurePrints[assetID] = cachedFP
                }
                let clutterMatch = ClutterDetector.detect(
                    ClutterInput(
                        mediaType: mediaKind,
                        isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot),
                        originalFilename: cached.originalFilename,
                        pixelWidth: asset.pixelWidth,
                        pixelHeight: asset.pixelHeight,
                        duration: asset.duration,
                        fileSizeBytes: cached.fileSizeBytes,
                        sourceAlbumHints: albumHints,
                        hasCameraEXIF: cached.hasCameraEXIF,
                        isAnimatedOrGIF: cached.isAnimatedOrGIF,
                        uniformTypeIdentifier: cached.uniformTypeIdentifier,
                        isUtilityImage: cached.isUtilityImage,
                        recognizedTextLength: cached.detectedTextSnippet.count
                    )
                )

                scannedItems.append(
                    PhotoItem(
                        id: assetID,
                        mediaType: mediaKind,
                        creationDate: asset.creationDate,
                        modificationDate: asset.modificationDate,
                        pixelWidth: asset.pixelWidth,
                        pixelHeight: asset.pixelHeight,
                        duration: asset.duration,
                        fileSizeBytes: cached.fileSizeBytes,
                        originalFilename: cached.originalFilename,
                        isFavorite: asset.isFavorite,
                        isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot),
                        isBurst: asset.representsBurst,
                        burstIdentifier: asset.burstIdentifier,
                        latitude: lat,
                        longitude: lon,
                        locationCity: cachedCity,
                        sourceAlbumHints: albumHints,
                        hasCameraEXIF: cached.hasCameraEXIF,
                        sharpnessScore: cached.sharpnessScore,
                        exposureScore: cached.exposureScore,
                        aestheticsScore: cached.aestheticsScore,
                        isUtilityImage: cached.isUtilityImage,
                        dHash: cached.dHash,
                        smartCategory: cached.smartCategory,
                        smartCategoryConfidence: cached.smartCategoryConfidence,
                        visionLabels: cached.visionLabels,
                        detectedTextSnippet: cached.detectedTextSnippet,
                        faceCount: cached.faceCount,
                        animalCount: cached.animalCount,
                        clutterCategory: clutterMatch?.category,
                        clutterReason: clutterMatch?.reason
                    )
                )
            } else {
                let resourceMeta = photoService.extractResourceMetadata(for: asset)
                let exifInspection = await photoService.inspectLocalEXIFAndAnimation(for: asset)
                let inferredHasCameraEXIF: Bool = {
                    if let explicit = exifInspection.hasCameraEXIF {
                        return explicit
                    }
                    // Fallback heuristic when original bytes reside only in iCloud
                    let lowerName = resourceMeta.originalFilename.lowercased()
                    let lowerUTI = resourceMeta.uniformTypeIdentifier.lowercased()
                    return asset.location != nil || (lowerName.hasPrefix("img_") && (lowerUTI.contains("heic") || lowerUTI.contains("jpeg")))
                }()

                var sharpness: Double = 60.0
                var exposure: Double = 0.7
                var dHash: UInt64?
                var aestheticsScore: Double?
                var isUtility = false
                var smartCategory: SmartCategory = .other
                var smartConfidence: Double = 0.2
                var labels: [String] = []
                var textSnippet = ""
                var textLength = 0
                var faceCount = 0
                var animalCount = 0
                var fpObservation: VNFeaturePrintObservation?

                if mediaKind == .photo {
                    if let cgImage = await photoService.requestAnalysisCGImage(
                        for: asset,
                        targetSize: CGSize(width: 512, height: 512),
                        allowNetwork: currentSettings.allowICloudThumbnailDownload
                    ) {
                        let ocrEnabled = currentSettings.enableOCRForDocuments
                        let analysisTuple = await Task.detached(priority: .utility) {
                            let quality = ImageQualityAnalyzer.analyze(cgImage: cgImage)
                            let vision = VisionAnalysisService.analyze(cgImage: cgImage, enableOCR: ocrEnabled)
                            return (quality, vision)
                        }.value

                        sharpness = analysisTuple.0.sharpnessScore
                        exposure = analysisTuple.0.exposureScore
                        dHash = analysisTuple.0.dHash

                        fpObservation = analysisTuple.1.featurePrint
                        aestheticsScore = analysisTuple.1.aestheticsScore
                        isUtility = analysisTuple.1.isUtilityImage
                        smartCategory = analysisTuple.1.smartCategory
                        smartConfidence = analysisTuple.1.smartCategoryConfidence
                        labels = analysisTuple.1.topLabels
                        textSnippet = analysisTuple.1.recognizedTextSnippet
                        textLength = analysisTuple.1.recognizedTextLength
                        faceCount = analysisTuple.1.faceCount
                        animalCount = analysisTuple.1.animalCount

                        if let fpObservation {
                            featurePrints[assetID] = fpObservation
                        }
                    }
                }

                let clutterMatch = ClutterDetector.detect(
                    ClutterInput(
                        mediaType: mediaKind,
                        isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot),
                        originalFilename: resourceMeta.originalFilename,
                        pixelWidth: asset.pixelWidth,
                        pixelHeight: asset.pixelHeight,
                        duration: asset.duration,
                        fileSizeBytes: resourceMeta.fileSizeBytes,
                        sourceAlbumHints: albumHints,
                        hasCameraEXIF: inferredHasCameraEXIF,
                        isAnimatedOrGIF: exifInspection.isAnimatedOrGIF,
                        uniformTypeIdentifier: resourceMeta.uniformTypeIdentifier,
                        isUtilityImage: isUtility,
                        recognizedTextLength: textLength
                    )
                )

                let cachedRecord = CachedAssetAnalysis(
                    schemaVersion: CachedAssetAnalysis.currentSchemaVersion,
                    assetID: assetID,
                    modificationTimestamp: asset.modificationDate?.timeIntervalSince1970 ?? 0,
                    sharpnessScore: sharpness,
                    exposureScore: exposure,
                    aestheticsScore: aestheticsScore,
                    isUtilityImage: isUtility,
                    dHash: dHash,
                    smartCategory: smartCategory,
                    smartCategoryConfidence: smartConfidence,
                    visionLabels: labels,
                    detectedTextSnippet: textSnippet,
                    faceCount: faceCount,
                    animalCount: animalCount,
                    hasCameraEXIF: inferredHasCameraEXIF,
                    isAnimatedOrGIF: exifInspection.isAnimatedOrGIF,
                    originalFilename: resourceMeta.originalFilename,
                    uniformTypeIdentifier: resourceMeta.uniformTypeIdentifier,
                    fileSizeBytes: resourceMeta.fileSizeBytes,
                    featurePrintRevision: fpObservation?.requestRevision
                )
                await cacheStore.saveAnalysis(cachedRecord, featurePrint: fpObservation)

                scannedItems.append(
                    PhotoItem(
                        id: assetID,
                        mediaType: mediaKind,
                        creationDate: asset.creationDate,
                        modificationDate: asset.modificationDate,
                        pixelWidth: asset.pixelWidth,
                        pixelHeight: asset.pixelHeight,
                        duration: asset.duration,
                        fileSizeBytes: resourceMeta.fileSizeBytes,
                        originalFilename: resourceMeta.originalFilename,
                        isFavorite: asset.isFavorite,
                        isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot),
                        isBurst: asset.representsBurst,
                        burstIdentifier: asset.burstIdentifier,
                        latitude: lat,
                        longitude: lon,
                        locationCity: cachedCity,
                        sourceAlbumHints: albumHints,
                        hasCameraEXIF: inferredHasCameraEXIF,
                        sharpnessScore: sharpness,
                        exposureScore: exposure,
                        aestheticsScore: aestheticsScore,
                        isUtilityImage: isUtility,
                        dHash: dHash,
                        smartCategory: smartCategory,
                        smartCategoryConfidence: smartConfidence,
                        visionLabels: labels,
                        detectedTextSnippet: textSnippet,
                        faceCount: faceCount,
                        animalCount: animalCount,
                        clutterCategory: clutterMatch?.category,
                        clutterReason: clutterMatch?.reason
                    )
                )
            }

            if idx % 10 == 0 || idx == assets.count - 1 {
                progress.processedCount = idx + 1
                progress.currentHint = "已分析 \(idx + 1) / \(assets.count) 项"
            }
            if idx % 120 == 119 {
                await cacheStore.flushIndexToDisk()
            }
        }

        await cacheStore.flushIndexToDisk()

        // Step 2: Reverse geocode unique GPS coordinate grids
        if currentSettings.enableReverseGeocoding && !coordinatesToResolve.isEmpty && !Task.isCancelled {
            progress.phaseTitle = "正在解析拍摄城市..."
            progress.currentHint = "按 2km 网格去重缓存，避免频繁请求"
            let resolvedMap = await locationResolver.resolveLocations(
                coordinates: coordinatesToResolve,
                maxFreshLookups: 35
            ) { done, total in
                Task { @MainActor [weak self] in
                    self?.progress.currentHint = "解析新地点 \(done) / \(total)"
                }
            }
            for i in scannedItems.indices {
                if let lat = scannedItems[i].latitude, let lon = scannedItems[i].longitude {
                    let key = await locationResolver.gridKey(latitude: lat, longitude: lon)
                    if let city = resolvedMap[key] {
                        scannedItems[i].locationCity = city
                    }
                }
            }
        }

        if Task.isCancelled {
            progress.isScanning = false
            return
        }

        // Step 3: Cluster duplicates, bursts, and near-similar photos
        progress.phaseTitle = "正在聚类相似与连拍照片..."
        progress.currentHint = "基于 Apple Vision 特征向量与感知哈希"
        let finalItems = scannedItems
        let finalPrints = featurePrints
        let sensitivity = currentSettings.similaritySensitivity

        let clusters = await Task.detached(priority: .userInitiated) {
            SimilarityClusterer.cluster(
                items: finalItems,
                featurePrints: finalPrints,
                sensitivity: sensitivity
            )
        }.value

        self.allItems = finalItems
        self.itemsByID = Dictionary(uniqueKeysWithValues: finalItems.map { ($0.id, $0) })
        self.loadedFeaturePrints = finalPrints
        self.similarityGroups = clusters
        self.lastScanDate = Date()
        self.cacheSizeBytes = await cacheStore.calculateDiskSizeBytes()
        self.progress = ScanProgressState(
            isScanning: false,
            phaseTitle: "扫描完成",
            processedCount: finalItems.count,
            totalCount: finalItems.count,
            currentHint: "共扫描 \(finalItems.count) 项，所有建议均需你确认后执行"
        )
    }
}
