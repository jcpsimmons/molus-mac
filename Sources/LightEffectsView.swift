import SwiftUI

struct LightEffectsView: View {
    @ObservedObject var light: BluetoothLight

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Picker("Mac-generated effect", selection: $light.selectedEffect) {
                    ForEach(LightEffect.allCases) { effect in
                        Text(effect.rawValue).tag(effect)
                    }
                }
                .disabled(light.isEffectRunning)
                if light.isEffectRunning {
                    Button("Stop effect", action: light.stopEffect)
                } else {
                    Button("Start effect", action: light.startEffect)
                        .disabled(!light.effectReady || light.isBusy)
                }
            }
            Text("Effects peak at the starting brightness. Stop restores that level.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Text("Choose FX or Music on the fixture to use its built-in modes.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}
