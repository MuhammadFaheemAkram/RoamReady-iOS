//
//  CityMapper.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import Foundation

/// Pure translation functions between the three city representations:
/// `CityDTO` (network) → `CityEntity` (SwiftData) → `City` (domain).
///
/// Keeping mapping in one place enforces the layered rule that no single type
/// serves two roles, and makes the transformations independently testable.
enum CityMapper {
    static func makeEntity(from dto: CityDTO, now: Date) -> CityEntity {
        CityEntity(
            id: dto.id,
            name: dto.name,
            country: dto.country,
            summary: dto.description,
            imageURLString: dto.imageURL,
            travelTips: dto.travelTips,
            lastUpdated: now
        ).withPackFields(dto)
    }

    /// Updates an existing entity in place, refreshing its `lastUpdated` stamp.
    static func update(_ entity: CityEntity, from dto: CityDTO, now: Date) {
        entity.name = dto.name
        entity.country = dto.country
        entity.summary = dto.description
        entity.imageURLString = dto.imageURL
        entity.travelTips = dto.travelTips
        entity.lastUpdated = now
        entity.withPackFields(dto)
    }

    /// Produces the domain value, deriving `cacheStatus` from the entity's
    /// `lastUpdated` and the active policy at the current instant.
    static func toDomain(_ entity: CityEntity, now: Date, policy: CachePolicy) -> City {
        City(
            id: entity.id,
            name: entity.name,
            country: entity.country,
            description: entity.summary,
            imageURL: entity.imageURLString.flatMap(URL.init(string:)),
            travelTips: entity.travelTips,
            lastUpdated: entity.lastUpdated,
            cacheStatus: policy.status(lastUpdated: entity.lastUpdated, now: now),
            timeZone: entity.timeZone
        )
    }
}

extension CityEntity {
    /// Phase 7A: the fields only the API sends.
    @discardableResult
    func withPackFields(_ dto: CityDTO) -> CityEntity {
        latitude = dto.latitude
        longitude = dto.longitude
        timeZone = dto.timeZone
        placeCount = dto.placeCount
        version = dto.version
        return self
    }
}
