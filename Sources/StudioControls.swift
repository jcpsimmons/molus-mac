import AppKit
import SwiftUI

enum StudioTheme {
    static let windowTop = Color(red: 0.085, green: 0.095, blue: 0.115)
    static let windowBottom = Color(red: 0.055, green: 0.060, blue: 0.075)
    static let cardFill = Color(red: 0.115, green: 0.125, blue: 0.150)
    static let cardElevated = Color(red: 0.145, green: 0.160, blue: 0.190)
    static let hairline = Color.white.opacity(0.085)
    static let hairlineStrong = Color.white.opacity(0.15)
    static let amber = Color(red: 1.0, green: 0.72, blue: 0.30)
    static let amberStrong = Color(red: 0.96, green: 0.62, blue: 0.14)
    static let standbyAccent = Color(red: 0.54, green: 0.62, blue: 1.0)
    static let emerald = Color(red: 0.25, green: 0.84, blue: 0.58)
    static let ice = Color(red: 0.60, green: 0.82, blue: 1.0)
}

/// Tactile optical-gradient slider with click-to-jump, drag scrubbing, and full VoiceOver support.
struct StudioSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let trackGradient: LinearGradient
    var centerTick: Bool = false
    var isDisabled: Bool = false
    var onEdit: (() -> Void)? = nil
    var accessibilityLabel: String
    var accessibilityValue: String

    @State private var isDragging = false
    @State private var isHovering = false

    private var fraction: Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return min(1, max(0, (value - range.lowerBound) / span))
    }

    var body: some View {
        GeometryReader { geo in
            let thumbSize: CGFloat = (isDragging || isHovering) && !isDisabled ? 18 : 16
            let usableWidth = max(1, geo.size.width - thumbSize)
            let xOffset = CGFloat(fraction) * usableWidth

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(trackGradient)
                    .frame(height: 8)
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75)
                    )
                    .opacity(isDisabled ? 0.35 : 1)

                if centerTick {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(Color.white.opacity(0.45))
                        .frame(width: 2, height: 12)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                }

                Circle()
                    .fill(isDisabled ? Color.white.opacity(0.35) : Color.white)
                    .frame(width: thumbSize, height: thumbSize)
                    .overlay(
                        Circle()
                            .strokeBorder(Color.black.opacity(0.35), lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.55), radius: isDragging ? 5 : 3, y: 1.5)
                    .offset(x: xOffset)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onHover { hovering in
                isHovering = hovering
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        guard !isDisabled else { return }
                        isDragging = true
                        let raw = (drag.location.x - thumbSize / 2) / usableWidth
                        let clamped = min(1, max(0, raw))
                        let target = range.lowerBound + clamped * (range.upperBound - range.lowerBound)
                        let snapped = step > 0 ? (target / step).rounded() * step : target
                        let bounded = min(range.upperBound, max(range.lowerBound, snapped))
                        if abs(bounded - value) > 0.0001 {
                            value = bounded
                            onEdit?()
                        }
                    }
                    .onEnded { _ in
                        isDragging = false
                    }
            )
        }
        .frame(height: 24)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(accessibilityValue)
        .accessibilityAdjustableAction { direction in
            guard !isDisabled else { return }
            let delta = max(step, (range.upperBound - range.lowerBound) / 20)
            switch direction {
            case .increment:
                value = min(range.upperBound, value + delta)
                onEdit?()
            case .decrement:
                value = max(range.lowerBound, value - delta)
                onEdit?()
            @unknown default:
                break
            }
        }
    }
}

/// Realistic COB LED lens badge reflecting the light's active color, brightness, and standby state.
struct EmitterOrb: View {
    let color: Color
    let brightness: Double
    let isConnected: Bool
    let isStandby: Bool

    var body: some View {
        let level = isConnected && !isStandby ? max(0.18, min(1.0, brightness / 100.0)) : 0.0
        ZStack {
            // Outer anodized ring
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.16), Color.black.opacity(0.65)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 42, height: 42)

            // Recessed bezel
            Circle()
                .fill(Color(red: 0.08, green: 0.09, blue: 0.11))
                .frame(width: 36, height: 36)

            if isConnected && !isStandby {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color.white.opacity(0.95), color, color.opacity(0.45)],
                            center: .center,
                            startRadius: 2,
                            endRadius: 17
                        )
                    )
                    .frame(width: 28, height: 28)
                    .opacity(0.35 + 0.65 * level)
                    .shadow(color: color.opacity(0.55 * level), radius: 10)
            } else if isConnected && isStandby {
                Circle()
                    .fill(StudioTheme.standbyAccent.opacity(0.14))
                    .frame(width: 28, height: 28)
                    .overlay(
                        Circle()
                            .strokeBorder(StudioTheme.standbyAccent.opacity(0.55), lineWidth: 1.25)
                    )
                Image(systemName: "moon.zzz.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(StudioTheme.standbyAccent)
            } else {
                Circle()
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
                    .foregroundStyle(Color.white.opacity(0.24))
                    .frame(width: 26, height: 26)
                Image(systemName: "bolt.slash")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.38))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Pill button with tactile dark studio styling.
struct StudioPillButtonStyle: ButtonStyle {
    enum Tone { case neutral, amber, standby, wake }
    var tone: Tone = .neutral
    var compact: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 11.5 : 12.5, weight: .semibold))
            .padding(.horizontal, compact ? 10 : 13)
            .padding(.vertical, compact ? 5 : 7)
            .foregroundStyle(foreground)
            .background(
                Capsule()
                    .fill(background(pressed: configuration.isPressed))
            )
            .overlay(
                Capsule()
                    .strokeBorder(border, lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }

    private var foreground: Color {
        switch tone {
        case .neutral: return Color.white.opacity(0.88)
        case .amber: return Color(red: 0.08, green: 0.06, blue: 0.02)
        case .standby: return Color(red: 0.85, green: 0.88, blue: 1.0)
        case .wake: return Color(red: 0.07, green: 0.08, blue: 0.10)
        }
    }

    private func background(pressed: Bool) -> Color {
        let boost: Double = pressed ? 0.82 : 1.0
        switch tone {
        case .neutral: return Color.white.opacity(pressed ? 0.14 : 0.085)
        case .amber: return StudioTheme.amber.opacity(boost)
        case .standby: return StudioTheme.standbyAccent.opacity(pressed ? 0.28 : 0.18)
        case .wake: return StudioTheme.emerald.opacity(boost)
        }
    }

    private var border: Color {
        switch tone {
        case .neutral: return Color.white.opacity(0.11)
        case .amber: return Color.white.opacity(0.28)
        case .standby: return StudioTheme.standbyAccent.opacity(0.45)
        case .wake: return Color.white.opacity(0.25)
        }
    }
}

struct StandbyOptionsPopover: View {
    @ObservedObject var light: BluetoothLight
    @ObservedObject var preferences: StandbyPreferences

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "moon.zzz.fill")
                    .foregroundStyle(StudioTheme.standbyAccent)
                Text("Standby & Power Options")
                    .font(.system(size: 13.5, weight: .semibold))
                Spacer()
            }

            if light.isConnected {
                HStack(spacing: 6) {
                    Circle()
                        .fill(light.usesHardwareStandby ? StudioTheme.emerald : StudioTheme.amber)
                        .frame(width: 6, height: 6)
                    Text(light.usesHardwareStandby
                         ? "Hardware standby (0x1008) confirmed on this fixture."
                         : "Using 0% brightness fallback for standby.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Toggle("Standby when Mac sleeps or locks", isOn: $preferences.standbyOnSleep)
                    .toggleStyle(.switch)
                    .controlSize(.small)

                Toggle("Wake when Mac unlocks", isOn: $preferences.wakeOnUnlock)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .disabled(!preferences.standbyOnSleep)
                    .opacity(preferences.standbyOnSleep ? 1 : 0.45)

                Toggle("Enter standby when quitting app", isOn: $preferences.standbyOnQuit)
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Auto-standby timer")
                        .font(.callout)
                    Spacer()
                    Picker("Auto-standby timer", selection: $preferences.autoStandby) {
                        ForEach(AutoStandbyInterval.allCases) { interval in
                            Text(interval.label).tag(interval)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 105)
                }
                if let remaining = light.standbyCountdownRemaining {
                    HStack {
                        Text("Enters standby in \(Self.formatCountdown(remaining))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(StudioTheme.standbyAccent)
                        Spacer()
                        Button("Reset") { light.resetAutoStandbyTimer() }
                            .buttonStyle(.link)
                            .font(.caption)
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Toggle("Auto-connect to last light on launch", isOn: $preferences.autoConnect)
                    .toggleStyle(.switch)
                    .controlSize(.small)

                Toggle("Live sync sliders (apply automatically)", isOn: $preferences.liveSync)
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
        }
        .padding(16)
        .frame(width: 310)
        .preferredColorScheme(.dark)
    }

    static func formatCountdown(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval.rounded(.up)))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}
