import Foundation
import Combine

@MainActor
final class KeyLightStore: ObservableObject {
    struct Panel: Identifiable {
        let id: String
        var state: KeyLightState?
        var failed = false
    }

    @Published private(set) var panels: [String: Panel] = [:]
    @Published private(set) var error: String?
    var sorted: [Panel] { panels.values.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending } }

    private let session: URLSession
    init(session: URLSession = .shared) {
        self.session = session
    }

    private let discovery = KeyLightDiscovery()
    private var endpoints: [String: URL] = [:]
    private var requests: [String: Task<Void, Never>] = [:]
    private var poll: Task<Void, Never>?
    private struct Change {
        var on: Bool?
        var brightness: Int?
        var kelvin: Int?
    }
    private var pending: [String: Change] = [:]

    func start() {
        guard poll == nil else { return }
        discovery.onFound = { [weak self] in self?.found($0, at: $1) }
        discovery.onLost = { [weak self] in self?.lost($0) }
        discovery.onError = { [weak self] in self?.error = $0 }
        discovery.start()
        poll = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                guard let self else { return }
                for id in self.endpoints.keys { self.sync(id) }
            }
        }
    }

    func refresh() {
        error = nil
        discovery.refresh()
    }

    func found(_ id: String, at url: URL) {
        error = nil
        if endpoints[id] != url {
            lost(id)
            endpoints[id] = url
            panels[id] = Panel(id: id)
        }
        sync(id)
    }

    func lost(_ id: String) {
        requests.removeValue(forKey: id)?.cancel()
        endpoints[id] = nil
        pending[id] = nil
        panels[id] = nil
    }

    func set(_ id: String, on: Bool? = nil, brightness: Int? = nil, kelvin: Int? = nil) {
        guard var state = panels[id]?.state else { return }
        var change = pending[id] ?? Change()
        if let on { state.on = on; change.on = on }
        if let brightness { state.brightness = brightness; change.brightness = brightness }
        if let kelvin { state.kelvin = kelvin; change.kelvin = kelvin }
        pending[id] = change
        panels[id]?.state = state
        sync(id)
    }

    // One request at a time per panel. Coalesce slider drags without letting stale reads win.
    private func sync(_ id: String) {
        guard requests[id] == nil, let url = endpoints[id] else { return }
        let api = KeyLightAPI(baseURL: url, session: session)
        requests[id] = Task {
            repeat {
                if pending[id] != nil { try? await Task.sleep(nanoseconds: 90_000_000) }
                guard !Task.isCancelled else { return }
                do {
                    let result: KeyLightState
                    if let change = pending.removeValue(forKey: id) {
                        result = try await api.set(on: change.on, brightness: change.brightness, kelvin: change.kelvin)
                    } else {
                        result = try await api.read()
                    }
                    guard !Task.isCancelled else { return }
                    if pending[id] == nil { panels[id] = Panel(id: id, state: result) }
                } catch {
                    guard !Task.isCancelled else { return }
                    pending[id] = nil
                    panels[id] = Panel(id: id, failed: true)
                }
            } while pending[id] != nil
            requests[id] = nil
        }
    }
}
