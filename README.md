# MOLUS Remote

A small native macOS controller for the ZHIYUN MOLUS X100 RGB (PLX110). It uses the Mac’s Bluetooth radio directly. The app can read brightness, dim to 10%, and adjust white temperature when the light reports it.

## Build and open

Requires macOS 13 or later and Apple's Xcode Command Line Tools. Run these commands inside the checkout.

```sh
bash build.sh
open "build/MOLUS Remote.app"
```

The script produces a locally signed app for the current Mac’s architecture.

## Use the light

1. Power on the X100 RGB near the Mac. If another controller has an active connection, close it.
2. Open MOLUS Remote and allow Bluetooth access when macOS asks.
3. Choose the light and click **Connect**. Wait for brightness to appear.
4. Click **10% brightness** to dim immediately. For other settings, move the sliders and click **Apply to light**.

Only edited settings are sent. The 10% shortcut sends brightness alone. The app checks the device’s reply after each change and displays the reported value. If the light does not reply, reconnect to get a fresh reading.

## Compatibility

The device must expose the ZHIYUN FEE9 control service and identify itself as an X100 RGB or PLX110. Discovery can show other ZHIYUN or Bluetooth Mesh devices. The app checks the selected device’s identity before enabling its controls. White temperature becomes available only after a valid temperature reading. The current version supports brightness and white temperature. RGB color and effects are outside this version.

Bluetooth framing and test vectors are based on public G60 protocol documentation. Passing those tests validates the codec; hardware behavior can vary by model and firmware. The app does not reset the fixture or change its mesh registration. If discovery is empty, check **System Settings › Privacy & Security › Bluetooth**, make sure the light is on, and click **Scan**.

See the [X100 RGB manual](https://zhiyun-website-shenzhen.oss-cn-shenzhen.aliyuncs.com/instruction/20250428/1745827211348-TwkXfXAY.pdf), [Lighttime’s protocol reference](https://github.com/aaditagrawal/zhiyun-light-control/blob/main/docs/api-contract.md) and [VegaBar’s protocol notes](https://github.com/dasmart/VegaBar/blob/main/PROTOCOL.md).

## Check the protocol

```sh
mkdir -p build
xcrun swiftc -module-cache-path build/ModuleCache Sources/LightProtocol.swift Tests/ProtocolTests.swift -o build/protocol-tests
build/protocol-tests
```
