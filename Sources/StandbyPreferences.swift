import Foundation

enum AutoStandbyInterval: Int, CaseIterable, Identifiable {
    case off = 0
    case fifteenMinutes = 15
    case thirtyMinutes = 30
    case oneHour = 60
    case twoHours = 120

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .off: return "Off"
        case .fifteenMinutes: return "15 min"
        case .thirtyMinutes: return "30 min"
        case .oneHour: return "1 hour"
        case .twoHours: return "2 hours"
        }
    }

    var seconds: TimeInterval? {
        rawValue > 0 ? TimeInterval(rawValue * 60) : nil
    }
}

final class StandbyPreferences: ObservableObject {
    private enum Key {
        static let autoConnect = "molus.autoConnect"
        static let lastDeviceID = "molus.lastDeviceID"
        static let standbyOnSleep = "molus.standbyOnSleep"
        static let wakeOnUnlock = "molus.wakeOnUnlock"
        static let standbyOnQuit = "molus.standbyOnQuit"
        static let autoStandbyMinutes = "molus.autoStandbyMinutes"
        static let liveSync = "molus.liveSync"
    }

    private let defaults: UserDefaults

    @Published var autoConnect: Bool {
        didSet { defaults.set(autoConnect, forKey: Key.autoConnect) }
    }
    @Published var standbyOnSleep: Bool {
        didSet {
            defaults.set(standbyOnSleep, forKey: Key.standbyOnSleep)
            if !standbyOnSleep && wakeOnUnlock { wakeOnUnlock = false }
        }
    }
    @Published var wakeOnUnlock: Bool {
        didSet { defaults.set(wakeOnUnlock, forKey: Key.wakeOnUnlock) }
    }
    @Published var standbyOnQuit: Bool {
        didSet { defaults.set(standbyOnQuit, forKey: Key.standbyOnQuit) }
    }
    @Published var autoStandby: AutoStandbyInterval {
        didSet { defaults.set(autoStandby.rawValue, forKey: Key.autoStandbyMinutes) }
    }
    @Published var liveSync: Bool {
        didSet { defaults.set(liveSync, forKey: Key.liveSync) }
    }

    var lastDeviceID: UUID? {
        get { defaults.string(forKey: Key.lastDeviceID).flatMap(UUID.init(uuidString:)) }
        set { defaults.set(newValue?.uuidString, forKey: Key.lastDeviceID) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if defaults.object(forKey: Key.autoConnect) == nil {
            self.autoConnect = true
        } else {
            self.autoConnect = defaults.bool(forKey: Key.autoConnect)
        }
        self.standbyOnSleep = defaults.bool(forKey: Key.standbyOnSleep)
        self.wakeOnUnlock = defaults.bool(forKey: Key.wakeOnUnlock)
        self.standbyOnQuit = defaults.bool(forKey: Key.standbyOnQuit)
        self.autoStandby = AutoStandbyInterval(rawValue: defaults.integer(forKey: Key.autoStandbyMinutes)) ?? .off
        self.liveSync = defaults.bool(forKey: Key.liveSync)
    }
}
