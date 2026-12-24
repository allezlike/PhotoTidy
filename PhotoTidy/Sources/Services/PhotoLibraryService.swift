import CoreGraphics
import Foundation
import ImageIO
import Photos
import UIKit

struct AssetResourceMetadata {
    let originalFilename: String
    let uniformTypeIdentifier: String
    let fileSizeBytes: Int64
}

struct LocalEXIFInspection {
    let hasCameraEXIF: Bool?
    let isAnimatedOrGIF: Bool
}

enum PhotoLibraryError: LocalizedError {
    case unauthorized
    case noValidAssets

    var errorDescription: String? {
        switch self {
        case .unauthorized:
            return "未获得系统相册访问权限，请在「设置 → 智理相册 → 照片」中开启权限。"
        case .noValidAssets:
            return "未找到可操作的有效照片，它们可能已被移动或删除。"
        }
    }
}

/// Safe PhotoKit abstraction handling authorization, efficient fetching, local EXIF inspection, album creation, and safe deletion.
final class PhotoLibraryService {
    static let shared = PhotoLibraryService()
    let cachingManager = PHCachingImageManager()

    private init() {
        cachingManager.allowsCachingHighQualityImages = false
    }

    // MARK: - Authorization

    func currentAuthorizationStatus() -> PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    func requestAuthorization() async -> PHAuthorizationStatus {
        await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    // MARK: - Asset Fetching

    func fetchAssets(scope: ScanScope) -> [PHAsset] {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]

        if let cutoff = scope.cutoffDate() {
            options.predicate = NSPredicate(
                format: "(mediaType == %d OR mediaType == %d) AND creationDate >= %@",
                PHAssetMediaType.image.rawValue,
                PHAssetMediaType.video.rawValue,
                cutoff as NSDate
            )
        } else {
            options.predicate = NSPredicate(
                format: "mediaType == %d OR mediaType == %d",
                PHAssetMediaType.image.rawValue,
                PHAssetMediaType.video.rawValue
            )
        }

        let result = PHAsset.fetchAssets(with: options)
        var assets: [PHAsset] = []
        assets.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            assets.append(asset)
        }
        return assets
    }

    func fetchAssets(withIDs ids: [String]) -> [PHAsset] {
        guard !ids.isEmpty else { return [] }
        let result = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var map: [String: PHAsset] = [:]
        map.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            map[asset.localIdentifier] = asset
        }
        return ids.compactMap { map[$0] }
    }

    /// Maps each PHAsset.localIdentifier to the titles of user/third-party app albums it belongs to (e.g., "微信", "小红书").
    func buildAlbumMembershipMap() -> [String: [String]] {
        var map: [String: [String]] = [:]
        let collections = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
        collections.enumerateObjects { collection, _, _ in
            guard let title = collection.localizedTitle, !title.isEmpty else { return }
            let assets = PHAsset.fetchAssets(in: collection, options: nil)
            assets.enumerateObjects { asset, _, _ in
                map[asset.localIdentifier, default: []].append(title)
            }
        }
        return map
    }

    func extractResourceMetadata(for asset: PHAsset) -> AssetResourceMetadata {
        let resources = PHAssetResource.assetResources(for: asset)
        let primary = resources.first(where: { $0.type == .photo || $0.type == .video || $0.type == .fullSizePhoto })
            ?? resources.first

        let filename = primary?.originalFilename ?? ""
        let uti = primary?.uniformTypeIdentifier ?? ""
        let size = (primary?.value(forKey: "fileSize") as? Int64)
            ?? Int64(asset.pixelWidth * asset.pixelHeight / 5)

        return AssetResourceMetadata(
            originalFilename: filename,
            uniformTypeIdentifier: uti,
            fileSizeBytes: max(0, size)
        )
    }

    /// Checks EXIF camera metadata & GIF animation ONLY if file bytes are already stored locally (zero iCloud bandwidth).
    func inspectLocalEXIFAndAnimation(for asset: PHAsset) async -> LocalEXIFInspection {
        guard asset.mediaType == .image else {
            return LocalEXIFInspection(hasCameraEXIF: nil, isAnimatedOrGIF: false)
        }

        return await withCheckedContinuation { continuation in
            let lock = NSLock()
            var didResume = false

            func finish(_ value: LocalEXIFInspection) {
                lock.lock()
                defer { lock.unlock() }
                guard !didResume else { return }
                didResume = true
                continuation.resume(returning: value)
            }

            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = false
            options.deliveryMode = .fastFormat
            options.version = .current

            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, dataUTI, _, _ in
                guard let data else {
                    let isGIF = (dataUTI ?? "").lowercased().contains("gif")
                    finish(LocalEXIFInspection(hasCameraEXIF: nil, isAnimatedOrGIF: isGIF))
                    return
                }

                guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
                    let isGIF = (dataUTI ?? "").lowercased().contains("gif")
                    finish(LocalEXIFInspection(hasCameraEXIF: nil, isAnimatedOrGIF: isGIF))
                    return
                }

                let frameCount = CGImageSourceGetCount(source)
                let isGIF = (dataUTI ?? "").lowercased().contains("gif") || frameCount > 1

                let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
                let tiff = properties?[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
                let exif = properties?[kCGImagePropertyExifDictionary] as? [CFString: Any]

                let hasMakeOrModel = (tiff?[kCGImagePropertyTIFFMake] as? String)?.isEmpty == false
                    || (tiff?[kCGImagePropertyTIFFModel] as? String)?.isEmpty == false
                let hasLensOrExposure = (exif?[kCGImagePropertyExifLensModel] as? String)?.isEmpty == false
                    || exif?[kCGImagePropertyExifExposureTime] != nil
                    || exif?[kCGImagePropertyExifFNumber] != nil

                finish(LocalEXIFInspection(hasCameraEXIF: hasMakeOrModel || hasLensOrExposure, isAnimatedOrGIF: isGIF))
            }
        }
    }

    /// Requests a single downsampled CGImage suitable for Vision + sharpness analysis, guaranteed to resume continuation strictly once.
    func requestAnalysisCGImage(
        for asset: PHAsset,
        targetSize: CGSize = CGSize(width: 512, height: 512),
        allowNetwork: Bool
    ) async -> CGImage? {
        await withCheckedContinuation { continuation in
            let lock = NSLock()
            var didResume = false

            func finish(_ cgImage: CGImage?) {
                lock.lock()
                defer { lock.unlock() }
                guard !didResume else { return }
                didResume = true
                continuation.resume(returning: cgImage)
            }

            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = allowNetwork
            options.isSynchronous = false

            cachingManager.requestImage(
                for: asset,
                targetSize: targetSize,
                contentMode: .aspectFit,
                options: options
            ) { image, info in
                let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                let isCancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
                let hasError = info?[PHImageErrorKey] != nil

                if isCancelled || hasError {
                    finish(nil)
                    return
                }
                if isDegraded {
                    return
                }
                finish(image?.cgImage)
            }
        }
    }

    // MARK: - Preview-Confirmed Mutations

    /// Creates missing albums (or reuses existing ones with the same title) and adds non-duplicate asset references.
    func createAlbumsAndAddAssets(_ plans: [AlbumCreationPlan]) async throws -> [String] {
        let status = currentAuthorizationStatus()
        guard status == .authorized || status == .limited else {
            throw PhotoLibraryError.unauthorized
        }

        // Index existing regular albums by title so we never create duplicate albums
        var existingAlbums: [String: PHAssetCollection] = [:]
        let fetchedAlbums = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
        fetchedAlbums.enumerateObjects { collection, _, _ in
            if let title = collection.localizedTitle {
                existingAlbums[title] = collection
            }
        }

        var summaries: [String] = []

        for plan in plans where !plan.photoIDs.isEmpty {
            let assetsToAdd = fetchAssets(withIDs: plan.photoIDs)
            guard !assetsToAdd.isEmpty else { continue }

            if let existing = existingAlbums[plan.albumName] {
                let currentAssets = PHAsset.fetchAssets(in: existing, options: nil)
                var existingIDs = Set<String>()
                currentAssets.enumerateObjects { asset, _, _ in
                    existingIDs.insert(asset.localIdentifier)
                }
                let deltaAssets = assetsToAdd.filter { !existingIDs.contains($0.localIdentifier) }
                if deltaAssets.isEmpty {
                    summaries.append("「\(plan.albumName)」已包含全部 \(assetsToAdd.count) 项，无需重复添加")
                    continue
                }
                try await PHPhotoLibrary.shared().performChanges {
                    if let request = PHAssetCollectionChangeRequest(for: existing) {
                        request.addAssets(deltaAssets as NSArray)
                    }
                }
                summaries.append("向已有相簿「\(plan.albumName)」新增 \(deltaAssets.count) 项")
            } else {
                try await PHPhotoLibrary.shared().performChanges {
                    let createRequest = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: plan.albumName)
                    createRequest.addAssets(assetsToAdd as NSArray)
                }
                summaries.append("新建相簿「\(plan.albumName)」并归类 \(assetsToAdd.count) 项")
            }
        }

        return summaries
    }

    /// Moves confirmed assets into iOS's built-in "最近删除" (30-day recovery). iOS always shows its own system confirmation alert.
    func moveAssetsToRecentlyDeleted(ids: [String]) async throws -> Int {
        let status = currentAuthorizationStatus()
        guard status == .authorized || status == .limited else {
            throw PhotoLibraryError.unauthorized
        }

        let assets = fetchAssets(withIDs: ids)
        guard !assets.isEmpty else {
            throw PhotoLibraryError.noValidAssets
        }

        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(assets as NSArray)
        }
        return assets.count
    }
}
