//
//  Operations.swift
//  RoamReady
//
//  Created by BitFuse on 04/12/2026.
//

import Foundation

/// The sync operations the API understands (Phase 7A), built as JSON in ONE
/// place. Field names are the API's (app/schemas/sync.py):
///
///   SAVE_PLACE        {placeId}
///   UNSAVE_PLACE      {placeId}
///   CREATE_TRIP       {tripId, cityId, title}
///   RENAME_TRIP       {tripId, title}
///   DELETE_TRIP       {tripId}                     (owner only)
///   ADD_STOP          {stopId, tripId, placeId, sortKey}
///   MOVE_STOP         {stopId, sortKey}
///   SET_STOP_VISITED  {stopId, visited, visitedAt?}
///   REMOVE_STOP       {stopId}
///
/// Each gets a NEW opId (a UUID) here, once, stored with it in the outbox.
/// A push retried after a timeout sends the same opId, and the server
/// answers "already done" instead of doing it twice.
nonisolated struct SyncOperation: Sendable, Equatable {
    let opId: String
    let type: String
    /// The trip / stop / place it's about.
    let entityId: String
    /// The JSON to push, exactly.
    let json: Data

    static let maxTitleLength = 80

    static func savePlace(_ placeId: String) -> SyncOperation { make("SAVE_PLACE", placeId, ["placeId": placeId]) }
    static func unsavePlace(_ placeId: String) -> SyncOperation { make("UNSAVE_PLACE", placeId, ["placeId": placeId]) }

    static func createTrip(tripId: String, cityId: String, title: String) -> SyncOperation {
        make("CREATE_TRIP", tripId, ["tripId": tripId, "cityId": cityId, "title": title])
    }

    static func renameTrip(tripId: String, title: String) -> SyncOperation {
        make("RENAME_TRIP", tripId, ["tripId": tripId, "title": title])
    }

    static func deleteTrip(_ tripId: String) -> SyncOperation { make("DELETE_TRIP", tripId, ["tripId": tripId]) }

    static func addStop(stopId: String, tripId: String, placeId: String, sortKey: String) -> SyncOperation {
        make("ADD_STOP", stopId, ["stopId": stopId, "tripId": tripId, "placeId": placeId, "sortKey": sortKey])
    }

    static func moveStop(stopId: String, sortKey: String) -> SyncOperation {
        make("MOVE_STOP", stopId, ["stopId": stopId, "sortKey": sortKey])
    }

    /// `visitedAt`: when it was ticked. Ticked offline at 10:00 and pushed at
    /// 20:00 is still "visited at 10:00" on the server.
    static func setStopVisited(stopId: String, visited: Bool, visitedAt: Date?) -> SyncOperation {
        var fields: [String: Any] = ["stopId": stopId, "visited": visited]
        if visited, let visitedAt { fields["visitedAt"] = ISO8601DateFormatter().string(from: visitedAt) }
        return make("SET_STOP_VISITED", stopId, fields)
    }

    static func removeStop(_ stopId: String) -> SyncOperation { make("REMOVE_STOP", stopId, ["stopId": stopId]) }

    /// A trip title as the API accepts it: trimmed, at most 80 characters.
    static func cleanTitle(_ title: String) -> String {
        String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxTitleLength))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func make(_ type: String, _ entityId: String, _ fields: [String: Any]) -> SyncOperation {
        let opId = UUID().uuidString.lowercased()
        var object = fields
        object["opId"] = opId
        object["type"] = type
        // .sortedKeys: the same operation always serializes the same way (tests, logs).
        let json = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
        return SyncOperation(opId: opId, type: type, entityId: entityId, json: json)
    }
}

/// A new id for a trip or a stop: a LOWERCASE UUID. The server stores UUIDs
/// lowercased, and the pull sends them back that way: an uppercase id here
/// (`UUID().uuidString`, v1's ids) would come back as a different string.
nonisolated func newEntityID() -> String { UUID().uuidString.lowercased() }
