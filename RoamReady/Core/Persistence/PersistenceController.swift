//
//  PersistenceController.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import Foundation
import SwiftData

/// Builds the app's `ModelContainer` — the root of the SwiftData stack and the
/// single source of truth every screen ultimately observes.
///
/// A `ModelContainer` wraps Core Data's `NSPersistentContainer`; the `.schema`
/// lists every `@Model` type so SwiftData can build the underlying object model.
enum PersistenceController {
    /// Every persisted model type, in one place, so the container and any test
    /// harness stay in sync.
    static let schema = Schema([
        CityEntity.self,
        PlaceEntity.self,
        ItineraryEntity.self,
        ItineraryPlaceEntity.self,
        SyncMetadata.self,
        // Phase 7A
        PendingOperationEntity.self,
        CityPackEntity.self,
        // Phase 7B
        TripMemberEntity.self
    ])

    /// Phase 7A: the SAME on-disk store as v1. SwiftData upgrades it in place
    /// (a lightweight migration: every new property has a default), so v1's
    /// trips and saved places are kept; `LegacyDataQueue` then queues them for
    /// the server.
    ///
    /// Creates a container.
    /// - Parameter inMemory: when `true`, data lives only for the process
    ///   lifetime. Used by previews and unit tests so each run starts clean.
    static func makeContainer(inMemory: Bool) -> ModelContainer {
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        do {
            return try ModelContainer(for: schema, configurations: configuration)
        } catch {
            // A failure here means the on-disk store is irrecoverably corrupt or
            // the schema is invalid — both are unrecoverable at launch.
            fatalError("Failed to create ModelContainer: \(error)")
        }
    }
}
