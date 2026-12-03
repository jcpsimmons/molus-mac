# MOLUS Remote

A native macOS Bluetooth controller for the ZHIYUN MOLUS X100 RGB (PLX110). Adjust white light, enter an RGB hex color, or run a brightness effect from your Mac.

## Build and connect

Requires macOS 13 or later and Apple’s Xcode Command Line Tools. From the checkout, run:

```sh
bash build.sh
open "build/MOLUS Remote.app"
```

1. Power on the light near the Mac and close any other active controller.
2. Open MOLUS Remote and allow Bluetooth access when macOS asks.
3. Choose the light and click **Connect**. The app reads the fixture before enabling its controls.

When upgrading, quit the earlier version and open the new build. The build script creates a locally signed app for the current Mac’s architecture.

## Controls

| Control | What it does |
| --- | --- |
| **RGB** | Enter a six-digit color such as `#FF8000`, use the color picker, or set each red, green, and blue channel from 0 to 255. Click **Apply to light** to select the fixture’s RGB mode. Global brightness is separate. |
| **HSI** | Choose a hue from 0–360° and saturation from 0–100%. The intensity slider sets the overall brightness. Click **Apply to light** to activate HSI mode. |
| **White** | Adjust the 2,500–10,000 K white temperature. Green–magenta tint appears when the light reports support. Click **Apply to light** to return from color to white. |
| **10% brightness** | Set brightness immediately in the current color mode. During a Mac-generated effect this stops the effect at 10%. **Standby** and **Wake** appear when the fixture reports its power state. |
| **Effects** | Run **Breathe**, **Candlelight**, or **Slow fade**. The Mac varies brightness under the level read at startup. **Stop effect** restores that level, including fractions of a percent. Keep the app connected while the effect runs. |

Opening a tab or editing a color leaves the light at its current setting. **Apply to light** sends the selected values and reads them back. If the firmware omits the active mode, the app reports which channel values it could confirm. A broken connection can leave an effect at its last level. Reconnect to check the fixture.

The X100 RGB also has 18 built-in FX and a music-reactive mode. For those, press the fixture’s **SELECT** dial until **FX** or **MUSIC** appears. The Mac’s three effects run locally. [X100 RGB specifications](https://www.zhiyun-tech.com/en/product/param/1077) · [Fixture manual](https://zhiyun-website-shenzhen.oss-cn-shenzhen.aliyuncs.com/instruction/20250428/1745827211348-TwkXfXAY.pdf#page=25)

## Compatibility

The app checks the selected fixture’s model and ZHIYUN FEE9 service. Each tab queries its own settings. RGB controls require three valid channel readings. HSI requires both hue and saturation. If RGB readback is unavailable, try **HSI**. If the scan is empty, check **System Settings › Privacy & Security › Bluetooth** and scan again.

The packet tests cover public G60 and FIVERAY M20C protocol captures plus synthetic boundary cases. The M20C documents the 0–255 channel encoding. Color, tint, power, and effects still need physical verification across X100 RGB firmware versions. [Lighttime protocol](https://github.com/aaditagrawal/zhiyun-light-control/blob/main/docs/api-contract.md) · [VegaBar command layouts](https://github.com/dasmart/VegaBar/blob/main/PROTOCOL.md) · [M20C RGB packets](https://github.com/kochaika/m20c-ble-api#examples)

## Tests

Run `bash test.sh` to check packet encoding and parsing, mode changes, readback comparisons, and effect brightness limits. These tests run without a nearby light.
