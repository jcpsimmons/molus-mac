import AppKit
import Combine
import CoreBluetooth
import Foundation
import os

struct LightDevice: Identifiable, Equatable {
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
    @Published private(set) var isSyncing = false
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
    @Published private(set) var isSoftwareStandby = false
    @Published private(set) var activeMode: LightMode?
    @Published private(set) var powerSource: PowerSource?
    @Published private(set) var firmwareVersion: String?
    @Published private(set) var standbyCountdownRemaining: TimeInterval?
    @Published var panel: LightPanel = .white {
        didSet {
            if oldValue != panel && !suppressPanelRefresh {
                refreshPanel()
            }
        }
    }
    @Published var selectedEffect = LightEffect.defaultEffect
    @Published var effectSpeed: Double = 1.0 {
        didSet {
            if isEffectRunning && task == nil && effectExit == nil {
                effectTick?.cancel()
                effectTick = nil
                scheduleEffectFrame(immediate: true)
            }
        }
    }
    @Published private(set) var isEffectRunning = false
    @Published private(set) var liveEffectFrame: EffectFrame?

    let preferences: StandbyPreferences
    let presets: PresetStore

    var isInStandby: Bool {
        if let powerEnabled { return !powerEnabled }
        return isSoftwareStandby
    }

    var canStandby: Bool {
        isConnected && hasReading
    }

    var usesHardwareStandby: Bool {
        powerEnabled != nil
    }

    var connectedDeviceName: String? {
        guard let id = peer?.identifier ?? selectedID else { return nil }
        return devices.first(where: { $0.id == id })?.name
    }

    var effectReady: Bool { isConnected && hasReading && !isInStandby }

    func canRunEffect(_ effect: LightEffect) -> Bool {
        guard effectReady else { return false }
        switch effect.requiredMode {
        case .none: return true
        case .cct: return hasTemperature
        case .rgb: return canRGB
        case .hsi: return canColor
        }
    }

    var canApply: Bool {
        effectReady && !isBusy && !isEffectRunning && panel != .effects
            && (panel != .color || canColor) && (panel != .rgb || canRGB)
    }

    var hasUnappliedChanges: Bool {
        guard canApply else { return false }
        let color = LightRGB(red: Int(red.rounded()), green: Int(green.rounded()), blue: Int(blue.rounded()))
        let draft = LampDraft(brightness: intensity, temperature: kelvin, hue: hue, saturation: saturation, tint: tint, rgb: color)
        return !LampChange.settings(panel: panel, actual: actual, draft: draft).operations.isEmpty
    }

    var liveSummary: String {
        guard isConnected else { return "Disconnected" }
        guard hasReading else { return "Reading fixture…" }
        if isInStandby {
            let saved = Int((actual.brightness ?? preStandbyBrightness ?? intensity).rounded())
            return "Standby · \(saved)% saved"
        }
        let pct = "\(Int((actual.brightness ?? intensity).rounded()))%"
        switch activeMode ?? inferredMode {
        case .cct:
            let k = (actual.temperature ?? Int(kelvin.rounded())).formatted(.number) + " K"
            return "White · \(k) · \(pct)"
        case .rgb:
            let hex = (actual.rgb ?? LightRGB(red: Int(red.rounded()), green: Int(green.rounded()), blue: Int(blue.rounded()))).hexString
            return "RGB · \(hex) · \(pct)"
        case .hsi:
            let h = Int((actual.hue ?? hue).rounded())
            let s = Int((actual.saturation ?? saturation).rounded())
            return "HSI · \(h)° \(s)% · \(pct)"
        }
    }

    private var inferredMode: LightMode {
        switch panel {
        case .white, .effects: return .cct
        case .color: return .hsi
        case .rgb: return .rgb
        }
    }

    func matchesPreset(_ preset: LightPreset) -> Bool {
        guard isConnected, hasReading, !isInStandby else { return false }
        let actualBrightness = actual.brightness ?? intensity
        guard abs(actualBrightness - preset.payload.brightness) <= 1.0 else { return false }
        switch preset.payload {
        case .white(let k, let t, _):
            let modeOK = activeMode == nil || activeMode == .cct
            let tintOK = actual.tint == nil || actual.tint == t
            return modeOK && actual.temperature == k && tintOK
        case .rgb(let rgb, _):
            let modeOK = activeMode == nil || activeMode == .rgb
            return modeOK && actual.rgb == rgb
        case .hsi(let h, let s, _):
            let modeOK = activeMode == nil || activeMode == .hsi
            guard let ah = actual.hue, let aSat = actual.saturation else { return false }
            let d = abs(ah - h).truncatingRemainder(dividingBy: 360)
            return modeOK && min(d, 360 - d) <= 1.5 && abs(aSat - s) <= 1.5
        }
    }

    func currentPayloadForPreset() -> PresetPayload {
        switch panel {
        case .white, .effects:
            let k = Int((kelvin / 100).rounded()) * 100
            return .white(kelvin: min(10000, max(2500, k)),
                          tint: canTint ? Int(tint.rounded()) : 0,
                          brightness: intensity.rounded())
        case .rgb:
            return .rgb(LightRGB(red: Int(red.rounded()), green: Int(green.rounded()), blue: Int(blue.rounded())),
                        brightness: intensity.rounded())
        case .color:
            return .hsi(hue: hue.rounded(), saturation: saturation.rounded(), brightness: intensity.rounded())
        }
    }

    private static let log = Logger(subsystem: "io.github.jcpsimmons.molus-mac", category: "bluetooth")
    private static let service = CBUUID(string: "FEE9")
    private static let writeUUID = CBUUID(string: "D44BC439-ABFD-45A2-B575-925416129600")
    private static let notifyUUID = CBUUID(string: "D44BC439-ABFD-45A2-B575-925416129601")
    private static let meshServices = [CBUUID(string: "1827"), CBUUID(string: "1828")]

    private enum TaskKind {
        case initial, refresh, keepalive, settings, dim, preset(String)
        case power(Bool), softwareStandby(Bool)
        case effectStart, effectFrame(EffectFrame), effectEnd(Double)

        var probing: Bool {
            switch self {
            case .initial, .refresh, .effectStart: return true
            default: return false
            }
        }
    }

    private struct EffectBaseline {
        let brightness: Double
        let mode: LightMode?
        let temperature: Int?
        let tint: Int?
        let rgb: LightRGB?
        let hue: Double?
        let saturation: Double?
    }

    private enum EffectExit { case restore, dim, disconnect, standby }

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
    private var effectBaseline: EffectBaseline?
    private var effectBegan = Date()
    private var effectExit: EffectExit?
    private var effectAppliedMode: LightMode?
    private var lastEffectFrame: EffectFrame?
    private var effectMutatedColorOrMode = false
    private var quitHandler: (() -> Void)?
    private var userDisconnected = false
    private var suppressPanelRefresh = false
    private var preStandbyBrightness: Double?
    private var standbyTriggeredBySleep = false
    private var autoStandbyDeadline: Date?
    private var autoStandbyTimer: Timer?
    private var autoApplyWork: DispatchWorkItem?
    private var pendingAutoApply = false
    private var effectDebounceWork: DispatchWorkItem?
    private var pendingEffectStart: LightEffect?
    private var pendingPreset: LightPreset?
    private var pendingStandbyReason: String?
    private var pendingWake = false
    private var pendingBrightness: Int?
    private var pendingRefresh = false
    private var pendingWakeAfterReconnect = false
    private var keepaliveTimer: Timer?
    private var reconnectWork: DispatchWorkItem?
    private var reconnectAttempt = 0
    private var reconnectTargetID: UUID?
    private var reconnectTargetName: String?
    private var operationRetries = 0
    private var consecutiveFailures = 0
    private var activityToken: NSObjectProtocol?
    private var cancellables: Set<AnyCancellable> = []

    init(preferences: StandbyPreferences = StandbyPreferences(),
         presets: PresetStore = PresetStore(),
         startBluetooth: Bool = true) {
        self.preferences = preferences
        self.presets = presets
        super.init()
        observeSystemPowerEvents()
        observePreferences()
        if startBluetooth {
            central = CBCentralManager(delegate: self, queue: .main)
        }
    }

    deinit {
        autoStandbyTimer?.invalidate()
        stopKeepaliveTimer()
        reconnectWork?.cancel()
        endConnectionActivity()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        DistributedNotificationCenter.default().removeObserver(self)
    }

    private func observePreferences() {
        preferences.$autoStandby
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.resetAutoStandbyTimer() }
            .store(in: &cancellables)
    }

    private func observeSystemPowerEvents() {
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(handleSystemSleepOrLock),
                       name: NSWorkspace.willSleepNotification, object: nil)
        ws.addObserver(self, selector: #selector(handleSystemWakeOrUnlock),
                       name: NSWorkspace.didWakeNotification, object: nil)

        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(handleSystemSleepOrLock),
                        name: Notification.Name("com.apple.screenIsLocked"), object: nil)
        dnc.addObserver(self, selector: #selector(handleSystemWakeOrUnlock),
                        name: Notification.Name("com.apple.screenIsUnlocked"), object: nil)
    }

    @objc private func handleSystemSleepOrLock() {
        guard preferences.standbyOnSleep, isConnected, hasReading, !isInStandby else { return }
        standbyTriggeredBySleep = true
        enterStandby(reason: "Auto-standby on Mac sleep/lock…")
    }

    @objc private func handleSystemWakeOrUnlock() {
        if preferences.standbyOnSleep && preferences.wakeOnUnlock && standbyTriggeredBySleep && isConnected && isInStandby {
            standbyTriggeredBySleep = false
            wakeFromStandby()
            return
        }
        if !isConnected && !userDisconnected && preferences.autoConnect && central?.state == .poweredOn && peer == nil,
           let lastID = preferences.lastDeviceID ?? selectedID {
            if preferences.standbyOnSleep && preferences.wakeOnUnlock && standbyTriggeredBySleep {
                pendingWakeAfterReconnect = true
                standbyTriggeredBySleep = false
            }
            reconnectAttempt = 0
            let name = devices.first(where: { $0.id == lastID })?.name ?? "light"
            attemptReconnect(id: lastID, name: name)
        } else {
            standbyTriggeredBySleep = false
        }
    }

    /// Debounces any parameter change (slider drag, quick pill, hex, color picker) and sends it straight to the light.
    func scheduleAutoApply() {
        guard isConnected, hasReading, !isInStandby, !isEffectRunning, panel != .effects else { return }
        if panel == .color && !canColor { return }
        if panel == .rgb && !canRGB { return }
        autoApplyWork?.cancel()
        pendingAutoApply = true
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.autoApplyWork = nil
            self.flushAutoApplyIfReady()
        }
        autoApplyWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16, execute: work)
    }

    private func flushAutoApplyIfReady() {
        guard pendingAutoApply else { return }
        guard isConnected, hasReading, !isInStandby, !isEffectRunning, panel != .effects else {
            pendingAutoApply = false
            return
        }
        guard task == nil else { return }
        pendingAutoApply = false
        let color = LightRGB(red: Int(red.rounded()), green: Int(green.rounded()), blue: Int(blue.rounded()))
        let draft = LampDraft(brightness: intensity, temperature: kelvin, hue: hue, saturation: saturation, tint: tint, rgb: color)
        let plan = LampChange.settings(panel: panel, actual: actual, draft: draft)
        guard !plan.operations.isEmpty else {
            isSyncing = false
            return
        }
        change = plan
        begin(.settings, plan.operations, "Syncing to light…")
    }

    /// Debounced 1-click effect trigger: clicking a card starts or hot-swaps; clicking the active running card stops it.
    func triggerEffectCard(_ effect: LightEffect) {
        guard canRunEffect(effect) else { return }
        effectDebounceWork?.cancel()
        if isEffectRunning && selectedEffect == effect {
            stopEffect()
            return
        }
        selectedEffect = effect
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.effectDebounceWork = nil
            self.startEffect(effect)
        }
        effectDebounceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.10, execute: work)
    }

    func resetAutoStandbyTimer() {
        autoStandbyTimer?.invalidate()
        autoStandbyTimer = nil
        guard isConnected, hasReading, !isInStandby, let seconds = preferences.autoStandby.seconds else {
            autoStandbyDeadline = nil
            standbyCountdownRemaining = nil
            return
        }
        let deadline = Date().addingTimeInterval(seconds)
        autoStandbyDeadline = deadline
        standbyCountdownRemaining = seconds
        autoStandbyTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            guard self.isConnected, self.hasReading, !self.isInStandby,
                  let deadline = self.autoStandbyDeadline else {
                self.resetAutoStandbyTimer()
                return
            }
            let remaining = deadline.timeIntervalSinceNow
            if remaining <= 0 {
                self.autoStandbyTimer?.invalidate()
                self.autoStandbyTimer = nil
                self.autoStandbyDeadline = nil
                self.standbyCountdownRemaining = nil
                self.enterStandby(reason: "Auto-standby timer elapsed…")
            } else {
                self.standbyCountdownRemaining = remaining
            }
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            scan()
            return
        }
        let reason: String
        switch central.state {
        case .unauthorized: reason = "Allow Studio Lights in System Settings › Privacy & Security › Bluetooth."
        case .poweredOff: reason = "Turn on Bluetooth in System Settings, then scan again."
        case .unsupported: reason = "This Mac does not report Bluetooth Low Energy support."
        default: reason = "Waiting for the Mac’s Bluetooth adapter…"
        }
        stopScan()
        cancelReconnect()
        finish(reason)
        devices.removeAll()
        candidates.removeAll()
        selectedID = nil
    }

    func scan() {
        guard let central, central.state == .poweredOn, peer == nil, !isScanning else { return }
        cancelReconnect()
        userDisconnected = false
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
            if self.peer == nil {
                self.status = self.devices.isEmpty
                    ? "No light found. Keep it on and nearby, close ZY Vega if connected, then scan again."
                    : "Choose your light and connect to read its settings."
            }
        }
        scanTimeout = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: timer)
    }

    private func stopScan() {
        scanTimeout?.cancel()
        scanTimeout = nil
        if isScanning && central?.state == .poweredOn { central.stopScan() }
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
            || upper.contains("X100") || upper.contains("X110")
            || upper.range(of: #"^PL[A-Z]?[0-9]{3}"#, options: .regularExpression) != nil
        guard connected || named || manufacturer?.prefix(2) == Data([0x05, 0x09])
                || services.contains(Self.service) || services.contains(where: Self.meshServices.contains) else { return }
        let id = peripheral.identifier
        candidates[id] = peripheral
        let label = name.isEmpty ? "Nearby light · " + String(id.uuidString.suffix(4)) : name
        if let index = devices.firstIndex(where: { $0.id == id }) {
            if devices[index].name != label { devices[index] = LightDevice(id: id, name: label) }
        } else {
            devices.append(LightDevice(id: id, name: label))
            if devices.count == 1 || preferences.lastDeviceID == id {
                selectedID = id
            }
            status = "Choose your light and connect to read its settings."
            if preferences.autoConnect && !userDisconnected && peer == nil && !isBusy {
                let isRemembered = preferences.lastDeviceID == id
                let isOnlyNamed = preferences.lastDeviceID == nil && named && devices.count == 1
                if isRemembered || isOnlyNamed {
                    selectedID = id
                    connect()
                }
            }
        }
    }

    func connect() {
        guard let central, central.state == .poweredOn, peer == nil, let id = selectedID,
              let device = candidates[id] else { return }
        cancelReconnect()
        userDisconnected = false
        stopScan()
        peer = device
        device.delegate = self
        isBusy = true
        status = "Connecting to \(devices.first(where: { $0.id == id })?.name ?? "light")…"
        armTimeout("Connection timed out. Close other light controllers and try again.", seconds: 12)
        central.connect(device)
    }

    func disconnect() {
        userDisconnected = true
        cancelReconnect()
        if isEffectRunning { endEffect(.disconnect) }
        else { finish("Disconnected.") }
    }

    func prepareForQuit(_ completion: @escaping () -> Void) {
        if preferences.standbyOnQuit && isConnected && hasReading && !isInStandby {
            quitHandler = completion
            enterStandby(reason: "Putting light in standby before quit…")
            return
        }
        if isEffectRunning {
            quitHandler = completion
            endEffect(.restore)
            return
        }
        completion()
    }

    func applyPreviewState(deviceName: String, connected: Bool, standby: Bool, panel: LightPanel,
                           brightness: Double, kelvin: Int, tint: Int, hue: Double, saturation: Double,
                           rgb: LightRGB, firmware: String?, powerSource: PowerSource?, status: String) {
        let id = UUID()
        self.devices = [LightDevice(id: id, name: deviceName)]
        self.selectedID = id
        self.isConnected = connected
        self.hasReading = connected
        self.hasTemperature = connected
        self.canColor = connected
        self.canRGB = connected
        self.canTint = connected
        self.powerEnabled = connected ? !standby : nil
        self.intensity = brightness
        self.kelvin = Double(kelvin)
        self.tint = Double(tint)
        self.hue = hue
        self.saturation = saturation
        self.red = Double(rgb.red)
        self.green = Double(rgb.green)
        self.blue = Double(rgb.blue)
        self.firmwareVersion = firmware
        self.powerSource = powerSource
        self.status = status
        let mode: LightMode = panel == .rgb ? .rgb : (panel == .color ? .hsi : .cct)
        self.activeMode = connected ? mode : nil
        self.actual = LampSnapshot(
            brightness: connected ? brightness : nil,
            temperature: connected ? kelvin : nil,
            hue: connected ? hue : nil,
            saturation: connected ? saturation : nil,
            tint: connected ? tint : nil,
            mode: connected ? mode : nil,
            modeUsesDeviceQuery: true,
            power: connected ? !standby : nil,
            battery: powerSource,
            firmware: firmware,
            rgb: connected ? rgb : nil
        )
        suppressPanelRefresh = true
        self.panel = panel
        suppressPanelRefresh = false
    }

    private func beginConnectionActivity() {
        guard activityToken == nil else { return }
        activityToken = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
            reason: "Maintain Bluetooth connection to MOLUS light"
        )
    }

    private func endConnectionActivity() {
        guard let token = activityToken else { return }
        ProcessInfo.processInfo.endActivity(token)
        activityToken = nil
    }

    private func startKeepaliveTimer() {
        stopKeepaliveTimer()
        keepaliveTimer = Timer.scheduledTimer(withTimeInterval: ConnectionPolicy.keepaliveInterval, repeats: true) { [weak self] _ in
            guard let self else { return }
            guard self.isConnected, self.hasReading, self.target != nil, self.task == nil,
                  !self.isEffectRunning, !self.pendingAutoApply, self.autoApplyWork == nil else { return }
            let cmd = ConnectionPolicy.keepaliveCommand(supportsBattery: self.actual.battery != nil)
            self.begin(.keepalive, [.read(cmd)], self.status)
        }
    }

    private func stopKeepaliveTimer() {
        keepaliveTimer?.invalidate()
        keepaliveTimer = nil
    }

    private func cancelReconnect() {
        reconnectWork?.cancel()
        reconnectWork = nil
        reconnectAttempt = 0
        reconnectTargetID = nil
        reconnectTargetName = nil
        pendingWakeAfterReconnect = false
    }

    private func handleUnexpectedDisconnect(reason: String) {
        let droppedPeer = peer
        let droppedID = peer?.identifier ?? reconnectTargetID ?? selectedID
        let droppedName = connectedDeviceName ?? reconnectTargetName ?? peer?.name ?? "light"
        let canReconnect = !userDisconnected && preferences.autoConnect && central?.state == .poweredOn
        Self.log.warning("Unexpected disconnect (\(reason, privacy: .public)); willReconnect=\(canReconnect)")
        finish(reason)
        if let droppedID {
            if let droppedPeer { candidates[droppedID] = droppedPeer }
            selectedID = droppedID
        }
        if canReconnect, let droppedID {
            scheduleReconnect(for: droppedID, name: droppedName)
        }
    }

    private func scheduleReconnect(for id: UUID, name: String) {
        reconnectWork?.cancel()
        guard let delay = ConnectionPolicy.reconnectDelay(forAttempt: reconnectAttempt) else {
            cancelReconnect()
            status = "The light disconnected. Turn it on and click Connect or Scan."
            return
        }
        reconnectTargetID = id
        reconnectTargetName = name
        reconnectAttempt += 1
        status = "Connection lost — reconnecting (\(reconnectAttempt)/\(ConnectionPolicy.reconnectDelays.count))…"
        let work = DispatchWorkItem { [weak self] in
            self?.attemptReconnect(id: id, name: name)
        }
        reconnectWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func attemptReconnect(id: UUID, name: String) {
        reconnectWork = nil
        guard let central, central.state == .poweredOn, peer == nil, !userDisconnected, preferences.autoConnect else { return }
        let device = central.retrieveConnectedPeripherals(withServices: [Self.service] + Self.meshServices).first(where: { $0.identifier == id })
            ?? central.retrievePeripherals(withIdentifiers: [id]).first
            ?? candidates[id]
        guard let device else {
            scan()
            return
        }
        candidates[id] = device
        selectedID = id
        if !devices.contains(where: { $0.id == id }) {
            devices.append(LightDevice(id: id, name: name))
        }
        stopScan()
        peer = device
        device.delegate = self
        isBusy = true
        status = "Reconnecting to \(name)…"
        armTimeout("Reconnect timed out.", seconds: 10)
        central.connect(device)
    }

    private func drainPendingUserActions() {
        guard isConnected, hasReading, task == nil, !isEffectRunning else { return }
        if let reason = pendingStandbyReason {
            pendingStandbyReason = nil
            enterStandby(reason: reason)
        } else if pendingWake {
            pendingWake = false
            wakeFromStandby()
        } else if let preset = pendingPreset {
            pendingPreset = nil
            applyPreset(preset)
        } else if let effect = pendingEffectStart {
            pendingEffectStart = nil
            startEffect(effect)
        } else if let percent = pendingBrightness {
            pendingBrightness = nil
            setBrightnessImmediate(percent)
        } else if pendingAutoApply && autoApplyWork == nil {
            flushAutoApplyIfReady()
        } else if pendingRefresh {
            pendingRefresh = false
            refreshPanel()
        }
    }

    private func finish(_ message: String) {
        timeout?.cancel()
        timeout = nil
        autoApplyWork?.cancel()
        autoApplyWork = nil
        pendingAutoApply = false
        effectDebounceWork?.cancel()
        effectDebounceWork = nil
        pendingEffectStart = nil
        pendingPreset = nil
        pendingStandbyReason = nil
        pendingWake = false
        pendingBrightness = nil
        pendingRefresh = false
        operationRetries = 0
        consecutiveFailures = 0
        stopKeepaliveTimer()
        endConnectionActivity()
        autoStandbyTimer?.invalidate()
        autoStandbyTimer = nil
        autoStandbyDeadline = nil
        standbyCountdownRemaining = nil
        let old = peer
        peer = nil
        old?.delegate = nil
        if let old, central?.state == .poweredOn, old.state != .disconnected {
            central.cancelPeripheralConnection(old)
        }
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
        isSoftwareStandby = false
        preStandbyBrightness = nil
        activeMode = nil
        powerSource = nil
        firmwareVersion = nil
        hasReading = false
        hasTemperature = false
        isConnected = false
        isBusy = false
        isSyncing = false
        status = message
        finishQuitIfNeeded()
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peer === peripheral else { return }
        preferences.lastDeviceID = peripheral.identifier
        beginConnectionActivity()
        isConnected = true
        status = "Checking the light’s Bluetooth service…"
        armTimeout("The light did not finish Bluetooth discovery.")
        peripheral.discoverServices([Self.service])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard peer === peripheral else { return }
        Self.log.warning("Failed to connect: \(error?.localizedDescription ?? "none", privacy: .public)")
        if reconnectTargetID != nil && !userDisconnected && preferences.autoConnect {
            handleUnexpectedDisconnect(reason: error?.localizedDescription ?? "Reconnect failed.")
        } else {
            finish(error?.localizedDescription ?? "Could not connect. Scan and try again.")
        }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard peer === peripheral, peripheral.state == .disconnected else { return }
        Self.log.warning("Peripheral disconnected: \(error?.localizedDescription ?? "none", privacy: .public)")
        if !userDisconnected && preferences.autoConnect && central.state == .poweredOn {
            handleUnexpectedDisconnect(reason: isEffectRunning ? "Connection lost — reconnecting…" : "The light disconnected — reconnecting…")
        } else {
            finish(isEffectRunning ? "Connection lost. Reconnect to check the fixture’s brightness." : "The light disconnected. Reconnect to read its current settings.")
        }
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
        let initialReads: [LightCommand] = [
            .info, .deviceID, .firmware, .battery,
            .power, .deviceMode, .brightness, .temperature, .tint,
            .rgb, .hue, .saturation
        ]
        begin(.initial, initialReads.map(LampOperation.read), "Reading the light’s settings…")
    }

    private func probeCommands(for panel: LightPanel) -> [LightCommand] {
        switch panel {
        case .white: return [.brightness, .temperature, .tint, .power, .deviceMode, .battery]
        case .color: return [.brightness, .hue, .saturation, .deviceMode, .power]
        case .rgb: return [.brightness, .rgb, .deviceMode, .power]
        case .effects: return [.brightness, .power]
        }
    }

    func refreshPanel() {
        guard isConnected, target != nil, !isEffectRunning else { return }
        if case .keepalive = task {
            pendingRefresh = true
            return
        }
        guard task == nil else { return }
        begin(.refresh, probeCommands(for: panel).map(LampOperation.read), "Reading current settings…")
    }

    func apply() {
        guard canApply, task == nil else { return }
        autoApplyWork?.cancel()
        autoApplyWork = nil
        pendingAutoApply = false
        let color = LightRGB(red: Int(red.rounded()), green: Int(green.rounded()), blue: Int(blue.rounded()))
        let draft = LampDraft(brightness: intensity, temperature: kelvin, hue: hue, saturation: saturation, tint: tint, rgb: color)
        let plan = LampChange.settings(panel: panel, actual: actual, draft: draft)
        guard !plan.operations.isEmpty else { status = "Synced."; return }
        change = plan
        begin(.settings, plan.operations, "Syncing to light…")
    }

    func setBrightnessImmediate(_ percent: Int) {
        guard isConnected, hasReading, !isInStandby else { return }
        if isEffectRunning {
            if percent == 10 { endEffect(.dim); return }
            return
        }
        let clamped = min(100, max(0, percent))
        if case .keepalive = task {
            pendingBrightness = clamped
            return
        }
        guard task == nil else { return }
        let plan = LampChange.brightness(clamped, actual: actual)
        guard !plan.operations.isEmpty else { return }
        change = plan
        begin(.dim, plan.operations, "Setting brightness to \(clamped)%…")
    }

    func dimToTen() {
        setBrightnessImmediate(10)
    }

    func applyPreset(_ preset: LightPreset) {
        guard isConnected, hasReading, !isBusy, !isEffectRunning else { return }
        autoApplyWork?.cancel()
        autoApplyWork = nil
        pendingAutoApply = false
        pendingEffectStart = nil
        standbyTriggeredBySleep = false
        if task != nil {
            pendingPreset = preset
            return
        }
        pendingPreset = nil

        var ops: [LampOperation] = []
        var needsWake = false
        if isInStandby {
            if powerEnabled == false {
                ops.append(.write(.power, 1))
                needsWake = true
            }
            isSoftwareStandby = false
        }

        let targetPanel = preset.payload.panel
        suppressPanelRefresh = true
        panel = targetPanel
        suppressPanelRefresh = false

        intensity = preset.payload.brightness
        var draftTint = tint
        var draftKelvin = kelvin
        var draftHue = hue
        var draftSat = saturation
        var draftRGB = LightRGB(red: Int(red.rounded()), green: Int(green.rounded()), blue: Int(blue.rounded()))

        switch preset.payload {
        case .white(let k, let t, _):
            kelvin = Double(k)
            draftKelvin = Double(k)
            if canTint {
                tint = Double(t)
                draftTint = Double(t)
            }
        case .rgb(let rgb, _):
            guard canRGB else {
                status = "RGB channels aren’t available on this fixture."
                return
            }
            red = Double(rgb.red)
            green = Double(rgb.green)
            blue = Double(rgb.blue)
            draftRGB = rgb
        case .hsi(let h, let s, _):
            guard canColor else {
                status = "HSI controls aren’t available on this fixture."
                return
            }
            hue = h
            saturation = s
            draftHue = h
            draftSat = s
        }

        let draft = LampDraft(brightness: intensity, temperature: draftKelvin,
                              hue: draftHue, saturation: draftSat, tint: draftTint, rgb: draftRGB)
        let plan = LampChange.settings(panel: targetPanel, actual: actual, draft: draft)
        ops.append(contentsOf: plan.operations)
        if needsWake { ops.append(.read(.power)) }

        guard !ops.isEmpty else {
            status = "Preset “\(preset.name)” is already active."
            return
        }
        change = plan
        begin(.preset(preset.name), ops, "Applying “\(preset.name)”…")
    }

    func toggleStandby() {
        if isInStandby {
            wakeFromStandby()
        } else {
            enterStandby()
        }
    }

    func togglePower() {
        toggleStandby()
    }

    func enterStandby(reason: String = "Putting the light in standby…") {
        guard isConnected, hasReading else { return }
        autoApplyWork?.cancel()
        autoApplyWork = nil
        pendingAutoApply = false
        effectDebounceWork?.cancel()
        effectDebounceWork = nil
        pendingEffectStart = nil
        pendingPreset = nil
        pendingStandbyReason = nil
        if isEffectRunning {
            endEffect(.standby)
            return
        }
        guard task == nil else {
            pendingStandbyReason = reason
            return
        }
        pendingStandbyReason = nil
        if powerEnabled != nil {
            begin(.power(false), [.write(.power, 0), .read(.power)], reason)
        } else {
            // Software standby fallback for fixtures that do not report 0x1008.
            let current = actual.brightness ?? intensity
            if current > 0 { preStandbyBrightness = current }
            begin(.softwareStandby(true), [.preciseBrightness(0), .read(.brightness)], reason)
        }
    }

    func wakeFromStandby() {
        guard isConnected, hasReading, !isEffectRunning else { return }
        if case .keepalive = task {
            pendingWake = true
            return
        }
        guard task == nil else { return }
        standbyTriggeredBySleep = false
        if powerEnabled != nil {
            begin(.power(true), [.write(.power, 1), .read(.power)], "Waking the light…")
        } else if isSoftwareStandby {
            let restore = max(1, preStandbyBrightness ?? 50)
            begin(.softwareStandby(false), [.preciseBrightness(restore), .read(.brightness)], "Waking the light…")
        }
    }

    func startEffect(_ effect: LightEffect? = nil) {
        if let effect { selectedEffect = effect }
        guard canRunEffect(selectedEffect) else { return }
        if isEffectRunning {
            // Switch smoothly to the new effect while preserving the original pre-effect baseline.
            effectTick?.cancel()
            effectTick = nil
            effectBegan = Date()
            effectAppliedMode = nil
            lastEffectFrame = nil
            status = selectedEffect.rawValue + " is running."
            if task == nil { scheduleEffectFrame(immediate: true) }
            return
        }
        guard task == nil else {
            pendingEffectStart = selectedEffect
            return
        }
        pendingEffectStart = nil
        isEffectRunning = true
        effectAppliedMode = nil
        lastEffectFrame = nil
        effectMutatedColorOrMode = false
        begin(.effectStart, [.read(.brightness), .read(.deviceMode)], "Preparing \(selectedEffect.rawValue)…")
    }

    func stopEffect() {
        effectDebounceWork?.cancel()
        effectDebounceWork = nil
        pendingEffectStart = nil
        pendingPreset = nil
        pendingStandbyReason = nil
        endEffect(.restore)
    }

    private func endEffect(_ action: EffectExit) {
        guard isEffectRunning else { finishQuitIfNeeded(); return }
        if effectExit != .disconnect || action == .disconnect { effectExit = action }
        effectTick?.cancel()
        effectTick = nil
        if task == nil { restoreEffect() }
    }

    private func restorationOperations(for baseline: EffectBaseline, brightness targetBrightness: Double) -> [LampOperation] {
        var ops: [LampOperation] = []
        if effectMutatedColorOrMode {
            let restoreMode = baseline.mode ?? .cct
            switch restoreMode {
            case .cct:
                if let k = baseline.temperature { ops.append(.write(.temperature, k)) }
                ops.append(.mode(.cct, targetBrightness))
                ops.append(.preciseBrightness(targetBrightness))
                if let t = baseline.tint { ops.append(.write(.tint, t)) }
            case .rgb:
                if let rgb = baseline.rgb, rgb.isValid { ops.append(.rgb(rgb)) }
                ops.append(.mode(.rgb, targetBrightness))
                ops.append(.preciseBrightness(targetBrightness))
            case .hsi:
                if let s = baseline.saturation { ops.append(.write(.saturation, Int(s.rounded()))) }
                if let h = baseline.hue { ops.append(.write(.hue, Int(h.rounded()))) }
                ops.append(.mode(.hsi, targetBrightness))
                ops.append(.preciseBrightness(targetBrightness))
            }
        } else {
            ops.append(.preciseBrightness(targetBrightness))
        }
        return ops
    }

    private func restoreEffect() {
        guard let action = effectExit else { return }
        if action == .standby {
            let baseline = effectBaseline
            let opsPrefix = baseline.map { restorationOperations(for: $0, brightness: $0.brightness) } ?? []
            clearEffect()
            if powerEnabled != nil {
                begin(.power(false), opsPrefix + [.write(.power, 0), .read(.power)],
                      "Stopping effect and entering standby…")
            } else {
                if let b = baseline?.brightness, b > 0 { preStandbyBrightness = b }
                begin(.softwareStandby(true), [.preciseBrightness(0), .read(.brightness)],
                      "Stopping effect and entering standby…")
            }
            return
        }
        guard let baseline = effectBaseline else { clearEffect(); finishQuitIfNeeded(); return }
        let desired = action == .dim ? 10.0 : baseline.brightness
        var ops = restorationOperations(for: baseline, brightness: desired)
        ops.append(.read(.brightness))
        if effectMutatedColorOrMode {
            if actual.modeUsesDeviceQuery { ops.append(.read(.deviceMode)) }
            if baseline.temperature != nil { ops.append(.read(.temperature)) }
            if baseline.rgb != nil { ops.append(.read(.rgb)) }
        }
        begin(.effectEnd(desired), ops,
              action == .dim ? "Stopping effect at 10%…" : "Restoring original lighting…")
    }

    private func scheduleEffectFrame(immediate: Bool = false) {
        guard isEffectRunning else { return }
        if effectExit != nil { restoreEffect(); return }
        let delay = immediate ? 0.02 : max(0.18, selectedEffect.tickInterval / max(0.5, effectSpeed))
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.isEffectRunning, self.task == nil, let baseline = self.effectBaseline else { return }
            if self.effectExit != nil { self.restoreEffect(); return }
            let elapsed = Date().timeIntervalSince(self.effectBegan) * self.effectSpeed
            let frame = self.selectedEffect.frame(at: elapsed, ceiling: Int(baseline.brightness.rounded()))
            self.liveEffectFrame = frame

            var ops: [LampOperation] = []
            let targetMode = frame.output.requiredMode
            let needsModeSwitch = targetMode != nil && self.effectAppliedMode != targetMode

            switch frame.output {
            case .brightnessOnly:
                if self.lastEffectFrame?.brightness != frame.brightness {
                    ops.append(.write(.brightness, frame.brightness))
                }
            case .cct(let kelvin):
                self.effectMutatedColorOrMode = true
                if needsModeSwitch || self.lastEffectFrame?.output != .cct(kelvin: kelvin) {
                    ops.append(.write(.temperature, kelvin))
                }
                if needsModeSwitch {
                    ops.append(.mode(.cct, Double(frame.brightness)))
                    ops.append(.write(.brightness, frame.brightness))
                    self.effectAppliedMode = .cct
                } else if self.lastEffectFrame?.brightness != frame.brightness {
                    ops.append(.write(.brightness, frame.brightness))
                }
            case .rgb(let rgb):
                self.effectMutatedColorOrMode = true
                if needsModeSwitch || self.lastEffectFrame?.output != .rgb(rgb) {
                    ops.append(.rgb(rgb))
                }
                if needsModeSwitch {
                    ops.append(.mode(.rgb, Double(frame.brightness)))
                    ops.append(.write(.brightness, frame.brightness))
                    self.effectAppliedMode = .rgb
                } else if self.lastEffectFrame?.brightness != frame.brightness {
                    ops.append(.write(.brightness, frame.brightness))
                }
            }

            if ops.isEmpty {
                self.scheduleEffectFrame()
            } else {
                self.begin(.effectFrame(frame), ops, self.selectedEffect.rawValue + " is running.")
            }
        }
        effectTick = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func clearEffect() {
        effectTick?.cancel()
        effectTick = nil
        effectExit = nil
        effectBaseline = nil
        effectAppliedMode = nil
        lastEffectFrame = nil
        effectMutatedColorOrMode = false
        liveEffectFrame = nil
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
        switch kind {
        case .keepalive:
            isBusy = false
            isSyncing = false
        case .effectFrame:
            isBusy = false
            isSyncing = false
            status = message
        case .settings:
            // Keep sliders live and responsive while debounced settings write in the background.
            isBusy = false
            isSyncing = true
            status = message
        default:
            isBusy = true
            isSyncing = false
            status = message
        }
        next()
    }

    private func next() {
        timeout?.cancel()
        guard let task else { return }
        guard !queue.isEmpty else { completed(task); return }
        operationRetries = 0
        let operation = queue.removeFirst()
        active = operation
        sendOperation(operation, for: task)
    }

    private func sendOperation(_ operation: LampOperation, for task: TaskKind) {
        guard let peer, let writer else { finish("Connection lost."); return }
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
        let timeoutSeconds: Double
        if case .keepalive = task {
            timeoutSeconds = ConnectionPolicy.keepaliveTimeout
        } else if task.probing && isOptional(operation.command) {
            timeoutSeconds = 1.5
        } else {
            timeoutSeconds = 4.0
        }
        armTimeout("The light did not confirm the request. Reconnect to read its current settings.", seconds: timeoutSeconds)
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
        case .temperature, .hue, .saturation, .rgb, .mode, .deviceMode, .tint, .power, .battery, .firmware:
            return true
        default:
            return false
        }
    }

    private func forget(_ command: LightCommand) {
        switch command {
        case .temperature: actual.temperature = nil
        case .hue: actual.hue = nil
        case .rgb: actual.rgb = nil
        case .saturation: actual.saturation = nil
        case .mode, .deviceMode:
            actual.mode = nil
            actual.modeUsesDeviceQuery = false
        case .tint: actual.tint = nil
        case .power: actual.power = nil
        case .battery: actual.battery = nil
        case .firmware: actual.firmware = nil
        default: break
        }
    }

    private func armTimeout(_ message: String, seconds: Double = 6) {
        timeout?.cancel()
        let timer = DispatchWorkItem { [weak self] in
            guard let self else { return }
            guard let currentTask = self.task else {
                Self.log.warning("Connection/discovery timeout: \(message, privacy: .public)")
                if !self.userDisconnected && self.preferences.autoConnect && (self.reconnectTargetID != nil || self.peer != nil) {
                    self.handleUnexpectedDisconnect(reason: message)
                } else {
                    self.finish(message)
                }
                return
            }
            guard let activeOp = self.active else { return }
            let isOptionalRead: Bool
            if currentTask.probing, self.ack, case .read(let command) = activeOp, self.isOptional(command) {
                isOptionalRead = true
            } else {
                isOptionalRead = false
            }
            let isKeepalive: Bool
            if case .keepalive = currentTask { isKeepalive = true } else { isKeepalive = false }
            let isInitial: Bool
            if case .initial = currentTask { isInitial = true } else { isInitial = false }

            switch ConnectionPolicy.timeoutAction(
                isProbingOptionalRead: isOptionalRead,
                isKeepalive: isKeepalive,
                isInitial: isInitial,
                retryCount: self.operationRetries,
                consecutiveFailures: self.consecutiveFailures
            ) {
            case .skipOptionalRead:
                if case .read(let command) = activeOp { self.forget(command) }
                self.active = nil
                self.next()
            case .retryOperation:
                self.operationRetries += 1
                Self.log.warning("Retrying timed-out operation \(String(describing: activeOp.command), privacy: .public) (attempt \(self.operationRetries))")
                self.sendOperation(activeOp, for: currentTask)
            case .abandonKeepalive:
                self.consecutiveFailures += 1
                Self.log.warning("Keepalive missed (\(self.consecutiveFailures)/\(ConnectionPolicy.maxConsecutiveFailures))")
                self.active = nil
                self.task = nil
                self.queue = []
                self.unsent = Data()
                self.drainPendingUserActions()
            case .abandonTask:
                self.consecutiveFailures += 1
                Self.log.warning("Task timed out (\(self.consecutiveFailures)/\(ConnectionPolicy.maxConsecutiveFailures)): \(message, privacy: .public)")
                let wasEffectFrame: Bool
                if case .effectFrame = currentTask { wasEffectFrame = true } else { wasEffectFrame = false }
                self.active = nil
                self.task = nil
                self.queue = []
                self.change = nil
                self.unsent = Data()
                self.isBusy = false
                self.isSyncing = false
                if wasEffectFrame && self.isEffectRunning {
                    self.scheduleEffectFrame()
                } else {
                    self.status = "Light didn’t reply — still connected."
                    self.finishQuitIfNeeded()
                    self.drainPendingUserActions()
                }
            case .disconnectAndReconnect:
                self.handleUnexpectedDisconnect(reason: message)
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
        if case .effectFrame = task {
            delay = 0.095
        }
        if case .read = operation {
            guard let reply, record(reply.value) else { return }
            delay = 0.025
        } else if case .write(.power, _) = operation {
            // Give firmware time to switch power/standby state before readback.
            delay = 0.35
        }
        consecutiveFailures = 0
        operationRetries = 0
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
                cancelReconnect()
                finish("The selected light reports model “" + name + "”. This app requires an X100 RGB (PLX110).")
                return false
            }
        case .deviceID(let id): target = id
        case .firmware(let version): actual.firmware = version
        case .battery(let source): actual.battery = source
        case .brightness(let value): actual.brightness = value
        case .temperature(let value): actual.temperature = value
        case .tint(let value): actual.tint = value
        case .hue(let value): actual.hue = value
        case .rgb(let value): actual.rgb = value
        case .saturation(let value): actual.saturation = value
        case .mode(let value, _):
            actual.mode = value
            actual.modeUsesDeviceQuery = false
        case .deviceMode(let value):
            actual.mode = value
            actual.modeUsesDeviceQuery = true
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
        activeMode = actual.mode ?? actual.lastRequestedMode
        powerSource = actual.battery
        firmwareVersion = actual.firmware
    }

    private func syncPanelToFixtureMode() {
        guard let mode = actual.mode else { return }
        let targetPanel: LightPanel
        switch mode {
        case .cct: targetPanel = .white
        case .rgb: targetPanel = .rgb
        case .hsi: targetPanel = .color
        }
        if panel != targetPanel && panel != .effects {
            suppressPanelRefresh = true
            panel = targetPanel
            suppressPanelRefresh = false
        }
    }

    private func completed(_ completedTask: TaskKind) {
        active = nil
        task = nil
        isBusy = false
        isSyncing = false
        let userStillEditing = pendingAutoApply || autoApplyWork != nil
        if case .keepalive = completedTask {
            if let battery = actual.battery { powerSource = battery }
        } else if case .settings = completedTask, userStillEditing {
            // Avoid snapping sliders backward while the user is still dragging.
            powerEnabled = actual.power
            activeMode = actual.mode ?? actual.lastRequestedMode
        } else {
            showReadings()
        }
        switch completedTask {
        case .initial:
            let shouldWakeAfterReconnect = pendingWakeAfterReconnect
            cancelReconnect()
            consecutiveFailures = 0
            syncPanelToFixtureMode()
            if isInStandby {
                status = "Connected · Light is in standby."
            } else {
                status = "Connected · Settings synced."
            }
            resetAutoStandbyTimer()
            startKeepaliveTimer()
            if shouldWakeAfterReconnect && isInStandby {
                wakeFromStandby()
            }
        case .keepalive:
            consecutiveFailures = 0
            drainPendingUserActions()
        case .refresh:
            if panel == .color && !canColor { status = "The light did not report hue and saturation." }
            else if panel == .rgb && !canRGB { status = "This firmware did not return compatible RGB channels. Try the HSI tab." }
            else if isInStandby { status = "Light is in standby." }
            else { status = "Settings synced from fixture." }
            resetAutoStandbyTimer()
            if let queuedEffect = pendingEffectStart {
                pendingEffectStart = nil
                startEffect(queuedEffect)
            }
        case .settings, .dim:
            let confirmed = change?.matches(actual) == true
            let selectedMode = change?.operations.contains { if case .mode = $0 { return true }; return false } == true
            change = nil
            if let standbyReason = pendingStandbyReason {
                pendingStandbyReason = nil
                enterStandby(reason: standbyReason)
                return
            }
            if let preset = pendingPreset {
                pendingPreset = nil
                applyPreset(preset)
                return
            }
            if let queuedEffect = pendingEffectStart {
                pendingEffectStart = nil
                startEffect(queuedEffect)
                return
            }
            if userStillEditing {
                if autoApplyWork == nil {
                    flushAutoApplyIfReady()
                }
                return
            }
            if !confirmed { status = "Fixture reported different values. Current readings shown." }
            else if selectedMode && actual.mode == nil { status = "Synced." }
            else { status = "Synced." }
            resetAutoStandbyTimer()
        case .preset(let name):
            let confirmed = change?.matches(actual) == true
            change = nil
            status = confirmed ? "Preset “\(name)” active." : "Applied “\(name)” — showing fixture readings."
            resetAutoStandbyTimer()
        case .power(let expected):
            if actual.power == expected {
                status = expected ? "Light is awake." : "Standby active. Settings preserved."
            } else {
                status = "Fixture reported a different power state."
            }
            resetAutoStandbyTimer()
            if quitHandler != nil {
                finishQuitIfNeeded()
            } else if expected && actual.power == true {
                refreshPanel()
            }
        case .softwareStandby(let entering):
            isSoftwareStandby = entering
            status = entering ? "Standby active (dimmed to 0%)." : "Light is awake."
            resetAutoStandbyTimer()
            finishQuitIfNeeded()
        case .effectStart:
            guard let brightness = actual.brightness else { clearEffect(); finishQuitIfNeeded(); return }
            effectBaseline = EffectBaseline(
                brightness: brightness,
                mode: actual.mode ?? actual.lastRequestedMode,
                temperature: actual.temperature,
                tint: actual.tint,
                rgb: actual.rgb,
                hue: actual.hue,
                saturation: actual.saturation
            )
            effectBegan = Date()
            status = selectedEffect.rawValue + " is running."
            scheduleEffectFrame(immediate: true)
        case .effectFrame(let frame):
            lastEffectFrame = frame
            if effectExit != nil {
                restoreEffect()
            } else {
                scheduleEffectFrame()
            }
        case .effectEnd(let expected):
            let action = effectExit
            let confirmed = actual.brightness.map { abs($0 - expected) < 0.05 } ?? false
            clearEffect()
            status = confirmed ? "Effect stopped · restored to " + expected.formatted() + "%." : "Effect stopped. Showing fixture readings."
            resetAutoStandbyTimer()
            if action == .disconnect { finish(status + " Disconnected.") }
            else { finishQuitIfNeeded() }
        }
    }
}
