import Foundation

/// Bonjour discovery stays active when the panels are powered down. Foundation
/// schedules its browser and service callbacks on the calling (main) run loop.
@MainActor
final class KeyLightDiscovery: NSObject, @preconcurrency NetServiceBrowserDelegate, @preconcurrency NetServiceDelegate {
    var onFound: ((String, URL) -> Void)?
    var onLost: ((String) -> Void)?
    var onError: ((String) -> Void)?

    private var browser: NetServiceBrowser?
    private var services: [String: NetService] = [:]
    private var resolved: Set<String> = []
    private var retry: Task<Void, Never>?
    private var resolutions: [String: Task<Void, Never>] = [:]

    func start() {
        guard browser == nil else { return }
        retry?.cancel()
        retry = nil
        let browser = NetServiceBrowser()
        self.browser = browser
        browser.delegate = self
        browser.searchForServices(ofType: "_elg._tcp.", inDomain: "local.")
    }

    func refresh() {
        reset()
        start()
    }

    private func reset() {
        retry?.cancel()
        retry = nil
        browser?.delegate = nil
        browser?.stop()
        browser = nil
        for name in Array(services.keys) {
            remove(name)
        }
    }

    private func remove(_ name: String) {
        resolutions.removeValue(forKey: name)?.cancel()
        let service = services.removeValue(forKey: name)
        service?.delegate = nil
        service?.stop()
        if resolved.remove(name) != nil {
            onLost?(name)
        }
    }

    func netServiceBrowser(_ sender: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        guard sender === browser, services[service.name] == nil else { return }
        services[service.name] = service
        service.delegate = self
        service.resolve(withTimeout: 6)
    }

    func netServiceBrowser(_ sender: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        guard sender === browser else { return }
        remove(service.name)
    }

    func netServiceBrowser(_ sender: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
        guard sender === browser else { return }
        reset()
        retry = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 15_000_000_000) } catch { return }
            self?.start()
        }
        onError?("Can't search for panels. Check Local Network access in System Settings and your Wi-Fi connection.")
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        guard services[sender.name] === sender else { return }
        var endpoint = URLComponents()
        endpoint.scheme = "http"
        endpoint.host = sender.hostName?.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard let host = endpoint.host, !host.isEmpty, (1...65535).contains(sender.port) else {
            retryResolution(sender)
            return
        }
        endpoint.port = sender.port
        guard let url = endpoint.url else {
            retryResolution(sender)
            return
        }
        resolutions.removeValue(forKey: sender.name)?.cancel()
        resolved.insert(sender.name)
        onFound?(sender.name, url)
    }

    func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {
        guard services[sender.name] === sender else { return }
        retryResolution(sender)
    }

    private func retryResolution(_ service: NetService) {
        let name = service.name
        resolutions[name]?.cancel()
        resolutions[name] = Task { [weak self, weak service] in
            do { try await Task.sleep(nanoseconds: 8_000_000_000) } catch { return }
            guard let self, let service, self.services[name] === service else { return }
            self.resolutions[name] = nil
            service.resolve(withTimeout: 6)
        }
    }
}
