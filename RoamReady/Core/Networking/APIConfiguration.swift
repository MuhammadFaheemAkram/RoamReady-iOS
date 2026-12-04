//
//  APIConfiguration.swift
//  RoamReady
//
//  Created by BitFuse on 04/12/2026.
//

import Foundation

/// Where the RoamReady API lives (Phase 7A): the FastAPI project in
/// `~/BitFuse/Python/roamready-api`, port 8008.
///
/// The Simulator shares the Mac's network, so `127.0.0.1` IS the Mac (the
/// Android emulator needs `10.0.2.2` instead). For an iPhone on the same
/// Wi-Fi, set `ROAMREADY_API_BASE_URL` in the scheme's environment variables,
/// e.g. `http://192.168.1.20:8010/api/v1/`.
///
/// Plain `http` to a local address is allowed by `NSAllowsLocalNetworking` in
/// `Info.plist` (project root) (App Transport Security blocks it otherwise).
nonisolated enum APIConfiguration {
    static let defaultBaseURL = URL(string: "http://127.0.0.1:8010/api/v1/")!

    static var baseURL: URL {
        if let override = ProcessInfo.processInfo.environment["ROAMREADY_API_BASE_URL"],
           let url = URL(string: override) {
            return url
        }
        return defaultBaseURL
    }
}
