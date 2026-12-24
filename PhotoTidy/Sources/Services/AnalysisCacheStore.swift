import Foundation
import Vision

/// Persists incremental scan results, archived Vision feature prints, user settings, and operation history locally on device.
actor AnalysisCacheStore {
    private let baseDirectory: URL
    private let featurePrintDirectory: URL
    private let indexURL: URL
    private let historyURL: URL
    private let settingsURL: URL

    private var index: [String: CachedAssetAnalysis] = [:]

    init() {
        let fileManager = FileManager.default
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let base = appSupport.appendingPathComponent("PhotoTidy", isDirectory: true)
        let fpDir = base.appendingPathComponent("FeaturePrints", isDirectory: true)

        try? fileManager.createDirectory(at: base, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: fpDir, withIntermediateDirectories: true)

        self.baseDirectory = base
        self.featurePrintDirectory = fpDir
        self.indexURL = base.appendingPathComponent("analysis_index_v1.json")
        self.historyURL = base.appendingPathComponent("operation_history.json")
        self.settingsURL = base.appendingPathComponent("scan_settings.json")

        if let data = try? Data(contentsOf: indexURL),
           let envelope = try? JSONDecoder().decode(CacheEnvelope.self, from: data),
           envelope.schemaVersion == CachedAssetAnalysis.currentSchemaVersion {
            self.index = envelope.items
        }
    }

    // MARK: - Asset Analysis Cache

    func cachedAnalysis(for assetID: String, modificationDate: Date?) -> CachedAssetAnalysis? {
        guard let record = index[assetID] else { return nil }
        let modTS = modificationDate?.timeIntervalSince1970 ?? 0
        guard abs(record.modificationTimestamp - modTS) < 1.0 else {
            return nil
        }
        return record
    }

    func saveAnalysis(_ analysis: CachedAssetAnalysis, featurePrint: VNFeaturePrintObservation?) {
        index[analysis.assetID] = analysis
        if let featurePrint {
            saveFeaturePrint(featurePrint, for: analysis.assetID)
        }
    }

    func loadFeaturePrint(for assetID: String) -> VNFeaturePrintObservation? {
        let url = featurePrintURL(for: assetID)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: VNFeaturePrintObservation.self, from: data)
    }

    func flushIndexToDisk() {
        let envelope = CacheEnvelope(schemaVersion: CachedAssetAnalysis.currentSchemaVersion, items: index)
        if let data = try? JSONEncoder().encode(envelope) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }

    func removeAssets(ids: [String]) {
        let fileManager = FileManager.default
        for id in ids {
            index.removeValue(forKey: id)
            try? fileManager.removeItem(at: featurePrintURL(for: id))
        }
        flushIndexToDisk()
    }

    func clearAnalysisCache() {
        index.removeAll()
        let fileManager = FileManager.default
        try? fileManager.removeItem(at: indexURL)
        try? fileManager.removeItem(at: featurePrintDirectory)
        try? fileManager.createDirectory(at: featurePrintDirectory, withIntermediateDirectories: true)
    }

    func calculateDiskSizeBytes() -> Int64 {
        let fileManager = FileManager.default
        guard let enumerator = fileManager.enumerator(
            at: baseDirectory,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let size = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    // MARK: - Settings & Operation History

    func loadSettings() -> ScanSettings {
        guard let data = try? Data(contentsOf: settingsURL),
              let decoded = try? JSONDecoder().decode(ScanSettings.self, from: data) else {
            return ScanSettings()
        }
        return decoded
    }

    func saveSettings(_ settings: ScanSettings) {
        if let data = try? JSONEncoder().encode(settings) {
            try? data.write(to: settingsURL, options: .atomic)
        }
    }

    func loadHistory() -> [OperationRecord] {
        guard let data = try? Data(contentsOf: historyURL),
              let decoded = try? JSONDecoder().decode([OperationRecord].self, from: data) else {
            return []
        }
        return decoded
    }

    func appendHistory(_ record: OperationRecord) -> [OperationRecord] {
        var records = loadHistory()
        records.insert(record, at: 0)
        if records.count > 100 {
            records = Array(records.prefix(100))
        }
        if let data = try? JSONEncoder().encode(records) {
            try? data.write(to: historyURL, options: .atomic)
        }
        return records
    }

    // MARK: - Private Helpers

    private func saveFeaturePrint(_ observation: VNFeaturePrintObservation, for assetID: String) {
        guard let data = try? NSKeyedArchiver.archivedData(
            withRootObject: observation,
            requiringSecureCoding: true
        ) else {
            return
        }
        try? data.write(to: featurePrintURL(for: assetID), options: .atomic)
    }

    private func featurePrintURL(for assetID: String) -> URL {
        // PHAsset.localIdentifier contains "/" (e.g., "UUID/L0/001"), so encode safely as filename
        let safeName = Data(assetID.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "=", with: "")
        return featurePrintDirectory.appendingPathComponent("\(safeName).fp")
    }
}
