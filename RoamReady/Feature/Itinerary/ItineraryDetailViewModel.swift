//
//  ItineraryDetailViewModel.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import Foundation

/// A day of the trip, with its stops in walking order ("Day 1 · Wed 12 May"),
/// or "Not scheduled" / "Stops".
struct DaySection: Identifiable, Equatable {
    /// "day-1", "unscheduled", "all".
    let id: String
    let title: String
    let dayIndex: Int?
    /// "4.2 km · ~57 min walk", "Nothing planned", or nil.
    let routeText: String?
    let stops: [StopLine]
}

struct StopLine: Identifiable, Equatable {
    let stop: ItineraryPlace
    /// From the previous stop of the same day: "650 m · ~11 min".
    let legText: String?

    var id: String { stop.id }
}

/// UI state for one trip (Phase 7B: its dates and days, its route, its people).
struct ItineraryDetailState: Equatable {
    var isLoading = true
    var itinerary: Itinerary? = nil
    var cityName = ""
    /// "Day 2 of 3 · Lisbon time", "Starts in 5 days", "Finished", "No dates yet".
    var timingText = ""
    /// "12 May – 13 May 2027".
    var datesText: String? = nil
    var dayCount = 0
    /// "3 stops · 4.2 km · ~57 min walk".
    var routeText = ""
    var sections: [DaySection] = []
    var members: [TripMember] = []
    var activity: [ActivityItem] = []
    /// Why there is no activity to show ("Activity needs a connection.").
    var activityMessage: String? = nil
    var distanceUnit = "KM"
    var isOnline = true
    /// Saved places for this itinerary's city that aren't already added.
    var addablePlaces: [Place] = []
    /// A server call is running (Optimize, an invite, ...).
    var isWorking = false
    /// Phase 7A: a refused action ("You can view this trip, but not change it.").
    var errorMessage: String? = nil
    /// A short confirmation ("Demo Friend is now a viewer").
    var infoMessage: String? = nil
    /// Phase 7B: the server's proposals, waiting for "Apply" or "Keep".
    var optimizeProposal: OptimizeProposal? = nil
    var splitProposal: SplitDaysProposal? = nil
    /// A new invite link, shown ONCE (the server keeps only its hash).
    var inviteLink: String? = nil
    /// The trip is gone from this device (left, or deleted elsewhere): close the screen.
    var isClosed = false
}

/// Drives ONE TRIP (Phase 7B: the 7A itinerary detail, grown).
///
/// What works offline: everything about the trip itself (dates, days, notes,
/// the route's distances, Open in Maps): local edits with an outbox
/// operation, or computed here. What needs the server: Optimize and Split
/// into days (the server's planner), sharing, members' changes, activity.
///
/// The 7B actions call the repositories directly: one-line use cases would
/// add files, not logic (the same choice as the Android app).
@MainActor
@Observable
final class ItineraryDetailViewModel {
    let itineraryId: String
    private(set) var state = ItineraryDetailState()

    private var environment: AppEnvironment?
    private var observeItineraries: ObserveItinerariesUseCase?
    private var observeSaved: ObserveSavedPlacesUseCase?
    private var addPlace: AddPlaceToItineraryUseCase?
    private var removePlace: RemovePlaceFromItineraryUseCase?
    private var markVisited: MarkPlaceVisitedUseCase?
    private var reorder: ReorderItineraryUseCase?
    private var rename: RenameItineraryUseCase?

    private var allSaved: [Place] = []
    private var cities: [City] = []
    private let clock: DateProvider
    /// The activity is the server's: after a change here (or one pulled from
    /// another member), fetch it again once the sync has had time to push.
    private var activityRefresh: Task<Void, Never>?
    nonisolated static let activityRefreshDelay: Duration = .seconds(4)

    init(itineraryId: String, clock: DateProvider = SystemDateProvider()) {
        self.itineraryId = itineraryId
        self.clock = clock
    }

    func observe(environment: AppEnvironment) async {
        configure(environment)
        async let itinerariesLoop: Void = runItinerariesLoop()
        async let savedLoop: Void = runSavedLoop()
        async let citiesLoop: Void = runCitiesLoop()
        async let membersLoop: Void = runMembersLoop()
        async let settingsLoop: Void = runSettingsLoop()
        async let onlineLoop: Void = runOnlineLoop()
        _ = await (itinerariesLoop, savedLoop, citiesLoop, membersLoop, settingsLoop, onlineLoop)
    }

    // MARK: - Stops (offline OK)

    func add(_ place: Place) {
        run { try self.addPlace?(itineraryId: self.itineraryId, place: place) }
    }

    func removeStop(_ stop: ItineraryPlace) {
        run { try self.removePlace?(stopId: stop.id) }
    }

    func toggleVisited(_ stop: ItineraryPlace) {
        run { try self.markVisited?(stopId: stop.id, isVisited: !stop.isVisited) }
    }

    /// Persists a new stop order. Phase 7A: only the stops that really moved
    /// get a new sort key (MOVE_STOP).
    func reorderStops(_ orderedStopIds: [String]) {
        run { try self.reorder?(itineraryId: self.itineraryId, orderedStopIds: orderedStopIds) }
    }

    /// Phase 7B: a drag INSIDE one day. The day's stops take the same places
    /// in the whole trip's order, in their new order; the others don't move.
    func reorderWithinSection(_ section: DaySection, from offsets: IndexSet, to destination: Int) {
        guard let itinerary = state.itinerary else { return }
        let sectionIds = Self.move(section.stops.map(\.id), from: offsets, to: destination)
        let inSection = Set(sectionIds)
        var next = sectionIds.makeIterator()
        let ordered = itinerary.places.map { stop in inSection.contains(stop.id) ? (next.next() ?? stop.id) : stop.id }
        reorderStops(ordered)
    }

    /// Phase 7A: RENAME_TRIP.
    func renameTrip(to title: String) {
        run { try self.rename?(id: self.itineraryId, title: title) }
    }

    // MARK: - Dates, days, notes (offline OK)

    /// Dates from the pickers: midnight UTC of each chosen day (the view sets
    /// the pickers' time zone to UTC, so a picked "12 May" is 12 May here too).
    func setDates(start: Date, end: Date) {
        let utc = TimeZone(identifier: "UTC")!
        let first = CivilDate(start, in: utc).description
        let last = CivilDate(end, in: utc).description
        let hadDates = state.itinerary?.startDate != nil
        run { try self.environment?.itineraryRepository.setDates(itineraryId: self.itineraryId, startDate: first, endDate: last) }
        // The first time a trip gets dates, a "starts tomorrow" reminder starts to make sense.
        if !hadDates, let reminders = environment?.tripReminders {
            Task { _ = await reminders.requestPermission() }
        }
    }

    func clearDates() {
        run { try self.environment?.itineraryRepository.setDates(itineraryId: self.itineraryId, startDate: nil, endDate: nil) }
    }

    func setDay(_ stop: ItineraryPlace, day: Int?) {
        run { try self.environment?.itineraryRepository.setStopDay(stopId: stop.id, dayIndex: day) }
    }

    func setNote(_ stop: ItineraryPlace, note: String) {
        run { try self.environment?.itineraryRepository.setStopNote(stopId: stop.id, note: note) }
    }

    /// Google Maps, walking, through the stops of `dayIndex` (or the whole trip) in order.
    func mapsURL(dayIndex: Int?) -> URL? {
        guard let itinerary = state.itinerary else { return nil }
        let stops = itinerary.places.filter { dayIndex == nil || $0.dayIndex == dayIndex }
        return MapsLinks.walkingDirections(stops.map { ($0.latitude, $0.longitude) })
    }

    // MARK: - The server's planner (online)

    func optimize(dayIndex: Int? = nil) {
        work {
            guard let planning = self.environment?.planningRepository else { return }
            let proposal = try await planning.optimize(tripId: self.itineraryId, dayIndex: dayIndex)
            if proposal.savedM <= 0 || proposal.operations.isEmpty {
                self.state.infoMessage = "This order is already the shortest found."
            } else {
                self.state.optimizeProposal = proposal
            }
        }
    }

    func splitDays() {
        guard state.dayCount > 0 else {
            state.errorMessage = "Give the trip dates first."
            return
        }
        work {
            guard let planning = self.environment?.planningRepository else { return }
            self.state.splitProposal = try await planning.splitDays(tripId: self.itineraryId)
        }
    }

    /// "Apply": the proposals become ordinary edits (local at once, pushed with new opIds).
    func applyProposal() {
        let operations = state.optimizeProposal?.operations ?? state.splitProposal?.operations ?? []
        dismissProposal()
        run { try self.environment?.itineraryRepository.applyProposals(itineraryId: self.itineraryId, proposals: operations) }
    }

    func dismissProposal() {
        state.optimizeProposal = nil
        state.splitProposal = nil
    }

    // MARK: - Sharing (online)

    /// A new link for `role` (EDITOR or VIEWER). Shown ONCE: the server keeps only its hash.
    func createInvite(role: String) {
        work {
            guard let sharing = self.environment?.sharingRepository else { return }
            self.state.inviteLink = try await sharing.createInvite(tripId: self.itineraryId, role: role)
        }
    }

    func dismissInvite() {
        state.inviteLink = nil
    }

    /// What to share: "Join my trip "Lisbon weekend" on RoamReady: roamready://invite/…".
    func inviteMessage(_ link: String) -> String {
        "Join my trip \"\(state.itinerary?.title ?? "")\" on RoamReady: \(link)"
    }

    func changeRole(_ member: TripMember, to role: String) {
        work {
            try await self.environment?.sharingRepository.changeRole(tripId: self.itineraryId, userId: member.userId, role: role)
            self.state.infoMessage = role == "OWNER"
                ? "\(member.name) now owns the trip"
                : "\(member.name) is now \(Self.roleName(role).lowercased())"
        }
    }

    func removeMember(_ member: TripMember) {
        work {
            try await self.environment?.sharingRepository.removeMember(tripId: self.itineraryId, userId: member.userId)
            self.state.infoMessage = "\(member.name) was removed"
        }
    }

    func leave() {
        work {
            try await self.environment?.sharingRepository.leave(tripId: self.itineraryId)
            self.state.isClosed = true
        }
    }

    func refreshActivity() async {
        guard let sharing = environment?.sharingRepository else { return }
        do {
            state.activity = try await sharing.activity(tripId: itineraryId)
            state.activityMessage = state.activity.isEmpty ? "Nothing yet." : nil
        } catch AppError.offline {
            state.activityMessage = "Activity needs a connection."
        } catch {
            // A trip still only on this device (not pushed yet) has no history on the server.
            state.activityMessage = "No activity yet."
        }
    }

    private func scheduleActivityRefresh() {
        activityRefresh?.cancel()
        activityRefresh = Task { [weak self] in
            try? await Task.sleep(for: Self.activityRefreshDelay) // the push goes 2 s after a change
            guard !Task.isCancelled else { return }
            await self?.refreshActivity()
        }
    }

    func dismissError() {
        state.errorMessage = nil
    }

    func dismissInfo() {
        state.infoMessage = nil
    }

    /// `List.onMove`'s arithmetic (SwiftUI's `move(fromOffsets:toOffset:)`,
    /// without importing SwiftUI here): `destination` counts the moved rows too.
    nonisolated static func move(_ ids: [String], from offsets: IndexSet, to destination: Int) -> [String] {
        let moving = offsets.map { ids[$0] }
        var rest = ids.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        rest.insert(contentsOf: moving, at: destination - offsets.filter { $0 < destination }.count)
        return rest
    }

    nonisolated static func roleName(_ role: String) -> String {
        switch role {
        case "OWNER": "Owner"
        case "EDITOR": "Editor"
        default: "Viewer"
        }
    }

    // MARK: - Plumbing

    /// Phase 7A: a refused change is shown (v1 ignored errors: nothing could refuse).
    private func run(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            state.errorMessage = Self.message(error)
        }
    }

    /// A server call: the spinner meanwhile, the server's message if refused.
    private func work(_ action: @escaping @MainActor () async throws -> Void) {
        guard !state.isWorking else { return }
        state.isWorking = true
        Task {
            do {
                try await action()
            } catch {
                state.errorMessage = Self.message(error)
            }
            state.isWorking = false
        }
    }

    private static func message(_ error: Error) -> String {
        if case AppError.offline = error { return "You're offline. This needs a connection." }
        return (error as? AppError)?.errorDescription ?? error.localizedDescription
    }

    private func configure(_ environment: AppEnvironment) {
        guard self.environment == nil else { return }
        self.environment = environment
        observeItineraries = ObserveItinerariesUseCase(repository: environment.itineraryRepository)
        rename = RenameItineraryUseCase(repository: environment.itineraryRepository)
        observeSaved = ObserveSavedPlacesUseCase(repository: environment.savedPlaceRepository)
        addPlace = AddPlaceToItineraryUseCase(repository: environment.itineraryRepository)
        removePlace = RemovePlaceFromItineraryUseCase(repository: environment.itineraryRepository)
        markVisited = MarkPlaceVisitedUseCase(repository: environment.itineraryRepository)
        reorder = ReorderItineraryUseCase(repository: environment.itineraryRepository)
    }

    private func runItinerariesLoop() async {
        guard let observeItineraries else { return }
        for await itineraries in observeItineraries() {
            let wasShown = state.itinerary != nil
            state.itinerary = itineraries.first { $0.id == itineraryId }
            if wasShown && state.itinerary == nil { state.isClosed = true } // left, or deleted on another device
            state.isLoading = false
            rebuild()
            if wasShown { scheduleActivityRefresh() }
        }
    }

    private func runSavedLoop() async {
        guard let observeSaved else { return }
        for await saved in observeSaved() {
            allSaved = saved
            rebuild()
        }
    }

    private func runCitiesLoop() async {
        guard let repository = environment?.cityRepository else { return }
        for await cities in repository.observeCities() {
            self.cities = cities
            rebuild()
        }
    }

    private func runMembersLoop() async {
        guard let sharing = environment?.sharingRepository else { return }
        for await members in sharing.observeMembers(tripId: itineraryId) {
            state.members = members
        }
    }

    private func runSettingsLoop() async {
        guard let settings = environment?.accountSettingsRepository else { return }
        for await value in settings.observe() {
            state.distanceUnit = value.distanceUnit
            rebuild()
        }
    }

    private func runOnlineLoop() async {
        guard let monitor = environment?.networkMonitor else { return }
        for await online in monitor.isOnline {
            state.isOnline = online
        }
    }

    // MARK: - Building the screen

    private func rebuild() {
        guard let itinerary = state.itinerary else {
            state.addablePlaces = []
            state.sections = []
            return
        }
        let addedPlaceIds = Set(itinerary.places.map(\.placeId))
        state.addablePlaces = allSaved.filter { $0.cityId == itinerary.cityId && !addedPlaceIds.contains($0.id) }

        let city = cities.first { $0.id == itinerary.cityId }
        let unit = state.distanceUnit
        let timing = TripDays.timing(
            startDate: itinerary.startDate, endDate: itinerary.endDate,
            cityTimeZone: city?.timeZone ?? "UTC", now: clock.now
        )
        state.cityName = city?.name ?? allSaved.first { $0.cityId == itinerary.cityId }?.cityName ?? itinerary.cityId
        state.timingText = Self.timingText(timing, cityName: city?.name)
        state.datesText = Self.datesText(itinerary.startDate, itinerary.endDate)
        state.dayCount = timing.dayCount ?? 0

        let count = itinerary.places.count
        let whole = RoutePlanner.route(itinerary.places.map(Self.point))
        state.routeText = "\(count) stop\(count == 1 ? "" : "s")" + (count > 1 ? " · " + Self.routeText(whole.totals, unit: unit) : "")

        var sections: [DaySection] = []
        if let start = itinerary.startDate, let days = timing.dayCount {
            for day in 1...days {
                let stops = itinerary.places.filter { $0.dayIndex == day }
                let date = TripDays.dateOfDay(startDate: start, dayIndex: day)
                let title = "Day \(day)" + (date.map { " · " + Self.dayFormatter.string(from: $0.utcMidnight) } ?? "")
                sections.append(Self.section(id: "day-\(day)", title: title, day: day, stops: stops, unit: unit, showEmpty: true))
            }
            let unscheduled = itinerary.places.filter { $0.dayIndex == nil }
            if !unscheduled.isEmpty {
                sections.append(Self.section(id: "unscheduled", title: "Not scheduled", day: nil, stops: unscheduled, unit: unit, showEmpty: false))
            }
        } else {
            sections.append(Self.section(id: "all", title: "Stops", day: nil, stops: itinerary.places, unit: unit, showEmpty: false))
        }
        state.sections = sections
    }

    private static func section(id: String, title: String, day: Int?, stops: [ItineraryPlace], unit: String, showEmpty: Bool) -> DaySection {
        let route = RoutePlanner.route(stops.map(point))
        let lines = stops.enumerated().map { index, stop in
            let leg = index == 0 ? nil : route.legs[index - 1].totals
            return StopLine(stop: stop, legText: leg.map { "\(Distances.format($0.walkingM, unit: unit)) · ~\($0.walkingMinutes) min" })
        }
        let routeLine: String? = if stops.count > 1 {
            routeText(route.totals, unit: unit)
        } else if stops.isEmpty && showEmpty {
            "Nothing planned"
        } else {
            nil
        }
        return DaySection(id: id, title: title, dayIndex: day, routeText: routeLine, stops: lines)
    }

    private static func point(_ stop: ItineraryPlace) -> RoutePoint {
        RoutePoint(id: stop.id, latitude: stop.latitude, longitude: stop.longitude)
    }

    private static func routeText(_ totals: RouteTotals, unit: String) -> String {
        "\(Distances.format(totals.walkingM, unit: unit)) · ~\(totals.walkingMinutes) min walk"
    }

    private static func timingText(_ timing: TripTiming, cityName: String?) -> String {
        switch timing.status {
        case .noDates: "No dates yet"
        case .ongoing: "Day \(timing.currentDay ?? 1) of \(timing.dayCount ?? 1) · \(cityName ?? "local") time"
        case .finished: "Finished"
        case .upcoming: timing.daysUntilStart == 1 ? "Starts tomorrow" : "Starts in \(timing.daysUntilStart ?? 0) days"
        }
    }

    private static func datesText(_ start: String?, _ end: String?) -> String? {
        guard let first = start.flatMap(CivilDate.init), let last = end.flatMap(CivilDate.init) else { return nil }
        if first == last { return dateFormatter.string(from: first.utcMidnight) }
        return "\(dateFormatter.string(from: first.utcMidnight)) – \(dateFormatter.string(from: last.utcMidnight))"
    }

    /// Plain dates are shown as midnight UTC, formatted IN UTC: "12 May" stays 12 May in any zone.
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.setLocalizedDateFormatFromTemplate("d MMM yyyy")
        return formatter
    }()

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.setLocalizedDateFormatFromTemplate("EEE d MMM")
        return formatter
    }()
}
