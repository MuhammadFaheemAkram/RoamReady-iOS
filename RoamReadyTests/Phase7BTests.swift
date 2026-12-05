//
//  Phase7BTests.swift
//  RoamReadyTests
//
//  Created by BitFuse on 05/12/2026.
//

import Foundation
import SwiftData
import Testing
@testable import RoamReady

private func instant(_ text: String) -> Date { ISODate.parse(text)! }

// MARK: - Pure planning code

@Suite("Phase 7B: route, days, distances, links")
struct Phase7BPlanningTests {
    /// The phone's route must be the SERVER's route, to the metre: the
    /// recorded GET /me/trips/{id}/route of a real 3-stop Lisbon trip.
    @Test("the same legs and totals as the server")
    func routeMatchesServer() throws {
        let route = try Recorded.json("route.json")
        let stops = route["stops"] as! [[String: Any]]
        let points = stops.map { RoutePoint(id: $0["stopId"] as! String, latitude: $0["latitude"] as! Double, longitude: $0["longitude"] as! Double) }
        let mine = RoutePlanner.route(points)

        let serverLegs = route["legs"] as! [[String: Any]]
        #expect(mine.legs.count == serverLegs.count)
        for (server, leg) in zip(serverLegs, mine.legs) {
            #expect(leg.fromId == server["fromStopId"] as? String)
            #expect(leg.totals.distanceM == server["distanceM"] as? Int)
            #expect(leg.totals.walkingM == server["walkingM"] as? Int)
            #expect(leg.totals.walkingMinutes == server["walkingMinutes"] as? Int)
        }
        let totals = route["totals"] as! [String: Any]
        #expect(mine.totals.distanceM == totals["distanceM"] as? Int)
        #expect(mine.totals.walkingM == totals["walkingM"] as? Int)
        #expect(mine.totals.walkingMinutes == totals["walkingMinutes"] as? Int)
    }

    @Test("no stop or one stop is no walk; minutes come from the total, rounded up")
    func routeEdges() {
        #expect(RoutePlanner.route([]).totals == .zero)
        #expect(RoutePlanner.route([RoutePoint(id: "a", latitude: 38.7, longitude: -9.1)]).totals == .zero)
        // Ten 30-m hops north are a ~390 m walk: 5 minutes, not 10.
        let points = (0...10).map { RoutePoint(id: "s\($0)", latitude: 38.7 + Double($0) * 0.00027, longitude: -9.1) }
        let route = RoutePlanner.route(points)
        #expect(route.totals.walkingMinutes == 5)
        #expect(route.legs.map(\.totals.walkingMinutes).reduce(0, +) == 10)
        // Python's round: half to even.
        #expect(RoutePlanner.metres(2.5) == 2)
        #expect(RoutePlanner.metres(3.5) == 4)
    }

    /// 12-13 May in Lisbon (UTC+1 in May). 23:30 UTC on the 11th is already the 12th in Lisbon.
    @Test("days are counted in the city's clock, not UTC's")
    func cityClock() {
        let now = instant("2027-05-11T23:30:00Z")
        let lisbon = TripDays.timing(startDate: "2027-05-12", endDate: "2027-05-13", cityTimeZone: "Europe/Lisbon", now: now)
        #expect(lisbon.status == .ongoing)
        #expect(lisbon.currentDay == 1)
        #expect(lisbon.dayCount == 2)
        let newYork = TripDays.timing(startDate: "2027-05-12", endDate: "2027-05-13", cityTimeZone: "America/New_York", now: now)
        #expect(newYork.status == .upcoming)
        #expect(newYork.daysUntilStart == 1) // tomorrow, in New York
    }

    @Test("upcoming, finished, no dates, unknown zones")
    func timings() {
        let now = instant("2027-05-01T12:00:00Z")
        #expect(TripDays.timing(startDate: "2027-05-12", endDate: "2027-05-13", cityTimeZone: "Europe/Lisbon", now: now).daysUntilStart == 11)
        #expect(TripDays.timing(startDate: "2027-04-01", endDate: "2027-04-03", cityTimeZone: "Europe/Lisbon", now: now).status == .finished)
        let none = TripDays.timing(startDate: nil, endDate: nil, cityTimeZone: "Europe/Lisbon", now: now)
        #expect(none.status == .noDates)
        #expect(none.dayCount == nil)
        let mars = TripDays.timing(startDate: "2027-05-12", endDate: "2027-05-13", cityTimeZone: "Mars/Olympus", now: instant("2027-05-12T12:00:00Z"))
        #expect(mars.status == .ongoing) // falls back to UTC instead of crashing
        #expect(TripDays.dayCount(CivilDate("2027-05-12")!, CivilDate("2027-05-14")!) == 3)
        #expect(TripDays.dateOfDay(startDate: "2027-05-12", dayIndex: 2)?.description == "2027-05-13")
        #expect(TripDays.dateOfDay(startDate: "2027-02-28", dayIndex: 2)?.description == "2027-03-01")
        #expect(CivilDate("12 May") == nil)
    }

    @Test("distances in the account's unit")
    func distances() {
        #expect(Distances.format(850, unit: "KM") == "850 m")
        #expect(Distances.format(4_180, unit: "KM") == "4.2 km")
        #expect(Distances.format(4_180, unit: "MI") == "2.6 mi")
        #expect(Distances.format(50, unit: "MI").hasSuffix("ft"))
    }

    @Test("open in maps walks through the stops in order (9 waypoints at most)")
    func mapsLinks() throws {
        let url = try #require(MapsLinks.walkingDirections([(38.6916, -9.216), (38.7375, -9.1545), (38.7069, -9.1459)])).absoluteString
        #expect(url.hasPrefix("https://www.google.com/maps/dir/?api=1&origin=38.691600,-9.216000"))
        #expect(url.contains("&destination=38.706900,-9.145900"))
        #expect(url.contains("&waypoints=38.737500,-9.154500"))
        #expect(url.hasSuffix("&travelmode=walking"))
        #expect(MapsLinks.walkingDirections([(1, 2)])?.absoluteString.contains("/maps/search/") == true)
        #expect(MapsLinks.walkingDirections([]) == nil)
        let many = try #require(MapsLinks.walkingDirections((0...14).map { (Double($0), 0) })).absoluteString
        let waypoints = many.components(separatedBy: "waypoints=")[1].components(separatedBy: "&")[0]
        #expect(waypoints.components(separatedBy: "%7C").count == 9)
    }

    @Test("the reminder: 18:00 in the city, the evening before; nothing once it has passed")
    func reminderTime() {
        // Lisbon is UTC+1 in May: 18:00 on 11 May there is 17:00 UTC.
        let fire = TripReminders.fireDate(startDate: "2027-05-12", cityTimeZone: "Europe/Lisbon", now: instant("2027-05-01T00:00:00Z"))
        #expect(fire == instant("2027-05-11T17:00:00Z"))
        // Tokyo (UTC+9): 18:00 on the 11th is 09:00 UTC.
        #expect(TripReminders.fireDate(startDate: "2027-05-12", cityTimeZone: "Asia/Tokyo", now: instant("2027-05-01T00:00:00Z")) == instant("2027-05-11T09:00:00Z"))
        #expect(TripReminders.fireDate(startDate: "2027-05-12", cityTimeZone: "Europe/Lisbon", now: instant("2027-05-11T17:30:00Z")) == nil)
        #expect(TripReminders.fireDate(startDate: nil, cityTimeZone: "Europe/Lisbon", now: Date()) == nil)
    }

    @Test("invite links: from a URL, or from a pasted message")
    func inviteLinks() {
        #expect(AppLinks.inviteToken(from: "roamready://invite/abc_DEF-123") == "abc_DEF-123")
        #expect(AppLinks.inviteToken(from: "Join my trip \"Lisbon\" on RoamReady: roamready://invite/tok123 see you") == "tok123")
        #expect(AppLinks.inviteToken(from: "roamready://invite/tok123.") == "tok123")
        #expect(AppLinks.inviteToken(from: "https://example.com/invite/tok") == nil)
        #expect(AppLinks.inviteToken(from: "roamready://invite/") == nil)
    }

    @Test("a drag inside one day keeps the other stops where they are")
    func moveArithmetic() {
        #expect(ItineraryDetailViewModel.move(["a", "b", "c"], from: [2], to: 0) == ["c", "a", "b"])
        #expect(ItineraryDetailViewModel.move(["a", "b", "c"], from: [0], to: 3) == ["b", "c", "a"])
        #expect(ItineraryDetailViewModel.move(["a", "b", "c"], from: [0], to: 2) == ["b", "a", "c"])
    }
}

// MARK: - Operations and the API's shapes

@Suite("Phase 7B: operations and recorded answers")
struct Phase7BContractTests {
    private func object(_ operation: SyncOperation) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: operation.json) as! [String: Any]
    }

    /// The fields of a planning push the server ACCEPTED (recorded), and
    /// "no dates" / "not scheduled" / "no note" SENT as null.
    @Test("planning operations have the server's fields; nil is sent as null")
    func planningOperations() throws {
        let accepted = (try Recorded.json("sync_push_planning_request.json")["operations"] as! [[String: Any]])
        let mine = [
            try object(.setTripDates(tripId: "t", startDate: "2027-05-12", endDate: "2027-05-13")),
            try object(.setStopDay(stopId: "s", dayIndex: 1)),
            try object(.setStopNote(stopId: "s", note: "Book tickets online")),
        ]
        for (server, ours) in zip(accepted, mine) {
            #expect(Set(server.keys) == Set(ours.keys))
            #expect(server["type"] as? String == ours["type"] as? String)
        }
        let cleared = try object(.setTripDates(tripId: "t", startDate: nil, endDate: nil))
        #expect(cleared["startDate"] is NSNull)
        #expect(cleared["endDate"] is NSNull)
        #expect(try object(.setStopDay(stopId: "s", dayIndex: nil))["dayIndex"] is NSNull)
        #expect(try object(.setStopNote(stopId: "s", note: nil))["note"] is NSNull)
        #expect(SyncOperation.cleanNote("   ") == nil)
        #expect(SyncOperation.cleanNote(String(repeating: "x", count: 600))?.count == 500)
    }

    @Test("the server's proposals become operations with a NEW opId")
    func proposals() throws {
        let optimize = try Recorded.decode(OptimizeResponseDTO.self, "optimize.json")
        #expect(optimize.savedM == 3724)
        let move = try #require(SyncOperation.fromProposal(optimize.operations[0]))
        let json = try object(move)
        #expect(json["type"] as? String == "MOVE_STOP")
        #expect(json["sortKey"] as? String == "Y")
        #expect((json["opId"] as? String)?.count == 36)
        let split = try Recorded.decode(SplitDaysResponseDTO.self, "split_days.json")
        #expect(split.operations.compactMap(SyncOperation.fromProposal).map(\.type) == ["SET_STOP_DAY", "SET_STOP_DAY", "MOVE_STOP"])
        #expect(SyncOperation.fromProposal(ProposedOperation(type: "SOMETHING_NEW", stopId: "s")) == nil)
    }

    @Test("sharing, planning, near me and settings answers decode")
    func recordedAnswers() throws {
        #expect(try Recorded.decode(InviteCreatedDTO.self, "invite_created.json").url == "roamready://invite/test-invite-token")
        let preview = try Recorded.decode(InvitePreviewDTO.self, "invite_preview.json")
        #expect(preview.invitedBy == "Sara Owner")
        #expect(preview.alreadyMember == false)
        #expect(try Recorded.decode(InviteAcceptedDTO.self, "invite_accepted.json").role == "EDITOR")
        #expect(try Recorded.decode([MemberDTO].self, "members.json").first?.role == "OWNER")
        #expect(try Recorded.decode(MemberDTO.self, "member_role_changed.json").role == "VIEWER")
        let activity = try Recorded.decode(ActivityPageDTO.self, "activity.json")
        #expect(activity.items.first?.text == "Ali Friend visited Gulbenkian Museum")
        #expect(try Recorded.decode([NearbyPlaceDTO].self, "nearby.json").first?.name == "Time Out Market")
        #expect(try Recorded.decode(AccountSettingsDTO.self, "settings.json").distanceUnit == "KM")
        #expect(try Recorded.decode(AccountSettingsDTO.self, "settings_patched.json").distanceUnit == "MI")
        let split = try Recorded.decode(SplitDaysResponseDTO.self, "split_days.json")
        #expect(split.days.map(\.stopIds.count) == [2, 1])
    }

    @Test("PATCH /settings sends ONE field; /optimize sends dayIndex as null")
    func requestBodies() throws {
        let patch = try JSONEncoder().encode(["distanceUnit": SettingValue.string("MI")])
        #expect(String(data: patch, encoding: .utf8) == #"{"distanceUnit":"MI"}"#)
        let optimize = try JSONEncoder().encode(OptimizeRequestDTO(dayIndex: nil))
        #expect(String(data: optimize, encoding: .utf8) == #"{"dayIndex":null}"#)
    }
}

// MARK: - The sync and the repositories, on an in-memory store

@MainActor
@Suite("Phase 7B: shared trips, dates and days")
struct Phase7BSyncTests {
    static let tripId = "3ba2d90f-7229-44e2-a97d-4d4e8152859d"
    static let timeOut = "d231f3cc-26b4-4caa-98b7-86457cc59ac8"
    static let belem = "af747c3d-46ed-4fa8-83af-a9ffce01d7b0"
    static let gulbenkian = "aa1d81e5-5c6d-419e-9eb0-956303942f3d"

    /// A world that has pulled the recorded shared trip: "Lisbon long
    /// weekend", 12-13 May 2027, Sara Owner's, I'm an EDITOR.
    private func sharedWorld() async throws -> TestWorld {
        let world = TestWorld(cities: [Fixtures.cityDTO(id: "lisbon", name: "Lisbon")])
        world.api.pullPages = [try Recorded.decode(PullResponseDTO.self, "sync_pull_shared.json")]
        #expect(await world.engine.sync() == .synced(refused: 0))
        return world
    }

    private func members(_ world: TestWorld) throws -> [TripMemberEntity] {
        try world.context.fetch(FetchDescriptor<TripMemberEntity>(sortBy: [SortDescriptor(\.name)]))
    }

    @Test("a pull brings dates, days, notes and the members")
    func pullStoresSharedTrip() async throws {
        let world = try await sharedWorld()
        let trip = try #require(await firstValue(of: world.itineraryRepository.observeItineraries())?.first)
        #expect(trip.role == "EDITOR")
        #expect(trip.startDate == "2027-05-12")
        #expect(trip.endDate == "2027-05-13")
        #expect(trip.places.map(\.name) == ["Time Out Market", "Belém Tower", "Gulbenkian Museum"])
        #expect(trip.places[0].dayIndex == 1)
        #expect(trip.places[1].note == "Book tickets online")
        #expect(trip.places[0].latitude == 38.7069)
        #expect(try members(world).map { "\($0.name) \($0.role)" } == ["Ali Friend EDITOR", "Sara Owner OWNER"])
        #expect(try SyncMetadata.load(in: world.context).storedFieldsVersion == SyncMetadata.currentFieldsVersion)
    }

    /// 7A's pulls carried these fields too, but 7A dropped them, and its
    /// cursor moved past them: after the upgrade, the next sync pulls everything once.
    @Test("an app that stores more fields pulls everything once")
    func outdatedFieldsPullEverything() async throws {
        let world = TestWorld(cities: [Fixtures.cityDTO(id: "lisbon", name: "Lisbon")])
        let metadata = try SyncMetadata.load(in: world.context)
        metadata.pullCursor = "600000.0" // where a 7A build stopped
        metadata.storedFieldsVersion = 1
        try world.context.save()

        await world.engine.sync()
        #expect(world.api.pullCursors == [nil]) // from the start, not from 600000.0
        await world.engine.sync()
        #expect(world.api.pullCursors.last == "1.0") // then deltas again
    }

    @Test("a member leaving, or the trip going, removes them here")
    func memberChanges() async throws {
        let world = try await sharedWorld()
        let left = #"{"changes":[{"entity":"MEMBER","id":"\#(Self.tripId):e7ebedab-f183-4f13-8962-e27980e88ffa","deleted":true,"record":null}],"cursor":"683900.0","hasMore":false}"#
        world.api.pullPages = [try JSONDecoder().decode(PullResponseDTO.self, from: Data(left.utf8))]
        await world.engine.sync()
        #expect(try members(world).map(\.name) == ["Sara Owner"])

        let gone = #"{"changes":[{"entity":"TRIP","id":"\#(Self.tripId)","deleted":true,"record":null}],"cursor":"684000.0","hasMore":false}"#
        world.api.pullPages = [try JSONDecoder().decode(PullResponseDTO.self, from: Data(gone.utf8))]
        await world.engine.sync()
        #expect(try members(world).isEmpty)
        #expect(try world.itineraryStore.fetchAll().isEmpty)
    }

    @Test("dates: both or neither, at most 30 days; shortening un-schedules")
    func dates() async throws {
        let world = try await sharedWorld()
        let repository = world.itineraryRepository
        #expect(throws: AppError.self) { try repository.setDates(itineraryId: Self.tripId, startDate: "2027-05-12", endDate: nil) }
        #expect(throws: AppError.self) { try repository.setDates(itineraryId: Self.tripId, startDate: "2027-05-13", endDate: "2027-05-12") }
        #expect(throws: AppError.self) { try repository.setDates(itineraryId: Self.tripId, startDate: "2027-05-01", endDate: "2027-05-31") }

        try repository.setStopDay(stopId: Self.belem, dayIndex: 2)
        try repository.setDates(itineraryId: Self.tripId, startDate: "2027-05-12", endDate: "2027-05-12") // one day now
        let trip = try #require(try world.itineraryStore.fetch(id: Self.tripId))
        let belem = try #require(trip.places.first { $0.id == Self.belem })
        #expect(belem.dayIndex == nil) // day 2 no longer exists
        #expect(trip.places.first { $0.id == Self.timeOut }?.dayIndex == 1) // day 1 does
        #expect(try world.outbox().map(\.type) == ["SET_STOP_DAY", "SET_TRIP_DATES"])
    }

    @Test("a day needs dates and must exist; a note is trimmed, empty = none")
    func dayAndNote() async throws {
        let world = try await sharedWorld()
        let repository = world.itineraryRepository
        #expect(throws: AppError.self) { try repository.setStopDay(stopId: Self.belem, dayIndex: 3) }
        try repository.setStopNote(stopId: Self.belem, note: "  Go early  ")
        #expect(try world.itineraryStore.fetch(id: Self.tripId)?.places.first { $0.id == Self.belem }?.note == "Go early")
        try repository.setStopNote(stopId: Self.belem, note: "   ")
        #expect(try world.itineraryStore.fetch(id: Self.tripId)?.places.first { $0.id == Self.belem }?.note == nil)

        try repository.setDates(itineraryId: Self.tripId, startDate: nil, endDate: nil)
        #expect(throws: AppError.self) { try repository.setStopDay(stopId: Self.belem, dayIndex: 1) }
    }

    @Test("applying a split: local at once, and pushed as our own operations")
    func applySplit() async throws {
        let world = try await sharedWorld()
        let split = try Recorded.decode(SplitDaysResponseDTO.self, "split_days.json")
        try world.itineraryRepository.applyProposals(itineraryId: Self.tripId, proposals: split.operations)

        let trip = try #require(await firstValue(of: world.itineraryRepository.observeItineraries())?.first)
        #expect(trip.places.first { $0.id == Self.gulbenkian }?.dayIndex == 1)
        #expect(trip.places.first { $0.id == Self.belem }?.dayIndex == 2)
        #expect(trip.places.last?.id == Self.belem) // key Y: after X
        #expect(try world.outbox().map(\.type) == ["SET_STOP_DAY", "SET_STOP_DAY", "MOVE_STOP"])

        await world.engine.sync()
        #expect(world.api.pushedTypes == ["SET_STOP_DAY", "SET_STOP_DAY", "MOVE_STOP"])
        #expect(Set(world.api.pushed.compactMap { $0["opId"] as? String }).count == 3)
    }

    @Test("a viewer can't plan either")
    func viewerCantPlan() async throws {
        let world = try await sharedWorld()
        try world.itineraryStore.fetch(id: Self.tripId)?.role = "VIEWER"
        try world.context.save()
        #expect(throws: AppError.self) { try world.itineraryRepository.setStopNote(stopId: Self.belem, note: "x") }
        #expect(throws: AppError.self) {
            try world.itineraryRepository.setDates(itineraryId: Self.tripId, startDate: nil, endDate: nil)
        }
    }

    @Test("leaving: on the server first, then gone from this device")
    func leave() async throws {
        let world = try await sharedWorld()
        let sharing = SharingRepositoryImpl(api: world.api, context: world.context, observer: world.observer, engine: world.engine)
        world.api.pullPages = [] // the server's answer after leaving: nothing new
        try await sharing.leave(tripId: Self.tripId)
        #expect(world.api.sharingCalls == ["leave \(Self.tripId)"])
        #expect(try world.itineraryStore.fetchAll().isEmpty)
        #expect(try members(world).isEmpty)
    }

    @Test("an invite: preview, then join and sync")
    func invite() async throws {
        let world = TestWorld(cities: [Fixtures.cityDTO(id: "lisbon", name: "Lisbon")])
        let sharing = SharingRepositoryImpl(api: world.api, context: world.context, observer: world.observer, engine: world.engine)
        let preview = try await sharing.previewInvite(token: "test-invite-token")
        #expect(preview.title == "Lisbon long weekend")
        world.api.pullPages = [try Recorded.decode(PullResponseDTO.self, "sync_pull_shared.json")]
        let tripId = try await sharing.acceptInvite(token: "test-invite-token")
        #expect(tripId == Self.tripId)
        #expect(try world.itineraryStore.fetch(id: tripId)?.title == "Lisbon long weekend") // arrived with the sync
        let people = await firstValue(of: sharing.observeMembers(tripId: tripId))
        #expect(people?.map(\.role) == ["OWNER", "EDITOR"]) // the owner first
    }

    @Test("the optimizer's answer, with the stops' names")
    func optimizeProposal() async throws {
        let world = try await sharedWorld()
        let planning = PlanningRepositoryImpl(api: world.api, context: world.context)
        let proposal = try await planning.optimize(tripId: Self.tripId, dayIndex: nil)
        #expect(proposal.savedM == 3724)
        #expect(proposal.orderNames == ["Time Out Market", "Gulbenkian Museum", "Belém Tower"])
    }
}

@MainActor
@Suite("Phase 7B: near me, account settings, reminders")
struct Phase7BFeatureTests {
    @Test("near me: the server when online, the downloads when not")
    func nearby() async throws {
        let world = TestWorld()
        // Two downloaded places: Time Out (961 m from Rossio) and one in Paris.
        let timeOut = PlaceEntity(id: "time-out-market", cityId: "lisbon", cityName: "Lisbon", name: "Time Out Market", summary: "", categoryRaw: "FOOD", imageURLString: nil, rating: 4.4, isSaved: false, lastUpdated: Date())
        timeOut.latitude = 38.7069
        timeOut.longitude = -9.1459
        let eiffel = PlaceEntity(id: "paris-eiffel", cityId: "paris", cityName: "Paris", name: "Eiffel Tower", summary: "", categoryRaw: "LANDMARK", imageURLString: nil, rating: 4.7, isSaved: false, lastUpdated: Date())
        eiffel.latitude = 48.8584
        eiffel.longitude = 2.2945
        world.context.insert(timeOut)
        world.context.insert(eiffel)
        try world.context.save()
        let repository = NearbyRepositoryImpl(api: world.api, context: world.context, networkMonitor: world.networkMonitor)
        let rossio = (latitude: 38.7139, longitude: -9.1394)

        let online = await repository.nearby(latitude: rossio.latitude, longitude: rossio.longitude)
        #expect(online.fromDownloads == false)
        #expect(online.places.first?.name == "Time Out Market")

        world.networkMonitor.setOnline(false)
        let offline = await repository.nearby(latitude: rossio.latitude, longitude: rossio.longitude)
        #expect(offline.fromDownloads)
        #expect(offline.places.map(\.name) == ["Time Out Market"]) // Paris isn't a walk away
        #expect((900...1000).contains(offline.places[0].distanceM))

        // "Online", but the API can't answer: the downloads still know the way.
        world.networkMonitor.setOnline(true)
        world.api.error = .offline
        #expect(await repository.nearby(latitude: rossio.latitude, longitude: rossio.longitude).fromDownloads)
    }

    @Test("account settings: ONE field patched, cached for offline, forgotten at sign-out")
    func accountSettings() async throws {
        let api = ScriptedAPI()
        let defaults = UserDefaults(suiteName: "test.\(UUID().uuidString)")!
        let repository = AccountSettingsRepositoryImpl(api: api, defaults: defaults)
        try await repository.setDistanceUnit("MI")
        #expect(api.settingsPatches == [["distanceUnit": .string("MI")]])
        #expect(repository.current.distanceUnit == "MI")
        // A new launch, offline: the cached value.
        #expect(AccountSettingsRepositoryImpl(api: OfflineRoamReadyAPI(), defaults: defaults).current.distanceUnit == "MI")
        api.error = .offline
        await #expect(throws: AppError.self) { try await repository.setTripReminders(false) }
        #expect(repository.current.tripReminders == true) // not done until the server says so
        repository.forget()
        #expect(AccountSettingsRepositoryImpl(api: api, defaults: defaults).current == AccountSettings())
    }

    @Test("reminders: scheduled for trips ahead, removed for the rest, none when off")
    func reminders() async {
        let center = FakeReminderCenter()
        let clock = MutableDateProvider(now: instant("2027-05-01T00:00:00Z"))
        let scheduler = TripReminderScheduler(center: center, clock: clock)
        let lisbon = City(id: "lisbon", name: "Lisbon", country: "Portugal", description: "", imageURL: nil, travelTips: [], lastUpdated: Date(), cacheStatus: .fresh, timeZone: "Europe/Lisbon")
        let ahead = Itinerary(id: "t1", title: "Lisbon weekend", cityId: "lisbon", places: [], startDate: "2027-05-12", endDate: "2027-05-13")
        let past = Itinerary(id: "t2", title: "Old trip", cityId: "lisbon", places: [], startDate: "2027-04-01", endDate: "2027-04-02")
        center.pending = ["trip-reminder-deleted-trip", "something-else"]

        await scheduler.citiesChanged([lisbon])
        await scheduler.tripsChanged([ahead, past])
        #expect(center.scheduled.map(\.identifier) == ["trip-reminder-t1"]) // the past trip gets none
        #expect(center.scheduled.last?.fireDate == instant("2027-05-11T17:00:00Z"))
        #expect(center.scheduled.last?.body == "Lisbon weekend in Lisbon · 0 stops")
        #expect(center.removed.contains("trip-reminder-deleted-trip"))
        #expect(!center.removed.contains("something-else")) // not ours

        center.scheduled = []
        center.pending = ["trip-reminder-t1"]
        await scheduler.settingChanged(enabled: false)
        #expect(center.scheduled.isEmpty)
        #expect(center.removed.contains("trip-reminder-t1"))

        center.authorized = false
        center.scheduled = []
        await scheduler.settingChanged(enabled: true)
        #expect(center.scheduled.isEmpty) // no permission: nothing to schedule
    }
}

@MainActor
final class FakeReminderCenter: ReminderCenter {
    var authorized = true
    var pending: [String] = []
    var scheduled: [TripReminder] = []
    var removed: [String] = []

    func isAuthorized() async -> Bool { authorized }
    func requestAuthorization() async -> Bool { authorized }
    func pendingIdentifiers() async -> [String] { pending }
    func schedule(_ reminder: TripReminder) async { scheduled.append(reminder) }
    func remove(identifiers: [String]) {
        removed += identifiers
        pending.removeAll { identifiers.contains($0) }
    }
}
