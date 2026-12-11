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
        testColorAndPower()
        testRGB()
        testDeviceCommonAndFirmware()
        print("Light protocol tests passed.")
    }

    static func testDeviceCommonAndFirmware() {
        var parser = LightReplyParser()
        // Real hardware captures from MOLUS X100 RGB (PLX110, firmware 1.6.0):
        precondition(LightProtocol.query(.firmware, sequence: 5) == bytes("243c0600000105000180adb4"))
        let fwReply = parser.append(bytes("243c0c00010005000180312e362e30003d13"))
        precondition(fwReply.count == 1 && fwReply[0].value == .firmware("1.6.0"))

        precondition(LightProtocol.query(.battery, sequence: 15, deviceID: 0) == bytes("243c080000010f0001120000d526"))
        let dcReply = parser.append(bytes("243c090001000f0001120000655701"))
        precondition(dcReply.count == 1 && dcReply[0].value == .battery(.externalPower) && dcReply[0].targetID == 0)

        precondition(LightProtocol.query(.deviceMode, sequence: 17, deviceID: 0) == bytes("243c080000011100031200009a51"))
        let modeReply = parser.append(bytes("243c0900010011000312000001056c"))
        precondition(modeReply.count == 1 && modeReply[0].value == .deviceMode(.cct) && modeReply[0].targetID == 0)

        // Real hardware standby echo (rw=1) must be ignored by read reply decoder, while rw=0 reply decodes.
        precondition(parser.append(bytes("243c0a0001000400081000000100015a")).isEmpty)
        let standbyReply = parser.append(bytes("243c0a0001000500081000000000e32e"))
        precondition(standbyReply.count == 1 && standbyReply[0].value == .power(false))
        let awakeReply = parser.append(bytes("243c0a0001000900081000000001752f"))
        precondition(awakeReply.count == 1 && awakeReply[0].value == .power(true))
    }

    static func testRGB() {
        let id: UInt16 = 0x8000
        let red = LightRGB(red: 255, green: 0, blue: 0)
        // Matches the FIVERAY M20C red command in kochaika/m20c-ble-api.
        precondition(LightProtocol.setRGB(red, sequence: 10, deviceID: id) ==
                     bytes("243c0f0000010a000310008001ff0000000000ce07"))
        precondition(LightProtocol.query(.rgb, sequence: 10, deviceID: id) ==
                     bytes("243c0f0000010a00031000800000000000000010eb"))
        let mixed = LightRGB(red: 10, green: 127, blue: 255)
        precondition(LightProtocol.setRGB(mixed, sequence: 11, deviceID: id) ==
                     bytes("243c0f0000010b0003100080010a007f00ff007405"))
        var parser = LightReplyParser()
        let valid = parser.append(bytes("243c0f0001000b0003100080000a007f00ff008868"))
        precondition(valid.count == 1 && valid[0].value == .rgb(mixed))
        precondition(valid[0].command == .rgb && valid[0].sequence == 11 && valid[0].targetID == id)
        // Green=256 in a valid reply envelope. Reject the reply as a whole.
        precondition(parser.append(bytes("243c0f0001000b00031000800000000001180004c6")).isEmpty)
        for value in [-1, 256] {
            let invalid = [
                LightRGB(red: value, green: 0, blue: 0), LightRGB(red: 0, green: value, blue: 0),
                LightRGB(red: 0, green: 0, blue: value)
            ]
            for color in invalid {
                precondition(LightProtocol.setRGB(color, sequence: 1, deviceID: id) == nil)
            }
        }
    }

    static func testColorAndPower() {
        var parser = LightReplyParser()
        let id: UInt16 = 0x8000
        // Independently encoded examples for the layouts in VegaBar PROTOCOL.md.
        let scalarFixtures: [(LightCommand, Int, LightValue, String, String, String)] = [
            (.hue, 315, .hue(315), "243c0d0000010200041000800000000000bdd6",
             "243c0d0000010200041000800100809d43a651", "243c0d0001000200041000800000809d43e1bd"),
            (.saturation, 75, .saturation(75), "243c0d00000102000510008000000000009e3d",
             "243c0d0000010200051000800100009642044d", "243c0d000100020005100080000000964243a1"),
            (.tint, -10, .tint(-10), "243c0a000001020006100080000064d6",
             "243c0a00000102000610008001f68c6a", "243c0a00010002000610008000f6dbdd"),
            (.power, 1, .power(true), "243c0a0000010200081000800000c756",
             "243c0a0000010200081000800101d775", "243c0a000100020008100080000180c2")
        ]
        for (command, input, expectedValue, query, setter, reply) in scalarFixtures {
            precondition(LightProtocol.query(command, sequence: 2, deviceID: id) == bytes(query))
            precondition(LightProtocol.set(command, value: input, sequence: 2, deviceID: id) == bytes(setter))
            let decoded = parser.append(bytes(reply))
            precondition(decoded.count == 1 && decoded[0].value == expectedValue)
            precondition(decoded[0].command == command && decoded[0].sequence == 2 && decoded[0].targetID == id)
        }
        precondition(parser.append(bytes("243c0a0001000200081000800000a1d2")).first?.value == .power(false))
        precondition(LightProtocol.query(.mode, sequence: 2, deviceID: id) == bytes("243c0e00000102000b1000800000000000000a40"))
        precondition(LightProtocol.setMode(.hsi, brightness: 55, sequence: 2, deviceID: id) ==
                     bytes("243c0e00000102000b1000800100005c4203c875"))
        precondition(LightProtocol.setMode(.hsi, brightness: 55.5, sequence: 2, deviceID: id) ==
                     bytes("243c0e00000102000b1000800100005e4203a81b"))
        precondition(LightProtocol.setBrightness(52.375, sequence: 2, deviceID: id) ==
                     bytes("243c0d00000102000110008001008051427265"))
        precondition(parser.append(bytes("243c0e00010002000b1000800000005c42036a0e")).first?.value == .mode(.hsi, 55))
        // This vector also appears in the upstream protocol notes.
        precondition(LightProtocol.setMode(.cct, brightness: 50, sequence: 3, deviceID: id) ==
                     bytes("243c0e00000103000b1000800100004842015cc9"))
        for invalid in [Double.infinity, -.infinity, .nan, -0.5, 101] {
            precondition(LightProtocol.setMode(.hsi, brightness: invalid, sequence: 2, deviceID: id) == nil)
            precondition(LightProtocol.setBrightness(invalid, sequence: 2, deviceID: id) == nil)
        }
        let bounds: [(LightCommand, Int, Int)] = [(.hue, 0, 360), (.saturation, 0, 100), (.tint, -10, 10), (.power, 0, 1)]
        for (command, low, high) in bounds {
            for invalid in [low - 1, high + 1] {
                precondition(LightProtocol.set(command, value: invalid, sequence: 2, deviceID: id) == nil)
            }
            for valid in [low, high] {
                precondition(LightProtocol.set(command, value: valid, sequence: 2, deviceID: id) != nil)
            }
        }
        let invalidReplies = [
            "243c0d000100020004100080000080b4439f01", // 361 degrees
            "243c0d000100020005100080000000c07fa4e2", // saturation NaN
            "243c0a00010002000610008000f5b8ed",       // tint -11
            "243c0a0001000200081000800002e3f2",       // invalid power flag
            "243c0e00010002000b100080000000a040ffa8d0" // unknown mode
        ]
        for invalid in invalidReplies {
            precondition(parser.append(bytes(invalid)).isEmpty)
        }
    }
}
