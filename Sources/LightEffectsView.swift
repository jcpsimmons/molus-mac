import SwiftUI

struct LightEffectsView: View {
    @ObservedObject var light: BluetoothLight

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Mac-Generated Effects", systemImage: "sparkles")
                    .font(.system(size: 13.5, weight: .semibold))
                Spacer()
                if light.isEffectRunning {
                    Button(action: light.stopEffect) {
                        Label("Stop effect", systemImage: "stop.fill")
                    }
                    .buttonStyle(StudioPillButtonStyle(tone: .standby))
                } else {
                    Button(action: light.startEffect) {
                        Label("Start effect", systemImage: "play.fill")
                    }
                    .buttonStyle(StudioPillButtonStyle(tone: .amber))
                    .disabled(!light.effectReady || light.isBusy)
                }
            }

            HStack(spacing: 10) {
                ForEach(LightEffect.allCases) { effect in
                    effectCard(effect)
                }
            }

            HStack(spacing: 6) {
                Image(systemName: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(light.isEffectRunning
                     ? "Running under the captured brightness ceiling. Stop restores that exact level."
                     : "Effects modulate brightness in your active color mode. For the fixture’s 18 built-in FX or Music modes, use the dial.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func effectCard(_ effect: LightEffect) -> some View {
        let selected = light.selectedEffect == effect
        let running = selected && light.isEffectRunning
        return Button {
            light.selectedEffect = effect
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: icon(for: effect))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(selected ? StudioTheme.amber : Color.white.opacity(0.65))
                    Spacer()
                    if running {
                        Circle()
                            .fill(StudioTheme.emerald)
                            .frame(width: 7, height: 7)
                    }
                }
                Text(effect.rawValue)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(selected ? 0.96 : 0.78))
                Text(subtitle(for: effect))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(11)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(selected ? StudioTheme.amber.opacity(0.12) : Color.white.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(selected ? StudioTheme.amber.opacity(0.55) : StudioTheme.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(light.isEffectRunning)
    }

    private func icon(for effect: LightEffect) -> String {
        switch effect {
        case .breathe: return "wind"
        case .candlelight: return "flame.fill"
        case .slowFade: return "waveform.path"
        }
    }

    private func subtitle(for effect: LightEffect) -> String {
        switch effect {
        case .breathe: return "8s smooth pulse · 45–100%"
        case .candlelight: return "Organic warm flicker"
        case .slowFade: return "30s deep cinema wave"
        }
    }
}
