import SwiftUI

struct StudioView: View {
    @ObservedObject var light: BluetoothLight

    private let amber = Color(red: 1, green: 0.77, blue: 0.43)
    private let ice = Color(red: 0.70, green: 0.84, blue: 1)

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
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
            lightControls

            HStack(alignment: .center, spacing: 14) {
                HStack(alignment: .top, spacing: 7) {
                    if light.isBusy || light.isScanning {
                        ProgressView().controlSize(.small)
                    }
                    Text(light.status)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel("Status, " + light.status)
                }
                Spacer(minLength: 0)
                Button("10% brightness", action: light.dimToTen)
                    .accessibilityLabel("Set brightness to ten percent")
                    .help("Set brightness to 10% immediately.")
                    .fixedSize()
                    .disabled(!light.isConnected || !light.hasReading || light.isBusy)
                Button("Apply to light", action: light.apply)
                    .keyboardShortcut(.return, modifiers: [.command])
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!light.canApply || light.isBusy)
            }
        }
        .padding(24)
        .frame(minWidth: 510, idealWidth: 560, maxWidth: .infinity,
               minHeight: 375, idealHeight: 415, maxHeight: .infinity, alignment: .topLeading)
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

    private var lightControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            control(label: "Brightness", icon: "sun.max", value: $light.intensity,
                    available: light.hasReading, range: 0...100, step: 1, unit: "%",
                    low: "0%", high: "100%", tint: amber)
            Divider().overlay(Color.white.opacity(0.12))
            control(label: "White temperature", icon: "thermometer.medium", value: $light.kelvin,
                    available: light.hasTemperature, range: 2500...10000, step: 100, unit: " K",
                    low: "2,500 K", high: "10,000 K", tint: ice)
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(LinearGradient(colors: [Color(red: 0.15, green: 0.17, blue: 0.19),
                                              Color(red: 0.09, green: 0.10, blue: 0.12)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .environment(\.colorScheme, .dark)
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
                .disabled(!available || !light.canApply || light.isBusy)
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
