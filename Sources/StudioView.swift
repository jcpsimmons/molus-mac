import AppKit
import SwiftUI

struct StudioView: View {
    @ObservedObject var light: BluetoothLight
    @State private var hexDraft: String?
    @State private var hsiChoseBlack = false

    private let amber = Color(red: 1, green: 0.77, blue: 0.43)
    private let ice = Color(red: 0.70, green: 0.84, blue: 1)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text("MOLUS X100 RGB")
                        .font(.system(size: 24, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Label(light.isConnected ? "Connected" : "Disconnected",
                          systemImage: light.isConnected ? "link" : "link.slash")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                deviceControls
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 8)
            .fixedSize(horizontal: false, vertical: true)

            GeometryReader { viewport in
                ScrollView(.vertical) {
                    lightControls(wide: viewport.size.width >= 800)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 6)
                }
            }

            Divider()
            actionFooter
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(minWidth: 460, idealWidth: 560, maxWidth: .infinity,
               minHeight: 320, idealHeight: 490, maxHeight: .infinity)
        .onChange(of: light.panel) { _ in resetColorEntry() }
        .onChange(of: light.canRGB) { _ in hexDraft = nil }
        .onChange(of: light.canColor) { _ in hsiChoseBlack = false }
        .onChange(of: light.selectedID) { _ in resetColorEntry() }
    }

    private var actionFooter: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 7) {
                if light.isBusy || light.isScanning {
                    ProgressView().controlSize(.small)
                }
                Text(light.status)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .help(light.status)
                    .accessibilityLabel("Status, " + light.status)
            }
            HStack {
                Button("10% brightness", action: light.dimToTen)
                    .accessibilityLabel("Set brightness to ten percent")
                    .help("Set brightness to 10% immediately.")
                    .disabled(!light.isConnected || !light.hasReading || light.isBusy || light.powerEnabled == false)
                if let powered = light.powerEnabled {
                    Button(powered ? "Standby" : "Wake", action: light.togglePower)
                        .disabled(!light.isConnected || light.isBusy || light.isEffectRunning)
                }
                Spacer()
                if light.panel != .effects {
                    Button("Apply to light") {
                        hexDraft = nil
                        hsiChoseBlack = false
                        light.apply()
                    }
                        .keyboardShortcut(.return, modifiers: [.command])
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(!light.canApply || light.isBusy || light.isEffectRunning ||
                                  (light.panel == .rgb && hexIssue != nil) ||
                                  (light.panel == .color && hsiChoseBlack && light.intensity > 0))
                }
            }
        }
    }

    private var deviceControls: some View {
        HStack(spacing: 8) {
            Picker("Light", selection: $light.selectedID) {
                Text(light.devices.isEmpty ? "No lights found" : "Choose a light")
                    .tag(nil as UUID?)
                ForEach(light.devices) { device in
                    Text(device.name).tag(Optional(device.id))
                }
            }
            .labelsHidden()
            .accessibilityLabel("Nearby lights")
            .frame(maxWidth: .infinity)
            .disabled(light.isConnected || light.isBusy || light.devices.isEmpty)

            Button(action: light.scan) {
                Label("Scan", systemImage: "arrow.clockwise")
            }
            .disabled(light.isConnected || light.isBusy || light.isScanning)
            if light.isConnected {
                Button("Disconnect", action: light.disconnect)
            } else {
                Button("Connect", action: light.connect)
                    .disabled(light.selectedID == nil || light.isBusy)
            }
        }
    }

    private var brightnessControl: some View {
        control(label: "Brightness", icon: "sun.max", value: $light.intensity,
                available: light.hasReading, range: 0...100, step: 1, unit: "%",
                low: "0%", high: "100%", tint: amber)
    }

    private func lightControls(wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Controls", selection: $light.panel) {
                Text("White").tag(LightPanel.white)
                Text("HSI").tag(LightPanel.color)
                Text("RGB").tag(LightPanel.rgb)
                Text("Effects").tag(LightPanel.effects)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(light.isBusy || light.isEffectRunning)
            if wide && light.panel != .effects {
                HStack(alignment: .top, spacing: 20) {
                    brightnessControl.frame(width: 240)
                    Divider()
                    VStack(alignment: .leading, spacing: 12) { panelControls }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                if light.panel != .effects {
                    brightnessControl
                    Divider()
                }
                panelControls
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(LinearGradient(colors: [Color(red: 0.15, green: 0.17, blue: 0.19),
                                              Color(red: 0.09, green: 0.10, blue: 0.12)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private var panelControls: some View {
        switch light.panel {
        case .white:
            control(label: "White temperature", icon: "thermometer.medium", value: $light.kelvin,
                    available: light.hasTemperature, range: 2500...10000, step: 100, unit: " K",
                    low: "2,500 K", high: "10,000 K", tint: ice)
            if light.canTint {
                fineControl("Green–magenta tint", value: $light.tint, range: -10...10,
                            unit: "", tint: Color(red: 0.92, green: 0.72, blue: 0.89))
            }
        case .color:
            if light.canColor {
                VStack(spacing: 10) {
                    HStack {
                        Label("Hue and saturation", systemImage: "paintpalette").font(.headline)
                        Spacer()
                        ColorPicker("Choose color", selection: selectedColor, supportsOpacity: false)
                            .labelsHidden()
                            .accessibilityLabel("Choose light color")
                    }
                    Text(hsiChoseBlack && light.intensity > 0 ?
                         "For black, set Brightness to 0%, then apply." :
                         "The picker sets hue and saturation. Brightness is controlled separately.")
                        .font(.caption)
                        .foregroundStyle(hsiChoseBlack && light.intensity > 0 ? amber : Color.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    fineControl("Hue", value: sliderInput($light.hue), range: 0...360, unit: "°",
                                tint: Color(hue: light.hue / 360, saturation: 0.6, brightness: 1))
                    fineControl("Saturation", value: sliderInput($light.saturation), range: 0...100, unit: "%",
                                tint: ice)
                }
                .disabled(!light.isConnected || light.isBusy)
            } else {
                HStack {
                    Text(light.isConnected ? "Waiting for hue and saturation from the light." :
                         "Connect the light to read its color settings.")
                        .font(.callout)
                    Spacer()
                    Button("Load color settings", action: light.refreshPanel)
                        .disabled(!light.isConnected || light.isBusy)
                }
            }
        case .rgb:
            if light.canRGB {
                rgbControls
                    .disabled(!light.isConnected || light.isBusy)
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    Text(light.isConnected ? "Waiting for red, green and blue from the light." :
                         "Connect the light to read its RGB settings.")
                        .font(.callout)
                    HStack {
                        Button("Load RGB settings", action: light.refreshPanel)
                        if light.canColor {
                            Button("Use HSI color picker") { light.panel = .color }
                        }
                    }
                    .disabled(!light.isConnected || light.isBusy)
                }
            }
        case .effects:
            LightEffectsView(light: light)
            if light.isEffectRunning {
                Text("Stop the effect to switch modes.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var selectedColor: Binding<Color> {
        Binding {
            Color(hue: light.hue / 360, saturation: light.saturation / 100, brightness: 1)
        } set: { color in
            guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
            stageHSI(rgb)
        }
    }

    private var rgbControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("RGB channels", systemImage: "slider.horizontal.3").font(.headline)
                Spacer()
                Text("Hex").font(.callout)
                TextField("RRGGBB", text: hexColor)
                    .font(.system(.body, design: .monospaced))
                    .frame(width: 90)
                    .accessibilityLabel("RGB hex color")
                ColorPicker("Choose RGB color", selection: pickedRGB, supportsOpacity: false)
                    .labelsHidden()
                    .accessibilityLabel("Choose RGB color")
            }
            Text(hexIssue ?? "Hex sets the three RGB channels. Brightness is controlled separately.")
                .font(.caption)
                .foregroundStyle(hexIssue == nil ? Color.secondary : amber)
            fineControl("Red", value: sliderInput($light.red), range: 0...255, unit: "", tint: .red)
            fineControl("Green", value: sliderInput($light.green), range: 0...255, unit: "", tint: .green)
            fineControl("Blue", value: sliderInput($light.blue), range: 0...255, unit: "", tint: ice)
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

    private func fineControl(_ title: String, value: Binding<Double>, range: ClosedRange<Double>,
                             unit: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.callout)
                .frame(width: 118, alignment: .leading)
            Slider(value: Binding(get: { value.wrappedValue }, set: { newValue in
                resetColorEntry()
                value.wrappedValue = newValue
            }), in: range, step: 1)
                .tint(tint)
                .accessibilityLabel(title)
                .accessibilityValue("\(Int(value.wrappedValue))\(unit)")
                .disabled(!light.isConnected || light.isBusy)
            Text("\(Int(value.wrappedValue))\(unit)")
                .font(.system(.callout, design: .monospaced))
                .frame(width: 45, alignment: .trailing)
                .accessibilityHidden(true)
        }
    }

    private func control(label: String, icon: String, value: Binding<Double>,
                         available: Bool, range: ClosedRange<Double>, step: Double, unit: String,
                         low: String, high: String, tint: Color) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .foregroundStyle(tint)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                Text(label).font(.headline)
                Spacer()
                Text(available ? value.wrappedValue.formatted(.number.precision(.fractionLength(0))) + unit : "—")
                    .font(.system(size: 21, weight: .medium, design: .monospaced))
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
            }
            Slider(value: value, in: range, step: step)
                .tint(tint)
                .accessibilityLabel(label)
                .accessibilityValue(available ? "\(Int(value.wrappedValue))\(unit)" : "No reading")
                .disabled(!available || !light.isConnected || light.isBusy)
            HStack {
                Text(low)
                Spacer()
                Text(high)
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        }
    }
}
