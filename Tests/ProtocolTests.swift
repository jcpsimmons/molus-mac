import Foundation

// Compile this file together with Sources/LightProtocol.swift.
@main
struct ProtocolTests {
    static func bytes(_ hex: String) -> Data {
        precondition(hex.count.isMultiple(of: 2))
        var data = Data()
        var cursor = hex.startIndex
        while cursor < hex.endIndex {
            let end = hex.index(cursor, offsetBy: 2)
            data.append(UInt8(hex[cursor..<end], radix: 16)!)
            cursor = end
        }
        return data
    }

    static func main() {
        // Published G60 query and state vectors exercise the common light protocol.
        let queries: [(LightCommand, UInt16, String)] = [
            (.info, 1, "243c0600000101000320d4ad"),
            (.deviceID, 2, "243c0600000102000520ae9c"),
            (.brightness, 3, "243c0d000001030001100000000000000018ad"),
            (.temperature, 4, "243c0b000001040002100000000000cd89")
        ]
        for (command, sequence, expected) in queries {
            precondition(LightProtocol.query(command, sequence: sequence) == bytes(expected))
        }
        let states = [
            bytes("243c0800010002000520000010f6"),
            bytes("243c0d000100030001100000000000a040b4be"),
            bytes("243c0b000100040002100000008813a28e")
        ]
        let stream = states.reduce(Data(), +)
        var parser = LightReplyParser()
        for i in 0...stream.count {
            let first = parser.append(stream.prefix(i))
            let replies = first + parser.append(stream.dropFirst(i))
            precondition(replies.map(\.value) == [.deviceID(0), .brightness(5), .temperature(5000)])
            precondition(replies.map(\.targetID) == [nil, 0, 0])
            precondition(replies.map(\.sequence) == [2, 3, 4])
        }

        // Synthetic vectors generated independently via Python struct and binascii.crc_hqx.
        let info = bytes("243c130001000700032046414b4500504c5831313000006cf7")
        precondition(parser.append(info).first?.value == .model("PLX110"))
        precondition(LightProtocol.set(.brightness, value: 43, sequence: 5, deviceID: 77) ==
                     bytes("243c0d000001050001104d000100002c4256ea"))
        precondition(LightProtocol.set(.temperature, value: 6100, sequence: 6, deviceID: 77) ==
                     bytes("243c0b000001060002104d0001d417bdf3"))
        for value in [-1, 101] {
            precondition(LightProtocol.set(.brightness, value: value, sequence: 0, deviceID: 0) == nil)
        }
        for value in [2400, 4350, 10100] {
            precondition(LightProtocol.set(.temperature, value: value, sequence: 0, deviceID: 0) == nil)
        }
        precondition(LightProtocol.set(.info, value: 0, sequence: 0, deviceID: 0) == nil)

        var corrupt = states[0]
        corrupt[corrupt.count - 1] ^= 1
        let noise = bytes("0024243cffff243c0000")
        let badBrightness = bytes("243c0d000100090001100200000000c07ffc10")
        let writeEcho = bytes("243c0d0001000900011002000100003042924e")
        let badTemperature = bytes("243c0b000100090002100200001127b640")
        let malformed = noise + corrupt + bytes(queries[0].2) + badBrightness + writeEcho + badTemperature
        let recovered = parser.append(malformed + info)
        precondition(recovered.count == 1 && recovered[0].value == .model("PLX110"))
        print("Light protocol tests passed.")
    }
}
