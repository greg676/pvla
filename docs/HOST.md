# Host tools

MIT tools live in `host/`. GPL PulseView integration lives in `drivers/libsigrok-pvla-gpl/`.

## Capture CLI

```bash
python3 host/ft601-capture/ft601_capture.py --self-test
python3 host/ft601-capture/ft601_capture.py --arm --pattern-byte 0x54 --stages 4 --pretrig 16384 --posttrig 2048 --sr capture.sr
```

`--sr` writes a sigrok v2 session PulseView can open. Stock UART / I2C / SPI / Parallel decoders then run on that file.

## Loopback

```bash
python3 host/ft601-loopback/ft601_loopback.py --self-test
```

## Trigger applet

```bash
python3 host/trigger/pvla_trigger_applet.py
```

One-shot recipe: 8-bit pattern (hex or decimal) or a host decoder match, plus trigger-line percent. Sequential stages are not in this applet.

## PulseView

See `drivers/libsigrok-pvla-gpl/README.md`. That tree is GPL-3. The MIT host can export `.sr` files without building libsigrok.
