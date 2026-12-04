//
//  AppError.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import Foundation

/// The single error type surfaced to the domain and UI layers.
///
/// Lower layers (networking, persistence) translate their failures into an
/// `AppError` so that view models and views reason about a small, stable set of
/// cases rather than leaking `URLError`, `DecodingError`, or SwiftData errors
/// upward.
///
/// Phase 7A: the RoamReady API (Core/Networking/APIClient.swift) adds
/// `server(message:code:statusCode:)` and `sessionExpired`.
enum AppError: Error, Sendable, Equatable {
    /// No connection, a timeout, or the server is down.
    case offline
    /// The server answered 4xx / 5xx; `message` is its `detail`, `code` its
    /// stable code (e.g. SYNC_RESET_REQUIRED, EMAIL_TAKEN).
    case server(message: String, code: String, statusCode: Int)
    /// The refresh token was refused: the session is over (the sign-in screen shows).
    case sessionExpired
    /// An answer this app version can't read.
    case decoding(String)
    /// A requested resource does not exist.
    case notFound
    /// Reading or writing the local store failed.
    case persistence(String)
    /// Anything not covered above.
    case unknown
}

extension AppError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .offline:
            "Can't reach RoamReady. Showing what's on this phone."
        case .server(let message, _, _):
            message
        case .sessionExpired:
            "Your session has ended. Please sign in again."
        case .decoding:
            "Unexpected answer from the server. Please update the app."
        case .notFound:
            "We couldn't find what you were looking for."
        case .persistence(let message):
            "A local storage error occurred: \(message)"
        case .unknown:
            "Something went wrong. Please try again."
        }
    }

    /// The server refused this request and always will (a rule, a malformed
    /// request): retrying can't help. 401 (session), 408 and 429 (try later)
    /// are NOT permanent. (Android: `ApiException.isPermanent()`.)
    nonisolated var isPermanent: Bool {
        guard case .server(_, _, let status) = self else { return false }
        return (400...499).contains(status) && ![401, 408, 429].contains(status)
    }
}
