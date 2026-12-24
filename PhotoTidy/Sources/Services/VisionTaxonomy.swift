import Foundation

struct VisionSignalInput {
    let classifications: [(identifier: String, confidence: Double)]
    let faceCount: Int
    let animalCount: Int
    let recognizedText: String
    let textBlockCount: Int
}

struct SmartCategoryResult: Equatable {
    let category: SmartCategory
    let confidence: Double
}

/// Maps Apple Vision classification identifiers + face/animal/OCR signals to user-friendly Chinese photo categories.
enum VisionTaxonomy {
    private static let documentOCRKeywords: [String] = [
        "发票", "电子普通发票", "增值税", "收据", "小票", "实付", "合计", "订单号", "订单编号",
        "身份证", "居民身份证", "护照", "驾驶证", "行驶证", "银行卡", "社保卡",
        "登机牌", "火车票", "车次", "检票口", "快递", "运单号", "合同", "协议",
        "病历", "处方", "体检报告", "检验报告", "验证码", "转账", "付款成功", "账单",
        "invoice", "receipt", "subtotal", "total", "order", "boarding pass", "passport", "license"
    ]

    private static let categoryKeywords: [SmartCategory: [String]] = [
        .pets: [
            "cat", "dog", "pet", "puppy", "kitten", "feline", "canine", "mammal",
            "animal", "bird", "wildlife", "rabbit", "hamster", "squirrel", "horse",
            "duck", "swan", "parrot", "fish", "aquarium", "turtle", "panda", "bear", "deer"
        ],
        .food: [
            "food", "dish", "meal", "cuisine", "dessert", "cake", "coffee", "tea",
            "drink", "beverage", "noodle", "ramen", "sushi", "pizza", "burger", "sandwich",
            "meat", "steak", "seafood", "shrimp", "crab", "fruit", "salad", "breakfast",
            "soup", "bread", "pastry", "ice_cream", "chocolate", "snack", "vegetable",
            "rice", "dumpling", "barbecue", "bbq", "wine", "beer", "cocktail", "bakery", "dining"
        ],
        .people: [
            "person", "people", "portrait", "selfie", "adult", "child", "baby", "kid",
            "crowd", "group", "wedding", "bride", "groom", "human", "face", "family",
            "smile", "fashion", "clothing", "athlete", "dancer"
        ],
        .documents: [
            "document", "receipt", "paper", "text", "handwriting", "screenshot", "whiteboard",
            "blackboard", "poster", "menu", "ticket", "card", "letter", "newspaper",
            "magazine", "book_page", "barcode", "qr", "sign", "chart", "diagram", "slide", "webpage"
        ],
        .scenery: [
            "landscape", "mountain", "ocean", "sea", "beach", "shore", "coast", "sky",
            "sunset", "sunrise", "cloud", "forest", "woods", "lake", "river", "waterfall",
            "snow", "glacier", "desert", "valley", "canyon", "meadow", "hill", "island",
            "nature", "outdoor", "horizon", "countryside", "scenic", "park", "trail"
        ],
        .architecture: [
            "building", "architecture", "skyscraper", "city", "cityscape", "skyline", "street",
            "bridge", "tower", "temple", "palace", "church", "cathedral", "castle",
            "landmark", "monument", "urban", "downtown", "plaza", "alley", "roof", "facade"
        ],
        .plants: [
            "flower", "plant", "blossom", "petal", "rose", "tulip", "sunflower", "lotus",
            "cherry_blossom", "bouquet", "garden", "botanical", "leaf", "foliage", "flora",
            "succulent", "cactus", "herb", "bonsai", "tree"
        ],
        .vehicles: [
            "car", "vehicle", "automobile", "sedan", "suv", "truck", "bus", "train",
            "railway", "subway", "airplane", "aircraft", "jet", "helicopter", "bicycle",
            "motorcycle", "scooter", "boat", "ship", "yacht", "ferry", "highway", "traffic"
        ],
        .indoor: [
            "indoor", "interior", "room", "bedroom", "living_room", "kitchen", "bathroom",
            "office", "furniture", "table", "desk", "chair", "sofa", "couch", "bed",
            "lamp", "window", "curtain", "shelf", "laptop", "computer", "monitor", "home"
        ]
    ]

    static func classify(_ input: VisionSignalInput) -> SmartCategoryResult {
        var scores: [SmartCategory: Double] = [:]
        let lowerText = input.recognizedText.lowercased()

        // 1. OCR signals for documents / receipts / IDs
        let matchedDocKeywords = documentOCRKeywords.filter { lowerText.contains($0) }.count
        if matchedDocKeywords >= 1 {
            scores[.documents, default: 0] += min(1.0, 0.72 + Double(matchedDocKeywords) * 0.12)
        } else if input.recognizedText.count >= 45 && input.textBlockCount >= 5 && input.faceCount == 0 {
            scores[.documents, default: 0] += 0.78
        }

        // 2. Dedicated Vision detectors (high precision)
        if input.animalCount > 0 {
            scores[.pets, default: 0] += 0.92
        }
        if input.faceCount > 0 {
            scores[.people, default: 0] += min(0.95, 0.68 + Double(min(input.faceCount, 4)) * 0.06)
        }

        // 3. General VNClassifyImageRequest observations
        for item in input.classifications where item.confidence >= 0.15 {
            let normalizedID = item.identifier.lowercased()
            let tokens = Set(normalizedID.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))

            for (category, keywords) in categoryKeywords {
                let matched = keywords.contains { keyword in
                    if keyword.contains("_") {
                        return normalizedID.contains(keyword)
                    }
                    return tokens.contains(keyword) || normalizedID == keyword
                }
                if matched {
                    // Use max + modest additive boost so a single strong label isn't drowned out by generic ones
                    let current = scores[category, default: 0]
                    let weight: Double = (category == .indoor) ? 0.68 : 0.95
                    let weighted = item.confidence * weight
                    scores[category] = max(current, weighted) + min(0.15, weighted * 0.18)
                }
            }
        }

        // Slight disambiguation: if clear food or pet dominates, don't let background indoor/table win
        if let foodScore = scores[.food], foodScore >= 0.55 {
            scores[.indoor] = (scores[.indoor] ?? 0) * 0.55
        }
        if let petScore = scores[.pets], petScore >= 0.60 {
            scores[.indoor] = (scores[.indoor] ?? 0) * 0.55
        }
        if let peopleScore = scores[.people], peopleScore >= 0.65, input.faceCount > 0 {
            scores[.indoor] = (scores[.indoor] ?? 0) * 0.60
        }

        if let best = scores.max(by: { $0.value < $1.value }), best.value >= 0.25 {
            return SmartCategoryResult(category: best.key, confidence: min(1.0, best.value))
        }

        return SmartCategoryResult(category: .other, confidence: 0.2)
    }
}
