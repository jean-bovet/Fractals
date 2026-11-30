import Foundation
import os
@testable import xFractal

/// The gallery's network boundary: while registered, it counts and refuses every http(s) request that reaches
/// `URLSession.shared`. A session with its own configuration does not consult a registered `URLProtocol`; the app has
/// no `URLSession` at all, so the count is zero unless something starts using the shared one.
final class GalleryNetworkBoundary: URLProtocol {
    private static let requests = OSAllocatedUnfairLock(initialState: 0)

    /// The requests refused so far in this process.
    static var count: Int { requests.withLock { $0 } }

    override class func canInit(with request: URLRequest) -> Bool {
        ["http", "https"].contains(request.url?.scheme?.lowercased() ?? "")
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requests.withLock { $0 += 1 }
        client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
    }

    override func stopLoading() {}
}

/// One measurement of what a gallery run must not cross, printed as the boundary line
/// (`gallery: boundaries isolation=<n> network=<n>`), which scripts/snapshot-gallery.sh requires with both counters at
/// zero.
///
/// - `isolation`: how many of the app's two saved values (`StateStore.stateKey`, `StateStore.journalKey`) differ in the
///   measured store between the start and `end`. Every scenario has its own suite (`GalleryScenario.build`), so a change
///   in `UserDefaults.standard` means a scenario, or the host app, wrote the real store.
/// - `network`: the requests `GalleryNetworkBoundary` refused in between.
///
/// The interval runs from the initializer to `drain` after `end()` is called: `StateStore` saves after a debounce (0.5 s at
/// most, `saveJournalDebounced`), so a save scheduled by the last scenario still lands inside it. Not seen: a write that
/// puts back the exact bytes, and a write later than the interval. The counter catches a leak, not an adversary.
@MainActor
final class GalleryBoundaries {
    struct Counters: Equatable {
        var isolation: Int
        var network: Int
        var line: String { "gallery: boundaries isolation=\(isolation) network=\(network)" }
    }

    /// Longer than the store's longest save debounce.
    static let drain: Duration = .milliseconds(600)

    private struct Saved: Equatable {
        var state: Data?
        var journal: Data?

        init(_ store: UserDefaults) {
            state = store.data(forKey: StateStore.stateKey)
            journal = store.data(forKey: StateStore.journalKey)
        }
    }

    private let store: UserDefaults
    private let before: Saved
    private let requestsBefore: Int
    /// False once `end()` or `cancel()` has unregistered the network boundary.
    private(set) var isRegistered = true

    /// Begins the measurement: reads the store's two saved values and registers the network boundary.
    init(measuring store: UserDefaults) {
        self.store = store
        before = Saved(store)
        requestsBefore = GalleryNetworkBoundary.count
        URLProtocol.registerClass(GalleryNetworkBoundary.self)
    }

    /// Waits for the pending saves, reads the counters and ends the measurement.
    func end() async throws -> Counters {
        defer { cancel() }
        try await Task.sleep(for: Self.drain)
        let after = Saved(store)
        return Counters(isolation: (after.state != before.state ? 1 : 0) + (after.journal != before.journal ? 1 : 0),
                        network: GalleryNetworkBoundary.count - requestsBefore)
    }

    /// Unregisters the network boundary; does nothing once the measurement has ended. For a `defer`, so a run that
    /// throws before `end()` leaves nothing registered for the tests that follow.
    func cancel() {
        guard isRegistered else { return }
        isRegistered = false
        URLProtocol.unregisterClass(GalleryNetworkBoundary.self)
    }
}
