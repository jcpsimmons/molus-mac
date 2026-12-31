import Foundation

private final class PanelMock: URLProtocol {
    private static var states = [
        "fill.local": ["on": 0, "brightness": 18, "temperature": 179],
        "wall.local": ["on": 1, "brightness": 40, "temperature": 200]
    ]
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        precondition(url.path == "/elgato/lights" && url.port == 9123)
        let host = url.host!
        var data = Data()
        var status = 200
        if var values = Self.states[host] {
            if request.httpMethod == "PUT" {
                let body: Data
                if let bytes = request.httpBody {
                    body = bytes
                } else {
                    let stream = request.httpBodyStream!
                    stream.open()
                    defer { stream.close() }
                    var buffer = [UInt8](repeating: 0, count: 1024)
                    let length = stream.read(&buffer, maxLength: buffer.count)
                    body = Data(buffer.prefix(length))
                }
                let object = try! JSONSerialization.jsonObject(with: body) as! [String: Any]
                precondition(object["numberOfLights"] as? Int == 1)
                let changes = object["lights"] as! [[String: Int]]
                precondition(changes.count == 1)
                precondition(!changes[0].isEmpty)
                values.merge(changes[0]) { _, new in new }
                Self.states[host] = values
            } else {
                precondition(request.httpMethod == "GET")
            }
            if host == "wall.local" && request.httpMethod == "PUT" {
                status = 204
            } else {
                data = try! JSONSerialization.data(withJSONObject: ["lights": [values]])
            }
        } else if host == "bad.local" {
            data = Data(#"{"lights":[{"on":1,"brightness":12,"temperature":0}]}"#.utf8)
        } else {
            status = 503
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        client!.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client!.urlProtocol(self, didLoad: data)
        client!.urlProtocolDidFinishLoading(self)
    }
}

@main
struct KeyLightAPITests {
    @MainActor static func main() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [PanelMock.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        func panel(_ host: String) -> KeyLightAPI {
            KeyLightAPI(baseURL: URL(string: "http://\(host).local:9123")!, session: session)
        }
        let fill = panel("fill"), wall = panel("wall")
        var state = try await fill.read()
        precondition(state == KeyLightState(on: false, brightness: 18, kelvin: 5600))
        state = try await fill.set(brightness: 25)
        precondition(state == KeyLightState(on: false, brightness: 25, kelvin: 5600))
        state = try await wall.set(kelvin: 2800)
        precondition(state == KeyLightState(on: true, brightness: 40, kelvin: 2900))
        state = try await fill.set(on: true)
        precondition(state == KeyLightState(on: true, brightness: 25, kelvin: 5600))
        state = try await fill.set(kelvin: 7500)
        precondition(state.kelvin == 7000)
        state = try await wall.set(brightness: 103)
        precondition(state == KeyLightState(on: true, brightness: 100, kelvin: 2900))
        for (host, code) in [("bad", URLError.cannotParseResponse), ("offline", URLError.badServerResponse)] {
            do {
                _ = try await panel(host).read()
                fatalError("Expected a failure for \(host)")
            } catch let error as URLError {
                precondition(error.code == code)
            }
        }
        let store = KeyLightStore(session: session)
        store.found("Fill", at: fill.baseURL)
        store.found("Wall", at: wall.baseURL)
        for _ in 0..<100 {
            if store.sorted.compactMap({ $0.state }).count == 2 { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        precondition(store.sorted.compactMap { $0.state }.count == 2)
        store.set("Fill", on: true, brightness: 10, kelvin: 5600)
        for level in 1...20 { store.set("Wall", brightness: level) }
        try await Task.sleep(nanoseconds: 350_000_000)
        let a = try await fill.read(), b = try await wall.read()
        precondition(a == KeyLightState(on: true, brightness: 10, kelvin: 5600))
        precondition(b == KeyLightState(on: true, brightness: 20, kelvin: 2900))
        store.set("Wall", on: false)
        store.lost("Wall")
        try await Task.sleep(nanoseconds: 150_000_000)
        let untouched = try await wall.read()
        precondition(store.sorted.map { $0.id } == ["Fill"] && untouched == b)
        print("Key Light API and independent panel controls passed")
    }
}
