import SwiftUI

struct LightEffectsView: View {
    @ObservedObject var light: BluetoothLight
    @State private var selectedCategory: EffectCategory? = nil

    private let speeds: [Double] = [0.5, 1.0, 1.5, 2.0]

    private var visibleEffects: [LightEffect] {
        guard let selectedCategory else { return LightEffect.allCases }
        return LightEffect.allCases.filter { $0.category == selectedCategory }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            // Top bar: title, speed selector, and Start / Stop CTA
            HStack(spacing: 8) {
                Label("Studio Effects (\(LightEffect.allCases.count))", systemImage: "sparkles")
                    .font(.system(size: 13.5, weight: .semibold))
                    .lineLimit(1)

                Spacer(minLength: 4)

                // Speed pills
                HStack(spacing: 3) {
                    Text("Speed")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.5))
                        .padding(.trailing, 2)
                    ForEach(speeds, id: \.self) { speed in
                        let active = abs(light.effectSpeed - speed) < 0.05
                        Button(formatSpeed(speed)) {
                            light.effectSpeed = speed
                        }
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .foregroundStyle(active ? Color.white : Color.white.opacity(0.62))
                        .background(
                            RoundedRectangle(cornerRadius: 5)
                                .fill(active ? Color.white.opacity(0.16) : Color.white.opacity(0.04))
                        )
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.28)))

                if light.isEffectRunning {
                    Button(action: light.stopEffect) {
                        Label("Stop", systemImage: "stop.fill")
                    }
                    .buttonStyle(StudioPillButtonStyle(tone: .standby, compact: true))
                } else {
                    Button {
                        light.startEffect()
                    } label: {
                        Label("Start", systemImage: "play.fill")
                    }
                    .buttonStyle(StudioPillButtonStyle(tone: .amber, compact: true))
                    .disabled(!light.canRunEffect(light.selectedEffect) || light.isBusy)
                    .opacity((!light.canRunEffect(light.selectedEffect) || light.isBusy) ? 0.45 : 1)
                }
            }

            // Category filter pills
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    categoryPill(title: "All (\(LightEffect.allCases.count))", icon: "square.grid.2x2", category: nil)
                    ForEach(EffectCategory.allCases) { category in
                        let count = LightEffect.allCases.filter { $0.category == category }.count
                        categoryPill(title: "\(category.rawValue) (\(count))", icon: category.systemImage, category: category)
                    }
                }
            }

            // Adaptive effect cards grid
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 152, maximum: 220), spacing: 8)], spacing: 8) {
                ForEach(visibleEffects) { effect in
                    effectCard(effect)
                }
            }

            HStack(spacing: 6) {
                Image(systemName: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(light.isEffectRunning
                     ? "Click any card to hot-swap live. Stop restores your exact pre-effect mode, color, and brightness."
                     : "All effects peak under your current brightness ceiling and restore your lighting cleanly on Stop.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func categoryPill(title: String, icon: String, category: EffectCategory?) -> some View {
        let active = selectedCategory == category
        return Button {
            selectedCategory = category
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .foregroundStyle(active ? Color.white : Color.white.opacity(0.65))
            .background(
                Capsule()
                    .fill(active ? StudioTheme.cardElevated : Color.white.opacity(0.045))
            )
            .overlay(
                Capsule()
                    .strokeBorder(active ? StudioTheme.hairlineStrong : StudioTheme.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func effectCard(_ effect: LightEffect) -> some View {
        let selected = light.selectedEffect == effect
        let running = selected && light.isEffectRunning
        let supported = !light.isConnected || light.canRunEffect(effect) || light.isInStandby
        let accent = effect.previewColors.first ?? StudioTheme.amber

        return Button {
            if light.isEffectRunning {
                light.startEffect(effect)
            } else {
                light.selectedEffect = effect
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                // Mini spectrum/mood bar across top of card
                Capsule()
                    .fill(LinearGradient(colors: effect.previewColors, startPoint: .leading, endPoint: .trailing))
                    .frame(height: 3.5)
                    .opacity(selected ? 1.0 : 0.72)

                HStack(spacing: 6) {
                    Image(systemName: effect.systemImage)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(selected ? accent : Color.white.opacity(0.72))
                        .frame(width: 16)

                    Text(effect.rawValue)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(selected ? 0.98 : 0.85))
                        .lineLimit(1)

                    Spacer(minLength: 2)

                    if running {
                        Circle()
                            .fill(StudioTheme.emerald)
                            .frame(width: 7, height: 7)
                            .shadow(color: StudioTheme.emerald.opacity(0.8), radius: 3)
                    } else if let mode = effect.requiredMode {
                        Text(mode == .rgb ? "RGB" : "CCT")
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color.white.opacity(0.48))
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Color.white.opacity(0.07)))
                    }
                }

                Text(effect.subtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(Color.white.opacity(0.54))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(9)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(selected ? accent.opacity(0.14) : Color.white.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(
                        running ? StudioTheme.emerald.opacity(0.75)
                            : (selected ? accent.opacity(0.65) : StudioTheme.hairline),
                        lineWidth: selected ? 1.2 : 1
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(!supported)
        .opacity(supported ? 1.0 : 0.4)
        .contextMenu {
            Button("Start \(effect.rawValue)") {
                light.startEffect(effect)
            }
            .disabled(!light.canRunEffect(effect) || (light.isBusy && !light.isEffectRunning))
        }
    }

    private func formatSpeed(_ speed: Double) -> String {
        speed.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(speed))×" : String(format: "%.1f×", speed)
    }
}
