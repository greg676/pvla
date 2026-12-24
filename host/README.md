# Host (MIT)

CLI and Python utilities for FT601 bring-up, capture, and PulseView export.

| Path | Role |
|---|---|
| `common/` | libusb / D3XX FT601 transport |
| `ft601-loopback/` | 245 loopback checker |
| `ft601-capture/` | LA dump, ARM/QUERY, `.sr` export |
| `trigger/` | One-shot pattern / decoder recipe applet |

GPL PulseView / libsigrok integration is **not** in this directory. See `drivers/libsigrok-pvla-gpl/`.
