import Foundation

@main
struct ConnectionPolicyTests {
    static func main() {
        // Keepalive command selection
        precondition(ConnectionPolicy.keepaliveCommand(supportsBattery: true) == .battery)
        precondition(ConnectionPolicy.keepaliveCommand(supportsBattery: false) == .brightness)

        // Keepalive timeouts tolerate transient misses before forcing reconnect
        precondition(
            ConnectionPolicy.timeoutAction(
                isProbingOptionalRead: false,
                isKeepalive: true,
                isInitial: false,
                retryCount: 0,
                consecutiveFailures: 0
            ) == .abandonKeepalive
        )
        precondition(
            ConnectionPolicy.timeoutAction(
                isProbingOptionalRead: false,
                isKeepalive: true,
                isInitial: false,
                retryCount: 0,
                consecutiveFailures: 1
            ) == .abandonKeepalive
        )
        precondition(
            ConnectionPolicy.timeoutAction(
                isProbingOptionalRead: false,
                isKeepalive: true,
                isInitial: false,
                retryCount: 0,
                consecutiveFailures: 2
            ) == .disconnectAndReconnect
        )

        // Regular commands retry once, then abandon task without dropping link until maxConsecutiveFailures
        precondition(
            ConnectionPolicy.timeoutAction(
                isProbingOptionalRead: false,
                isKeepalive: false,
                isInitial: false,
                retryCount: 0,
                consecutiveFailures: 0
            ) == .retryOperation
        )
        precondition(
            ConnectionPolicy.timeoutAction(
                isProbingOptionalRead: false,
                isKeepalive: false,
                isInitial: false,
                retryCount: 1,
                consecutiveFailures: 0
            ) == .abandonTask
        )
        precondition(
            ConnectionPolicy.timeoutAction(
                isProbingOptionalRead: false,
                isKeepalive: false,
                isInitial: false,
                retryCount: 1,
                consecutiveFailures: 2
            ) == .disconnectAndReconnect
        )

        // Probing optional reads skip immediately
        precondition(
            ConnectionPolicy.timeoutAction(
                isProbingOptionalRead: true,
                isKeepalive: false,
                isInitial: true,
                retryCount: 0,
                consecutiveFailures: 0
            ) == .skipOptionalRead
        )

        // Initial required reads retry once, then trigger reconnect
        precondition(
            ConnectionPolicy.timeoutAction(
                isProbingOptionalRead: false,
                isKeepalive: false,
                isInitial: true,
                retryCount: 0,
                consecutiveFailures: 0
            ) == .retryOperation
        )
        precondition(
            ConnectionPolicy.timeoutAction(
                isProbingOptionalRead: false,
                isKeepalive: false,
                isInitial: true,
                retryCount: 1,
                consecutiveFailures: 0
            ) == .disconnectAndReconnect
        )

        // Reconnect backoff schedule
        let expectedDelays: [TimeInterval] = [0.5, 1.5, 3.0, 5.0, 8.0, 12.0]
        for (attempt, expected) in expectedDelays.enumerated() {
            precondition(ConnectionPolicy.reconnectDelay(forAttempt: attempt) == expected)
        }
        precondition(ConnectionPolicy.reconnectDelay(forAttempt: expectedDelays.count) == nil)
        precondition(ConnectionPolicy.reconnectDelay(forAttempt: -1) == nil)

        print("Connection policy tests passed.")
    }
}
