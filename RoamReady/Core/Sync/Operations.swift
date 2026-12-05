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
///   SET_TRIP_DATES    {tripId, startDate, endDate}  (7B; both null = no dates)
///   SET_STOP_DAY      {stopId, dayIndex}            (7B; null = not scheduled)
///   SET_STOP_NOTE     {stopId, note}                (7B; null = no note)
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
    /// Phase 7B: the API's limit for a stop note.
    static let maxNoteLength = 500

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

    // MARK: Phase 7B

    /// Plain dates ("2027-05-12"), in the trip's CITY. The server wants both
    /// or neither, so a nil is SENT as null (not left out): "no dates" must
    /// reach the server.
    static func setTripDates(tripId: String, startDate: String?, endDate: String?) -> SyncOperation {
        make("SET_TRIP_DATES", tripId, ["tripId": tripId, "startDate": startDate ?? NSNull(), "endDate": endDate ?? NSNull()])
    }

    static func setStopDay(stopId: String, dayIndex: Int?) -> SyncOperation {
        make("SET_STOP_DAY", stopId, ["stopId": stopId, "dayIndex": dayIndex ?? NSNull()])
    }

    static func setStopNote(stopId: String, note: String?) -> SyncOperation {
        make("SET_STOP_NOTE", stopId, ["stopId": stopId, "note": note ?? NSNull()])
    }

    /// An operation the SERVER proposed (/optimize, /split-days answer
    /// MOVE_STOP / SET_STOP_DAY without an opId). It gets a fresh opId and is
    /// pushed like our own: the server only suggests, the traveller decides.
    /// nil for a kind this version doesn't know (not applied, not sent).
    static func fromProposal(_ proposal: ProposedOperation) -> SyncOperation? {
        switch proposal.type {
        case "MOVE_STOP":
            guard let sortKey = proposal.sortKey else { return nil }
            return moveStop(stopId: proposal.stopId, sortKey: sortKey)
        case "SET_STOP_DAY":
            return setStopDay(stopId: proposal.stopId, dayIndex: proposal.dayIndex)
        default:
            return nil
        }
    }

    /// A stop note as the API accepts it: trimmed, at most 500 characters, nil when empty.
    static func cleanNote(_ note: String?) -> String? {
        guard let note else { return nil }
        let clean = String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxNoteLength))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : clean
    }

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
