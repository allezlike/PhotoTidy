import Photos
import SwiftUI
import UIKit

/// Efficient asynchronous PHAsset image view backed by PHCachingImageManager with automatic cancellation.
struct AssetThumbnailView: View {
    let assetID: String
    var targetSize: CGSize = CGSize(width: 260, height: 260)
    var contentMode: ContentMode = .fill
    var highQuality: Bool = false
    var duration: TimeInterval? = nil

    @State private var image: UIImage?
    @State private var requestID: PHImageRequestID = PHInvalidImageRequestID

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                Rectangle()
                    .fill(Color.secondary.opacity(0.14))
                    .overlay {
                        Image(systemName: "photo")
                            .font(.callout)
                            .foregroundStyle(.tertiary)
                    }
            }

            if let duration, duration > 0 {
                Text(Self.formatDuration(duration))
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(.black.opacity(0.65), in: Capsule())
                    .padding(4)
            }
        }
        .onAppear {
            loadThumbnail()
        }
        .onChange(of: assetID) { _, _ in
            cancelRequest()
            image = nil
            loadThumbnail()
        }
        .onDisappear {
            cancelRequest()
        }
    }

    private func loadThumbnail() {
        let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: [assetID], options: nil)
        guard let asset = fetchResult.firstObject else { return }

        let options = PHImageRequestOptions()
        options.deliveryMode = highQuality ? .highQualityFormat : .opportunistic
        options.resizeMode = highQuality ? .exact : .fast
        options.isNetworkAccessAllowed = true

        let phContentMode: PHImageContentMode = (contentMode == .fill) ? .aspectFill : .aspectFit

        requestID = PhotoLibraryService.shared.cachingManager.requestImage(
            for: asset,
            targetSize: targetSize,
            contentMode: phContentMode,
            options: options
        ) { resultImage, _ in
            if let resultImage {
                DispatchQueue.main.async {
                    self.image = resultImage
                }
            }
        }
    }

    private func cancelRequest() {
        if requestID != PHInvalidImageRequestID {
            PhotoLibraryService.shared.cachingManager.cancelImageRequest(requestID)
            requestID = PHInvalidImageRequestID
        }
    }

    private static func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }
}
