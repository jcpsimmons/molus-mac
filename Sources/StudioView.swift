import AppKit
import SwiftUI

struct StudioView: View {
    @ObservedObject var light: BluetoothLight
    @ObservedObject var preferences: StandbyPreferences
    @ObservedObject var presets: PresetStore

    @State private var hexDraft: String?
    @State private var hsiChoseBlack = false
    @State private var showStandbyOptions = false
    @State private var showSavePreset = false
    @State private var newPresetName = ""

    private let quickBrightnessSteps = [0, 10, 25, 50, 75, 100]
    private let quickKelvinSteps = [2700, 3200, 4400, 5600, 6500]
    private let quickColorSwatches: [(String, Double, Double)] = [
        ("Amber", 28, 95),
        ("Ember", 4, 100),
        ("Magenta", 315, 90),
        ("Indigo", 242, 88),
        ("Cyan", 192, 100),
        ("Emerald", 148, 85),
    ]

    init(light: BluetoothLight) {
        self.light = light
        self.preferences = light.preferences
        self.presets = light.presets
    }

    /// Live preview color reflecting the active mode, settings, or live running effect frame.
    private var previewColor: Color {
        if light.isEffectRunning, let frame = light.liveEffectFrame {
            switch frame.output {
            case .rgb(let rgb):
                return Color(.sRGB, red: Double(rgb.red) / 255, green: Double(rgb.green) / 255, blue: Double(rgb.blue) / 255)
            case .cct(let kelvin):
                return Color.kelvinColor(Double(kelvin))
            case .brightnessOnly:
                break
            }
        }
        switch light.panel {
        case .white, .effects:
            return Color.kelvinColor(light.kelvin)
        case .color:
            return Color(hue: light.hue / 360, saturation: light.saturation / 100, brightness: 1)
        case .rgb:
            return Color(.sRGB, red: light.red / 255, green: light.green / 255, blue: light.blue / 255)
        }
    }

    private var displayedBrightness: Double {
        if light.isEffectRunning, let frame = light.liveEffectFrame {
            return Double(frame.brightness)
        }
        return light.intensity
    }

    private var ambientGlowOpacity: Double {
        guard light.isConnected, light.hasReading, !light.isInStandby else { return 0.0 }
        return 0.08 + 0.14 * min(1, max(0, displayedBrightness / 100))
    }

    var body: some View {
        ZStack {
            // Unified obsidian studio chassis
            LinearGradient(
                colors: [StudioTheme.windowTop, StudioTheme.windowBottom],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            // Subtle dynamic ambient halo behind the top deck
            RadialGradient(
                colors: [previewColor.opacity(ambientGlowOpacity), Color.clear],
                center: UnitPoint(x: 0.25, y: 0.0),
                startRadius: 10,
                endRadius: 340
            )
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.35), value: light.isInStandby)
            .animation(.easeInOut(duration: 0.25), value: light.intensity)

            GeometryReader { windowGeo in
                let isWide = windowGeo.size.width >= 760
                let isShort = windowGeo.size.height < 480

                VStack(alignment: .leading, spacing: 0) {
                    headerSection(wide: isWide)
                        .padding(.horizontal, 18)
                        .padding(.top, isShort ? 8 : 11)
                        .padding(.bottom, isShort ? 7 : 9)
                        .fixedSize(horizontal: false, vertical: true)

                    Rectangle()
                        .fill(StudioTheme.hairline)
                        .frame(height: 1)

                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(alignment: .leading, spacing: isShort ? 8 : 11) {
                            if light.isConnected && light.isInStandby {
                                standbyBanner
                            }

                            presetsStrip(compact: isShort)

                            lightControlsDeck(wide: isWide, compact: isShort)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 18)
                        .padding(.vertical, isShort ? 8 : 11)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    Rectangle()
                        .fill(StudioTheme.hairline)
                        .frame(height: 1)

                    actionFooter(wide: isWide && isShort)
                        .padding(.horizontal, 18)
                        .padding(.vertical, isShort ? 8 : 10)
                        .background(Color.black.opacity(0.24))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .preferredColorScheme(.dark)
        .frame(minWidth: 460, idealWidth: 620, maxWidth: .infinity,
               minHeight: 320, idealHeight: 620, maxHeight: .infinity)
        .onChange(of: light.panel) { _ in resetColorEntry() }
        .onChange(of: light.canRGB) { _ in hexDraft = nil }
        .onChange(of: light.canColor) { _ in hsiChoseBlack = false }
        .onChange(of: light.selectedID) { _ in resetColorEntry() }
    }

    // MARK: - Header

    private func headerSection(wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 12) {
                EmitterOrb(
                    color: previewColor,
                    brightness: displayedBrightness,
                    isConnected: light.isConnected,
                    isStandby: light.isInStandby
                )

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 7) {
                        Text("MOLUS X100 RGB")
                            .font(.system(size: 17.5, weight: .bold, design: .rounded))
                            .tracking(-0.2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                            .accessibilityAddTraits(.isHeader)

                        if let fw = light.firmwareVersion {
                            Text("v\(fw)")
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(Color.white.opacity(0.45))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(Color.white.opacity(0.06)))
                                .fixedSize()
                        }
                    }

                    HStack(spacing: 8) {
                        connectionBadge
                        if light.isConnected, let source = light.powerSource {
                            Label(source.label, systemImage: source.systemImage)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.65))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.white.opacity(0.06)))
                        }
                    }
                }

                Spacer(minLength: 8)

                if wide {
                    deviceControls(inline: true)
                }

                // Prominent, always-visible Standby / Wake hero control + Standby Options gear
                HStack(spacing: 6) {
                    Button(action: light.toggleStandby) {
                        Label(
                            light.isInStandby ? "Wake" : "Standby",
                            systemImage: light.isInStandby ? "sun.max.fill" : "moon.zzz.fill"
                        )
                    }
                    .buttonStyle(StudioPillButtonStyle(tone: light.isInStandby ? .wake : .standby))
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                    .disabled(!light.canStandby || light.isBusy)
                    .opacity(light.canStandby ? 1.0 : 0.45)
                    .help(light.canStandby
                          ? (light.isInStandby
                             ? "Wake the light from standby (⇧⌘P)"
                             : "Put the light into standby while keeping settings preserved (⇧⌘P)")
                          : "Connect to the light to use Standby")

                    Button {
                        showStandbyOptions.toggle()
                    } label: {
                        Image(systemName: hasStandbyAutomations ? "clock.badge.checkmark" : "slider.horizontal.below.square.filled.and.square")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(hasStandbyAutomations ? StudioTheme.standbyAccent : Color.white.opacity(0.75))
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Color.white.opacity(0.08)))
                            .overlay(
                                Circle()
                                    .strokeBorder(hasStandbyAutomations ? StudioTheme.standbyAccent.opacity(0.5) : StudioTheme.hairline, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Standby and power options")
                    .help("Configure standby on sleep, auto-standby timer, auto-connect, and live sync")
                    .popover(isPresented: $showStandbyOptions, arrowEdge: .bottom) {
                        StandbyOptionsPopover(light: light, preferences: preferences)
                    }
                }
            }

            if !wide {
                deviceControls(inline: false)
            }
        }
    }

    private var hasStandbyAutomations: Bool {
        preferences.standbyOnSleep || preferences.standbyOnQuit || preferences.autoStandby != .off
    }

    private var connectionBadge: some View {
        let dotColor: Color = {
            if !light.isConnected { return Color.white.opacity(0.35) }
            if light.isInStandby { return StudioTheme.standbyAccent }
            return StudioTheme.emerald
        }()
        return HStack(spacing: 5) {
            Circle()
                .fill(dotColor)
                .frame(width: 6.5, height: 6.5)
            Text(light.liveSummary)
                .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                .foregroundStyle(light.isInStandby ? StudioTheme.standbyAccent : Color.white.opacity(0.75))
                .lineLimit(1)
        }
        .accessibilityLabel(light.isConnected ? "Connected, \(light.liveSummary)" : "Disconnected")
    }

    private func deviceControls(inline: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(light.isConnected ? StudioTheme.emerald : Color.white.opacity(0.4))

            if light.isConnected {
                Text(light.connectedDeviceName ?? "MOLUS X100 RGB")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.88))
                    .lineLimit(1)
                if !inline {
                    Spacer(minLength: 4)
                }
            } else {
                Picker("Light", selection: $light.selectedID) {
                    Text(light.devices.isEmpty ? "No lights found" : "Choose a light")
                        .tag(nil as UUID?)
                    ForEach(light.devices) { device in
                        Text(device.name).tag(Optional(device.id))
                    }
                }
                .labelsHidden()
                .accessibilityLabel("Nearby lights")
                .frame(maxWidth: inline ? 170 : .infinity, alignment: .leading)
                .disabled(light.isBusy || light.devices.isEmpty)
            }

            Button(action: light.scan) {
                Label("Scan", systemImage: "arrow.clockwise")
            }
            .buttonStyle(StudioPillButtonStyle(tone: .neutral, compact: true))
            .disabled(light.isConnected || light.isBusy || light.isScanning)
            .opacity((light.isConnected || light.isBusy || light.isScanning) ? 0.45 : 1)

            if light.isConnected {
                Button("Disconnect", action: light.disconnect)
                    .buttonStyle(StudioPillButtonStyle(tone: .neutral, compact: true))
            } else {
                Button("Connect", action: light.connect)
                    .buttonStyle(StudioPillButtonStyle(tone: .amber, compact: true))
                    .disabled(light.selectedID == nil || light.isBusy)
                    .opacity((light.selectedID == nil || light.isBusy) ? 0.45 : 1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.white.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(StudioTheme.hairline, lineWidth: 1)
        )
    }

    // MARK: - Standby Banner

    private var standbyBanner: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(StudioTheme.standbyAccent.opacity(0.18))
                    .frame(width: 34, height: 34)
                Image(systemName: "moon.zzz.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(StudioTheme.standbyAccent)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Fixture in Standby")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.95))
                Text("LED emitter is off while Bluetooth stays connected. Wake or pick a preset to resume.")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.65))
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            Button(action: light.wakeFromStandby) {
                Label("Wake Light", systemImage: "sun.max.fill")
            }
            .buttonStyle(StudioPillButtonStyle(tone: .wake))
            .disabled(light.isBusy)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(StudioTheme.standbyAccent.opacity(0.11))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(StudioTheme.standbyAccent.opacity(0.38), lineWidth: 1)
        )
    }

    // MARK: - Presets Strip

    private func presetsStrip(compact: Bool) -> some View {
        Group {
            if compact {
                HStack(spacing: 8) {
                    presetScrollRow
                    savePresetButton(compact: true)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("PRESETS")
                            .font(.system(size: 10.5, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(Color.white.opacity(0.45))
                        Spacer()
                        savePresetButton(compact: false)
                    }
                    presetScrollRow
                }
            }
        }
    }

    private func savePresetButton(compact: Bool) -> some View {
        Button {
            newPresetName = defaultPresetName()
            showSavePreset = true
        } label: {
            Label(compact ? "Save" : "Save Current", systemImage: "plus")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(StudioTheme.amber)
                .padding(.horizontal, compact ? 9 : 0)
                .padding(.vertical, compact ? 6 : 0)
                .background(compact ? RoundedRectangle(cornerRadius: 9).fill(StudioTheme.amber.opacity(0.10)) : nil)
                .overlay(compact ? RoundedRectangle(cornerRadius: 9).strokeBorder(StudioTheme.amber.opacity(0.35), lineWidth: 1) : nil)
        }
        .buttonStyle(.plain)
        .disabled(!light.isConnected || !light.hasReading || light.panel == .effects)
        .opacity((light.isConnected && light.hasReading && light.panel != .effects) ? 1 : 0.4)
        .popover(isPresented: $showSavePreset, arrowEdge: .bottom) {
            savePresetPopover
        }
    }

    private var presetScrollRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(presets.allPresets) { preset in
                    presetChip(preset)
                }
            }
            .padding(.vertical, 1)
            .padding(.trailing, 14)
        }
        .mask(
            HStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 18)
            }
        )
    }

    private func presetChip(_ preset: LightPreset) -> some View {
        let active = light.matchesPreset(preset)
        let disabled = !light.isConnected || !light.hasReading || light.isBusy || light.isEffectRunning
        return Button {
            hexDraft = nil
            hsiChoseBlack = false
            light.applyPreset(preset)
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(preset.payload.swatchColor)
                    .frame(width: 11, height: 11)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.75))
                    .shadow(color: preset.payload.swatchColor.opacity(0.65), radius: 3)

                VStack(alignment: .leading, spacing: 1) {
                    Text(preset.name)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(active ? 1.0 : 0.88))
                        .lineLimit(1)
                    Text(preset.payload.subtitle)
                        .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.5))
                        .lineLimit(1)
                }

                if !preset.isBuiltIn {
                    Image(systemName: "star.fill")
                        .font(.system(size: 8.5))
                        .foregroundStyle(StudioTheme.amber.opacity(0.8))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(active ? StudioTheme.amber.opacity(0.16) : StudioTheme.cardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(active ? StudioTheme.amber.opacity(0.65) : StudioTheme.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
        .contextMenu {
            Button("Apply “\(preset.name)”") {
                light.applyPreset(preset)
            }
            .disabled(disabled)
            if !preset.isBuiltIn {
                Divider()
                Button("Delete Preset", role: .destructive) {
                    presets.delete(preset)
                }
            }
        }
    }

    private var savePresetPopover: some View {
        let payload = light.currentPayloadForPreset()
        return VStack(alignment: .leading, spacing: 10) {
            Text("Save Lighting Preset")
                .font(.system(size: 13, weight: .semibold))
            HStack(spacing: 8) {
                Circle()
                    .fill(payload.swatchColor)
                    .frame(width: 12, height: 12)
                Text(payload.subtitle)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            TextField("Preset name", text: $newPresetName)
                .textFieldStyle(.roundedBorder)
                .onSubmit { commitPresetSave() }
            HStack {
                Spacer()
                Button("Cancel") { showSavePreset = false }
                    .buttonStyle(StudioPillButtonStyle(tone: .neutral, compact: true))
                Button("Save") { commitPresetSave() }
                    .buttonStyle(StudioPillButtonStyle(tone: .amber, compact: true))
                    .disabled(newPresetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(14)
        .frame(width: 240)
        .preferredColorScheme(.dark)
    }

    private func commitPresetSave() {
        let trimmed = newPresetName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        presets.save(name: trimmed, payload: light.currentPayloadForPreset())
        showSavePreset = false
    }

    private func defaultPresetName() -> String {
        switch light.panel {
        case .white, .effects: return "White \(Int((light.kelvin / 100).rounded()) * 100)K"
        case .rgb: return "RGB \(LightRGB(red: Int(light.red.rounded()), green: Int(light.green.rounded()), blue: Int(light.blue.rounded())).hexString)"
        case .color: return "HSI \(Int(light.hue.rounded()))°"
        }
    }

    // MARK: - Main Controls Deck

    private func lightControlsDeck(wide: Bool, compact: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: compact ? 10 : 13) {
            modeSegmentedBar

            Group {
                if wide && light.panel != .effects {
                    HStack(alignment: .top, spacing: 18) {
                        brightnessControl
                            .frame(width: 255)
                        Rectangle()
                            .fill(StudioTheme.hairline)
                            .frame(width: 1)
                        VStack(alignment: .leading, spacing: compact ? 8 : 11) { panelControls }
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    if light.panel != .effects {
                        brightnessControl
                        Rectangle()
                            .fill(StudioTheme.hairline)
                            .frame(height: 1)
                    }
                    panelControls
                }
            }
            .opacity(light.isInStandby ? 0.45 : 1.0)
            .disabled(light.isInStandby)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(compact ? 12 : 15)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(StudioTheme.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(StudioTheme.hairline, lineWidth: 1)
        )
    }

    private var modeSegmentedBar: some View {
        HStack(spacing: 4) {
            ForEach(LightPanel.allCases, id: \.self) { tab in
                let selected = light.panel == tab
                Button {
                    light.panel = tab
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 11, weight: .semibold))
                        Text(tab.title)
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .foregroundStyle(selected ? Color.white : Color.white.opacity(0.58))
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(selected ? StudioTheme.cardElevated : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(selected ? StudioTheme.hairlineStrong : Color.clear, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .disabled(light.isBusy || light.isEffectRunning)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.black.opacity(0.35))
        )
    }

    private var brightnessControl: some View {
        let disabled = !light.hasReading || !light.isConnected || light.isBusy || light.isInStandby
        let accent = light.panel == .white ? StudioTheme.amber : previewColor
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "sun.max.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(accent)
                    .accessibilityHidden(true)
                Text("Brightness")
                    .font(.system(size: 13.5, weight: .semibold))
                Spacer()
                Text(light.hasReading ? "\(Int(light.intensity.rounded()))%" : "—")
                    .font(.system(size: 22, weight: .semibold, design: .monospaced))
                    .foregroundStyle(accent)
                    .accessibilityHidden(true)
            }

            StudioSlider(
                value: $light.intensity,
                range: 0...100,
                step: 1,
                trackGradient: LinearGradient(
                    colors: [Color(red: 0.14, green: 0.15, blue: 0.18), accent],
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                isDisabled: disabled,
                onEdit: { light.scheduleLiveSyncIfEnabled() },
                accessibilityLabel: "Brightness",
                accessibilityValue: light.hasReading ? "\(Int(light.intensity.rounded()))%" : "No reading"
            )

            HStack(spacing: 5) {
                ForEach(quickBrightnessSteps, id: \.self) { step in
                    let isCurrent = light.hasReading && Int(light.intensity.rounded()) == step
                    Button("\(step)%") {
                        light.intensity = Double(step)
                        light.scheduleLiveSyncIfEnabled()
                    }
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 3.5)
                    .foregroundStyle(isCurrent ? Color.white : Color.white.opacity(0.72))
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(isCurrent ? accent.opacity(0.28) : Color.white.opacity(0.055))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(isCurrent ? accent.opacity(0.78) : Color.clear, lineWidth: 1)
                    )
                    .buttonStyle(.plain)
                    .disabled(disabled)
                }
            }
        }
    }

    @ViewBuilder
    private var panelControls: some View {
        switch light.panel {
        case .white:
            whiteControls
        case .color:
            hsiControls
        case .rgb:
            rgbPanelControls
        case .effects:
            LightEffectsView(light: light)
        }
    }

    private var whiteControls: some View {
        let disabled = !light.hasTemperature || !light.isConnected || light.isBusy || light.isInStandby
        let kColor = Color.kelvinColor(light.kelvin)
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "thermometer.medium")
                        .font(.system(size: 13))
                        .foregroundStyle(kColor)
                        .accessibilityHidden(true)
                    Text("Color Temperature")
                        .font(.system(size: 13.5, weight: .semibold))
                    Spacer()
                    Text(light.hasTemperature
                         ? "\(Int((light.kelvin / 100).rounded()) * 100) K"
                         : "—")
                        .font(.system(size: 20, weight: .semibold, design: .monospaced))
                        .foregroundStyle(kColor)
                        .accessibilityHidden(true)
                }

                StudioSlider(
                    value: $light.kelvin,
                    range: 2500...10000,
                    step: 100,
                    trackGradient: LinearGradient(
                        stops: [
                            .init(color: Color(red: 1.0, green: 0.62, blue: 0.25), location: 0.0),
                            .init(color: Color(red: 1.0, green: 0.87, blue: 0.68), location: 0.28),
                            .init(color: Color(red: 0.99, green: 0.98, blue: 0.96), location: 0.44),
                            .init(color: Color(red: 0.72, green: 0.86, blue: 1.0), location: 1.0),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    isDisabled: disabled,
                    onEdit: { light.scheduleLiveSyncIfEnabled() },
                    accessibilityLabel: "White temperature",
                    accessibilityValue: light.hasTemperature ? "\(Int(light.kelvin)) K" : "No reading"
                )

                HStack(spacing: 5) {
                    ForEach(quickKelvinSteps, id: \.self) { step in
                        let isCurrent = light.hasTemperature && Int((light.kelvin / 100).rounded()) * 100 == step
                        let pillColor = Color.kelvinColor(Double(step))
                        Button(String(step) + "K") {
                            light.kelvin = Double(step)
                            light.scheduleLiveSyncIfEnabled()
                        }
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 3.5)
                        .foregroundStyle(isCurrent ? Color.white : Color.white.opacity(0.72))
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(isCurrent ? pillColor.opacity(0.24) : Color.white.opacity(0.055))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(isCurrent ? pillColor.opacity(0.75) : Color.clear, lineWidth: 1)
                        )
                        .buttonStyle(.plain)
                        .disabled(disabled)
                    }
                }
            }

            if light.canTint {
                fineSliderRow(
                    title: "Green–Magenta",
                    value: $light.tint,
                    range: -10...10,
                    unit: "",
                    signed: true,
                    centerTick: true,
                    gradient: LinearGradient(
                        colors: [
                            Color(red: 0.36, green: 0.86, blue: 0.48),
                            Color(red: 0.72, green: 0.74, blue: 0.78),
                            Color(red: 0.94, green: 0.44, blue: 0.84),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
            }
        }
    }

    @ViewBuilder
    private var hsiControls: some View {
        if light.canColor {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(hue: light.hue / 360, saturation: light.saturation / 100, brightness: 1))
                        .frame(width: 22, height: 22)
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.white.opacity(0.28), lineWidth: 1))
                    Text("Hue & Saturation")
                        .font(.system(size: 13.5, weight: .semibold))
                    Spacer()
                    ColorPicker("Choose color", selection: selectedColor, supportsOpacity: false)
                        .labelsHidden()
                        .accessibilityLabel("Choose light color")
                }

                if hsiChoseBlack && light.intensity > 0 {
                    Text("For black, set Brightness to 0%, then apply.")
                        .font(.caption)
                        .foregroundStyle(StudioTheme.amber)
                }

                fineSliderRow(
                    title: "Hue",
                    value: sliderInput($light.hue),
                    range: 0...360,
                    unit: "°",
                    gradient: LinearGradient(
                        colors: stride(from: 0.0, through: 1.0, by: 0.125).map {
                            Color(hue: $0, saturation: 0.9, brightness: 1)
                        },
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )

                fineSliderRow(
                    title: "Saturation",
                    value: sliderInput($light.saturation),
                    range: 0...100,
                    unit: "%",
                    gradient: LinearGradient(
                        colors: [
                            Color.white.opacity(0.85),
                            Color(hue: light.hue / 360, saturation: 1, brightness: 1)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )

                HStack(spacing: 8) {
                    Text("Quick")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(quickColorSwatches, id: \.0) { name, h, s in
                        Button {
                            resetColorEntry()
                            light.hue = h
                            light.saturation = s
                            light.scheduleLiveSyncIfEnabled()
                        } label: {
                            Circle()
                                .fill(Color(hue: h / 360, saturation: s / 100, brightness: 1))
                                .frame(width: 20, height: 20)
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.32), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .help(name)
                        .accessibilityLabel(name)
                    }
                    Spacer()
                }
            }
            .disabled(!light.isConnected || light.isBusy || light.isInStandby)
        } else {
            emptyCapabilityView(
                message: light.isConnected
                    ? "Waiting for hue and saturation from the light."
                    : "Connect the light to read its HSI color settings.",
                buttonTitle: "Load color settings",
                action: light.refreshPanel
            )
        }
    }

    @ViewBuilder
    private var rgbPanelControls: some View {
        if light.canRGB {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(.sRGB, red: light.red / 255, green: light.green / 255, blue: light.blue / 255))
                        .frame(width: 22, height: 22)
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.white.opacity(0.28), lineWidth: 1))
                    Text("RGB Channels")
                        .font(.system(size: 13.5, weight: .semibold))
                    Spacer()
                    TextField("RRGGBB", text: hexColor)
                        .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .frame(width: 86)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(Color.black.opacity(0.38))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .strokeBorder(hexIssue == nil ? StudioTheme.hairlineStrong : StudioTheme.amber, lineWidth: 1)
                        )
                        .accessibilityLabel("RGB hex color")
                    ColorPicker("Choose RGB color", selection: pickedRGB, supportsOpacity: false)
                        .labelsHidden()
                        .accessibilityLabel("Choose RGB color")
                }

                if let hexIssue {
                    Text(hexIssue)
                        .font(.caption)
                        .foregroundStyle(StudioTheme.amber)
                }

                fineSliderRow(
                    title: "Red",
                    value: sliderInput($light.red),
                    range: 0...255,
                    unit: "",
                    gradient: LinearGradient(
                        colors: [Color(red: 0.16, green: 0.12, blue: 0.13), Color(red: 1.0, green: 0.24, blue: 0.24)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                fineSliderRow(
                    title: "Green",
                    value: sliderInput($light.green),
                    range: 0...255,
                    unit: "",
                    gradient: LinearGradient(
                        colors: [Color(red: 0.12, green: 0.16, blue: 0.13), Color(red: 0.24, green: 0.92, blue: 0.44)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                fineSliderRow(
                    title: "Blue",
                    value: sliderInput($light.blue),
                    range: 0...255,
                    unit: "",
                    gradient: LinearGradient(
                        colors: [Color(red: 0.12, green: 0.14, blue: 0.18), Color(red: 0.26, green: 0.62, blue: 1.0)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
            }
            .disabled(!light.isConnected || light.isBusy || light.isInStandby)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                emptyCapabilityView(
                    message: light.isConnected
                        ? "Waiting for red, green, and blue from the light."
                        : "Connect the light to read its RGB settings.",
                    buttonTitle: "Load RGB settings",
                    action: light.refreshPanel
                )
                if light.canColor {
                    Button("Switch to HSI Picker") { light.panel = .color }
                        .buttonStyle(StudioPillButtonStyle(tone: .neutral, compact: true))
                        .disabled(!light.isConnected || light.isBusy)
                }
            }
        }
    }

    private func emptyCapabilityView(message: String, buttonTitle: String, action: @escaping () -> Void) -> some View {
        HStack {
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Button(buttonTitle, action: action)
                .buttonStyle(StudioPillButtonStyle(tone: .neutral, compact: true))
                .disabled(!light.isConnected || light.isBusy)
        }
        .padding(.vertical, 6)
    }

    private func fineSliderRow(title: String, value: Binding<Double>, range: ClosedRange<Double>,
                               unit: String, signed: Bool = false, centerTick: Bool = false,
                               gradient: LinearGradient) -> some View {
        let disabled = !light.isConnected || light.isBusy || light.isInStandby
        let intVal = Int(value.wrappedValue.rounded())
        let formatted = signed && intVal > 0 ? "+\(intVal)\(unit)" : "\(intVal)\(unit)"
        return HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.75))
                .frame(width: 96, alignment: .leading)

            StudioSlider(
                value: Binding(
                    get: { value.wrappedValue },
                    set: { newValue in
                        resetColorEntry()
                        value.wrappedValue = newValue
                    }
                ),
                range: range,
                step: 1,
                trackGradient: gradient,
                centerTick: centerTick,
                isDisabled: disabled,
                onEdit: { light.scheduleLiveSyncIfEnabled() },
                accessibilityLabel: title,
                accessibilityValue: formatted
            )

            Text(formatted)
                .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                .foregroundStyle(Color.white.opacity(0.88))
                .frame(width: 44, alignment: .trailing)
                .accessibilityHidden(true)
        }
    }

    // MARK: - Pinned Action Footer

    private func actionFooter(wide: Bool) -> some View {
        Group {
            if wide {
                HStack(spacing: 10) {
                    footerQuickButtons
                    Rectangle()
                        .fill(StudioTheme.hairline)
                        .frame(width: 1, height: 18)
                    footerStatusRow
                    Spacer(minLength: 6)
                    applyActionButton
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    footerStatusRow
                    HStack(spacing: 8) {
                        footerQuickButtons
                        Spacer()
                        applyActionButton
                    }
                }
            }
        }
    }

    private var footerStatusRow: some View {
        HStack(alignment: .center, spacing: 7) {
            if light.isBusy || light.isScanning {
                ProgressView().controlSize(.small)
            } else {
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 6.5, height: 6.5)
            }
            Text(light.status)
                .font(.system(size: 12))
                .foregroundStyle(Color.white.opacity(0.68))
                .lineLimit(1)
                .truncationMode(.tail)
                .help(light.status)
                .accessibilityLabel("Status, " + light.status)

            if let remaining = light.standbyCountdownRemaining {
                Label(StandbyOptionsPopover.formatCountdown(remaining), systemImage: "timer")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(StudioTheme.standbyAccent)
            }
        }
    }

    private var footerQuickButtons: some View {
        HStack(spacing: 8) {
            Button(action: light.dimToTen) {
                Label("10% Dim", systemImage: "sun.min")
            }
            .buttonStyle(StudioPillButtonStyle(tone: .neutral, compact: true))
            .accessibilityLabel("Set brightness to ten percent")
            .help("Set brightness to 10% immediately")
            .disabled(!light.isConnected || !light.hasReading || light.isBusy || light.isInStandby)
            .opacity((!light.isConnected || !light.hasReading || light.isBusy || light.isInStandby) ? 0.45 : 1)

            Button {
                preferences.liveSync.toggle()
            } label: {
                Label("Live", systemImage: preferences.liveSync ? "bolt.fill" : "bolt")
            }
            .buttonStyle(StudioPillButtonStyle(tone: preferences.liveSync ? .standby : .neutral, compact: true))
            .help("When enabled, slider drags push directly to the light without clicking Apply")
        }
    }

    @ViewBuilder
    private var applyActionButton: some View {
        if light.panel != .effects {
            let applyDisabled = !light.canApply || light.isBusy || light.isEffectRunning ||
                (light.panel == .rgb && hexIssue != nil) ||
                (light.panel == .color && hsiChoseBlack && light.intensity > 0)
            Button {
                hexDraft = nil
                hsiChoseBlack = false
                light.apply()
            } label: {
                HStack(spacing: 6) {
                    if light.hasUnappliedChanges && !applyDisabled {
                        Circle()
                            .fill(Color(red: 0.08, green: 0.06, blue: 0.02))
                            .frame(width: 6, height: 6)
                    }
                    Text("Apply to light")
                }
            }
            .keyboardShortcut(.return, modifiers: [.command])
            .buttonStyle(StudioPillButtonStyle(tone: .amber))
            .disabled(applyDisabled)
            .opacity(applyDisabled ? 0.42 : 1)
        }
    }

    private var statusDotColor: Color {
        if !light.isConnected { return Color.white.opacity(0.32) }
        if light.isInStandby { return StudioTheme.standbyAccent }
        if light.hasUnappliedChanges { return StudioTheme.amber }
        return StudioTheme.emerald
    }

    // MARK: - Color Entry Helpers

    private var selectedColor: Binding<Color> {
        Binding {
            Color(hue: light.hue / 360, saturation: light.saturation / 100, brightness: 1)
        } set: { color in
            guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
            stageHSI(rgb)
            light.scheduleLiveSyncIfEnabled()
        }
    }

    private func sliderInput(_ value: Binding<Double>) -> Binding<Double> {
        Binding(get: { value.wrappedValue }, set: {
            resetColorEntry()
            value.wrappedValue = $0
        })
    }

    private var pickedRGB: Binding<Color> {
        Binding {
            Color(.sRGB, red: light.red / 255, green: light.green / 255, blue: light.blue / 255)
        } set: { color in
            guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
            hexDraft = nil
            light.red = (min(1, max(0, rgb.redComponent)) * 255).rounded()
            light.green = (min(1, max(0, rgb.greenComponent)) * 255).rounded()
            light.blue = (min(1, max(0, rgb.blueComponent)) * 255).rounded()
            light.scheduleLiveSyncIfEnabled()
        }
    }

    private var hexColor: Binding<String> {
        Binding {
            if let hexDraft { return hexDraft }
            return String(format: "#%02X%02X%02X", Int(light.red), Int(light.green), Int(light.blue))
        } set: { input in
            hexDraft = input
            guard let value = hexValue(input) else { return }
            light.red = Double((value >> 16) & 255)
            light.green = Double((value >> 8) & 255)
            light.blue = Double(value & 255)
            light.scheduleLiveSyncIfEnabled()
        }
    }

    private func hexValue(_ input: String) -> UInt32? {
        var digits = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if digits.hasPrefix("#") { digits.removeFirst() }
        guard digits.count == 6, digits.allSatisfy(\.isHexDigit) else { return nil }
        return UInt32(digits, radix: 16)
    }

    private var hexIssue: String? {
        guard let hexDraft else { return nil }
        return hexValue(hexDraft) == nil ? "Enter six hex digits, such as #FF8800." : nil
    }

    private func resetColorEntry() {
        hexDraft = nil
        hsiChoseBlack = false
    }

    private func stageHSI(_ rgb: NSColor) {
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var value: CGFloat = 0
        rgb.getHue(&hue, saturation: &saturation, brightness: &value, alpha: nil)
        hsiChoseBlack = value <= 0
        guard value > 0 else { return }
        if saturation > 0 { light.hue = (hue * 360).rounded() }
        light.saturation = (saturation * 100).rounded()
    }
}
