# Contributing

PVLA is an internal FPGA logic-analyzer IP. Keep changes reviewable, SRAM-safe, and license-clean.

## Ground rules

1. Do not add DDR3/MIG capture paths to the core IP. Host designs keep DDR.
2. Do not add QSPI / flash programming flows. Bitstreams load to SRAM only.
3. Keep `ip/`, `sim/`, `host/`, `examples/`, and `docs/` MIT-licensed.
4. Keep GPL-3 libsigrok / PulseView / Sipeed sources inside `drivers/libsigrok-pvla-gpl/`.
5. Do not commit secrets, tokens, private keys, or machine-local credentials.
6. Hardware loads happen only after a Verilog review of the exact RTL being built.

## Before you open a change

```bash
python3 ip/pvla/scripts/check_pvla_ip.py
python3 ip/pvla/scripts/tb_pvla_word_packer.py
iverilog -g2012 -o /tmp/tb_pvla_samp_clk.vvp ip/pvla/scripts/tb_pvla_samp_clk.v ip/pvla/hdl/pvla_samp_clk.v && vvp /tmp/tb_pvla_samp_clk.vvp
make -C sim/la test
python3 host/ft601-capture/ft601_capture.py --self-test
python3 host/ft601-loopback/ft601_loopback.py --self-test
make -C drivers/libsigrok-pvla-gpl test
```

Vivado catalog / Block Design smoke tests need a Vivado install. Note the Vivado version in the change description.

## Pull requests

- Describe which capture width/rate, trigger path, and host tool you touched.
- If RTL changed, say whether the bitstream is safe to SRAM-load.
- If you touch `drivers/libsigrok-pvla-gpl/`, keep the GPL README and `LICENSE-GPLv3` in that directory.
