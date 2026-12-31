import SwiftUI

struct KeyLightView: View {
    @ObservedObject var store: KeyLightStore

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Label("Elgato Key Lights", systemImage: "wifi")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                Spacer()
                Button { store.refresh() } label: {
                    Label("Rescan", systemImage: "arrow.clockwise")
                }
            }
            if store.panels.isEmpty {
                Spacer()
                Image(systemName: "light.panel")
                    .font(.system(size: 42)).foregroundStyle(StudioTheme.amber)
                Text("Looking for panels…").font(.title3.bold())
                Text(store.error ?? "Power on your Key Lights on the same network as this Mac. Allow Studio Lights in System Settings → Privacy & Security → Local Network.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .frame(maxWidth: 340).fixedSize(horizontal: false, vertical: true)
                Spacer()
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(store.sorted) { panel in
                            if let state = panel.state {
                                KeyLightCard(store: store, id: panel.id, state: state)
                            } else {
                                HStack {
                                    Text(panel.id)
                                    Spacer()
                                    Text(panel.failed ? "Unavailable · Retrying…" : "Connecting…")
                                        .foregroundStyle(.secondary)
                                }.padding()
                            }
                        }
                    }
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(StudioTheme.windowBottom)
    }
}

private struct KeyLightCard: View {
    let store: KeyLightStore
    let id: String
    let state: KeyLightState

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                EmitterOrb(color: Color.kelvinColor(Double(state.kelvin)), brightness: Double(state.brightness),
                           isConnected: true, isStandby: !state.on)
                Text(id).font(.headline).lineLimit(1).truncationMode(.middle)
                Spacer()
                Toggle("Power", isOn: Binding(get: { state.on }, set: { store.set(id, on: $0) }))
                    .labelsHidden().toggleStyle(.switch).tint(StudioTheme.emerald)
                    .accessibilityLabel("Power for " + id)
            }
            control("Brightness", state.brightness, "%", 0...100, 1, [.gray, .white]) {
                store.set(id, brightness: $0)
            }
            control("Temperature", state.kelvin, " K", 2900...7000, 50, [StudioTheme.amber, .white, StudioTheme.ice]) {
                store.set(id, kelvin: $0)
            }
            Divider()
            HStack {
                Button("Low Fill · 10% · 5600 K") {
                    store.set(id, on: true, brightness: 10, kelvin: 5600)
                }.help("Turn on this panel at 10% and match Studio Key")
                Spacer()
                ForEach([5, 15, 25], id: \.self) { level in
                    Button("\(level)%") { store.set(id, brightness: level) }
                }
            }
        }
        .padding(16)
        .background(StudioTheme.cardFill, in: RoundedRectangle(cornerRadius: 14))
    }

    private func control(_ name: String, _ value: Int, _ unit: String, _ range: ClosedRange<Double>,
                         _ step: Double, _ colors: [Color], update: @escaping (Int) -> Void) -> some View {
        let label = String(value) + unit
        return HStack {
            Text(name).frame(width: 90, alignment: .leading)
            StudioSlider(value: Binding(get: { Double(value) }, set: { update(Int($0.rounded())) }),
                         range: range, step: step,
                         trackGradient: LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing),
                         accessibilityLabel: name + " for " + id, accessibilityValue: label)
            Text(label).monospacedDigit().frame(width: 65, alignment: .trailing)
        }
    }
}
