//
//  RelativeTime.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import Foundation

/// Formats timestamps as human-friendly relative strings ("2 hours ago",
/// "Never") for sync/last-updated labels throughout the app.
enum RelativeTime {
    private static let formatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return f
    }()

    /// Returns e.g. "2 hours ago", or `placeholder` when `date` is `nil`.
    static func string(for date: Date?, relativeTo now: Date, placeholder: String = "Never") -> String {
        guard let date else { return placeholder }
        // A sync that just finished is stamped a moment AFTER the screen read
        // `now`, which the formatter calls "in 0 seconds". Anything under 5 s
        // old (or a hair in the future) reads as "just now".
        if now.timeIntervalSince(date) < 5 { return "just now" }
        return formatter.localizedString(for: date, relativeTo: now)
    }
}
