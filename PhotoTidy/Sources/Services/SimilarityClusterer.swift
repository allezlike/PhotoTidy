import Foundation
import Vision

/// Clusters duplicate, near-duplicate, and burst photos using Vision feature-print distances + dHash pre-filtering + Union-Find.
enum SimilarityClusterer {
    private struct DisjointSet {
        var parent: [Int]
        var rank: [Int]

        init(count: Int) {
            parent = Array(0..<count)
            rank = Array(repeating: 0, count: count)
        }

        mutating func find(_ x: Int) -> Int {
            var root = x
            while parent[root] != root {
                root = parent[root]
            }
            var current = x
            while parent[current] != root {
                let next = parent[current]
                parent[current] = root
                current = next
            }
            return root
        }

        mutating func union(_ a: Int, _ b: Int) {
            let rootA = find(a)
            let rootB = find(b)
            guard rootA != rootB else { return }
            if rank[rootA] < rank[rootB] {
                parent[rootA] = rootB
            } else if rank[rootA] > rank[rootB] {
                parent[rootB] = rootA
            } else {
                parent[rootB] = rootA
                rank[rootA] += 1
            }
        }
    }

    static func cluster(
        items: [PhotoItem],
        featurePrints: [String: VNFeaturePrintObservation],
        sensitivity: SimilaritySensitivity
    ) -> [SimilarityGroup] {
        // Focus clustering on photos (videos use metadata/duration rather than single-frame feature prints)
        let candidates = items
            .filter { $0.mediaType == .photo && featurePrints[$0.id] != nil }
            .sorted { ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast) }

        let count = candidates.count
        guard count >= 2 else { return [] }

        let prints: [VNFeaturePrintObservation] = candidates.compactMap { featurePrints[$0.id] }
        guard prints.count == count else { return [] }

        var dsu = DisjointSet(count: count)
        var pairDistances: [Int: [Float]] = [:]
        var comparedPairs = Set<UInt64>()

        func pairKey(_ a: Int, _ b: Int) -> UInt64 {
            let low = UInt64(min(a, b))
            let high = UInt64(max(a, b))
            return (low << 32) | high
        }

        func evaluatePair(_ i: Int, _ j: Int) {
            let key = pairKey(i, j)
            guard comparedPairs.insert(key).inserted else { return }

            let fpA = prints[i]
            let fpB = prints[j]
            guard fpA.requestRevision == fpB.requestRevision else { return }

            let threshold: Float = (fpA.requestRevision == VNGenerateImageFeaturePrintRequestRevision2)
                ? sensitivity.revision2DistanceThreshold
                : sensitivity.revision1DistanceThreshold

            var distance: Float = .greatestFiniteMagnitude
            do {
                try fpA.computeDistance(&distance, to: fpB)
            } catch {
                return
            }

            if distance <= threshold {
                dsu.union(i, j)
                pairDistances[i, default: []].append(distance)
                pairDistances[j, default: []].append(distance)
            }
        }

        // Tier 1: Native burst groups (always compare every photo sharing a burstIdentifier)
        let burstBuckets = Dictionary(grouping: Array(0..<count)) { index -> String in
            candidates[index].burstIdentifier ?? ""
        }
        for (burstID, indices) in burstBuckets where !burstID.isEmpty && indices.count >= 2 {
            for a in 0..<indices.count {
                for b in (a + 1)..<indices.count {
                    evaluatePair(indices[a], indices[b])
                }
            }
        }

        // Tier 2: Sliding temporal window (catches consecutive shots, retakes, and manual bursts)
        let maxWindowNeighbors = 36
        let maxWindowInterval: TimeInterval = 72 * 3600 // 72 hours
        for i in 0..<count {
            let dateI = candidates[i].creationDate
            let upperBound = min(count, i + maxWindowNeighbors + 1)
            for j in (i + 1)..<upperBound {
                if let dI = dateI, let dJ = candidates[j].creationDate, abs(dJ.timeIntervalSince(dI)) > maxWindowInterval {
                    break
                }
                evaluatePair(i, j)
            }
        }

        // Tier 3: Cross-date duplicates pre-filtered via 64-bit dHash Hamming distance
        let dHashLimit = sensitivity.dHashHammingThreshold
        let aspectBuckets = Dictionary(grouping: Array(0..<count)) { index -> Int in
            let item = candidates[index]
            guard item.pixelHeight > 0 else { return 0 }
            return Int((Double(item.pixelWidth) / Double(item.pixelHeight) * 5.0).rounded())
        }

        for (_, indices) in aspectBuckets where indices.count >= 2 {
            // Cap ultra-large single-aspect buckets cleanly by sliding stride if needed, while remaining exhaustive for typical libraries (< 6,000 items/bucket)
            let bucketCount = indices.count
            if bucketCount <= 6_000 {
                for a in 0..<bucketCount {
                    let idxA = indices[a]
                    guard let hashA = candidates[idxA].dHash else { continue }
                    for b in (a + 1)..<bucketCount {
                        let idxB = indices[b]
                        guard let hashB = candidates[idxB].dHash else { continue }
                        if ImageQualityAnalyzer.hammingDistance(hashA, hashB) <= dHashLimit {
                            evaluatePair(idxA, idxB)
                        }
                    }
                }
            } else {
                // Partition very large buckets by SmartCategory to keep comparison instant on 10k+ libraries
                let subBuckets = Dictionary(grouping: indices) { candidates[$0].smartCategory }
                for (_, subIndices) in subBuckets where subIndices.count >= 2 {
                    for a in 0..<subIndices.count {
                        let idxA = subIndices[a]
                        guard let hashA = candidates[idxA].dHash else { continue }
                        for b in (a + 1)..<subIndices.count {
                            let idxB = subIndices[b]
                            guard let hashB = candidates[idxB].dHash else { continue }
                            if ImageQualityAnalyzer.hammingDistance(hashA, hashB) <= dHashLimit {
                                evaluatePair(idxA, idxB)
                            }
                        }
                    }
                }
            }
        }

        // Assemble connected components with >= 2 photos
        var components: [Int: [Int]] = [:]
        for i in 0..<count {
            let root = dsu.find(i)
            components[root, default: []].append(i)
        }

        var groups: [SimilarityGroup] = []
        for (_, memberIndices) in components where memberIndices.count >= 2 {
            let memberItems = memberIndices.map { candidates[$0] }
            let ranked = BestShotScorer.rankCluster(items: memberItems)
            guard let best = ranked.first else { continue }

            let allDists = memberIndices.flatMap { pairDistances[$0] ?? [] }
            let avgDist: Float = allDists.isEmpty ? 0.0 : (allDists.reduce(0, +) / Float(allDists.count))

            let reason = classifyClusterReason(items: memberItems, averageDistance: avgDist, sensitivity: sensitivity)
            let groupID = "sim_\(best.id)"

            groups.append(
                SimilarityGroup(
                    id: groupID,
                    reason: reason,
                    photoIDs: ranked.map(\.id),
                    recommendedKeepID: best.id,
                    averageDistance: avgDist
                )
            )
        }

        return groups.sorted { lhs, rhs in
            if lhs.photoIDs.count != rhs.photoIDs.count {
                return lhs.photoIDs.count > rhs.photoIDs.count
            }
            return lhs.averageDistance < rhs.averageDistance
        }
    }

    private static func classifyClusterReason(
        items: [PhotoItem],
        averageDistance: Float,
        sensitivity: SimilaritySensitivity
    ) -> String {
        let burstIDs = Set(items.compactMap(\.burstIdentifier))
        if burstIDs.count == 1 && items.allSatisfy({ $0.burstIdentifier != nil }) {
            return "连拍选优"
        }

        let dates = items.compactMap(\.creationDate).sorted()
        let spanSeconds: TimeInterval = {
            guard let first = dates.first, let last = dates.last else { return 0 }
            return last.timeIntervalSince(first)
        }()

        if averageDistance <= sensitivity.revision2DistanceThreshold * 0.50 {
            return spanSeconds > 3600 ? "跨日期重复图片" : "高度重复照片"
        }
        if spanSeconds <= 300 {
            return "连续拍摄相似"
        }
        return "画面高度相似"
    }
}
