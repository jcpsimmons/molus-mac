import Combine
import CoreBluetooth
import Foundation

struct LightDevice: Identifiable {
    let id: UUID
    let name: String
}

final class BluetoothLight: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published private(set) var devices: [LightDevice] = []
    @Published var selectedID: UUID?
    @Published private(set) var status = "Waiting for Bluetooth…"
    @Published private(set) var isScanning = false
    @Published private(set) var isConnected = false
    @Published private(set) var isBusy = false
    @Published private(set) var hasReading = false
    @Published private(set) var hasTemperature = false
    @Published var intensity = 0.0
    @Published var kelvin = 5000.0
    var canApply: Bool { isConnected && hasReading && !isBusy }

    private static let service = CBUUID(string: "FEE9")
    private static let writeUUID = CBUUID(string: "D44BC439-ABFD-45A2-B575-925416129600")
    private static let notifyUUID = CBUUID(string: "D44BC439-ABFD-45A2-B575-925416129601")
    private static let meshServices = [CBUUID(string: "1827"), CBUUID(string: "1828")]

    private enum Operation {
        case read(LightCommand)
        case write(LightCommand, Int)

        var command: LightCommand {
            switch self {
            case .read(let command), .write(let command, _): return command
            }
        }
    }

    private var central: CBCentralManager!
    private var candidates: [UUID: CBPeripheral] = [:]
    private var peer: CBPeripheral?
    private var writer: CBCharacteristic?
    private var receiver: CBCharacteristic?
    private var parser = LightReplyParser()
    private var timeout: DispatchWorkItem?
    private var scanTimeout: DispatchWorkItem?
    private var sequence: UInt16 = 0
    private var target: UInt16?
    private var queue: [Operation] = []
    private var active: Operation?
    private var ack = false
    private var reply: LightReply?
    private var actualBrightness: Double?
    private var actualTemperature: Int?
    private var wantedBrightness: Int?
    private var wantedTemperature: Int?
    private var applying = false

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            scan()
            return
        }
        let reason: String
        switch central.state {
        case .unauthorized: reason = "Allow MOLUS Remote in System Settings › Privacy & Security › Bluetooth."
        case .poweredOff: reason = "Turn on Bluetooth in System Settings, then scan again."
        case .unsupported: reason = "This Mac does not report Bluetooth Low Energy support."
        default: reason = "Waiting for the Mac’s Bluetooth adapter…"
        }
        stopScan()
        finish(reason)
        devices.removeAll()
        candidates.removeAll()
        selectedID = nil
    }

    func scan() {
        guard central.state == .poweredOn, peer == nil, !isScanning else { return }
        selectedID = nil
        devices.removeAll()
        candidates.removeAll()
        isScanning = true
        status = "Looking for nearby lights…"
        central.scanForPeripherals(withServices: nil)
        for device in central.retrieveConnectedPeripherals(withServices: [Self.service] + Self.meshServices) {
            consider(device, advertisement: [:], connected: true)
        }
        let timer = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.stopScan()
            self.status = self.devices.isEmpty
                ? "No light found. Keep it on and nearby, close ZY Vega if connected, then scan again."
                : "Choose your light and connect to read its settings."
        }
        scanTimeout = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: timer)
    }

    private func stopScan() {
        scanTimeout?.cancel()
        scanTimeout = nil
        if isScanning && central.state == .poweredOn { central.stopScan() }
        isScanning = false
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard isScanning else { return }
        consider(peripheral, advertisement: advertisementData, connected: false)
    }

    private func consider(_ peripheral: CBPeripheral, advertisement: [String: Any], connected: Bool) {
        let name = (advertisement[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? ""
        let upper = name.uppercased()
        let services = (advertisement[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? [])
            + Array((advertisement[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data] ?? [:]).keys)
        let manufacturer = advertisement[CBAdvertisementDataManufacturerDataKey] as? Data
        let named = upper.contains("ZHIYUN") || upper.contains("MOLUS")
            || upper.contains("X100") || upper.range(of: #"^PL[A-Z]?[0-9]{3}"#, options: .regularExpression) != nil
        guard connected || named || manufacturer?.prefix(2) == Data([0x05, 0x09])
                || services.contains(Self.service) || services.contains(where: Self.meshServices.contains) else { return }
        let id = peripheral.identifier
        candidates[id] = peripheral
        let label = name.isEmpty ? "Nearby light · " + String(id.uuidString.suffix(4)) : name
        if let index = devices.firstIndex(where: { $0.id == id }) {
            if devices[index].name != label { devices[index] = LightDevice(id: id, name: label) }
        } else {
            devices.append(LightDevice(id: id, name: label))
            if devices.count == 1 { selectedID = id }
            status = "Choose your light and connect to read its settings."
        }
    }

    func connect() {
        guard central.state == .poweredOn, peer == nil, let id = selectedID,
              let device = candidates[id] else { return }
        stopScan()
        peer = device
        device.delegate = self
        isBusy = true
        status = "Connecting to the selected light…"
        armTimeout("Connection timed out. Close other light controllers and try again.", seconds: 12)
        central.connect(device)
    }

    func disconnect() { finish("Disconnected.") }

    private func finish(_ message: String) {
        timeout?.cancel()
        timeout = nil
        let old = peer
        peer = nil
        old?.delegate = nil
        if let old, central.state == .poweredOn, old.state != .disconnected { central.cancelPeripheralConnection(old) }
        writer = nil
        receiver = nil
        parser = LightReplyParser()
        target = nil
        active = nil
        queue = []
        reply = nil
        applying = false
        actualBrightness = nil
        actualTemperature = nil
        wantedBrightness = nil
        wantedTemperature = nil
        hasReading = false
        hasTemperature = false
        isConnected = false
        isBusy = false
        status = message
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peer === peripheral else { return }
        isConnected = true
        status = "Checking the light’s Bluetooth service…"
        armTimeout("The light did not finish Bluetooth discovery.")
        peripheral.discoverServices([Self.service])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard peer === peripheral else { return }
        finish(error?.localizedDescription ?? "Could not connect. Scan and try again.")
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard peer === peripheral, peripheral.state == .disconnected else { return }
        finish(applying ? "Connection lost before the requested change could be confirmed." : "The light disconnected. Scan to reconnect.")
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peer === peripheral else { return }
        guard error == nil, let service = peripheral.services?.first(where: { $0.uuid == Self.service }) else {
            finish("This device did not expose the supported ZHIYUN light service.")
            return
        }
        peripheral.discoverCharacteristics([Self.writeUUID, Self.notifyUUID], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peer === peripheral else { return }
        let chars = service.characteristics ?? []
        guard error == nil, let w = chars.first(where: { $0.uuid == Self.writeUUID && $0.properties.contains(.write) }),
              let n = chars.first(where: { $0.uuid == Self.notifyUUID && ($0.properties.contains(.notify) || $0.properties.contains(.indicate)) }) else {
            finish("This device does not expose the expected lighting controls.")
            return
        }
        writer = w
        receiver = n
        peripheral.setNotifyValue(true, for: n)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard peer === peripheral, characteristic === receiver else { return }
        guard error == nil, characteristic.isNotifying else { finish("Could not subscribe to the light’s replies."); return }
        guard active == nil, !hasReading else { return }
        status = "Reading model and current settings…"
        queue = [.read(.info), .read(.deviceID), .read(.brightness), .read(.temperature)]
        next()
    }

    func dimToTen() {
        guard canApply else { return }
        if let actualTemperature { kelvin = Double(actualTemperature) }
        intensity = 10
        apply()
    }

    func apply() {
        guard canApply, let baseline = actualBrightness else { return }
        queue = []
        wantedBrightness = nil
        wantedTemperature = nil
        if abs(intensity - baseline) > 0.001 {
            let desired = Int(intensity.rounded())
            wantedBrightness = desired
            queue += [.write(.brightness, desired), .read(.brightness)]
        }
        if let temperature = actualTemperature, Int(kelvin.rounded()) != temperature {
            let desired = Int(kelvin.rounded())
            wantedTemperature = desired
            queue += [.write(.temperature, desired), .read(.temperature)]
        }
        guard !queue.isEmpty else { status = "The controls already match the last reading."; return }
        applying = true
        isBusy = true
        status = "Applying changes and reading them back…"
        next()
    }

    private func next() {
        timeout?.cancel()
        guard !queue.isEmpty else { completed(); return }
        guard let peer, let writer else { finish("Connection lost."); return }
        let operation = queue.removeFirst()
        active = operation
        sequence &+= 1
        ack = false
        reply = nil
        let data: Data
        switch operation {
        case .read(let command):
            data = LightProtocol.query(command, sequence: sequence, deviceID: target ?? 0)
        case .write(let command, let value):
            guard let target, let packet = LightProtocol.set(command, value: value, sequence: sequence, deviceID: target) else {
                finish("The requested setting is outside the supported range.")
                return
            }
            data = packet
        }
        armTimeout(applying ? "The light did not confirm the requested change. Reconnect to read its settings." : "This light did not return compatible setting data.")
        peer.writeValue(data, for: writer, type: .withResponse)
    }

    private func armTimeout(_ message: String, seconds: Double = 4) {
        timeout?.cancel()
        let timer = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if !self.applying, case .read(.temperature) = self.active, self.ack, self.actualBrightness != nil {
                self.active = nil
                self.next()
            } else {
                self.finish(message)
            }
        }
        timeout = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: timer)
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peer === peripheral, characteristic === writer, active != nil else { return }
        if let error { finish("Bluetooth write failed. " + error.localizedDescription); return }
        ack = true
        advanceIfReady()
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peer === peripheral, characteristic === receiver else { return }
        if let error { finish("Could not read the light. " + error.localizedDescription); return }
        guard let data = characteristic.value else { return }
        for frame in parser.append(data) {
            guard case .read(let command) = active, frame.command == command, frame.sequence == sequence,
                  frame.targetID == nil || frame.targetID == target else { continue }
            reply = frame
            advanceIfReady()
        }
    }

    private func advanceIfReady() {
        guard ack, let operation = active else { return }
        if case .read = operation {
            guard let reply else { return }
            switch reply.value {
            case .model(let model):
                let id = model.uppercased().filter { $0.isLetter || $0.isNumber }
                guard ["PLX110", "X100RGB", "MOLUSX100RGB", "ZHIYUNMOLUSX100RGB"].contains(id) else {
                    finish("The selected light reports model “" + model + "”. This app requires an X100 RGB (PLX110).")
                    return
                }
            case .deviceID(let id): target = id
            case .brightness(let value):
                actualBrightness = value
                intensity = value
                if let goal = wantedBrightness, abs(Double(goal) - value) > 0.05 {
                    queue = []
                    wantedTemperature = nil
                }
            case .temperature(let value):
                actualTemperature = value
                kelvin = Double(value)
            }
        }
        active = nil
        next()
    }

    private func completed() {
        active = nil
        isBusy = false
        hasReading = actualBrightness != nil
        hasTemperature = actualTemperature != nil
        defer {
            applying = false
            wantedBrightness = nil
            wantedTemperature = nil
        }
        if applying {
            if let goal = wantedBrightness, let actual = actualBrightness, abs(Double(goal) - actual) > 0.05 {
                if let actualTemperature { kelvin = Double(actualTemperature) }
                status = "Requested \(goal)%. The light reports \(actual.formatted())%."
            } else if let goal = wantedTemperature, let actual = actualTemperature, goal != actual {
                status = "Requested \(goal) K. The light reports \(actual) K."
            } else {
                status = "Applied and confirmed by the light."
            }
        } else {
            status = hasTemperature ? "Current settings read from the light." : "Brightness read from the light. White temperature is unavailable."
        }
    }
}
