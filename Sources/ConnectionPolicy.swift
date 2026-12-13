import Foundation

enum ConnectionPolicy {
    static let keepaliveInterval: TimeInterval = 15.0
    static let keepaliveTimeout: TimeInterval = 2.5
    static let maxOperationRetries = 1
    static let maxConsecutiveFailures = 3
    static let reconnectDelays: [TimeInterval] = [0.5, 1.5, 3.0, 5.0, 8.0, 12.0]

    enum TimeoutAction: Equatable {
        case skipOptionalRead
        case retryOperation
        case abandonKeepalive
        case abandonTask
        case disconnectAndReconnect
    }

    static func reconnectDelay(forAttempt attempt: Int) -> TimeInterval? {
        guard attempt >= 0, attempt < reconnectDelays.count else { return nil }
        return reconnectDelays[attempt]
    }

    static func keepaliveCommand(supportsBattery: Bool) -> LightCommand {
        supportsBattery ? .battery : .brightness
    }

    static func timeoutAction(
        isProbingOptionalRead: Bool,
        isKeepalive: Bool,
        isInitial: Bool,
        retryCount: Int,
        consecutiveFailures: Int
    ) -> TimeoutAction {
        if isKeepalive {
            return (consecutiveFailures + 1 >= maxConsecutiveFailures) ? .disconnectAndReconnect : .abandonKeepalive
        }
        if isProbingOptionalRead {
            return .skipOptionalRead
        }
        if retryCount < maxOperationRetries {
            return .retryOperation
        }
        if isInitial || consecutiveFailures + 1 >= maxConsecutiveFailures {
            return .disconnectAndReconnect
        }
        return .abandonTask
    }
}
