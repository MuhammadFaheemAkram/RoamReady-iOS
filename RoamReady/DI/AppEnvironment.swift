//
//  AppEnvironment.swift
//  RoamReady
//
//  Created by BitFuse on 05/08/2026.
//

import SwiftUI
import SwiftData

/// The app's single composition root.
///
/// This is the one place where concrete implementations are constructed and
/// wired together. Features depend only on the repository *protocols* exposed
/// here and receive them via the SwiftUI environment, so nothing reaches for a
/// global singleton and every dependency can be swapped for a fake in tests or
/// previews.
///
/// Phase 7A: the RoamReady API. The session (Keychain tokens), the API
/// client, the outbox writer, the sync engine and its scheduler, and the
/// pack sync join the SwiftData store, the network monitor and the
/// repositories. The fake travel service and the demo seeding are gone
/// (previews and tests still seed v1's bundled catalog: BundledCatalog).
@Observable
@MainActor
final class AppEnvironment {
    // Repositories — the only surface features are allowed to touch.
    let cityRepository: CityRepository
    let placeRepository: PlaceRepository
    let savedPlaceRepository: SavedPlaceRepository
    let itineraryRepository: ItineraryRepository
    let syncRepository: SyncRepository
    let settingsRepository: SettingsRepository

    // Phase 7A
    /// Who is signed in (RootView's session gate).
    let session: AuthSession
    let authRepository: any AuthRepository
    let syncEngine: SyncEngine
    let syncScheduler: SyncScheduler

    // Phase 7B
    let sharingRepository: SharingRepository
    let planningRepository: PlanningRepository
    let nearbyRepository: NearbyRepository
    let accountSettingsRepository: AccountSettingsRepositoryImpl
    /// Invite links and notification taps -> the right screen.
    let links = AppLinks()
    /// "Your trip starts tomorrow", as local notifications.
    let tripReminders: TripReminderScheduler

    /// Connectivity source: the real `NWPathMonitor` in the app.
    let networkMonitor: NetworkMonitor
    /// Non-nil only in previews and tests (a togglable fake monitor).
    let demoNetworkControl: FakeNetworkMonitor?

    // Retained so the container and its context outlive the repositories.
    private let modelContainer: ModelContainer
    private let writer: LocalWriter
    private let cityStore: CityStore
    private let placeStore: PlaceStore
    private let clock: DateProvider
    private let seedsBundledCatalog: Bool

    init(
        modelContainer: ModelContainer,
        api: RoamReadyAPI,
        session: AuthSession,
        networkMonitor: NetworkMonitor,
        demoNetworkControl: FakeNetworkMonitor?,
        settingsDefaults: UserDefaults,
        clock: DateProvider,
        seedsBundledCatalog: Bool,
        reminderCenter: ReminderCenter? = nil
    ) {
        self.modelContainer = modelContainer
        self.networkMonitor = networkMonitor
        self.demoNetworkControl = demoNetworkControl
        self.session = session
        self.clock = clock
        self.seedsBundledCatalog = seedsBundledCatalog

        let context = modelContainer.mainContext
        let observer = PersistenceObserver()

        // Stores (low-level SwiftData access).
        let cityStore = CityStore(context: context, observer: observer)
        let placeStore = PlaceStore(context: context, observer: observer)
        let itineraryStore = ItineraryStore(context: context, observer: observer)
        let metadataStore = SyncMetadataStore(context: context, observer: observer)
        let settingsStore = SettingsStore(defaults: settingsDefaults)
        self.cityStore = cityStore
        self.placeStore = placeStore

        // The sync (Phase 7A): the writer queues, the scheduler runs the engine.
        let scheduler = SyncScheduler()
        let writer = LocalWriter(context: context, observer: observer, scheduler: scheduler)
        let packSync = PackSync(api: api, context: context, observer: observer, clock: clock)
        let engine = SyncEngine(
            api: api, context: context, observer: observer, packSync: packSync,
            isLoggedIn: { [session] in session.isLoggedIn }, clock: clock
        )
        scheduler.engine = engine
        self.writer = writer
        self.syncEngine = engine
        self.syncScheduler = scheduler
        self.authRepository = APIAuthRepository(
            api: api, session: session, context: context, observer: observer, scheduler: scheduler
        )

        // Repositories.
        self.cityRepository = CityRepositoryImpl(
            store: cityStore, packSync: packSync, observer: observer, settings: settingsStore, clock: clock
        )
        self.placeRepository = PlaceRepositoryImpl(
            store: placeStore, cityStore: cityStore, packSync: packSync, writer: writer, observer: observer, clock: clock
        )
        self.savedPlaceRepository = SavedPlaceRepositoryImpl(store: placeStore, writer: writer, observer: observer, clock: clock)
        self.itineraryRepository = ItineraryRepositoryImpl(store: itineraryStore, writer: writer, observer: observer, clock: clock)
        self.settingsRepository = SettingsRepositoryImpl(store: settingsStore)
        self.sharingRepository = SharingRepositoryImpl(api: api, context: context, observer: observer, engine: engine)
        self.planningRepository = PlanningRepositoryImpl(api: api, context: context)
        self.nearbyRepository = NearbyRepositoryImpl(api: api, context: context, networkMonitor: networkMonitor)
        self.accountSettingsRepository = AccountSettingsRepositoryImpl(api: api, defaults: settingsDefaults)
        self.tripReminders = TripReminderScheduler(center: reminderCenter ?? SilentReminderCenter(), clock: clock)
        self.syncRepository = SyncRepositoryImpl(
            cityStore: cityStore,
            placeStore: placeStore,
            itineraryStore: itineraryStore,
            metadataStore: metadataStore,
            engine: engine,
            networkMonitor: networkMonitor,
            settings: settingsStore,
            observer: observer,
            clock: clock
        )
    }

    /// At launch, before any sync: v1's trips and saved places go into the
    /// outbox (once; LegacyDataQueue). Previews and tests also seed the
    /// bundled catalog. Safe to call on every launch.
    func bootstrap() async {
        if seedsBundledCatalog {
            try? BundledCatalog.seedIfEmpty(cityStore: cityStore, placeStore: placeStore, now: clock.now)
        }
        try? LegacyDataQueue.run(context: modelContainer.mainContext, writer: writer, now: clock.now)
    }

    // MARK: - Factories

    /// Production configuration: the on-disk SwiftData store (v1's, upgraded
    /// in place), the RoamReady API, tokens in the Keychain, and the real
    /// network monitor.
    static func live() -> AppEnvironment {
        let session = AuthSession(
            store: KeychainTokenStore(service: "BitFuse.RoamReady.auth"),
            accountStore: UserDefaultsAccountStore()
        )
        let api = LiveRoamReadyAPI(client: APIClient(authSession: session))
        return AppEnvironment(
            modelContainer: PersistenceController.makeContainer(inMemory: false),
            api: api,
            session: session,
            networkMonitor: RealNetworkMonitor(),
            demoNetworkControl: nil,
            settingsDefaults: .standard,
            clock: SystemDateProvider(),
            seedsBundledCatalog: false,
            reminderCenter: SystemReminderCenter()
        )
    }

    /// SwiftUI previews and tests: an in-memory store with the bundled
    /// catalog, a signed-in session in memory, an API that is never reached
    /// (unless a test passes one), and a togglable fake network monitor.
    static func preview(api: RoamReadyAPI? = nil, signedIn: Bool = true) -> AppEnvironment {
        let monitor = FakeNetworkMonitor()
        let session = AuthSession(
            store: InMemoryTokenStore(signedIn ? AuthTokens(accessToken: "preview", refreshToken: "preview") : nil),
            accountStore: InMemoryAccountStore(signedIn ? Account(id: "u1", email: "demo@roamready.app", name: "Demo Traveller") : nil)
        )
        return AppEnvironment(
            modelContainer: PersistenceController.makeContainer(inMemory: true),
            api: api ?? OfflineRoamReadyAPI(),
            session: session,
            networkMonitor: monitor,
            demoNetworkControl: monitor,
            settingsDefaults: UserDefaults(suiteName: "roamready.preview.\(UUID().uuidString)") ?? .standard,
            clock: SystemDateProvider(),
            seedsBundledCatalog: true
        )
    }
}
