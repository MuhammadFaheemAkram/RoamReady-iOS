//
//  LocalWriter.swift
//  RoamReady
//
//  Created by BitFuse on 04/12/2026.
//

import Foundation
import SwiftData

/// Every change to "my data" (saved places, trips) goes through here (Phase 7A).
///
///     let now = clock.now
///     stop.isVisited = true                                        // 1. the change
///     try writer.queue(.setStopVisited(stopId:visited:visitedAt:), at: now)  // 2. its operation
///     try writer.commit()                                          // 3. ONE save, then a sync soon
///
/// The change and its outbox row are saved by the SAME `context.save()`:
/// the app can be killed at any moment, and either both are on disk or
/// neither is. Then the screens re-read (PersistenceObserver) and a sync is
/// asked for (2 s later: ten quick taps = one sync).
///
/// Android analogy: `database.withTransaction { ... enqueue(op) }` +
/// `syncScheduler.requestSync()` (LocalWriter.kt).
@MainActor
final class LocalWriter {
    let context: ModelContext
    private let observer: PersistenceObserver
    /// Set after creation (the scheduler needs the engine, which needs the
    /// writer's context); nil in tests that only check what was queued.
    weak var scheduler: SyncScheduling?
    private var lastSequence: Int?

    init(context: ModelContext, observer: PersistenceObserver, scheduler: SyncScheduling? = nil) {
        self.context = context
        self.observer = observer
        self.scheduler = scheduler
    }

    /// Adds an operation to the outbox (saved by the next `commit()`).
    func queue(_ operation: SyncOperation, at time: Date) throws {
        let sequence = try nextSequence()
        context.insert(PendingOperationEntity(
            opId: operation.opId,
            type: operation.type,
            entityId: operation.entityId,
            payload: operation.json,
            createdAt: time,
            sequence: sequence
        ))
    }

    /// Saves the change + its operations together, then asks for a sync.
    /// A failed save is rolled back, so the screen and the disk agree.
    func commit() throws {
        do {
            try context.save()
        } catch {
            context.rollback()
            lastSequence = nil
            throw AppError.persistence(error.localizedDescription)
        }
        observer.notifyChange()
        scheduler?.requestSync()
    }

    /// The outbox's order: one more than the highest so far.
    private func nextSequence() throws -> Int {
        if lastSequence == nil {
            var descriptor = FetchDescriptor<PendingOperationEntity>(sortBy: [SortDescriptor(\.sequence, order: .reverse)])
            descriptor.fetchLimit = 1
            lastSequence = try context.fetch(descriptor).first?.sequence ?? 0
        }
        lastSequence! += 1
        return lastSequence!
    }
}
