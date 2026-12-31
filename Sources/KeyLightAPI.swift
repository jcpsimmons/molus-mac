import Foundation

struct KeyLightState: Equatable {
    var on: Bool
    var brightness: Int
    var kelvin: Int
}

/// A Key Light has its own HTTP server, even when its LEDs are off.
struct KeyLightAPI {
    let baseURL: URL
    private let session: URLSession

    init(baseURL: URL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    private struct Payload: Codable {
        struct Light: Codable {
            let on: Int?
            let brightness: Int?
            let temperature: Int?
        }
        let numberOfLights: Int?
        let lights: [Light]
    }

    func read() async throws -> KeyLightState {
        try await request(nil)
    }

    func set(on: Bool? = nil, brightness: Int? = nil, kelvin: Int? = nil) async throws -> KeyLightState {
        guard on != nil || brightness != nil || kelvin != nil else { return try await read() }
        // Send only touched controls: adjusting the fill must not switch it on.
        let update = Payload.Light(
            on: on.map { $0 ? 1 : 0 },
            brightness: brightness.map { min(100, max(0, $0)) },
            temperature: kelvin.map {
                let clamped = min(7000, max(2900, $0))
                return min(344, Int((1_000_000 / Double(clamped)).rounded()))
            }
        )
        return try await request(update)
    }

    private func request(_ update: Payload.Light?) async throws -> KeyLightState {
        let url = baseURL.appendingPathComponent("elgato/lights")
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 3)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let update {
            request.httpMethod = "PUT"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(Payload(numberOfLights: 1, lights: [update]))
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        if update != nil && data.isEmpty { return try await read() }
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        guard payload.numberOfLights ?? 1 == 1, payload.lights.count == 1,
              let light = payload.lights.first else { throw URLError(.cannotParseResponse) }
        guard let on = light.on, let brightness = light.brightness, let mired = light.temperature else {
            if update != nil { return try await read() }
            throw URLError(.cannotParseResponse)
        }
        guard (0...1).contains(on), (0...100).contains(brightness), (143...344).contains(mired) else {
            throw URLError(.cannotParseResponse)
        }
        // Mireds are integral. Round to a display step so 179 reads as 5600 K.
        let kelvin = Int((20_000 / Double(mired)).rounded()) * 50
        return KeyLightState(on: on == 1, brightness: brightness, kelvin: kelvin)
    }
}
