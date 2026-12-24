# Simulation

```bash
make -C sim/la test
python3 ip/pvla/scripts/tb_pvla_word_packer.py
```

`sim/la` runs the Au capture-top benches, including the PR #42 hard-trigger cases. `-DICARUS` selects the behavioral FIFO model.

`sim/compile_ip.sh` elaborates the catalog IP with Icarus and `sim/xilinx_stubs.v`. That checks hierarchy, not MMCM timing. Vivado remains the synthesis tool.
