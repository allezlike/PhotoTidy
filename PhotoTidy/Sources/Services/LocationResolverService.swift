import CoreLocation
import Foundation

/// Rate-limited, coordinate-grid-cached reverse geocoder so scanning thousands of photos never exceeds Apple's CLGeocoder quota.
actor LocationResolverService {
    private let geocoder = CLGeocoder()
    private let cacheURL: URL
    private var gridCache: [String: String] = [:]
    private var lastNetworkCallDate: Date = .distantPast

    /// Quantizes coordinates to ~2.2km grid cells to minimize redundant geocoding requests.
    private let gridStep: Double = 0.02

    init() {
        let cachesDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = cachesDir.appendingPathComponent("PhotoTidy", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        self.cacheURL = folder.appendingPathComponent("location_grid_cache.json")

        if let data = try? Data(contentsOf: cacheURL),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            self.gridCache = decoded
        }
    }

    func gridKey(latitude: Double, longitude: Double) -> String {
        let latBucket = Int((latitude / gridStep).rounded())
        let lonBucket = Int((longitude / gridStep).rounded())
        return "\(latBucket)_\(lonBucket)"
    }

    func cachedCity(latitude: Double, longitude: Double) -> String? {
        gridCache[gridKey(latitude: latitude, longitude: longitude)]
    }

    /// Resolves unique uncached coordinate grids with safe pacing (max ~45 calls/min).
    func resolveLocations(
        coordinates: [(latitude: Double, longitude: Double)],
        maxFreshLookups: Int = 35,
        onProgress: (@Sendable (Int, Int) -> Void)? = nil
    ) async -> [String: String] {
        var uniqueCells: [String: CLLocation] = [:]
        for coord in coordinates {
            let key = gridKey(latitude: coord.latitude, longitude: coord.longitude)
            if gridCache[key] == nil && uniqueCells[key] == nil {
                uniqueCells[key] = CLLocation(latitude: coord.latitude, longitude: coord.longitude)
            }
        }

        let keysToResolve = Array(uniqueCells.keys.prefix(maxFreshLookups))
        let total = keysToResolve.count
        var resolvedCount = 0
        var didModifyCache = false

        for key in keysToResolve {
            if Task.isCancelled { break }
            guard let location = uniqueCells[key] else { continue }

            // Pace requests to stay safely under Apple CLGeocoder's 50 req/min limit
            let elapsed = Date().timeIntervalSince(lastNetworkCallDate)
            if elapsed < 1.25 {
                let waitNs = UInt64((1.25 - elapsed) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: waitNs)
            }
            if Task.isCancelled { break }

            lastNetworkCallDate = Date()
            do {
                let placemarks = try await geocoder.reverseGeocodeLocation(
                    location,
                    preferredLocale: Locale(identifier: "zh_CN")
                )
                if let placemark = placemarks.first,
                   let cityName = Self.formatPlaceName(from: placemark) {
                    gridCache[key] = cityName
                    didModifyCache = true
                }
            } catch {
                // Stop further network lookups if rate-limited or offline; already-resolved results remain intact
                if let clError = error as? CLError, clError.code == .network {
                    break
                }
            }

            resolvedCount += 1
            onProgress?(resolvedCount, total)
        }

        if didModifyCache {
            persistCache()
        }
        return gridCache
    }

    func clearCache() {
        gridCache.removeAll()
        try? FileManager.default.removeItem(at: cacheURL)
    }

    private func persistCache() {
        if let data = try? JSONEncoder().encode(gridCache) {
            try? data.write(to: cacheURL, options: .atomic)
        }
    }

    private static func formatPlaceName(from placemark: CLPlacemark) -> String? {
        let country = placemark.country?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let admin = placemark.administrativeArea?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let city = placemark.locality?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let subLocality = placemark.subLocality?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let isChina = placemark.isoCountryCode == "CN" || country.contains("中国")

        if !city.isEmpty {
            if isChina {
                return city
            }
            return country.isEmpty ? city : "\(country) · \(city)"
        }
        if !admin.isEmpty {
            if isChina {
                return admin
            }
            return country.isEmpty ? admin : "\(country) · \(admin)"
        }
        if !subLocality.isEmpty {
            return subLocality
        }
        return country.isEmpty ? nil : country
    }
}
