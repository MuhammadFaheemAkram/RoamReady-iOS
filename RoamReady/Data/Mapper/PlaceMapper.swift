//
//  PlaceMapper.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import Foundation

/// Translation between `PlaceDTO` → `PlaceEntity` → `Place`.
enum PlaceMapper {
    static func makeEntity(from dto: PlaceDTO, cityName: String, now: Date, isSaved: Bool = false) -> PlaceEntity {
        PlaceEntity(
            id: dto.id,
            cityId: dto.cityId,
            cityName: cityName,
            name: dto.name,
            summary: dto.description,
            categoryRaw: dto.category.lowercased(),
            imageURLString: dto.imageURL,
            rating: dto.rating,
            isSaved: isSaved,
            lastUpdated: now
        ).withPackFields(dto)
    }

    /// Refreshes remote-owned fields while deliberately preserving `isSaved`,
    /// which is user-owned local state the remote must never overwrite.
    static func update(_ entity: PlaceEntity, from dto: PlaceDTO, cityName: String, now: Date) {
        entity.cityId = dto.cityId
        entity.cityName = cityName
        entity.name = dto.name
        entity.summary = dto.description
        entity.categoryRaw = dto.category.lowercased()
        entity.imageURLString = dto.imageURL
        entity.rating = dto.rating
        entity.lastUpdated = now
        entity.withPackFields(dto)
    }

    static func toDomain(_ entity: PlaceEntity) -> Place {
        Place(
            id: entity.id,
            cityId: entity.cityId,
            name: entity.name,
            description: entity.summary,
            category: PlaceCategory.from(entity.categoryRaw),
            imageURL: entity.imageURLString.flatMap(URL.init(string:)),
            rating: entity.rating,
            isSaved: entity.isSaved,
            cityName: entity.cityName,
            latitude: entity.latitude,
            longitude: entity.longitude
        )
    }
}

extension PlaceEntity {
    /// Phase 7A: the fields only the API sends.
    @discardableResult
    func withPackFields(_ dto: PlaceDTO) -> PlaceEntity {
        latitude = dto.latitude
        longitude = dto.longitude
        attribution = dto.attribution
        return self
    }
}
