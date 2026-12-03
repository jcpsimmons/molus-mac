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
    @Published var hue = 0.0
    @Published var saturation = 0.0
    @Published var tint = 0.0
    @Published var red = 0.0
    @Published var green = 0.0
    @Published var blue = 0.0
    @Published private(set) var canRGB = false
    @Published private(set) var canColor = false
    @Published private(set) var canTint = false
    @Published private(set) var powerEnabled: Bool?
    @Published var panel: LightPanel = .white {
        didSet { if oldValue != panel { refreshPanel() } }
    }
    @Published var selectedEffect = LightEffect.defaultEffect
    @Published private(set) var isEffectRunning = false
    var effectReady: Bool { isConnected && hasReading && powerEnabled != false }
    var canApply: Bool {
        effectReady && !isBusy && !isEffectRunning && panel != .effects
            && (panel != .color || canColor) && (panel != .rgb || canRGB)
    }

    private static let service = CBUUID(string: "FEE9")
    private static let writeUUID = CBUUID(string: "D44BC439-ABFD-45A2-B575-925416129600")
    private static let notifyUUID = CBUUID(string: "D44BC439-ABFD-45A2-B575-925416129601")
    private static let meshServices = [CBUUID(string: "1827"), CBUUID(string: "1828")]

    private enum TaskKind {
        case initial, refresh, settings, dim, power(Bool), effectStart, effectFrame(Int), effectEnd(Double)
        var probing: Bool {
            switch self {
            case .initial, .refresh: return true
            default: return false
            }
        }
    }
    private enum EffectExit { case restore, dim, disconnect }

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
    private var queue: [LampOperation] = []
    private var active: LampOperation?
    private var ack = false
    private var reply: LightReply?
    private var unsent = Data()
    private var actual = LampSnapshot()
    private var change: LampChange?
    private var task: TaskKind?
    private var scheduledAdvance: DispatchWorkItem?
    private var effectTick: DispatchWorkItem?
    private var effectBaseline: Double?
    private var effectBegan = Date()
    private var effectExit: EffectExit?
    private var quitHandler: (() -> Void)?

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

    func disconnect() {
        if isEffectRunning { endEffect(.disconnect) }
        else { finish("Disconnected.") }
    }

    func restoreBeforeQuit(_ completion: @escaping () -> Void) {
        quitHandler = completion
        endEffect(.restore)
    }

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
        unsent = Data()
        scheduledAdvance?.cancel()
        scheduledAdvance = nil
        clearEffect()
        task = nil
        actual = LampSnapshot()
        change = nil
        canColor = false
        canRGB = false
        canTint = false
        powerEnabled = nil
        hasReading = false
        hasTemperature = false
        isConnected = false
        isBusy = false
        status = message
        finishQuitIfNeeded()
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
        finish(isEffectRunning ? "Connection lost. Reconnect to check the fixture’s brightness." : "The light disconnected. Reconnect to read its current settings.")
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
        guard task == nil, !hasReading else { return }
        var probes = probeCommands(for: panel)
        if panel == .white { probes += [.rgb, .hue, .saturation] }
        begin(.initial, [.read(.info), .read(.deviceID)] + probes.map(LampOperation.read),
              "Reading the light’s settings…")
    }

    private func probeCommands(for panel: LightPanel) -> [LightCommand] {
        switch panel {
        case .white: return [.brightness, .temperature, .tint, .power, .mode]
        case .color: return [.brightness, .hue, .saturation, .mode, .power]
        case .rgb: return [.brightness, .rgb, .mode, .power]
        case .effects: return [.brightness, .power]
        }
    }

    func refreshPanel() {
        guard isConnected, target != nil, task == nil, !isEffectRunning else { return }
        begin(.refresh, probeCommands(for: panel).map(LampOperation.read), "Reading current settings…")
    }

    func apply() {
        guard canApply, task == nil else { return }
        let color = LightRGB(red: Int(red.rounded()), green: Int(green.rounded()), blue: Int(blue.rounded()))
        let draft = LampDraft(brightness: intensity, temperature: kelvin, hue: hue, saturation: saturation, tint: tint, rgb: color)
        let plan = LampChange.settings(panel: panel, actual: actual, draft: draft)
        guard !plan.operations.isEmpty else { status = "The controls already match the last reading."; return }
        change = plan
        begin(.settings, plan.operations, "Applying changes and checking the fixture’s reply…")
    }

    func dimToTen() {
        guard isConnected, hasReading, powerEnabled != false else { return }
        if isEffectRunning { endEffect(.dim); return }
        guard task == nil else { return }
        let plan = LampChange.brightness(10, actual: actual)
        change = plan
        begin(.dim, plan.operations, "Setting brightness to 10%…")
    }

    func togglePower() {
        guard let current = powerEnabled, task == nil, !isEffectRunning else { return }
        begin(.power(!current), [.write(.power, current ? 0 : 1), .read(.power)],
              current ? "Putting the light in standby…" : "Waking the light…")
    }

    func startEffect() {
        guard effectReady, task == nil, !isEffectRunning else { return }
        isEffectRunning = true
        begin(.effectStart, [.read(.brightness)], "Reading the effect’s starting brightness…")
    }

    func stopEffect() { endEffect(.restore) }

    private func endEffect(_ action: EffectExit) {
        guard isEffectRunning else { finishQuitIfNeeded(); return }
        if effectExit != .disconnect || action == .disconnect { effectExit = action }
        effectTick?.cancel()
        effectTick = nil
        if task == nil { restoreEffect() }
    }

    private func restoreEffect() {
        guard let action = effectExit, let baseline = effectBaseline else { return }
        let desired = action == .dim ? 10.0 : baseline
        begin(.effectEnd(desired), [.preciseBrightness(desired), .read(.brightness)],
              action == .dim ? "Stopping the effect at 10%…" : "Restoring the starting brightness…")
    }

    private func scheduleEffectFrame() {
        guard isEffectRunning else { return }
        if effectExit != nil { restoreEffect(); return }
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.task == nil, let level = self.effectBaseline else { return }
            let next = self.selectedEffect.brightness(at: Date().timeIntervalSince(self.effectBegan), ceiling: Int(level))
            if let current = self.actual.brightness, abs(current - Double(next)) < 0.05 {
                self.scheduleEffectFrame()
            } else {
                self.begin(.effectFrame(next), [.write(.brightness, next), .read(.brightness)], self.selectedEffect.rawValue + " is running.")
            }
        }
        effectTick = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: item)
    }

    private func clearEffect() {
        effectTick?.cancel()
        effectTick = nil
        effectExit = nil
        effectBaseline = nil
        isEffectRunning = false
    }

    private func finishQuitIfNeeded() {
        guard let callback = quitHandler else { return }
        quitHandler = nil
        DispatchQueue.main.async(execute: callback)
    }

    private func begin(_ kind: TaskKind, _ operations: [LampOperation], _ message: String) {
        task = kind
        queue = operations
        if case .effectFrame = kind { isBusy = false } else { isBusy = true }
        status = message
        next()
    }

    private func next() {
        timeout?.cancel()
        guard let task else { return }
        guard !queue.isEmpty else { completed(task); return }
        guard let peer, let writer else { finish("Connection lost."); return }
        let operation = queue.removeFirst()
        active = operation
        sequence &+= 1
        ack = false
        reply = nil
        let data: Data?
        if case .read(let command) = operation {
            data = LightProtocol.query(command, sequence: sequence, deviceID: target ?? 0)
        } else if let target {
            switch operation {
            case .write(let command, let value):
                data = LightProtocol.set(command, value: value, sequence: sequence, deviceID: target)
            case .preciseBrightness(let value):
                data = LightProtocol.setBrightness(value, sequence: sequence, deviceID: target)
            case .mode(let mode, let brightness):
                data = LightProtocol.setMode(mode, brightness: brightness, sequence: sequence, deviceID: target)
            case .rgb(let value):
                data = LightProtocol.setRGB(value, sequence: sequence, deviceID: target)
            case .read: return
            }
        } else { data = nil }
        guard let data else { finish("The requested setting is outside the supported range."); return }
        let optional = task.probing && isOptional(operation.command)
        armTimeout("The light did not confirm the request. Reconnect to read its current settings.", seconds: optional ? 1.8 : 4)
        unsent = data
        writeNextChunk(to: peer, characteristic: writer)
    }

    private func writeNextChunk(to peripheral: CBPeripheral, characteristic: CBCharacteristic) {
        let withResponse = peripheral.maximumWriteValueLength(for: .withResponse)
        let singlePacket = peripheral.maximumWriteValueLength(for: .withoutResponse)
        let limit = singlePacket > 0 ? min(withResponse, singlePacket) : withResponse
        guard limit > 0 else { finish("The light did not report a usable Bluetooth packet size."); return }
        let count = min(unsent.count, limit)
        let chunk = Data(unsent.prefix(count))
        unsent.removeFirst(count)
        peripheral.writeValue(chunk, for: characteristic, type: .withResponse)
    }

    private func isOptional(_ command: LightCommand) -> Bool {
        switch command {
        case .temperature, .hue, .saturation, .rgb, .mode, .tint, .power: return true
        default: return false
        }
    }

    private func forget(_ command: LightCommand) {
        switch command {
        case .temperature: actual.temperature = nil
        case .hue: actual.hue = nil
        case .rgb: actual.rgb = nil
        case .saturation: actual.saturation = nil
        case .mode: actual.mode = nil
        case .tint: actual.tint = nil
        case .power: actual.power = nil
        default: break
        }
    }

    private func armTimeout(_ message: String, seconds: Double = 6) {
        timeout?.cancel()
        let timer = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if self.task?.probing == true, self.ack, case .read(let command) = self.active, self.isOptional(command) {
                self.forget(command)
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
        if !unsent.isEmpty {
            writeNextChunk(to: peripheral, characteristic: characteristic)
            return
        }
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
        var delay = 0.13
        if case .read = operation {
            guard let reply, record(reply.value) else { return }
            delay = 0.025
        }
        if case .mode(let mode, _) = operation { actual.lastRequestedMode = mode }
        timeout?.cancel()
        active = nil
        let work = DispatchWorkItem { [weak self] in self?.next() }
        scheduledAdvance = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func record(_ value: LightValue) -> Bool {
        switch value {
        case .model(let name):
            let id = name.uppercased().filter { $0.isLetter || $0.isNumber }
            guard ["PLX110", "X100RGB", "MOLUSX100RGB", "ZHIYUNMOLUSX100RGB"].contains(id) else {
                finish("The selected light reports model “" + name + "”. This app requires an X100 RGB (PLX110).")
                return false
            }
        case .deviceID(let id): target = id
        case .brightness(let value): actual.brightness = value
        case .temperature(let value): actual.temperature = value
        case .tint(let value): actual.tint = value
        case .hue(let value): actual.hue = value
        case .rgb(let value): actual.rgb = value
        case .saturation(let value): actual.saturation = value
        case .mode(let value, _): actual.mode = value
        case .power(let value): actual.power = value
        }
        return true
    }

    private func showReadings() {
        if let value = actual.brightness { intensity = value }
        if let value = actual.temperature { kelvin = Double(value) }
        if let value = actual.hue { hue = value }
        if let value = actual.saturation { saturation = value }
        if let value = actual.tint { tint = Double(value) }
        if let color = actual.rgb {
            red = Double(color.red)
            green = Double(color.green)
            blue = Double(color.blue)
        }
        hasReading = actual.brightness != nil
        hasTemperature = actual.temperature != nil
        canColor = actual.hue != nil && actual.saturation != nil
        canRGB = actual.rgb != nil
        canTint = actual.tint != nil
        powerEnabled = actual.power
    }

    private func completed(_ completedTask: TaskKind) {
        active = nil
        task = nil
        isBusy = false
        showReadings()
        switch completedTask {
        case .initial, .refresh:
            if panel == .color && !canColor { status = "The light did not report hue and saturation." }
            else if panel == .rgb && !canRGB { status = "This firmware did not return compatible RGB channels. Try the HSI tab." }
            else { status = "Current settings read from the light." }
        case .settings, .dim:
            let confirmed = change?.matches(actual) == true
            let selectedMode = change?.operations.contains { if case .mode = $0 { return true }; return false } == true
            change = nil
            if !confirmed { status = "The fixture reported different settings. Its readings are shown." }
            else if selectedMode && actual.mode == nil { status = "Channel values confirmed. This fixture did not report its active mode." }
            else { status = "Applied and confirmed by the light." }
        case .power(let expected):
            status = actual.power == expected ? (expected ? "The light is awake." : "Standby confirmed.") : "The light reported a different power state."
            if expected && actual.power == true { refreshPanel() }
        case .effectStart:
            guard let baseline = actual.brightness else { clearEffect(); finishQuitIfNeeded(); return }
            effectBaseline = baseline
            effectBegan = Date()
            status = selectedEffect.rawValue + " is running."
            scheduleEffectFrame()
        case .effectFrame(let expected):
            if let value = actual.brightness, abs(value - Double(expected)) < 0.05 {
                scheduleEffectFrame()
            } else {
                if effectExit == nil { effectExit = .restore }
                restoreEffect()
            }
        case .effectEnd(let expected):
            let action = effectExit
            let confirmed = actual.brightness.map { abs($0 - expected) < 0.05 } ?? false
            clearEffect()
            status = confirmed ? "Effect stopped at " + expected.formatted() + "%." : "Effect stopped. The light reported a different brightness."
            if action == .disconnect { finish(status + " Disconnected.") }
            else { finishQuitIfNeeded() }
        }
    }
}
