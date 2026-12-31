#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"
mkdir -p build
check() {
    local name="$1"
    shift
    xcrun swiftc -module-cache-path build/ModuleCache "$@" -o "build/$name"
    "build/$name"
}
check protocol-tests Sources/LightProtocol.swift Tests/ProtocolTests.swift
check plan-tests Sources/LightProtocol.swift Sources/LightPlan.swift Tests/LightPlanTests.swift
check effect-tests Sources/LightProtocol.swift Sources/LightEffects.swift Tests/EffectTests.swift
check preset-tests Sources/LightProtocol.swift Sources/LightPlan.swift Sources/LightPresets.swift Sources/StandbyPreferences.swift Tests/PresetTests.swift
check connection-policy-tests Sources/LightProtocol.swift Sources/ConnectionPolicy.swift Tests/ConnectionPolicyTests.swift
check key-light-api-tests Sources/KeyLightAPI.swift Sources/KeyLightDiscovery.swift Sources/KeyLightStore.swift Tests/KeyLightAPITests.swift
