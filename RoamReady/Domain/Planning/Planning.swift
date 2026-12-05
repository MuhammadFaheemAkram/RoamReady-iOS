//
//  Planning.swift
//  RoamReady
//
//  Created by BitFuse on 05/12/2026.
//

import Foundation

// MARK: - The route

/// A point of a route: a stop, by id, where it is.
nonisolated struct RoutePoint: Sendable, Equatable {
    let id: String
    let latitude: Double
    let longitude: Double
}

nonisolated struct RouteTotals: Sendable, Equatable {
    let distanceM: Int
    let walkingM: Int
    let walkingMinutes: Int

    static let zero = RouteTotals(distanceM: 0, walkingM: 0, walkingMinutes: 0)
}

nonisolated struct RouteLeg: Sendable, Equatable {
    let fromId: String
    let toId: String
    let totals: RouteTotals
}

nonisolated struct TripRoute: Sendable, Equatable {
    let legs: [RouteLeg]
    let totals: RouteTotals
}

/// THE ROUTE OF A TRIP (Phase 7B), computed ON THE PHONE with the server's
/// formulas (app/domain/route_planning.py), so it works on a plane and agrees
/// with GET /me/trips/{id}/route to the metre (a test checks a recorded answer):
///
///   distance   the straight line between consecutive stops (haversine, on a
///              sphere of 6,371,008.8 m)
///   walking    x 1.3: streets don't go in straight lines (an ESTIMATE, shown as "~")
///   minutes    at 80 m a minute (4.8 km/h), rounded UP, from the TOTAL walk
///              (ten 30-m legs are a 5-minute walk, not "10 min")
///
/// The OPTIMIZER stays on the server (POST /optimize): exact up to 8 stops,
/// heuristics above, and the same answer for every member of the trip.
nonisolated enum RoutePlanner {
    static let earthRadiusM = 6_371_008.8
    static let detourFactor = 1.3
    static let walkingMPerMinute = 80.0

    static func route(_ points: [RoutePoint]) -> TripRoute {
        var legs: [RouteLeg] = []
        var straightTotal = 0.0
        for index in points.indices.dropLast() {
            let here = points[index]
            let there = points[index + 1]
            let straight = haversineM(here.latitude, here.longitude, there.latitude, there.longitude)
            straightTotal += straight
            legs.append(RouteLeg(fromId: here.id, toId: there.id, totals: totals(straight)))
        }
        return TripRoute(legs: legs, totals: totals(straightTotal))
    }

    /// Metres between two points (degrees). A line-by-line port of the server's haversine_m.
    static func haversineM(_ lat1: Double, _ lng1: Double, _ lat2: Double, _ lng2: Double) -> Double {
        let phi1 = lat1 * .pi / 180
        let phi2 = lat2 * .pi / 180
        let deltaPhi = (lat2 - lat1) * .pi / 180
        let deltaLambda = (lng2 - lng1) * .pi / 180
        var a = sin(deltaPhi / 2) * sin(deltaPhi / 2) + cos(phi1) * cos(phi2) * sin(deltaLambda / 2) * sin(deltaLambda / 2)
        a = min(1.0, a) // rounding can push it a hair above 1 for opposite points
        return earthRadiusM * 2 * atan2(a.squareRoot(), (1 - a).squareRoot())
    }

    private static func totals(_ straightM: Double) -> RouteTotals {
        let walking = straightM * detourFactor
        let minutes = walking <= 0 ? 0 : Int((walking / walkingMPerMinute).rounded(.up))
        return RouteTotals(distanceM: metres(straightM), walkingM: metres(walking), walkingMinutes: minutes)
    }

    /// Python's round(): HALF TO EVEN (2.5 -> 2, 3.5 -> 4). Swift's `rounded()`
    /// rounds half away from zero, and would sometimes be 1 m off the server.
    static func metres(_ value: Double) -> Int { Int(value.rounded(.toNearestOrEven)) }
}

// MARK: - Trip days

/// A calendar day with no time and no zone ("2027-05-12"): what trip dates are.
nonisolated struct CivilDate: Sendable, Hashable, Comparable, CustomStringConvertible {
    let year: Int
    let month: Int
    let day: Int

    /// "2027-05-12" -> 12 May 2027; nil if it isn't such a date.
    init?(_ text: String) {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// Today, in that zone (the CITY's clock, for a trip).
    init(_ instant: Date, in zone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.year, .month, .day], from: instant)
        self.init(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    var description: String { String(format: "%04d-%02d-%02d", year, month, day) }

    /// Days from `other` to this one (12 May - 10 May = 2).
    func days(since other: CivilDate) -> Int {
        Self.utc.dateComponents([.day], from: other.utcMidnight, to: utcMidnight).day ?? 0
    }

    func adding(days: Int) -> CivilDate {
        CivilDate(Self.utc.date(byAdding: .day, value: days, to: utcMidnight) ?? utcMidnight, in: TimeZone(identifier: "UTC")!)
    }

    /// Midnight UTC of this day: a Date that the system date pickers and formatters can show.
    var utcMidnight: Date {
        Self.utc.date(from: DateComponents(year: year, month: month, day: day)) ?? Date(timeIntervalSince1970: 0)
    }

    static func < (lhs: CivilDate, rhs: CivilDate) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
}

nonisolated enum TripStatus: Sendable, Equatable {
    case noDates, upcoming, ongoing, finished
}

nonisolated struct TripTiming: Sendable, Equatable {
    let status: TripStatus
    /// How many days (nil without dates).
    let dayCount: Int?
    /// Today's day of the trip IN THE CITY (1 = the first), when ongoing.
    let currentDay: Int?
    /// Days from today (in the city) to the first day, when upcoming: 1 = tomorrow.
    var daysUntilStart: Int? = nil
}

/// "Day 2 of 3", "Starts in 5 days", "Finished" (Phase 7B), computed on the
/// phone with the server's rules (app/domain/trip_days.py).
///
/// WHY THE CITY'S CLOCK: a trip's dates are calendar days IN THE CITY ("12 to
/// 13 May in Lisbon"). At 01:00 on 12 May in Lisbon it is 05:00 in Karachi:
/// the trip has started for a traveller in Karachi too. The phone's own zone
/// would get the first and last day wrong.
///
/// Not synced on purpose (the server says so too): it changes at midnight in
/// the city with no edit at all, so a synced copy would go stale.
nonisolated enum TripDays {
    /// The API's limit: a trip is at most 30 days.
    static let maxTripDays = 30

    static func timing(startDate: String?, endDate: String?, cityTimeZone: String, now: Date) -> TripTiming {
        guard let start = startDate.flatMap(CivilDate.init), let end = endDate.flatMap(CivilDate.init) else {
            return TripTiming(status: .noDates, dayCount: nil, currentDay: nil)
        }
        let today = CivilDate(now, in: zone(cityTimeZone))
        let days = dayCount(start, end)
        if today < start {
            return TripTiming(status: .upcoming, dayCount: days, currentDay: nil, daysUntilStart: start.days(since: today))
        }
        if end < today {
            return TripTiming(status: .finished, dayCount: days, currentDay: nil)
        }
        return TripTiming(status: .ongoing, dayCount: days, currentDay: today.days(since: start) + 1)
    }

    /// 12 to 14 May -> 3 days (both ends count).
    static func dayCount(_ start: CivilDate, _ end: CivilDate) -> Int { end.days(since: start) + 1 }

    /// Day 2 of a trip starting 12 May -> 13 May.
    static func dateOfDay(startDate: String, dayIndex: Int) -> CivilDate? {
        CivilDate(startDate)?.adding(days: dayIndex - 1)
    }

    /// A zone this device's tz data doesn't know falls back to UTC: close enough, and no crash.
    static func zone(_ identifier: String) -> TimeZone {
        TimeZone(identifier: identifier) ?? TimeZone(identifier: "UTC")!
    }
}

// MARK: - The trip reminder

/// "Your trip starts tomorrow" (Phase 7B). The server pushes it to Android
/// phones at 18:00 IN THE TRIP'S CITY the evening before; this iPhone has no
/// push (no Firebase on iOS), so it schedules the SAME moment as a local
/// notification (TripReminderScheduler).
nonisolated enum TripReminders {
    static let hour = 18

    /// 18:00 in the city, the day before the trip starts; nil without dates
    /// or once that moment has passed.
    static func fireDate(startDate: String?, cityTimeZone: String, now: Date) -> Date? {
        guard let start = startDate.flatMap(CivilDate.init) else { return nil }
        let evening = start.adding(days: -1)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TripDays.zone(cityTimeZone)
        guard let date = calendar.date(from: DateComponents(year: evening.year, month: evening.month, day: evening.day, hour: hour)) else {
            return nil
        }
        return date > now ? date : nil
    }
}

// MARK: - Distances and Maps

/// Distances as the account wants them (settings.distanceUnit; the API always sends metres).
nonisolated enum Distances {
    static func format(_ metres: Int, unit: String) -> String {
        if unit == "MI" {
            let miles = Double(metres) / 1609.344
            if miles < 0.1 { return "\(Int(Double(metres) * 3.28084)) ft" }
            return String(format: "%.1f mi", locale: Locale(identifier: "en_US_POSIX"), miles)
        }
        if metres < 1000 { return "\(metres) m" }
        return String(format: "%.1f km", locale: Locale(identifier: "en_US_POSIX"), Double(metres) / 1000)
    }
}

/// "Open in Maps" (Phase 7B): a Google Maps URL for WALKING directions
/// through the stops in order. Apple Maps' URLs take only a start and an end;
/// Google's take up to 9 stops in between, and open in Safari when the Google
/// Maps app isn't installed. A URL: no Maps SDK, no API key.
///
///   https://www.google.com/maps/dir/?api=1&origin=38.6916,-9.216
///       &destination=38.7069,-9.1459&waypoints=38.7375,-9.1545&travelmode=walking
nonisolated enum MapsLinks {
    static let maxWaypoints = 9

    static func walkingDirections(_ points: [(latitude: Double, longitude: Double)]) -> URL? {
        guard let origin = points.first, let destination = points.last else { return nil }
        if points.count == 1 {
            return URL(string: "https://www.google.com/maps/search/?api=1&query=\(format(origin))")
        }
        var url = "https://www.google.com/maps/dir/?api=1"
        url += "&origin=\(format(origin))"
        url += "&destination=\(format(destination))"
        let middle = points.dropFirst().dropLast().prefix(maxWaypoints)
        if !middle.isEmpty {
            url += "&waypoints=" + middle.map(format).joined(separator: "%7C") // "|", encoded
        }
        url += "&travelmode=walking"
        return URL(string: url)
    }

    private static func format(_ point: (latitude: Double, longitude: Double)) -> String {
        String(format: "%.6f,%.6f", locale: Locale(identifier: "en_US_POSIX"), point.latitude, point.longitude)
    }
}
