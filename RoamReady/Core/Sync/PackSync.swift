//
//  PackSync.swift
//  RoamReady
//
//  Created by BitFuse on 04/12/2026.
//

import Foundation
import SwiftData

/// What a pack check did, for the Sync Center.
nonisolated struct PackReport: Sendable, Equatable {
    var unchanged: Bool
    var downloadedCities: [String] = []
    var removedCities = 0

    var summary: String {
        if unchanged { return "City packs: up to date (304)" }
        if downloadedCities.isEmpty && removedCities == 0 { return "City packs: up to date" }
        var parts: [String] = []
        if !downloadedCities.isEmpty { parts.append("\(downloadedCities.joined(separator: ", ")) downloaded") }
        if removedCities > 0 { parts.append("\(removedCities) retired") }
        return "City packs: " + parts.joined(separator: ", ")
    }
}

/// "SYNC ALL" IS PACK DOWNLOADS (Phase 7A). v1 read bundled JSON; now:
///
///   1. GET /packs/manifest with If-None-Match: <our ETag>
///        304 -> nothing changed anywhere: ONE tiny request, done
///        200 -> for each city: is its sha256 the one we hold?
///   2. Only the cities whose sha256 changed: download the pack, gunzip,
///      check the hash (PackDecoder), replace the city and its places in ONE save
///   3. A city that left the manifest was retired: removed (saved places
///      are kept: detached from the city first, as "Clear cache" does)
///
/// The new ETag is saved only when EVERY pack is installed: if one download
/// fails, the next check gets a 200 again (not a 304) and retries it.
/// (Android: PackSync.kt.)
@MainActor
final class PackSync {
    private let api: RoamReadyAPI
    private let context: ModelContext
    private let observer: PersistenceObserver
    private let clock: DateProvider

    init(api: RoamReadyAPI, context: ModelContext, observer: PersistenceObserver, clock: DateProvider) {
        self.api = api
        self.context = context
        self.observer = observer
        self.clock = clock
    }

    /// `onlyCityId`: refresh one city (City details' refresh); nil = every city.
    @discardableResult
    func sync(onlyCityId: String? = nil) async throws -> PackReport {
        let metadata = try SyncMetadata.load(in: context)
        let installed = Dictionary(
            try context.fetch(FetchDescriptor<CityPackEntity>()).map { ($0.cityId, $0.sha256) },
            uniquingKeysWith: { first, _ in first }
        )
        // No pack installed (a fresh install, or the cache was cleared): ask for the full manifest.
        let etag = installed.isEmpty ? nil : metadata.manifestEtag
        let (manifest, newEtag) = try await api.packManifest(etag: etag)
        guard let manifest else {
            try confirmCatalog()
            return PackReport(unchanged: true)
        }
        guard manifest.format == supportedPackFormat else { throw PackDecoder.Failure.unsupportedFormat(manifest.format) }

        var report = PackReport(unchanged: false)
        for entry in manifest.packs {
            if let onlyCityId, entry.cityId != onlyCityId { continue }
            if installed[entry.cityId] == entry.sha256 { continue } // the usual case
            let bytes = try await api.downloadPack(path: entry.url)
            let pack = try PackDecoder.decode(bytes, expectedSHA256: entry.sha256)
            try install(pack, entry: entry)
            report.downloadedCities.append(entry.cityName)
        }

        if onlyCityId == nil {
            let current = Set(manifest.packs.map(\.cityId))
            for city in try context.fetch(FetchDescriptor<CityEntity>()) where !current.contains(city.id) {
                try removeCity(city)
                report.removedCities += 1
            }
            // Every pack is installed: from now on, an unchanged manifest is a 304.
            metadata.manifestEtag = newEtag
        }
        try context.save()
        try confirmCatalog()
        return report
    }

    /// One city and all its places, from its pack, in ONE save.
    private func install(_ pack: CityPackDTO, entry: PackEntryDTO) throws {
        let now = clock.now
        let city: CityEntity
        if let existing = try fetchCity(pack.city.id) {
            CityMapper.update(existing, from: pack.city, now: now)
            city = existing
        } else {
            city = CityMapper.makeEntity(from: pack.city, now: now)
            context.insert(city)
        }
        let cityId = pack.city.id
        let existingPlaces = try context.fetch(FetchDescriptor<PlaceEntity>(predicate: #Predicate { $0.cityId == cityId }))
        var byId = Dictionary(existingPlaces.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for dto in pack.places {
            if let place = byId.removeValue(forKey: dto.id) {
                PlaceMapper.update(place, from: dto, cityName: city.name, now: now) // keeps isSaved
                place.city = city
            } else {
                let place = PlaceMapper.makeEntity(from: dto, cityName: city.name, now: now)
                place.city = city
                context.insert(place)
            }
        }
        // Places the pack no longer has: gone, unless saved (MY data keeps its snapshot).
        for leftover in byId.values {
            if leftover.isSaved { leftover.city = nil } else { context.delete(leftover) }
        }
        if let pack = try fetchPack(cityId) {
            pack.sha256 = entry.sha256
            pack.version = entry.version
            pack.installedAt = now
        } else {
            context.insert(CityPackEntity(cityId: cityId, sha256: entry.sha256, version: entry.version, installedAt: now))
        }
        try context.save()
        observer.notifyChange()
    }

    private func removeCity(_ city: CityEntity) throws {
        for place in city.places {
            if place.isSaved { place.city = nil } else { context.delete(place) }
        }
        let cityId = city.id
        if let pack = try fetchPack(cityId) { context.delete(pack) }
        context.delete(city)
    }

    /// The server just confirmed our copy: the cache-status chips turn FRESH.
    private func confirmCatalog() throws {
        let now = clock.now
        for city in try context.fetch(FetchDescriptor<CityEntity>()) { city.lastUpdated = now }
        try context.save()
        observer.notifyChange()
    }

    private func fetchCity(_ id: String) throws -> CityEntity? {
        var descriptor = FetchDescriptor<CityEntity>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func fetchPack(_ cityId: String) throws -> CityPackEntity? {
        var descriptor = FetchDescriptor<CityPackEntity>(predicate: #Predicate { $0.cityId == cityId })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }
}

extension SyncMetadata {
    /// The single row, created on first use.
    @MainActor
    static func load(in context: ModelContext) throws -> SyncMetadata {
        var descriptor = FetchDescriptor<SyncMetadata>()
        descriptor.fetchLimit = 1
        if let existing = try context.fetch(descriptor).first { return existing }
        let created = SyncMetadata()
        context.insert(created)
        return created
    }
}
