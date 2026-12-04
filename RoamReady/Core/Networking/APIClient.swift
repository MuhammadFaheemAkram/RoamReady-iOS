//
//  APIClient.swift
//  RoamReady
//
//  Created by BitFuse on 04/12/2026.
//

import Foundation

/// One request to the RoamReady API.
nonisolated struct APIRequest: Sendable {
    var method: String
    var path: String
    var query: [URLQueryItem] = []
    var body: Data?
    var contentType: String?
    /// false for login / register / refresh / logout: no token, and a 401
    /// there must never trigger a refresh (it would loop).
    var isAuthenticated = true
    var headers: [String: String] = [:]

    static func get(_ path: String, query: [URLQueryItem] = []) -> APIRequest {
        APIRequest(method: "GET", path: path, query: query)
    }

    static func json(_ method: String, _ path: String, _ body: some Encodable, isAuthenticated: Bool = true) throws -> APIRequest {
        APIRequest(
            method: method,
            path: path,
            body: try JSONEncoder().encode(body),
            contentType: "application/json",
            isAuthenticated: isAuthenticated
        )
    }

    /// A PUT / DELETE without a body (bookmarks, a deleted note).
    static func bodyless(_ method: String, _ path: String, query: [URLQueryItem] = []) -> APIRequest {
        APIRequest(method: method, path: path, query: query)
    }

    /// `application/x-www-form-urlencoded`, for POST /auth/login (the OAuth2
    /// password flow: the email goes in a field called "username").
    static func form(_ path: String, _ fields: [String: String]) -> APIRequest {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let body = fields
            .sorted { $0.key < $1.key }
            .map { key, value in
                "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value)"
            }
            .joined(separator: "&")
        return APIRequest(
            method: "POST",
            path: path,
            body: Data(body.utf8),
            contentType: "application/x-www-form-urlencoded",
            isAuthenticated: false
        )
    }
}

/// `URLSession` + the API's rules, in one place (Phase 7A, ported from DevJourney iOS):
///
/// 1. adds `Authorization: Bearer <access token>`;
/// 2. on **401**, refreshes the tokens ONCE and repeats the request;
/// 3. turns every failure into an `AppError` the screens can show:
///
///    | What happened                         | AppError                       |
///    |---------------------------------------|--------------------------------|
///    | no connection / server down           | `.offline`                     |
///    | 4xx / 5xx                             | `.server(message:code:...)`    |
///    | refresh token refused (login is over) | `.sessionExpired` + signed out |
///    | JSON that doesn't match a DTO         | `.decoding`                    |
///
/// The Android app splits this into an OkHttp interceptor (1), an
/// Authenticator (2) and `apiCall { }` (3).
final class APIClient {
    let baseURL: URL
    private let session: URLSession
    private let authSession: AuthSession

    /// THE REFRESH RACE: the sync and a screen may send requests at once and
    /// get two 401s. If each refreshed, the second would send a refresh token
    /// the first already rotated away, and the server treats that as theft
    /// and revokes the whole login. So the first 401 starts ONE refresh task;
    /// the others await the same task. (Android: `synchronized`.) This class
    /// runs on the main actor, so checking and setting it can't interleave.
    private var refreshTask: Task<AuthTokens, Error>?

    init(baseURL: URL = APIConfiguration.baseURL, session: URLSession = .shared, authSession: AuthSession) {
        self.baseURL = baseURL
        self.session = session
        self.authSession = authSession
    }

    // MARK: - Public

    func send<Response: Decodable>(_ request: APIRequest, as type: Response.Type = Response.self) async throws -> Response {
        let data = try await data(for: request)
        do {
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw AppError.decoding(String(describing: error))
        }
    }

    /// For 204 No Content (bookmarks, a deleted note, logout).
    func sendWithoutResponse(_ request: APIRequest) async throws {
        _ = try await data(for: request)
    }

    /// The answer's raw bytes (a city pack file). The caller checks and decodes them.
    func sendRaw(_ request: APIRequest) async throws -> Data {
        try await data(for: request)
    }

    /// Phase 7A: a GET with `If-None-Match`. A 304 ("you already have it")
    /// returns nil data: the pack manifest is usually one tiny 304.
    func conditionalGet(_ request: APIRequest, etag: String?) async throws -> (data: Data?, etag: String?) {
        var request = request
        if let etag { request.headers["If-None-Match"] = etag }
        let (data, response) = try await data(for: request, acceptNotModified: true)
        if response.statusCode == 304 { return (nil, etag) }
        return (data, response.value(forHTTPHeaderField: "ETag"))
    }

    // MARK: - Status and refresh

    private func data(for request: APIRequest) async throws -> Data {
        try await data(for: request, acceptNotModified: false).0
    }

    private func data(for request: APIRequest, acceptNotModified: Bool) async throws -> (Data, HTTPURLResponse) {
        let token = request.isAuthenticated ? authSession.tokens?.accessToken : nil
        var (data, response) = try await perform(request, accessToken: token)

        if response.statusCode == 401, request.isAuthenticated, let token {
            // Expired access token: refresh (once, shared) and try again ONCE.
            let fresh = try await refreshedTokens(replacing: token)
            (data, response) = try await perform(request, accessToken: fresh.accessToken)
        }

        if acceptNotModified, response.statusCode == 304 { return (data, response) }
        guard (200..<300).contains(response.statusCode) else {
            let retryAfter = response.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init)
            throw Self.error(from: data, statusCode: response.statusCode, retryAfterSeconds: retryAfter)
        }
        return (data, response)
    }

    /// Returns tokens newer than `failedAccessToken`, refreshing only if nobody else has.
    private func refreshedTokens(replacing failedAccessToken: String) async throws -> AuthTokens {
        // Another request already refreshed while ours was in flight: just use it.
        if let current = authSession.tokens, current.accessToken != failedAccessToken {
            return current
        }
        if let refreshTask {
            do {
                return try await refreshTask.value
            } catch AppError.server(_, _, let status) where status == 401 || status == 403 {
                throw AppError.sessionExpired // the first request already signed out
            }
        }
        guard let refreshToken = authSession.tokens?.refreshToken else {
            throw AppError.sessionExpired
        }

        let task = Task { try await self.callRefresh(refreshToken) }
        refreshTask = task
        defer { refreshTask = nil }
        do {
            let tokens = try await task.value
            authSession.update(tokens)
            return tokens
        } catch AppError.server(_, _, let status) where status == 401 || status == 403 {
            // Refresh token expired, revoked, or the account was suspended.
            authSession.signOut()
            throw AppError.sessionExpired
        }
        // Offline during the refresh: the error passes through and the user
        // stays signed in (the next request will try again).
    }

    private func callRefresh(_ refreshToken: String) async throws -> AuthTokens {
        let request = try APIRequest.json("POST", "auth/refresh", RefreshRequestDTO(refreshToken: refreshToken), isAuthenticated: false)
        let dto: TokenResponseDTO = try await send(request)
        return AuthTokens(accessToken: dto.accessToken, refreshToken: dto.refreshToken)
    }

    // MARK: - Transport

    private func perform(_ request: APIRequest, accessToken: String?) async throws -> (Data, HTTPURLResponse) {
        // "/static/packs/…" (a path from the server, outside /api/v1/) is
        // resolved against the server's root; "me/sync/pull" against the base URL.
        let url = request.path.hasPrefix("/")
            ? URL(string: request.path, relativeTo: baseURL)!.absoluteURL
            : baseURL.appending(path: request.path)
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        if !request.query.isEmpty { components.queryItems = request.query }
        var urlRequest = URLRequest(url: components.url!)
        urlRequest.httpMethod = request.method
        urlRequest.httpBody = request.body
        urlRequest.timeoutInterval = 15
        // The app keeps its OWN copy of everything (SwiftData): URLSession's
        // cache must never answer for the server.
        urlRequest.cachePolicy = .reloadIgnoringLocalCacheData
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        if let contentType = request.contentType {
            urlRequest.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        if let accessToken {
            urlRequest.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        }
        for (name, value) in request.headers {
            urlRequest.setValue(value, forHTTPHeaderField: name)
        }

        do {
            let (data, response) = try await session.data(for: urlRequest)
            guard let http = response as? HTTPURLResponse else { throw AppError.offline }
            return (data, http)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError() // the screen went away: not an error to show
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as AppError {
            throw error
        } catch {
            throw AppError.offline
        }
    }

    /// The API's error body, turned into one readable message.
    /// "Some fields are invalid." alone doesn't help in an alert, so the
    /// first field error is added: "Some fields are invalid. password: ...".
    /// A 429 says how long to wait in `Retry-After`; the message tells the user.
    nonisolated static func error(from data: Data, statusCode: Int, retryAfterSeconds: Int? = nil) -> AppError {
        guard let dto = try? JSONDecoder().decode(APIErrorDTO.self, from: data) else {
            return .server(message: "The server returned an error (HTTP \(statusCode)).", code: "HTTP_\(statusCode)", statusCode: statusCode)
        }
        var message = dto.detail
        if dto.code == "VALIDATION_ERROR", let first = dto.errors?.first {
            message += " \(first.field ?? "request"): \(first.message)"
        } else if let retryAfterSeconds {
            message += " (Try again in \(waitText(retryAfterSeconds)).)"
        }
        return .server(message: message, code: dto.code, statusCode: statusCode)
    }

    /// A Retry-After wait a person can read: "45 s", "3 min", "11 h 40 min".
    /// (The export limit answers with waits like 41988 seconds.)
    /// Minutes round up, so "Try again in 3 min" is never too early.
    nonisolated static func waitText(_ seconds: Int) -> String {
        if seconds < 60 { return "\(max(seconds, 1)) s" }
        let minutes = (seconds + 59) / 60
        if minutes < 60 { return "\(minutes) min" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(rest) min"
    }
}
