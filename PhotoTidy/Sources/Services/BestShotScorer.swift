import Foundation

/// Computes unified quality scores for burst best-shot selection and builds preview archive buckets.
enum BestShotScorer {
    /// Returns a composite 0...100 quality score. Higher is better for keeping in duplicate/burst clusters.
    static func compositeScore(for item: PhotoItem) -> Double {
        var score: Double = 0

        // 1. Sharpness (0...100) -> 42% weight
        let clampedSharpness = min(100.0, max(0.0, item.sharpnessScore))
        score += clampedSharpness * 0.42

        // 2. Exposure balance (0...1) -> 16% weight
        let clampedExposure = min(1.0, max(0.0, item.exposureScore))
        score += clampedExposure * 16.0

        // 3. Resolution bonus (up to 12MP normalized) -> 12% weight
        let megapixels = Double(item.pixelWidth * item.pixelHeight) / 1_000_000.0
        let resolutionScore = min(1.0, megapixels / 12.0)
        score += resolutionScore * 12.0

        // 4. Apple Vision iOS 18+ Aesthetics score (0...1) -> 22% weight (or redistribute to sharpness if unavailable)
        if let aesthetics = item.aestheticsScore {
            score += min(1.0, max(0.0, aesthetics)) * 22.0
        } else {
            score += clampedSharpness * 0.16 + clampedExposure * 6.0
        }

        // 5. User intent signals: favorited photos strongly prefer being kept
        if item.isFavorite {
            score += 18.0
        }

        // 6. Mild penalty for utility/non-memorable flags
        if item.isUtilityImage {
            score -= 6.0
        }

        return min(100.0, max(0.0, score))
    }

    static func rankCluster(items: [PhotoItem]) -> [PhotoItem] {
        items.sorted { lhs, rhs in
            if abs(lhs.qualityScore - rhs.qualityScore) > 0.5 {
                return lhs.qualityScore > rhs.qualityScore
            }
            if lhs.pixelWidth * lhs.pixelHeight != rhs.pixelWidth * rhs.pixelHeight {
                return lhs.pixelWidth * lhs.pixelHeight > rhs.pixelWidth * rhs.pixelHeight
            }
            return (lhs.creationDate ?? .distantPast) < (rhs.creationDate ?? .distantPast)
        }
    }

    static func buildTimeOrLocationBuckets(
        items: [PhotoItem],
        mode: TimeGroupingMode,
        albumPrefix: String
    ) -> [ArchiveBucket] {
        let grouped: [String: [PhotoItem]]
        let icon: String

        switch mode {
        case .byMonth:
            grouped = Dictionary(grouping: items, by: { $0.yearMonthKey })
            icon = "calendar"
        case .byYear:
            grouped = Dictionary(grouping: items, by: { $0.yearKey })
            icon = "calendar.badge.clock"
        case .byLocation:
            let locatedItems = items.filter { $0.hasLocation }
            grouped = Dictionary(grouping: locatedItems, by: { item in
                if let city = item.locationCity, !city.isEmpty {
                    return city
                }
                return "已定位（待解析城市）"
            })
            icon = "mappin.and.ellipse"
        }

        return grouped.map { key, groupItems in
            let sortedItems = groupItems.sorted { ($0.creationDate ?? .distantPast) > ($1.creationDate ?? .distantPast) }
            let totalBytes = sortedItems.reduce(Int64(0)) { $0 + $1.fileSizeBytes }
            let sizeText = ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
            return ArchiveBucket(
                id: "\(mode.rawValue)_\(key)",
                title: key,
                suggestedAlbumName: "\(albumPrefix)\(key)",
                subtitle: "\(sortedItems.count) 项 · \(sizeText)",
                systemImage: icon,
                photoIDs: sortedItems.map(\.id),
                estimatedBytes: totalBytes
            )
        }
        .sorted { lhs, rhs in
            switch mode {
            case .byMonth, .byYear:
                return lhs.title > rhs.title
            case .byLocation:
                if lhs.photoIDs.count != rhs.photoIDs.count {
                    return lhs.photoIDs.count > rhs.photoIDs.count
                }
                return lhs.title < rhs.title
            }
        }
    }

    static func buildAICategoryBuckets(
        items: [PhotoItem],
        albumPrefix: String
    ) -> [(category: SmartCategory, bucket: ArchiveBucket)] {
        let photoItems = items.filter { $0.mediaType == .photo && $0.clutterCategory == nil }
        let grouped = Dictionary(grouping: photoItems, by: { $0.smartCategory })

        return SmartCategory.allCases.compactMap { category in
            guard let groupItems = grouped[category], !groupItems.isEmpty else { return nil }
            let sorted = groupItems.sorted { ($0.creationDate ?? .distantPast) > ($1.creationDate ?? .distantPast) }
            let totalBytes = sorted.reduce(Int64(0)) { $0 + $1.fileSizeBytes }
            let bucket = ArchiveBucket(
                id: "ai_\(category.rawValue)",
                title: category.title,
                suggestedAlbumName: "\(albumPrefix)\(category.title)",
                subtitle: "\(sorted.count) 张照片",
                systemImage: category.systemImage,
                photoIDs: sorted.map(\.id),
                estimatedBytes: totalBytes
            )
            return (category, bucket)
        }
        .sorted { $0.bucket.photoIDs.count > $1.bucket.photoIDs.count }
    }
}
