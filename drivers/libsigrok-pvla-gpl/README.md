# libsigrok / PulseView overlay (GPL-3.0-or-later)

This directory is **not** covered by the repository MIT license.

It contains:

- The `pvla` libsigrok 0.5.2 hardware driver (GPL-3, because it is a libsigrok plugin)
- PulseView 0.4.2 overlay sources and patches
- Vendored Sipeed `sipeed-slogic-analyzer` sources from [sipeed/libsigrok](https://github.com/sipeed/libsigrok) branch `slogic-dev` (GPL-3)
- A vendored libsigrok 0.5.2 source tarball used by the install scripts

License text: [LICENSE-GPLv3](LICENSE-GPLv3).

Do not copy these files into `ip/`, `host/`, `sim/`, or `examples/`. The MIT host can still export `.sr` files for PulseView without building this overlay.

## Install (Jetson / Linux, PulseView 0.4.2)

```bash
make -C drivers/libsigrok-pvla-gpl test
./drivers/libsigrok-pvla-gpl/install-jetson.sh
sudo cp drivers/libsigrok-pvla-gpl/udev/60-libsigrok-pvla.rules /etc/udev/rules.d/
./drivers/libsigrok-pvla-gpl/pulseview-pvla
```

Connect → Scan should list **PVLA Alchitry Au V2 Ft+**. Do not apt-upgrade PulseView past 0.4.2.

Sipeed SLogic16U3 support is optional bench tooling for a separate USB analyzer. It is vendored only so one PulseView Connect list can show that device next to PVLA.
