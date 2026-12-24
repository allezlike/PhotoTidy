import XCTest
@testable import PhotoTidy

final class PhotoTidyCoreTests: XCTestCase {

    // MARK: - ClutterDetector Tests

    func testNativeScreenshotDetected() {
        let input = ClutterInput(
            mediaType: .photo,
            isScreenshot: true,
            originalFilename: "IMG_9012.PNG",
            pixelWidth: 1179,
            pixelHeight: 2556,
            duration: 0,
            fileSizeBytes: 512_000,
            sourceAlbumHints: [],
            hasCameraEXIF: false,
            isAnimatedOrGIF: false,
            uniformTypeIdentifier: "public.png",
            isUtilityImage: true,
            recognizedTextLength: 80
        )
        let match = ClutterDetector.detect(input)
        XCTAssertEqual(match?.category, .screenshot)
    }

    func testScreenRecordingDetected() {
        let input = ClutterInput(
            mediaType: .video,
            isScreenshot: false,
            originalFilename: "RPReplay_Final1735000000.MP4",
            pixelWidth: 1179,
            pixelHeight: 2556,
            duration: 24.5,
            fileSizeBytes: 12_400_000,
            sourceAlbumHints: [],
            hasCameraEXIF: false,
            isAnimatedOrGIF: false,
            uniformTypeIdentifier: "public.mpeg-4",
            isUtilityImage: false,
            recognizedTextLength: 0
        )
        let match = ClutterDetector.detect(input)
        XCTAssertEqual(match?.category, .screenRecording)
    }

    func testWeChatSavedImageDetectedViaAlbumOrFilename() {
        let albumInput = ClutterInput(
            mediaType: .photo,
            isScreenshot: false,
            originalFilename: "IMG_4432.JPG",
            pixelWidth: 1080,
            pixelHeight: 1440,
            duration: 0,
            fileSizeBytes: 340_000,
            sourceAlbumHints: ["微信"],
            hasCameraEXIF: false,
            isAnimatedOrGIF: false,
            uniformTypeIdentifier: "public.jpeg",
            isUtilityImage: false,
            recognizedTextLength: 0
        )
        XCTAssertEqual(ClutterDetector.detect(albumInput)?.category, .socialSaved)

        let filenameInput = ClutterInput(
            mediaType: .photo,
            isScreenshot: false,
            originalFilename: "mmexport1734990012345.jpg",
            pixelWidth: 1080,
            pixelHeight: 1440,
            duration: 0,
            fileSizeBytes: 280_000,
            sourceAlbumHints: [],
            hasCameraEXIF: false,
            isAnimatedOrGIF: false,
            uniformTypeIdentifier: "public.jpeg",
            isUtilityImage: false,
            recognizedTextLength: 0
        )
        XCTAssertEqual(ClutterDetector.detect(filenameInput)?.category, .socialSaved)
    }

    func testStickerAndGIFDetected() {
        let gifInput = ClutterInput(
            mediaType: .photo,
            isScreenshot: false,
            originalFilename: "funny.gif",
            pixelWidth: 320,
            pixelHeight: 320,
            duration: 0,
            fileSizeBytes: 98_000,
            sourceAlbumHints: [],
            hasCameraEXIF: false,
            isAnimatedOrGIF: true,
            uniformTypeIdentifier: "com.compuserve.gif",
            isUtilityImage: false,
            recognizedTextLength: 0
        )
        XCTAssertEqual(ClutterDetector.detect(gifInput)?.category, .stickerOrMeme)
    }

    func testRealCameraPhotoNotFlaggedAsClutter() {
        let cameraPhoto = ClutterInput(
            mediaType: .photo,
            isScreenshot: false,
            originalFilename: "IMG_3821.HEIC",
            pixelWidth: 4032,
            pixelHeight: 3024,
            duration: 0,
            fileSizeBytes: 2_800_000,
            sourceAlbumHints: [],
            hasCameraEXIF: true,
            isAnimatedOrGIF: false,
            uniformTypeIdentifier: "public.heic",
            isUtilityImage: false,
            recognizedTextLength: 0
        )
        XCTAssertNil(ClutterDetector.detect(cameraPhoto))
    }

    // MARK: - VisionTaxonomy Tests

    func testDocumentReceiptClassificationViaOCR() {
        let result = VisionTaxonomy.classify(
            VisionSignalInput(
                classifications: [("paper", 0.55), ("indoor", 0.35)],
                faceCount: 0,
                animalCount: 0,
                recognizedText: "电子普通发票 实付金额 ¥128.00 订单编号 20261224001",
                textBlockCount: 6
            )
        )
        XCTAssertEqual(result.category, .documents)
    }

    func testPetClassificationViaAnimalDetector() {
        let result = VisionTaxonomy.classify(
            VisionSignalInput(
                classifications: [("indoor", 0.65), ("sofa", 0.52)],
                faceCount: 0,
                animalCount: 1,
                recognizedText: "",
                textBlockCount: 0
            )
        )
        XCTAssertEqual(result.category, .pets)
    }

    func testFoodClassificationBeatsIndoorBackground() {
        let result = VisionTaxonomy.classify(
            VisionSignalInput(
                classifications: [("food", 0.88), ("noodle", 0.72), ("table", 0.75), ("indoor", 0.65)],
                faceCount: 0,
                animalCount: 0,
                recognizedText: "",
                textBlockCount: 0
            )
        )
        XCTAssertEqual(result.category, .food)
    }

    func testPortraitClassificationViaFaceCount() {
        let result = VisionTaxonomy.classify(
            VisionSignalInput(
                classifications: [("outdoor", 0.45)],
                faceCount: 2,
                animalCount: 0,
                recognizedText: "",
                textBlockCount: 0
            )
        )
        XCTAssertEqual(result.category, .people)
    }

    // MARK: - BestShotScorer & Hamming Distance Tests

    func testBestShotScorerPrefersSharpFavoritedPhoto() {
        let blurry = makeSampleItem(id: "blurry", sharpness: 14, exposure: 0.4, favorite: false, aesthetics: 0.3)
        let sharpBest = makeSampleItem(id: "sharpBest", sharpness: 82, exposure: 0.9, favorite: true, aesthetics: 0.85)
        let normal = makeSampleItem(id: "normal", sharpness: 65, exposure: 0.8, favorite: false, aesthetics: 0.6)

        let ranked = BestShotScorer.rankCluster(items: [blurry, normal, sharpBest])
        XCTAssertEqual(ranked.map(\.id), ["sharpBest", "normal", "blurry"])
    }

    func testArchiveBucketBuilderGroupsByMonthAndCity() {
        let decItem = makeSampleItem(id: "1", city: "杭州市")
        let decItem2 = makeSampleItem(id: "2", city: "杭州市")
        let shItem = makeSampleItem(id: "3", city: "上海市")

        let cityBuckets = BestShotScorer.buildTimeOrLocationBuckets(
            items: [decItem, decItem2, shItem],
            mode: .byLocation,
            albumPrefix: "智理 · "
        )

        XCTAssertEqual(cityBuckets.count, 2)
        XCTAssertEqual(cityBuckets.first?.title, "杭州市")
        XCTAssertEqual(cityBuckets.first?.suggestedAlbumName, "智理 · 杭州市")
        XCTAssertEqual(cityBuckets.first?.photoIDs.count, 2)
    }

    func testDHashHammingDistance() {
        XCTAssertEqual(ImageQualityAnalyzer.hammingDistance(0b1010_1100, 0b1010_1100), 0)
        XCTAssertEqual(ImageQualityAnalyzer.hammingDistance(0b1010_1100, 0b1010_0011), 4)
    }

    // MARK: - Helpers

    private func makeSampleItem(
        id: String,
        sharpness: Double = 70,
        exposure: Double = 0.8,
        favorite: Bool = false,
        aesthetics: Double? = nil,
        city: String? = nil
    ) -> PhotoItem {
        PhotoItem(
            id: id,
            mediaType: .photo,
            creationDate: Date(timeIntervalSince1970: 1_766_534_400),
            modificationDate: Date(timeIntervalSince1970: 1_766_534_400),
            pixelWidth: 4032,
            pixelHeight: 3024,
            duration: 0,
            fileSizeBytes: 2_000_000,
            originalFilename: "IMG_\(id).HEIC",
            isFavorite: favorite,
            isScreenshot: false,
            isBurst: false,
            burstIdentifier: nil,
            latitude: city != nil ? 30.2741 : nil,
            longitude: city != nil ? 120.1551 : nil,
            locationCity: city,
            sourceAlbumHints: [],
            hasCameraEXIF: true,
            sharpnessScore: sharpness,
            exposureScore: exposure,
            aestheticsScore: aesthetics,
            isUtilityImage: false,
            dHash: 0,
            smartCategory: .scenery,
            smartCategoryConfidence: 0.8,
            visionLabels: ["landscape"],
            detectedTextSnippet: "",
            faceCount: 0,
            animalCount: 0,
            clutterCategory: nil,
            clutterReason: nil
        )
    }
}
