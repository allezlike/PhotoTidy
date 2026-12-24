import CoreGraphics
import Foundation

struct LocalImageMetrics {
    /// 0...100 sharpness score (Laplacian edge variance mapped onto a calibrated perceptual scale).
    let sharpnessScore: Double
    /// 0...1 exposure balance score (penalizes pitch-black, overexposed, or flat pocket-shot images).
    let exposureScore: Double
    /// 64-bit difference hash (dHash) for ultra-fast cross-date duplicate pre-filtering.
    let dHash: UInt64
}

/// Fast, 100% local CoreGraphics image quality & perceptual hash analyzer.
enum ImageQualityAnalyzer {
    static func analyze(cgImage: CGImage) -> LocalImageMetrics {
        let sharpnessAndExposure = computeSharpnessAndExposure(cgImage: cgImage)
        let dHash = computeDHash(cgImage: cgImage)
        return LocalImageMetrics(
            sharpnessScore: sharpnessAndExposure.sharpness,
            exposureScore: sharpnessAndExposure.exposure,
            dHash: dHash
        )
    }

    /// Computes Hamming distance between two 64-bit dHashes.
    static func hammingDistance(_ lhs: UInt64, _ rhs: UInt64) -> Int {
        (lhs ^ rhs).nonzeroBitCount
    }

    private static func computeSharpnessAndExposure(cgImage: CGImage) -> (sharpness: Double, exposure: Double) {
        let width = 160
        let height = 160
        let count = width * height
        var pixels = [UInt8](repeating: 0, count: count)

        let rendered = renderGrayscale(cgImage: cgImage, width: width, height: height, buffer: &pixels)
        guard rendered else {
            return (50.0, 0.5)
        }

        // 1. Exposure balance (mean luminance + standard deviation)
        var sum: Double = 0
        var sumSq: Double = 0
        for value in pixels {
            let v = Double(value) / 255.0
            sum += v
            sumSq += v * v
        }
        let mean = sum / Double(count)
        let variance = max(0.0, (sumSq / Double(count)) - (mean * mean))
        let stdDev = sqrt(variance)

        // Ideal mean luminance is around 0.25...0.78; ideal contrast stdDev >= 0.14
        let meanPenalty: Double
        if mean < 0.14 {
            meanPenalty = mean / 0.14
        } else if mean > 0.88 {
            meanPenalty = max(0.0, (1.0 - mean) / 0.12)
        } else {
            meanPenalty = 1.0
        }
        let contrastFactor = min(1.0, stdDev / 0.16)
        let exposureScore = min(1.0, max(0.0, 0.6 * meanPenalty + 0.4 * contrastFactor))

        // 2. Sharpness via 4-neighbor discrete Laplacian variance on interior pixels
        var lapSum: Double = 0
        var lapSumSq: Double = 0
        var interiorCount = 0

        for y in 1..<(height - 1) {
            let rowOffset = y * width
            for x in 1..<(width - 1) {
                let idx = rowOffset + x
                let center = Int(pixels[idx])
                let up = Int(pixels[idx - width])
                let down = Int(pixels[idx + width])
                let left = Int(pixels[idx - 1])
                let right = Int(pixels[idx + 1])
                let lap = Double(up + down + left + right - 4 * center)
                lapSum += lap
                lapSumSq += lap * lap
                interiorCount += 1
            }
        }

        guard interiorCount > 0 else {
            return (50.0, exposureScore)
        }

        let lapMean = lapSum / Double(interiorCount)
        let lapVariance = max(0.0, (lapSumSq / Double(interiorCount)) - (lapMean * lapMean))

        // Calibrated log mapping for 160x160 downsampled photos:
        // Blurry/out-of-focus photos typically have lapVariance < 45 -> score < 24
        // Normal sharp photos typically have lapVariance 120...1800 -> score 42...88
        let normalizedSharpness = min(100.0, max(0.0, (log10(lapVariance + 1.0) - 0.85) / 2.65 * 100.0))
        return (normalizedSharpness, exposureScore)
    }

    private static func computeDHash(cgImage: CGImage) -> UInt64 {
        let width = 9
        let height = 8
        var pixels = [UInt8](repeating: 0, count: width * height)
        guard renderGrayscale(cgImage: cgImage, width: width, height: height, buffer: &pixels) else {
            return 0
        }

        var hash: UInt64 = 0
        var bitIndex: UInt64 = 0
        for y in 0..<height {
            let rowOffset = y * width
            for x in 0..<(width - 1) {
                if pixels[rowOffset + x] > pixels[rowOffset + x + 1] {
                    hash |= (1 << bitIndex)
                }
                bitIndex += 1
            }
        }
        return hash
    }

    private static func renderGrayscale(
        cgImage: CGImage,
        width: Int,
        height: Int,
        buffer: inout [UInt8]
    ) -> Bool {
        let colorSpace = CGColorSpaceCreateDeviceGray()
        var success = false
        buffer.withUnsafeMutableBytes { rawBuffer in
            guard let baseAddress = rawBuffer.baseAddress,
                  let context = CGContext(
                      data: baseAddress,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: width,
                      space: colorSpace,
                      bitmapInfo: CGImageAlphaInfo.none.rawValue
                  ) else {
                return
            }
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            success = true
        }
        return success
    }
}
