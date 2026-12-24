import Foundation

struct ClutterInput {
    let mediaType: MediaKind
    let isScreenshot: Bool
    let originalFilename: String
    let pixelWidth: Int
    let pixelHeight: Int
    let duration: TimeInterval
    let fileSizeBytes: Int64
    let sourceAlbumHints: [String]
    let hasCameraEXIF: Bool
    let isAnimatedOrGIF: Bool
    let uniformTypeIdentifier: String
    let isUtilityImage: Bool
    let recognizedTextLength: Int
}

struct ClutterMatch: Equatable {
    let category: ClutterCategory
    let reason: String
}

/// Pure heuristic classifier for iOS screenshots, screen recordings, WeChat/social media saves, and stickers/memes.
enum ClutterDetector {
    private static let socialAlbumKeywords: [(keyword: String, label: String)] = [
        ("微信", "微信"),
        ("wechat", "微信"),
        ("micromsg", "微信"),
        ("qq", "QQ"),
        ("tim", "TIM"),
        ("小红书", "小红书"),
        ("xiaohongshu", "小红书"),
        ("微博", "微博"),
        ("weibo", "微博"),
        ("抖音", "抖音"),
        ("douyin", "抖音"),
        ("tiktok", "TikTok"),
        ("知乎", "知乎"),
        ("zhihu", "知乎"),
        ("哔哩", "哔哩哔哩"),
        ("bilibili", "哔哩哔哩"),
        ("淘宝", "淘宝"),
        ("拼多多", "拼多多"),
        ("闲鱼", "闲鱼"),
        ("豆瓣", "豆瓣"),
        ("贴吧", "贴吧"),
        ("telegram", "Telegram"),
        ("whatsapp", "WhatsApp"),
        ("instagram", "Instagram"),
        ("twitter", "X / Twitter"),
        ("pinterest", "Pinterest")
    ]

    private static let socialFilenamePrefixes: [(pattern: String, label: String)] = [
        ("mmexport", "微信导出"),
        ("wx_camera", "微信保存"),
        ("micromsg", "微信"),
        ("wechat", "微信"),
        ("mqq", "QQ"),
        ("qq_", "QQ"),
        ("xhs_", "小红书"),
        ("xiaohongshu", "小红书"),
        ("weibo", "微博"),
        ("sinaimg", "微博"),
        ("douyin", "抖音"),
        ("zhihu", "知乎"),
        ("bili", "哔哩哔哩"),
        ("taobao", "淘宝"),
        ("pdd_", "拼多多"),
        ("tg_", "Telegram")
    ]

    private static let stickerKeywords = ["sticker", "emoji", "meme", "biaoqing", "doutu", "表情"]

    static func detect(_ input: ClutterInput) -> ClutterMatch? {
        let lowerFilename = input.originalFilename.lowercased()
        let lowerUTI = input.uniformTypeIdentifier.lowercased()

        // 1. Native iOS screenshots
        if input.isScreenshot {
            return ClutterMatch(category: .screenshot, reason: "iOS 系统截屏标记")
        }
        if input.mediaType == .photo,
           (lowerFilename.hasPrefix("screenshot") || lowerFilename.contains("截屏") || lowerFilename.contains("截图")) {
            return ClutterMatch(category: .screenshot, reason: "文件名匹配截屏特征")
        }

        // 2. Screen recordings
        if input.mediaType == .video {
            if lowerFilename.hasPrefix("rpreplay") ||
                lowerFilename.contains("screenrecording") ||
                lowerFilename.contains("screen_recording") ||
                lowerFilename.contains("replaykit") ||
                lowerFilename.contains("录屏") {
                return ClutterMatch(category: .screenRecording, reason: "系统录屏文件名特征")
            }
            if !input.hasCameraEXIF && isLikelyIPhoneScreenAspect(width: input.pixelWidth, height: input.pixelHeight) {
                return ClutterMatch(category: .screenRecording, reason: "屏幕比例且无相机录制信息")
            }
            return nil
        }

        // 3. Stickers, GIFs, and tiny memes
        if input.isAnimatedOrGIF || lowerUTI.contains("gif") || lowerFilename.hasSuffix(".gif") {
            return ClutterMatch(category: .stickerOrMeme, reason: "GIF 动图或表情包")
        }
        if stickerKeywords.contains(where: { lowerFilename.contains($0) }) {
            return ClutterMatch(category: .stickerOrMeme, reason: "文件名匹配表情包特征")
        }

        let maxSide = max(input.pixelWidth, input.pixelHeight)
        let minSide = min(input.pixelWidth, input.pixelHeight)
        if !input.hasCameraEXIF && maxSide > 0 && maxSide <= 540 {
            return ClutterMatch(category: .stickerOrMeme, reason: "小尺寸无相机信息图（\(input.pixelWidth)×\(input.pixelHeight)）")
        }
        if !input.hasCameraEXIF && maxSide > 0 && maxSide <= 720 && minSide > 0 {
            let ratio = Double(maxSide) / Double(minSide)
            if ratio <= 1.25 && input.fileSizeBytes > 0 && input.fileSizeBytes < 260_000 {
                return ClutterMatch(category: .stickerOrMeme, reason: "方图小体积图片，疑似表情包或头像")
            }
        }

        // 4. Third-party social app album membership
        for albumName in input.sourceAlbumHints {
            let lowerAlbum = albumName.lowercased()
            for entry in socialAlbumKeywords where lowerAlbum.contains(entry.keyword) {
                return ClutterMatch(category: .socialSaved, reason: "来自「\(entry.label)」应用相簿")
            }
        }

        // 5. Social app filename patterns
        for entry in socialFilenamePrefixes where lowerFilename.contains(entry.pattern) {
            return ClutterMatch(category: .socialSaved, reason: "文件名匹配「\(entry.label)」保存规律")
        }

        // 6. Long stitched screenshots / chat history / web captures (missing camera EXIF + extreme aspect ratio)
        if !input.hasCameraEXIF && minSide > 0 {
            let aspect = Double(maxSide) / Double(minSide)
            if aspect >= 2.35 {
                return ClutterMatch(category: .socialSaved, reason: "超长比例图片（疑似聊天记录长截图或图文长图）")
            }
            if (lowerUTI.contains("png") || lowerUTI.contains("webp") || lowerFilename.hasSuffix(".png") || lowerFilename.hasSuffix(".webp"))
                && input.recognizedTextLength >= 18 {
                return ClutterMatch(category: .socialSaved, reason: "PNG/WebP 含文字图片（疑似应用保存或截屏）")
            }
            if isLikelyIPhoneScreenAspect(width: input.pixelWidth, height: input.pixelHeight) &&
                (lowerUTI.contains("png") || input.isUtilityImage) {
                return ClutterMatch(category: .screenshot, reason: "符合 iPhone 屏幕比例且无相机 EXIF")
            }
        }

        return nil
    }

    static func isLikelyIPhoneScreenAspect(width: Int, height: Int) -> Bool {
        guard width > 0, height > 0 else { return false }
        let longSide = Double(max(width, height))
        let shortSide = Double(min(width, height))
        let ratio = longSide / shortSide
        // Covers modern Face ID iPhones (~2.165:1) and classic 16:9 iPhones (~1.778:1)
        let matchesModernScreen = abs(ratio - 2.165) <= 0.06 && shortSide >= 750 && shortSide <= 1400
        let matchesClassicScreen = abs(ratio - 1.778) <= 0.04 && (shortSide == 750 || shortSide == 1080 || shortSide == 1242)
        return matchesModernScreen || matchesClassicScreen
    }
}
