import Foundation

// ZHIYUN light commands. Wire format and reference captures:
// https://github.com/aaditagrawal/zhiyun-light-control/blob/main/docs/api-contract.md
// Color command layouts and mode values: https://github.com/dasmart/VegaBar/blob/main/PROTOCOL.md
enum LightCommand: UInt16 {
    case brightness = 0x1001, temperature = 0x1002, rgb = 0x1003
    case hue = 0x1004, saturation = 0x1005, tint = 0x1006, power = 0x1008, mode = 0x100b
    case battery = 0x1201, deviceMode = 0x1203
    case info = 0x2003, deviceID = 0x2005, firmware = 0x8001

    // Functional reads reserve the same value field as their corresponding writes.
    // Common per-device reads (0x12xx) carry only the 2-byte device ID with no rw byte.
    fileprivate var fieldSize: Int? {
        switch self {
        case .info, .deviceID, .firmware, .battery, .deviceMode: return nil
        case .brightness, .hue, .saturation: return 4
        case .temperature: return 2
        case .rgb: return 6
        case .tint, .power: return 1
        case .mode: return 5
        }
    }

    fileprivate var isDeviceCommonQuery: Bool {
        switch self {
        case .battery, .deviceMode: return true
        default: return false
        }
    }
}

enum LightMode: UInt8, Equatable {
    case cct = 1, rgb = 2, hsi = 3

    var displayName: String {
        switch self {
        case .cct: return "White"
        case .rgb: return "RGB"
        case .hsi: return "HSI"
        }
    }
}

enum PowerSource: Equatable {
    case externalPower
    case battery(Int)

    var label: String {
        switch self {
        case .externalPower: return "DC Power"
        case .battery(let percent): return "\(percent)%"
        }
    }

    var systemImage: String {
        switch self {
        case .externalPower: return "bolt.fill"
        case .battery(let percent):
            if percent >= 85 { return "battery.100" }
            if percent >= 60 { return "battery.75" }
            if percent >= 35 { return "battery.50" }
            if percent >= 15 { return "battery.25" }
            return "battery.0"
        }
    }
}

// Three little-endian 16-bit fields with 8-bit channel values were documented on the
// FIVERAY M20C. https://github.com/kochaika/m20c-ble-api#examples
struct LightRGB: Equatable, Hashable, Codable {
    let red: Int
    let green: Int
    let blue: Int

    var isValid: Bool {
        (0...255).contains(red) && (0...255).contains(green) && (0...255).contains(blue)
    }

    var hexString: String {
        String(format: "#%02X%02X%02X", red, green, blue)
    }
}

enum LightValue: Equatable {
    case model(String), deviceID(UInt16), firmware(String)
    case brightness(Double), temperature(Int)
    case hue(Double), saturation(Double), tint(Int), mode(LightMode, Double), deviceMode(LightMode)
    case power(Bool), battery(PowerSource)
    case rgb(LightRGB)
}

struct LightReply {
    let command: LightCommand
    let sequence: UInt16
    let targetID: UInt16?
    let value: LightValue
}

enum LightProtocol {
    static let brightnessRange = 0...100
    static let temperatureRange = 2500...10000
    static let hueRange = 0...360
    static let saturationRange = 0...100
    static let tintRange = -10...10

    static func query(_ command: LightCommand, sequence: UInt16, deviceID: UInt16 = 0) -> Data {
        let payload: [UInt8]
        if let fieldSize = command.fieldSize {
            payload = littleEndianBytes(deviceID) + Array(repeating: 0, count: 1 + fieldSize)
        } else if command.isDeviceCommonQuery {
            payload = littleEndianBytes(deviceID)
        } else {
            payload = []
        }
        return request(command, sequence: sequence, payload: payload)
    }

    static func set(_ command: LightCommand, value: Int, sequence: UInt16, deviceID: UInt16) -> Data? {
        let encoded: [UInt8]
        switch command {
        case .brightness:
            return setBrightness(Double(value), sequence: sequence, deviceID: deviceID)
        case .hue where hueRange.contains(value),
             .saturation where saturationRange.contains(value):
            encoded = littleEndianBytes(Float(value).bitPattern)
        case .temperature where temperatureRange.contains(value) && value.isMultiple(of: 100):
            encoded = littleEndianBytes(UInt16(value))
        case .tint where tintRange.contains(value):
            encoded = [UInt8(bitPattern: Int8(value))]
        case .power where (0...1).contains(value):
            encoded = [UInt8(value)]
        default:
            return nil
        }
        return request(command, sequence: sequence, payload: littleEndianBytes(deviceID) + [1] + encoded)
    }

    static func setBrightness(_ value: Double, sequence: UInt16, deviceID: UInt16) -> Data? {
        guard value.isFinite, (0...100).contains(value) else { return nil }
        let encoded = littleEndianBytes(Float(value).bitPattern)
        return request(.brightness, sequence: sequence, payload: littleEndianBytes(deviceID) + [1] + encoded)
    }

    static func setRGB(_ color: LightRGB, sequence: UInt16, deviceID: UInt16) -> Data? {
        guard color.isValid else { return nil }
        let channels = [color.red, color.green, color.blue].flatMap { littleEndianBytes(UInt16($0)) }
        return request(.rgb, sequence: sequence, payload: littleEndianBytes(deviceID) + [1] + channels)
    }

    static func setMode(_ mode: LightMode, brightness: Double, sequence: UInt16, deviceID: UInt16) -> Data? {
        guard brightness.isFinite, (0...100).contains(brightness) else { return nil }
        let encoded = littleEndianBytes(Float(brightness).bitPattern) + [mode.rawValue]
        return request(.mode, sequence: sequence, payload: littleEndianBytes(deviceID) + [1] + encoded)
    }

    private static func request(_ command: LightCommand, sequence: UInt16, payload: [UInt8]) -> Data {
        let body = [0x00, 0x01] + littleEndianBytes(sequence) + littleEndianBytes(command.rawValue) + payload
        return Data([0x24, 0x3c] + littleEndianBytes(UInt16(body.count)) + body + littleEndianBytes(checksum(body)))
    }

    private static func littleEndianBytes<T: FixedWidthInteger>(_ number: T) -> [UInt8] {
        withUnsafeBytes(of: number.littleEndian) { Array($0) }
    }

    fileprivate static func checksum<Bytes: Collection>(_ body: Bytes) -> UInt16 where Bytes.Element == UInt8 {
        var crc: UInt16 = 0
        for byte in body {
            crc ^= UInt16(byte) << 8
            for _ in 0..<8 {
                crc = (crc & 0x8000 == 0) ? crc << 1 : (crc << 1) ^ 0x1021
            }
        }
        return crc
    }
}

struct LightReplyParser {
    private var buffer: [UInt8] = []
    private static let maxBodySize = 512

    mutating func append(_ data: Data) -> [LightReply] {
        buffer.append(contentsOf: data)
        var replies: [LightReply] = []
        var start = 0
        while start < buffer.count {
            guard buffer[start] == 0x24 else { start += 1; continue }
            guard start + 2 <= buffer.count else { break }
            guard buffer[start + 1] == 0x3c else { start += 1; continue }
            guard start + 4 <= buffer.count else { break }
            let length = Int(word(at: start + 2))
            guard (6...Self.maxBodySize).contains(length) else { start += 1; continue }
            let body = start + 4
            let end = body + length
            guard end + 2 <= buffer.count else { break }
            guard LightProtocol.checksum(buffer[body..<end]) == word(at: end) else { start += 1; continue }
            if let reply = decode(body: body, end: end) {
                replies.append(reply)
            }
            start = end + 2
        }
        buffer.removeFirst(start)
        return replies
    }

    private func word(at i: Int) -> UInt16 {
        UInt16(buffer[i]) | UInt16(buffer[i + 1]) << 8
    }

    private func float(at i: Int, within range: ClosedRange<Int>) -> Double? {
        let bits = UInt32(word(at: i)) | UInt32(word(at: i + 2)) << 16
        let value = Double(Float(bitPattern: bits))
        guard value.isFinite, value >= Double(range.lowerBound), value <= Double(range.upperBound) else { return nil }
        return value
    }

    private func decode(body: Int, end: Int) -> LightReply? {
        guard buffer[body] == 1, buffer[body + 1] == 0,
              let command = LightCommand(rawValue: word(at: body + 4)) else { return nil }
        let payload = body + 6
        let size = end - payload
        let value: LightValue
        var target: UInt16?
        if let fieldSize = command.fieldSize {
            guard size == 3 + fieldSize, buffer[payload + 2] == 0 else { return nil }
            target = word(at: payload)
        } else if command.isDeviceCommonQuery {
            guard size == 3 else { return nil }
            target = word(at: payload)
        }
        switch command {
        case .info:
            // The first field is the unit's serial number. Expose only its model identifier.
            guard let separator = buffer[payload..<end].firstIndex(of: 0) else { return nil }
            let fields = buffer[(separator + 1)..<end].drop(while: { $0 == 0 })
            let modelBytes = fields.prefix(while: { $0 != 0 })
            guard !modelBytes.isEmpty, modelBytes.allSatisfy({ (32...126).contains($0) }),
                  let model = String(bytes: modelBytes, encoding: .ascii) else { return nil }
            value = .model(model)
        case .deviceID:
            guard size == 2 else { return nil }
            value = .deviceID(word(at: payload))
        case .firmware:
            let versionBytes = buffer[payload..<end].prefix(while: { $0 != 0 })
            guard !versionBytes.isEmpty, versionBytes.allSatisfy({ (32...126).contains($0) }),
                  let version = String(bytes: versionBytes, encoding: .ascii) else { return nil }
            value = .firmware(version)
        case .battery:
            let raw = Int(buffer[payload + 2])
            if raw == 101 {
                value = .battery(.externalPower)
            } else if (0...100).contains(raw) {
                value = .battery(.battery(raw))
            } else {
                return nil
            }
        case .deviceMode:
            guard let mode = LightMode(rawValue: buffer[payload + 2]) else { return nil }
            value = .deviceMode(mode)
        case .brightness:
            guard let percent = float(at: payload + 3, within: LightProtocol.brightnessRange) else { return nil }
            value = .brightness(percent)
        case .temperature:
            let kelvin = Int(word(at: payload + 3))
            guard LightProtocol.temperatureRange.contains(kelvin) else { return nil }
            value = .temperature(kelvin)
        case .rgb:
            let color = LightRGB(red: Int(word(at: payload + 3)),
                                 green: Int(word(at: payload + 5)),
                                 blue: Int(word(at: payload + 7)))
            guard color.isValid else { return nil }
            value = .rgb(color)
        case .hue:
            guard let degrees = float(at: payload + 3, within: LightProtocol.hueRange) else { return nil }
            value = .hue(degrees)
        case .saturation:
            guard let percent = float(at: payload + 3, within: LightProtocol.saturationRange) else { return nil }
            value = .saturation(percent)
        case .tint:
            let offset = Int(Int8(bitPattern: buffer[payload + 3]))
            guard LightProtocol.tintRange.contains(offset) else { return nil }
            value = .tint(offset)
        case .power:
            let enabled = buffer[payload + 3]
            guard enabled <= 1 else { return nil }
            value = .power(enabled == 1)
        case .mode:
            guard let percent = float(at: payload + 3, within: LightProtocol.brightnessRange),
                  let mode = LightMode(rawValue: buffer[payload + 7]) else { return nil }
            value = .mode(mode, percent)
        }
        return LightReply(command: command, sequence: word(at: body + 2), targetID: target, value: value)
    }
}
