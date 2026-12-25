# PulseView 0.4.2 PVLA toolbar + trigger popup

Jetson PulseView **0.4.2** leaves three main-window tool buttons blank: the icons are SVG resources or `QIcon::fromTheme` names that Yaru/Adwaita resolve to empty symbolic glyphs (the PNG fallback is then ignored).

| Toolbar button | Stock 0.4.2 icon | What it actually does |
|---|---|---|
| **Add protocol decoder** | `add-decoder.svg` | Stock decoder selector (UART / I2C / SPI / Parallel / `pvla_counter`). Unchanged. |
| **Pattern / decoder trigger (PVLA)** | *(none in stock)* | New. Opens the undocked one-shot pattern / decoder applet. **Hidden unless Connect driver is `pvla`.** |
| **Configure Channels** | `channels.svg` | Enable/disable traces. Not a trigger. |
| **Show Cursors** | `show-cursors.svg` | Time cursors (`c`). Often the “what does this do?” blank. |

This overlay installs **24×24 PNG** assets and **tooltips**, and a PVLA-only undocked trigger window. Zoom in/out/fit also use bundled PNGs (those three look blank on a file session when `fromTheme("zoom-in")` wins).

`fx2lafw` and `sipeed-slogic-analyzer` keep stock USB backends. The trigger button is not shown for them. Stock Add decoder stays; nothing auto-adds Parallel.

The popup is **one-shot** (existing Run). Protocol: pattern / i2c / spi / uart / parallel. Match: any 8-bit value (hex `0x54` and decimal `54` both obvious) or stock PD output (I2C address **and** data, SPI, UART, Parallel). Trigger line 0–100%. Hardware recipe: 1–4 sequential FPGA stages, per-channel `x/0/1/r/f/e`, pulse-width min/max. Native PulseView channel triggers also map in the `pvla` driver. Decoder-output match stays host-side. Host recipe: `~/.local/share/pulseview/pvla-trigger-recipe.json`.
