import Foundation

// ZHIYUN light commands. Wire format and reference captures:
// https://github.com/aaditagrawal/zhiyun-light-control/blob/main/docs/api-contract.md
enum LightCommand: UInt16 {
    case brightness = 0x1001, temperature = 0x1002
    case info = 0x2003, deviceID = 0x2005
}

enum LightValue: Equatable {
    case model(String), deviceID(UInt16), brightness(Double), temperature(Int)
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

    static func query(_ command: LightCommand, sequence: UInt16, deviceID: UInt16 = 0) -> Data {
        let payload: [UInt8]
        switch command {
        case .info, .deviceID: payload = []
        case .brightness: payload = littleEndianBytes(deviceID) + [0, 0, 0, 0, 0]
        case .temperature: payload = littleEndianBytes(deviceID) + [0, 0, 0]
        }
        return request(command, sequence: sequence, payload: payload)
    }

    static func set(_ command: LightCommand, value: Int, sequence: UInt16, deviceID: UInt16) -> Data? {
        let encoded: [UInt8]
        switch command {
        case .brightness where brightnessRange.contains(value):
            encoded = littleEndianBytes(Float(value).bitPattern)
        case .temperature where temperatureRange.contains(value) && value.isMultiple(of: 100):
            encoded = littleEndianBytes(UInt16(value))
        default:
            return nil
        }
        return request(command, sequence: sequence, payload: littleEndianBytes(deviceID) + [1] + encoded)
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

    private func decode(body: Int, end: Int) -> LightReply? {
        guard buffer[body] == 1, buffer[body + 1] == 0,
              let command = LightCommand(rawValue: word(at: body + 4)) else { return nil }
        let payload = body + 6
        let size = end - payload
        let value: LightValue
        var target: UInt16?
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
        case .brightness:
            guard size == 7, buffer[payload + 2] == 0 else { return nil }
            let bits = UInt32(word(at: payload + 3)) | UInt32(word(at: payload + 5)) << 16
            let percent = Double(Float(bitPattern: bits))
            guard percent.isFinite, (0...100).contains(percent) else { return nil }
            target = word(at: payload)
            value = .brightness(percent)
        case .temperature:
            guard size == 5, buffer[payload + 2] == 0 else { return nil }
            let kelvin = Int(word(at: payload + 3))
            guard LightProtocol.temperatureRange.contains(kelvin) else { return nil }
            target = word(at: payload)
            value = .temperature(kelvin)
        }
        return LightReply(command: command, sequence: word(at: body + 2), targetID: target, value: value)
    }
}
