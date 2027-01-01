#!/usr/bin/env python3
"""Structural check for the PVLA Vivado IP (no Vivado required)."""
from __future__ import annotations

import re
import xml.etree.ElementTree as _ET
import sys
from pathlib import Path

IP = Path(__file__).resolve().parents[1]
REPO = IP.parents[1]
AU = REPO / "examples" / "alchitry-au-v2"
BOARD = REPO / "ip" / "boards" / "greg676" / "alchitry_au_v2"

ALPHA_DATA_0_13 = [
    "AB13", "AA13", "AA11", "AA10", "AB12", "AB11", "Y14", "W14",
    "AB15", "AA15", "W16", "W15", "AB17", "AB16",
]
V2_DATA_0_13 = [
    "R14", "P14", "R16", "P15", "R17", "P16", "P17", "N17",
    "W17", "V17", "T18", "R18", "AB20", "AA19",
]
AU_DATA_0_13 = [
    "T8", "T7", "T10", "T9", "T5", "R5", "T12", "R12",
    "R7", "R6", "T13", "R13", "R8", "P8",
]
PT_COMMON = {
    "ft_clk": "H4",
    "ft_wakeup": "AB22",
    "ft_reset": "AB21",
    "ft_rxf": "N2",
    "ft_txe": "P2",
    "ft_oe": "AB18",
    "ft_rd": "AA18",
    "ft_wr": "E3",
}
AU_COMMON = {
    "ft_clk": "D4",
    "ft_wakeup": "N6",
    "ft_reset": "M6",
    "ft_rxf": "L2",
    "ft_txe": "L3",
    "ft_oe": "P9",
    "ft_rd": "N9",
    "ft_wr": "J1",
}

ERRORS: list[str] = []


def err(msg: str) -> None:
    ERRORS.append(msg)


def must_exist(path: Path) -> None:
    if not path.is_file():
        err(f"missing {path}")


def parse_pkg_pins(xdc: Path) -> dict[str, str]:
    text = xdc.read_text()
    pins: dict[str, str] = {}
    for m in re.finditer(
        r"set_property\s+PACKAGE_PIN\s+(\S+)\s+\[get_ports\s+(\{[^}]+\}|[^\]]+)\]",
        text,
    ):
        pin, port = m.group(1), m.group(2).strip().strip("{}")
        pins[port] = pin
    return pins


def check_xdc_map(xdc: Path, data_0_13: list[str], common: dict[str, str]) -> None:
    pins = parse_pkg_pins(xdc)
    for port, expect in common.items():
        got = pins.get(port)
        if got != expect:
            err(f"{xdc.name}: {port} pin {got!r} != {expect!r}")
    for i, expect in enumerate(data_0_13):
        port = f"ft_data[{i}]"
        got = pins.get(port)
        if got != expect:
            err(f"{xdc.name}: {port} pin {got!r} != {expect!r}")


def main() -> int:
    hdl = [
        "hdl/pvla.v",
        "hdl/pvla_capture.v",
        "hdl/pvla_axi_lite.v",
        "hdl/pvla_word_packer.v",
        "hdl/pvla_clk_wiz.v",
        "hdl/pvla_samp_clk.v",
        "hdl/pvla_internal_src.v",
        "hdl/ft601_sync_fifo.v",
        "hdl/ft601_reset.v",
        "hdl/la_fifo36_fwft.v",
        "hdl/la_pattern_cmp.v",
        "hdl/pvla_seq_trigger.v",
        "hdl/pvla_pretrig_bram.v",
    ]
    xdc = [
        "xdc/ftplus_ft601_pt_alpha.xdc",
        "xdc/ftplus_ft601_pt_v2.xdc",
        "xdc/ftplus_ft601_au_v2.xdc",
        "xdc/ftplus_ft601_timing.xdc",
        "xdc/ftplus_ft601_impl.xdc",
        "xdc/br_bank_a_8ch.xdc",
        "xdc/au_v2_sysclk.xdc",
        "xdc/pt_v2_sysclk.xdc",
    ]
    meta = [
        "component.xml",
        "pvla_vivado_ip.tcl",
        "xgui/pvla_v1_0.tcl",
        "bd/bd.tcl",
        "pvla_v1_0_upgrade.tcl",
        "README.md",
    ]
    for rel in hdl + xdc + meta:
        must_exist(IP / rel)

    ft_bus_dir = REPO / "ip" / "interfaces" / "ft601"
    for rel in ("ft601.xml", "ft601_rtl.xml"):
        p_ft = ft_bus_dir / rel
        must_exist(p_ft)
        if p_ft.is_file():
            try:
                _ET.parse(p_ft)
            except _ET.ParseError as exc:
                err(f"{p_ft} is not well-formed: {exc}")

    must_exist(AU / "tcl" / "pvla_bd_example.tcl")
    PT = REPO / "examples" / "pt-alpha-catalog-ip"
    must_exist(PT / "rtl" / "pvla_pt_alpha_top.v")
    must_exist(PT / "tcl" / "build_pt_alpha_catalog.tcl")
    must_exist(PT / "tcl" / "program_ram.tcl")
    must_exist(PT / "scripts" / "program_sram.sh")
    must_exist(PT / "constraints" / "pt_alpha_board.xdc")
    pt_top = (PT / "rtl" / "pvla_pt_alpha_top.v").read_text()
    if "pvla_0" not in pt_top:
        err("PT_ALPHA example must instantiate catalog IP pvla_0")
    for token in ("HB_TICK_CYCLES", "10_000_000", "HB_BLINKS      = 2", "HB_PAUSE_TICKS = 5", "HB_SLOTS"):
        if token not in pt_top:
            err("PT_ALPHA example LED0 must be the ID 2 blink pattern (2 quick blinks, 0.5 s off); missing %r" % token)
    if "HB_HALF_CYCLES" in pt_top:
        err("PT_ALPHA example LED0 must use the numbered blink-ID pattern, not a fixed-rate heartbeat")
    if "PVLA_BUILD_VERSION" not in pt_top or "4'b0001" not in pt_top:
        err("PT_ALPHA example LED[7:4] must be build version 1")
    pt_build = (PT / "tcl" / "build_pt_alpha_catalog.tcl").read_text()
    for token in (
        "greg676:user:pvla:1.0", "C_BOARD {0}", "C_NUM_CH {8}",
        "C_SAMPLE_MHZ {200}", "C_PRETRIG_BRAM {16}", "C_TRIG_STAGES {4}",
        "xc7a100tfgg484-2", "generate_synth_checkpoint false",
        "get_files pvla_0.xci",
        "REF_NAME == IOBUF", "36",
    ):
        if token not in pt_build:
            err(f"PT_ALPHA catalog build missing {token}")
    if "create_ip_run" in pt_build:
        err("PT_ALPHA catalog build must not OOC-synthesize pvla_0 (create_ip_run)")
    pt_xdc = (PT / "constraints" / "pt_alpha_board.xdc").read_text()
    for pin in ("P19", "P20", "T21", "R19", "V22", "U21", "T20", "W20"):
        if pin not in pt_xdc:
            err(f"PT_ALPHA board XDC missing LED pin {pin}")
    if "ft_data[0]" not in pt_xdc or "AB13" not in pt_xdc or "ft_clk" not in pt_xdc:
        err("PT_ALPHA board XDC must own top-level FT601 PACKAGE_PIN constraints")
    for token in ("set_input_delay", "set_output_delay", "7.400", "0.900", "ft_rxf", "ft_txe"):
        if token not in pt_xdc:
            err(f"PT_ALPHA board XDC missing top-level FT601 timing token {token}")
    pt_ram = (PT / "tcl" / "program_ram.tcl").read_text()
    if "xc7a100t" not in pt_ram or "program_hw_devices" not in pt_ram:
        err("PT_ALPHA program_ram.tcl must be SRAM-only and require xc7a100t")
    pt_sh = (PT / "scripts" / "program_sram.sh").read_text()
    if "--write-sram" not in pt_sh or "--write-flash" not in pt_sh:
        err("program_sram.sh must use --write-sram and refuse --write-flash")
    if "xc7a100t" not in pt_sh:
        err("program_sram.sh must refuse a non-xc7a100t device")
    must_exist(AU / "rtl" / "la" / "la_capture_core.v")
    board_dir = BOARD / "1.0"
    must_exist(board_dir / "board.xml")
    must_exist(board_dir / "part0_pins.xml")
    must_exist(board_dir / "preset.xml")
    must_exist(board_dir / "alchitry_au_v2.png")
    must_exist(BOARD / "xitem.json")

    phy = (IP / "hdl" / "ft601_sync_fifo.v").read_text()
    if "ALWAYS_DRIVE" not in phy:
        err("Au PHY missing ALWAYS_DRIVE (need PR #18 Lucid WR)")
    if "TX_BURST_WORDS" not in phy and "1024" not in phy:
        err("Au PHY missing 4 KiB burst (TX_BURST_WORDS/1024)")
    if "ST_TX_SETUP" in phy:
        err("Au PHY still has ST_TX_SETUP; Lucid WR dropped that state")

    top = (IP / "hdl" / "pvla.v").read_text()
    for param in (
        "C_NUM_CH", "C_SAMPLE_MHZ", "C_SAMPLE_DIV", "C_SAMPLE_CLK_SRC",
        "C_INPUT_PATH", "C_PAD_MODE", "C_PRETRIG_SAMPLES", "C_PRETRIG_BRAM",
        "C_TRIG_STAGES", "C_PHY",
        "C_BOARD", "C_HAS_AXI", "C_INCLUDE_BR_XDC",
    ):
        if f"parameter integer {param}" not in top:
            err(f"pvla.v missing parameter {param}")
    if "C_BOARD           = 2" not in top and "C_BOARD = 2" not in top:
        err("pvla.v default C_BOARD should be AU_V2 (2)")
    if "C_SAMPLE_MHZ      = 200" not in top and "C_SAMPLE_MHZ = 200" not in top:
        err("pvla.v default C_SAMPLE_MHZ should be 200 (8ch advertised, 50 Mword/s USB)")
    if "probe_i" not in top:
        err("pvla.v missing probe_i")
    if "s_axi_awaddr" not in top:
        err("pvla.v missing AXI-lite")
    top_code = "\n".join(
        ln.split("//", 1)[0] for ln in top.splitlines() if not ln.lstrip().startswith("//")
    )
    if re.search(r"mig7|MIG7|ddr3_ui", top_code, re.I):
        err("pvla.v must not instantiate MIG/DDR3")
    if re.search(r"\bneorv32\b", top_code, re.I):
        err("pvla.v must not instantiate NeoRV32")
    if "pvla_clk_wiz" not in top:
        err("pvla.v must instantiate the Clocking Wizard wrapper (pvla_clk_wiz)")
    if "pvla_samp_clk" not in top:
        err("pvla.v must select 100/200/400 through pvla_samp_clk")
    if re.search(r"\bBUFGMUX(_CTRL)?\b", top_code):
        err("pvla.v must not cascade BUFGMUX after the clk_wiz BUFGs (Place 30-120)")

    samp = (IP / "hdl" / "pvla_samp_clk.v").read_text()
    samp_code = "\n".join(
        ln.split("//", 1)[0] for ln in samp.splitlines() if not ln.lstrip().startswith("//")
    )
    if "assign samp_clk = clk200" not in samp_code:
        err("pvla_samp_clk.v must drive samp_clk from clk200 for every C_NUM_CH (runtime width/rate switch)")
    if "C_NUM_CH == 16" in samp_code and "clk100" in samp_code and "assign samp_clk = clk100" in samp_code:
        err("pvla_samp_clk.v must not select clk100 when C_NUM_CH == 16 (halves runtime sample rates)")
    if "clk400" not in samp or "clk200" not in samp or "clk100" not in samp:
        err("pvla_samp_clk.v must expose clk100/clk200/clk400")
    if re.search(r"\bBUFG", samp_code):
        err("pvla_samp_clk.v must not instantiate BUFG/BUFGMUX (clocks are already buffered)")

    packer = (IP / "hdl" / "pvla_word_packer.v").read_text()
    for token in (
        "g_pack4", "g_pack8", "g_pack16", "word_o", "C_NUM_CH",
        "word_o[31:28]", "word_o[31:24]", "word_o[31:16]",
        "nibble_we", "byte_we",
    ):
        if token not in packer:
            err(f"pvla_word_packer.v missing {token}")
    if "IDDR" in packer:
        err("simple packer must not use IDDR (SDR first cut)")

    wiz = (IP / "hdl" / "pvla_clk_wiz.v").read_text()
    for token in (
        "MMCME2_ADV", "clk_out1", "clk_out7", "CLKOUT1_USED", "CLKOUT7_USED",
        "CLKIN1_PERIOD",
    ):
        if token not in wiz:
            err(f"pvla_clk_wiz.v missing {token}")

    cap = (IP / "hdl" / "pvla_capture.v").read_text()
    if "C_PHY" not in cap or "ft601_sync_fifo" not in cap:
        err("pvla_capture.v must wrap FT601 PHY")
    if "m_axis_tdata" not in cap:
        err("pvla_capture.v missing STREAM master")
    for inst in ("u_pack4", "u_pack8", "u_pack16"):
        if inst not in cap:
            err(f"pvla_capture.v must instantiate live {inst} (not generate-one-mode)")
    if re.search(r"pvla_word_packer\s+#\(\s*\.C_NUM_CH\s*\(\s*C_NUM_CH\s*\)", cap):
        err("pvla_capture.v must not generate-one-mode-only; mux u_pack4/8/16 by width")
    if "C_PAD_MODE" not in cap or "ALWAYS_DRIVE" not in cap:
        err("pvla_capture.v must pass C_PAD_MODE as PHY ALWAYS_DRIVE")
    if "la_pattern_cmp" not in cap:
        err("pvla_capture.v must instantiate 8-bit packed-byte compare")
    if "pvla_seq_trigger" not in cap:
        err("pvla_capture.v must instantiate the sequential hardware trigger")
    if "pvla_pretrig_bram" not in cap:
        err("pvla_capture.v must instantiate the circular pre-trigger BRAM")
    if "rx_ready (rx_ready_r)" not in cap and ".rx_ready (rx_ready_r)" not in cap:
        err("pvla_capture.v must clock host OUT (rx_ready from control FSM)")
    if "8'h50" not in cap:
        err("pvla_capture.v missing OUT packet magic 0x50")
    if "OP_CFG" not in cap:
        err("pvla_capture.v must accept host OUT CFG")
    if "ST_STATUS" not in cap:
        err("pvla_capture.v must send status IN after host OUT")
    if "TX_BURST_WORDS" not in cap:
        err("pvla_capture.v must set TX_BURST_WORDS (4 KiB bursts)")
    if "bank_ready" in cap:
        err("pvla_capture.v must not use filled[rd_bank]/bank_ready dump start")
    cap_code = "\n".join(
        ln.split("//", 1)[0] for ln in cap.splitlines() if not ln.lstrip().startswith("//")
    )
    if "dump_hold" in cap_code or re.search(r"\bdump_s\b", cap_code):
        err("pvla_capture.v must not freeze packer/xfer")
    if "u_b0" in cap:
        err("pvla_capture.v must not use independent-bank dump")
    if ".clk          (samp_clk)" not in cap:
        err("pvla_capture.v packers must share samp_clk with the source")
    if "pack_ready &&" not in cap:
        err("pvla_capture.v must gate the wrapping counter on pack_ready")
    if "burst_mem" in cap:
        err("pvla_capture.v must not use inferred burst_mem ping-pong")
    if "ft601_fwft_fifo" in cap:
        err("pvla_capture.v must not use the old echo FWFT starve path")
    if re.search(r"mig7|ddr3", cap_code, re.I):
        err("pvla_capture.v must not instantiate MIG/DDR3")

    live = (AU / "rtl" / "la" / "la_capture_core.v").read_text()
    if ".ALWAYS_DRIVE   (1)" in live or ".ALWAYS_DRIVE (1)" in live:
        err("la_capture_core.v must IOBUF (ALWAYS_DRIVE=0) so host OUT can land")
    if "rx_ready (1'b0)" in live or ".rx_ready (1'b0)" in live:
        err("la_capture_core.v must accept host OUT (not TX-only rx_ready=0)")
    if "queued >= 12'd1024" not in live:
        err("la_capture_core.v must start dump at queued >= 1024")
    if "la_pattern_cmp" not in live:
        err("la_capture_core.v must compare packed D0-D7 in fabric")
    if "ST_STATUS" not in live:
        err("la_capture_core.v must status IN after host OUT")

    timing = (IP / "xdc" / "ftplus_ft601_timing.xdc").read_text()
    if "0.900" not in timing:
        err("timing XDC must document the 0.90 ns output max delay")
    if "get_ports" in timing or "get_clocks" in timing:
        err("IP timing XDC must not query top-level ft_* ports/clocks")
    phy_iobuf = (IP / "hdl" / "ft601_sync_fifo.v").read_text()
    if "IOBUF" not in phy_iobuf:
        err("ft601_sync_fifo.v must instantiate explicit IOBUF pads")

    check_xdc_map(IP / "xdc" / "ftplus_ft601_pt_alpha.xdc", ALPHA_DATA_0_13, PT_COMMON)
    check_xdc_map(IP / "xdc" / "ftplus_ft601_pt_v2.xdc", V2_DATA_0_13, PT_COMMON)
    check_xdc_map(IP / "xdc" / "ftplus_ft601_au_v2.xdc", AU_DATA_0_13, AU_COMMON)

    br = (IP / "xdc" / "br_bank_a_8ch.xdc").read_text()
    if "probe_i[0]" not in br or "B13" not in br:
        err("br_bank_a_8ch.xdc should constrain probe_i, not la_in")

    xml = (IP / "component.xml").read_text()
    for token in (
        "greg676", "pvla", "C_NUM_CH", "C_INPUT_PATH", "C_PAD_MODE",
        "C_SAMPLE_DIV", "C_SAMPLE_CLK_SRC", "probe_i",
        "ftplus_ft601_timing.xdc", "ftplus_ft601_impl.xdc",
        "xgui/pvla_v1_0.tcl", "xilinx:enablement",
        "mmcm_locked_o",
        "hdl/ft601_sync_fifo.v",
        "hdl/la_fifo36_fwft.v",
        "hdl/la_pattern_cmp.v",
        "hdl/pvla_seq_trigger.v",
        "hdl/pvla_pretrig_bram.v",
        "hdl/pvla_word_packer.v", "hdl/pvla_clk_wiz.v", "hdl/pvla_samp_clk.v",
        "hdl/pvla_internal_src.v",
        "C_PRETRIG_BRAM", "C_TRIG_STAGES",
        "4 ch (8 samples/word)", "IOBUF 245",
        "400 MS/s (4ch)", "200 MS/s (8ch)", "100 MS/s (16ch)",
        "50 Mword/s USB",
        "BUSIF_ENABLEMENT.s_axi_aclk", "BUSIF_ENABLEMENT.s_axi_aresetn",
        "PORT_ENABLEMENT.s_axi_aclk", "PORT_ENABLEMENT.sample_clk",
        "PORT_ENABLEMENT.sample_rst_n", "xilinx_blockdiagram",
        "BUSIFPARAM_VALUE.CLK.FREQ_HZ",
        "BUSIF_ENABLEMENT.FT601",
        "ft601_rtl",
    ):
        if token not in xml:
            err(f"component.xml missing {token!r}")
    if "xilinx:fileInfo" in xml:
        err("component.xml must not use nested xilinx:fileInfo (IP_Flow 19-395)")
    if "spirit:isPresent" in xml:
        err("component.xml must not use spirit:isPresent inside spirit:file (IP_Flow 19-395)")
    if "scopedToRef" in xml:
        err("component.xml must not scope PACKAGE_PIN XDCs to the IP instance")
    for banned in (
        "ftplus_ft601_pt_alpha.xdc", "ftplus_ft601_pt_v2.xdc",
        "ftplus_ft601_au_v2.xdc", "au_v2_sysclk.xdc", "pt_v2_sysclk.xdc",
        "br_bank_a_8ch.xdc",
    ):
        if banned in xml:
            err(f"component.xml must not package board pin XDC {banned}")
    if "platforms/alchitry-" in xml:
        err("component.xml must not reference platform RTL paths")
    if "BUSIF_ENABLEMENT.s_axi_aclk" in xml and "C_HAS_AXI" not in xml.split("BUSIF_ENABLEMENT.s_axi_aclk")[1][:400]:
        err("s_axi_aclk bus enablement must depend on C_HAS_AXI")
    m_has = re.search(
        r'PARAM_VALUE.C_HAS_AXI" spirit:choiceRef="choice_list_bool">(\d+)',
        xml,
    )
    if m_has and m_has.group(1) != "0":
        err("component.xml default C_HAS_AXI must stay 0")
    if "BOARD.ASSOCIATED_PARAM" in xml:
        err("component.xml must not set BOARD.ASSOCIATED_PARAM")
    check_xdc_enablement(xml)

    phy_code = "\n".join(
        ln.split("//", 1)[0] for ln in phy.splitlines() if not ln.lstrip().startswith("//")
    )
    if re.search(r"can_wr\s*=.*ft_txe", phy_code):
        err("ft601_sync_fifo.v must gate can_wr from registered txe_r, not live ft_txe")
    if "txe_r == 1'b0" not in phy and "(txe_r == 1'b0)" not in phy:
        err("ft601_sync_fifo.v must use registered txe_r for write enable")

    packer_code = "\n".join(
        ln.split("//", 1)[0] for ln in packer.splitlines() if not ln.lstrip().startswith("//")
    )
    if re.search(r"if\s*\(\s*rst\s*\|\|\s*!arm\s*\)", packer_code):
        err("pvla_word_packer.v must not combo-reset on rst||!arm (400 MHz pack4 path)")
    if "rst_r" not in packer:
        err("pvla_word_packer.v must register reset for the 400 MHz pack4 path")

    impl = (IP / "xdc" / "ftplus_ft601_impl.xdc").read_text()
    if "foreach" in impl:
        err("ftplus_ft601_impl.xdc must not use foreach (Designutils 20-1307)")
    if "-quiet" not in impl:
        err("ftplus_ft601_impl.xdc must -quiet empty get_cells lists (Common 17-55)")
    if "be_i_r_reg" not in impl or "be_o_r_reg" not in impl:
        err("ftplus_ft601_impl.xdc must still name BE IOB registers")

    gui = (IP / "xgui" / "pvla_v1_0.tcl").read_text()
    for token in (
        "C_NUM_CH", "C_PHY", "C_BOARD", "C_INPUT_PATH", "C_PAD_MODE",
        "C_SAMPLE_DIV", "C_SAMPLE_CLK_SRC", "C_PRETRIG_BRAM", "C_TRIG_STAGES",
        "init_gui", "usb_Mword",
        "400/200/100", "50 Mword/s", "Clocking Wizard",
    ):
        if token not in gui:
            err(f"xgui missing {token}")

    pkg = (IP / "pvla_vivado_ip.tcl").read_text()
    if "ipx::package_project" not in pkg:
        err("packager must call ipx::package_project")
    if "ftplus_ft601_timing.xdc" not in pkg or "ftplus_ft601_impl.xdc" not in pkg:
        err("packager must include FT601 timing and impl XDCs")
    if "pvla_add_xdc xdc/ftplus_ft601_pt_alpha.xdc" in pkg:
        err("packager must not auto-include board PACKAGE_PIN XDCs")
    if "stamp_xdc_enablement.py" not in pkg:
        err("packager must re-stamp component.xml XDC files after save_core")
    must_exist(IP / "scripts" / "stamp_xdc_enablement.py")
    if "hdl/ft601_sync_fifo.v" not in pkg:
        err("packager must include in-tree FT601 PHY RTL")
    if "AU_V2" not in pkg:
        err("packager GUI must offer AU_V2 board pinout")
    if "pvla_word_packer.v" not in pkg:
        err("packager must include the visible word packer")
    if "pvla_clk_wiz.v" not in pkg:
        err("packager must include the Clocking Wizard wrapper")
    if "pvla_samp_clk.v" not in pkg:
        err("packager must include the 7-series sample-clock select")
    if "BUFGMUX tree" in pkg:
        err("packager GUI must not advertise a BUFGMUX tree")
    if "create_ip" not in pkg or "clk_wiz" not in pkg:
        err("packager must show create_ip clk_wiz (7 outs, enables)")
    if "C_PAD_MODE" not in pkg:
        err("packager GUI must offer C_PAD_MODE (IOBUF vs ALWAYS_DRIVE)")
    if "400/200/100" not in pkg and "400 MS/s" not in pkg:
        err("packager GUI must advertise 400/200/100 MS/s, not 800/400/200")
    if "block_diagram" not in pkg:
        err("packager must add bd.tcl to the xilinx_blockdiagram file group")
    pkg_code = "\n".join(ln.split("#", 1)[0] for ln in pkg.splitlines())
    if "BOARD.ASSOCIATED_PARAM" in pkg_code:
        err("packager must not add BOARD.ASSOCIATED_PARAM")
    if "au_v2_sysclk.xdc" not in pkg:
        err("packager must include Au V2 sysclk/reset XDC")
    if "s_axi_aclk" not in pkg or "C_HAS_AXI" not in pkg:
        err("packager must gate s_axi_aclk on C_HAS_AXI")
    if "sample_rst_n" not in pkg or "C_SAMPLE_CLK_SRC" not in pkg:
        err("packager must gate sample_rst_n on C_PHY / C_SAMPLE_CLK_SRC")
    if "la_pattern_cmp.v" not in pkg:
        err("packager must include la_pattern_cmp.v")
    if "pvla_seq_trigger.v" not in pkg:
        err("packager must include pvla_seq_trigger.v")
    if "pvla_pretrig_bram.v" not in pkg:
        err("packager must include pvla_pretrig_bram.v")
    if "C_PRETRIG_BRAM" not in pkg or "C_TRIG_STAGES" not in pkg:
        err("packager GUI must offer C_PRETRIG_BRAM and C_TRIG_STAGES")

    bd = (IP / "bd" / "bd.tcl").read_text()
    for token in (
        "pvla_bd_autoconnect", "pvla_bd_busy", "sys_clock", "reset",
        "FREQ_HZ", "s_axi_aclk", "ft_clk", "pvla_bd_promote_pin",
        "pvla_bd_has_net",
    ):
        if token not in bd:
            err(f"bd.tcl missing {token}")
    bd_code = "\n".join(ln.split("#", 1)[0] for ln in bd.splitlines())
    if re.search(r"make_bd_pins_external", bd_code):
        err("bd.tcl must not call make_bd_pins_external")
    if re.search(r"apply_bd_automation", bd_code):
        err("bd.tcl must not call apply_bd_automation")
    m_pp = re.search(
        r"proc\s+post_propagate\s*\{[^}]*\}\s*\{(.*?)\}",
        bd_code,
        re.S,
    )
    if not m_pp:
        err("bd.tcl missing proc post_propagate")
    elif "pvla_bd_autoconnect" in m_pp.group(1):
        err("post_propagate must be a no-op")
    if re.search(r"create_bd_cell\s+.*(?:axi_interconnect|smartconnect|axi_vip)", bd, re.I):
        err("bd.tcl must not invent an AXI master/interconnect")

    au_clk = (IP / "xdc" / "au_v2_sysclk.xdc").read_text()
    if "N14" not in au_clk or "P6" not in au_clk:
        err("au_v2_sysclk.xdc must pin clk=N14 rst_n=P6")
    if "LVCMOS33" not in au_clk:
        err("au_v2_sysclk.xdc must be LVCMOS33")

    board_xml = (board_dir / "board.xml").read_text()
    for token in (
        "alchitry_au_v2", "xc7a35tftg256-1", "sys_clock", "100000000",
        "greg676", "pvla", "ACTIVE_LOW", 'schema_version="2.2"',
        "<images>", "<jumpers>", "<jtag_chains>", "<connections>",
        'revision id="0"', "ip_associated_rules",
    ):
        if token not in board_xml:
            err(f"Au V2 board.xml missing {token!r}")
    if re.search(r'name="pvla"', board_xml):
        err("board.xml must not list pvla in ip_associated_rules")
    if re.search(r"ddr3|mig7", board_xml, re.I):
        err("Au V2 board.xml must not describe DDR3")
    try:
        import xml.etree.ElementTree as ET
        ET.fromstring(board_xml)
        ET.fromstring((board_dir / "part0_pins.xml").read_text())
        ET.fromstring((board_dir / "preset.xml").read_text())
    except ET.ParseError as exc:
        err(f"board XML is not well-formed: {exc}")
    pins_xml = (board_dir / "part0_pins.xml").read_text()
    if 'loc="N14"' not in pins_xml or 'loc="P6"' not in pins_xml:
        err("part0_pins.xml must map clk=N14 resetn=P6")

    example_path = AU / "tcl" / "pvla_bd_example.tcl"
    example = example_path.read_text()
    code_lines = "\n".join(
        ln for ln in example.splitlines() if not ln.lstrip().startswith("#")
    )
    if re.search(r"create_bd_net\s+", code_lines) and "ft_" in code_lines:
        err("example BD must not create FT601 nets")
    if "greg676:user:pvla:1.0" not in example:
        err("example BD missing PVLA VLNV")
    if "make_bd_pins_external -name probe_i" not in example:
        err("example BD must export probe_i")
    if "must be 4, 8, or 16" not in example:
        err("example BD must allow 4/8/16 channels")
    if re.search(r"create_bd_cell\s+-type\s+ip\s+.*mig", example, re.I):
        err("example BD must not instantiate MIG")
    if "pvla_bd_autoconnect" not in example:
        err("example BD must call pvla_bd_autoconnect")
    if "validate_bd_design" not in example:
        err("example BD must validate_bd_design")
    if re.search(r"axi_interconnect|smartconnect|jtag_axi", code_lines, re.I):
        err("example BD must not invent an AXI master")
    if re.search(r"apply_bd_automation", code_lines):
        err("example BD must not call apply_bd_automation")

    golden = IP / "scripts" / "tb_pvla_word_packer.py"
    must_exist(golden)
    samp_tb = IP / "scripts" / "tb_pvla_samp_clk.v"
    must_exist(samp_tb)
    if "BUFGMUX tree" in gui:
        err("xgui must not advertise a BUFGMUX tree")
    if not ERRORS:
        import runpy
        ns = runpy.run_path(str(golden), run_name="pvla_pack_golden")
        if "main" in ns and ns["main"]():
            err("tb_pvla_word_packer.py golden failed")
        if not run_samp_clk_tb(samp_tb):
            err("tb_pvla_samp_clk.v clock-select simulation failed")

    try:
        import xml.etree.ElementTree as ET
        ET.parse(IP / "component.xml")
    except ET.ParseError as exc:
        err(f"component.xml is not well-formed: {exc}")

    if ERRORS:
        print("PVLA IP check FAILED:")
        for e in ERRORS:
            print(f"  - {e}")
        dump_catalog_gaps()
        return 1
    print("PVLA IP check PASS")
    print(f"  IP dir : {IP}")
    print("  VLNV   : greg676:user:pvla:1.0")
    print("  Packer : 4/8/16 ch -> 32-bit USB word (visible RTL)")
    print("  PHY    : Lucid WR, 4 KiB, IOBUF default, OUT cmd + status IN")
    print("  Wizard : 4/8/16 @ 400/200/100 MS/s, BD autoconnect")
    print("  XDC    : PT_ALPHA / PT_V2 / AU_V2 DATA[0:13] match pin maps")
    dump_catalog_gaps()
    return 0


BOARD_XDC_ENABLEMENT = {
    "xdc/ftplus_ft601_pt_alpha.xdc": ("C_BOARD", "$C_BOARD == 0"),
    "xdc/ftplus_ft601_pt_v2.xdc": ("C_BOARD", "$C_BOARD == 1"),
    "xdc/ftplus_ft601_au_v2.xdc": ("C_BOARD", "$C_BOARD == 2"),
    "xdc/au_v2_sysclk.xdc": ("C_BOARD", "$C_BOARD == 2"),
    "xdc/pt_v2_sysclk.xdc": ("C_BOARD", "$C_BOARD == 0"),
    "xdc/br_bank_a_8ch.xdc": ("C_INCLUDE_BR_XDC", "C_INCLUDE_BR_XDC"),
}


def check_xdc_enablement(xml: str) -> None:
    """IP filesets may only carry timing/impl XDCs, never board pin maps."""
    files = list(
        re.finditer(
            r"<spirit:file>\s*<spirit:name>(xdc/[^<]+)</spirit:name>(.*?)</spirit:file>",
            xml,
            re.S,
        )
    )
    if not files:
        err("component.xml has no XDC file entries")
        return
    allowed = {"xdc/ftplus_ft601_timing.xdc", "xdc/ftplus_ft601_impl.xdc"}
    seen: dict[str, int] = {}
    for m in files:
        name, body = m.group(1), m.group(2)
        seen[name] = seen.get(name, 0) + 1
        if name not in allowed:
            err(f"component.xml must not package {name}")
        if "xilinx:enablement" not in body:
            err(f"component.xml {name} missing xilinx:enablement")
        if "spirit:isPresent" in body:
            err(f"component.xml {name} must not use spirit:isPresent")
        if "scopedToRef" in body:
            err(f"component.xml {name} must not set scopedToRef")
    for name in allowed:
        if name not in seen:
            err(f"component.xml missing {name}")


def run_samp_clk_tb(tb: Path) -> bool:
    """Icarus check: C_NUM_CH 4/8/16 picks 400/200/100 with no BUFGMUX."""
    import shutil
    import subprocess
    import tempfile

    iverilog = shutil.which("iverilog")
    vvp = shutil.which("vvp")
    if not iverilog or not vvp:
        err("iverilog/vvp required for tb_pvla_samp_clk.v")
        return False
    rtl = IP / "hdl" / "pvla_samp_clk.v"
    with tempfile.TemporaryDirectory() as td:
        out = Path(td) / "tb_pvla_samp_clk.vvp"
        comp = subprocess.run(
            [iverilog, "-g2012", "-o", str(out), str(tb), str(rtl)],
            capture_output=True,
            text=True,
        )
        if comp.returncode != 0:
            err(f"iverilog tb_pvla_samp_clk failed: {comp.stderr.strip()}")
            return False
        sim = subprocess.run([vvp, str(out)], capture_output=True, text=True)
        if sim.returncode != 0 or "PASS" not in sim.stdout:
            err(f"tb_pvla_samp_clk failed:\n{sim.stdout}{sim.stderr}")
            return False
    return True


def dump_catalog_gaps() -> None:
    xml = (IP / "component.xml").read_text()
    pkg = (IP / "pvla_vivado_ip.tcl").read_text()
    print("CATALOG DUMP (component.xml vs pvla_vivado_ip.tcl)")
    xml_files = re.findall(r"<spirit:name>([^<]+)</spirit:name>\s*<spirit:fileType>", xml)
    xml_xdc = re.findall(r"<spirit:name>(xdc/[^<]+)</spirit:name>", xml)
    print("  xml files :", ", ".join(xml_files) if xml_files else "(none)")
    print("  xml xdc   :", ", ".join(xml_xdc))
    m_xml_rev = re.search(r"<xilinx:coreRevision>(\d+)</xilinx:coreRevision>", xml)
    m_pkg_rev = re.search(r"core_revision\s+(\d+)", pkg)
    print(f"  xml coreRevision : {m_xml_rev.group(1) if m_xml_rev else '?'}")
    print(f"  pkg core_revision: {m_pkg_rev.group(1) if m_pkg_rev else '?'}")
    print(f"  xml nested fileInfo   : {'yes' if 'xilinx:fileInfo' in xml else 'no'}")
    print(f"  pkg scoped_to_ref     : {'yes' if 'scoped_to_ref' in pkg else 'no'}")
    print("  xml PHY path          : hdl/ft601_sync_fifo.v")
    print("  repo path that catalogs: <repo>/ip")


if __name__ == "__main__":
    sys.exit(main())
