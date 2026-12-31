# Studio Lights

A native macOS controller for Elgato Key Lights over Wi-Fi and the ZHIYUN MOLUS X100 RGB (PLX110) over Bluetooth. Control white temperature, tint, HSI, RGB hex color, presets, brightness effects, and hardware standby from a dedicated studio window or the macOS menu bar.

## Build and connect

Requires macOS 13 or later and Apple’s Xcode Command Line Tools. From the checkout, run:

```sh
bash build.sh
open "build/Studio Lights.app"
```

### Elgato panels

Allow Local Network access when prompted. Select **Elgato** to control each panel by its Bonjour name. Panels must already be joined to the same network as the Mac. Discovery continues while the app runs. If a panel is missing, check its power and network, then select **Rescan**.

Use **Low Fill** to turn on one panel at 10% and 5600 K. The individual brightness and temperature sliders leave power unchanged. Each panel also has a power toggle and Low Fill shortcut in the menu bar. MOLUS standby settings only affect the Bluetooth light.

### MOLUS

1. Power on the light near the Mac and close any other active controller (such as ZY Vega).
2. Open Studio Lights and allow Bluetooth access when macOS asks.
3. On subsequent launches, Studio Lights automatically reconnects to your last light (configurable in Standby & Power Options).

The build script creates a locally signed app bundle (including the custom app icon) for the current Mac’s architecture.

## MOLUS controls

| Control | What it does |
| --- | --- |
| **Standby / Wake** (`⇧⌘P`) | Always-visible power toggle in the header and menu bar. Uses the fixture’s native hardware standby (`0x1008`), keeping Bluetooth connected and preserving your brightness and color mode for instant wake. Falls back to 0% brightness dimming if a fixture omits `0x1008`. |
| **Standby Options** | Configure **Standby when Mac sleeps or locks**, optional **Wake when Mac unlocks**, **Enter standby on app quit**, **Auto-standby timer** (`15 min` – `2 hours`), and **Auto-connect**. |
| **Presets** | One-click built-in studio presets (**Studio Key**, **Warm Desk**, **Low Fill**, **Full Daylight**, **Amber Rim**, **Cyber Teal**) plus **Save Current** to store custom presets (right-click a custom preset to delete). Clicking a preset automatically wakes the light if it is in standby. |
| **White** | Adjust 2,500–10,000 K color temperature on a blackbody spectrum slider with quick Kelvin pills (`2700K`–`6500K`) and green–magenta tint (`-10` to `+10`). |
| **HSI** | Choose hue (`0–360°`) on a spectrum slider, saturation (`0–100%`), quick studio color dots, or the macOS color picker. |
| **RGB** | Enter a six-digit hex color such as `#FF7A1A`, use the color picker, or dial individual red, green, and blue channels (`0–255`). |
| **Effects (23)** | Run 23 Mac-driven lighting effects across **Ambient** (Breathe, Candlelight, Slow fade, Fireplace, Campfire, Heartbeat), **Cinema** (Lightning, TV Glow, Paparazzi, Bad Bulb, Welding Arc, Fireworks), **Color** (Aurora, Cyberpunk, Lava Lamp, Ocean Swell, Sunset Drift, Spectrum), and **Sci-Fi & Alert** (Police, Ambulance, Red Alert, Party Strobe, Warp Core) with `0.5×`–`2×` speed control and live hot-swapping. **Stop** restores your exact pre-effect mode, color, and brightness. |
| **Menu Bar Remote** | Quick bulb icon in the macOS menu bar showing live state, **Standby / Wake**, quick brightness steps, and all presets without opening the main window. |

All sliders, quick-step pills, hex/color inputs, presets, and effect cards automatically debounce and sync straight to the light — no separate Apply button required. Clicking a running effect card again (or **Stop**) restores your exact pre-effect lighting.

The X100 RGB also has 18 built-in FX and a music-reactive mode accessible from the fixture’s **SELECT** dial. [X100 RGB specifications](https://www.zhiyun-tech.com/en/product/param/1077) · [Fixture manual](https://zhiyun-website-shenzhen.oss-cn-shenzhen.aliyuncs.com/instruction/20250428/1745827211348-TwkXfXAY.pdf#page=25)

## Hardware protocol verification

Verified directly against a physical ZHIYUN MOLUS X100 RGB (`PLX110`, firmware `1.6.0`) over BLE GATT service `FEE9`:

- Hardware standby (`0x1008`): `0` enters standby while preserving brightness and keeping BLE connected; `1` wakes the fixture.
- Active mode query (`0x1203`), battery / external DC power status (`0x1201`), and firmware version (`0x8001`).
- Brightness (`0x1001`), CCT (`0x1002`), RGB (`0x1003`), Hue (`0x1004`), Saturation (`0x1005`), Tint (`0x1006`), and mode switch (`0x100B` followed by explicit brightness confirmation).

Reference documentation: [Lighttime protocol](https://github.com/aaditagrawal/zhiyun-light-control/blob/main/docs/api-contract.md) · [VegaBar command layouts](https://github.com/dasmart/VegaBar/blob/main/PROTOCOL.md) · [M20C RGB packets](https://github.com/kochaika/m20c-ble-api#examples)

## Tests

Run `bash test.sh` to verify packet encoding/decoding (including `PLX110` hardware captures), mode/readback plans, effect brightness bounds, and preset/standby preference persistence. These tests run offline without a nearby light.
