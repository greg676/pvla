#!/usr/bin/env python3
"""Stamp per-board XDC enablement and SCOPED_TO_REF into component.xml.

Vivado's packager Tcl sets enablement_tcl_expr / scoped_to_ref, but a
hand-maintained or incompletely saved component.xml can drop those file
properties. Catalog instantiation then enables every board XDC at once.
This script rewrites the XDC file entries so the committed XML matches
the packager expressions.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path
from xml.sax.saxutils import escape

IP = Path(__file__).resolve().parents[1]
XML = IP / "component.xml"

# Tcl expressions must match pvla_vivado_ip.tcl.
XDC_META = {
    "xdc/ftplus_ft601_pt_alpha.xdc": {
        "synth": True,
        "tcl": "$C_PHY == 0 && $C_BOARD == 0",
        "dep": "(spirit:decode(id(&apos;PARAM_VALUE.C_PHY&apos;)) = 0) and (spirit:decode(id(&apos;PARAM_VALUE.C_BOARD&apos;)) = 0)",
        "default": "false",
        "id": "FILE_ENABLEMENT.ftplus_ft601_pt_alpha",
    },
    "xdc/ftplus_ft601_pt_v2.xdc": {
        "synth": True,
        "tcl": "$C_PHY == 0 && $C_BOARD == 1",
        "dep": "(spirit:decode(id(&apos;PARAM_VALUE.C_PHY&apos;)) = 0) and (spirit:decode(id(&apos;PARAM_VALUE.C_BOARD&apos;)) = 1)",
        "default": "false",
        "id": "FILE_ENABLEMENT.ftplus_ft601_pt_v2",
    },
    "xdc/ftplus_ft601_au_v2.xdc": {
        "synth": True,
        "tcl": "$C_PHY == 0 && $C_BOARD == 2",
        "dep": "(spirit:decode(id(&apos;PARAM_VALUE.C_PHY&apos;)) = 0) and (spirit:decode(id(&apos;PARAM_VALUE.C_BOARD&apos;)) = 2)",
        "default": "true",
        "id": "FILE_ENABLEMENT.ftplus_ft601_au_v2",
    },
    "xdc/ftplus_ft601_timing.xdc": {
        "synth": True,
        "tcl": "$C_PHY == 0",
        "dep": "(spirit:decode(id(&apos;PARAM_VALUE.C_PHY&apos;)) = 0)",
        "default": "true",
        "id": "FILE_ENABLEMENT.ftplus_ft601_timing",
    },
    "xdc/ftplus_ft601_impl.xdc": {
        "synth": False,
        "tcl": "$C_PHY == 0",
        "dep": "(spirit:decode(id(&apos;PARAM_VALUE.C_PHY&apos;)) = 0)",
        "default": "true",
        "id": "FILE_ENABLEMENT.ftplus_ft601_impl",
    },
    "xdc/br_bank_a_8ch.xdc": {
        "synth": True,
        "tcl": "$C_INCLUDE_BR_XDC != 0",
        "dep": "(spirit:decode(id(&apos;PARAM_VALUE.C_INCLUDE_BR_XDC&apos;)) != 0)",
        "default": "false",
        "id": "FILE_ENABLEMENT.br_bank_a_8ch",
    },
    "xdc/au_v2_sysclk.xdc": {
        "synth": True,
        "tcl": "$C_PHY == 0 && $C_BOARD == 2",
        "dep": "(spirit:decode(id(&apos;PARAM_VALUE.C_PHY&apos;)) = 0) and (spirit:decode(id(&apos;PARAM_VALUE.C_BOARD&apos;)) = 2)",
        "default": "true",
        "id": "FILE_ENABLEMENT.au_v2_sysclk",
    },
    "xdc/pt_v2_sysclk.xdc": {
        "synth": True,
        "tcl": "$C_PHY == 0 && ($C_BOARD == 0 || $C_BOARD == 1)",
        "dep": "(spirit:decode(id(&apos;PARAM_VALUE.C_PHY&apos;)) = 0) and ((spirit:decode(id(&apos;PARAM_VALUE.C_BOARD&apos;)) = 0) or (spirit:decode(id(&apos;PARAM_VALUE.C_BOARD&apos;)) = 1))",
        "default": "false",
        "id": "FILE_ENABLEMENT.pt_v2_sysclk",
    },
}


def file_xml(rel: str, meta: dict) -> str:
    used = []
    if meta["synth"]:
        used.append("        <spirit:userFileType>USED_IN_synthesis</spirit:userFileType>")
    used.append("        <spirit:userFileType>USED_IN_implementation</spirit:userFileType>")
    used_s = "\n".join(used)
    present = "1" if meta["default"] == "true" else "0"
    tcl = escape(meta["tcl"], {'"': "&quot;"})
    return (
        f"      <spirit:file>\n"
        f"        <spirit:name>{rel}</spirit:name>\n"
        f"        <spirit:userFileType>xdc</spirit:userFileType>\n"
        f"{used_s}\n"
        f"        <spirit:isPresent spirit:dependency=\"{meta['dep']}\">{present}</spirit:isPresent>\n"
        f"        <spirit:vendorExtensions>\n"
        f"          <spirit:enablement>\n"
        f"            <spirit:isEnabled spirit:resolve=\"dependent\" spirit:dependency=\"{tcl}\">{meta['default']}</spirit:isEnabled>\n"
        f"          </spirit:enablement>\n"
        f"          <xilinx:enablement>\n"
        f"            <xilinx:isEnabled xilinx:resolve=\"dependent\" xilinx:id=\"{meta['id']}\" "
        f"xilinx:dependency=\"{meta['dep']}\">{meta['default']}</xilinx:isEnabled>\n"
        f"          </xilinx:enablement>\n"
        f"          <xilinx:scopedToRef>pvla</xilinx:scopedToRef>\n"
        f"        </spirit:vendorExtensions>\n"
        f"      </spirit:file>"
    )


def fileset_xml(name: str, rels: list[str]) -> str:
    body = "\n".join(file_xml(rel, XDC_META[rel]) for rel in rels)
    return (
        f"    <spirit:fileSet>\n"
        f"      <spirit:name>{name}</spirit:name>\n"
        f"{body}\n"
        f"    </spirit:fileSet>"
    )


SYNTH_XDCS = [rel for rel, meta in XDC_META.items() if meta["synth"]]
IMPL_XDCS = list(XDC_META.keys())

VIEW_ANY = """      <spirit:view>
        <spirit:name>xilinx_anylanguagesynthesis</spirit:name>
        <spirit:displayName>Synthesis</spirit:displayName>
        <spirit:envIdentifier>:vivado.xilinx.com:synthesis</spirit:envIdentifier>
        <spirit:fileSetRef>
          <spirit:localName>xilinx_anylanguagesynthesis_view_fileset</spirit:localName>
        </spirit:fileSetRef>
      </spirit:view>
"""

VIEW_IMPL = """      <spirit:view>
        <spirit:name>xilinx_implementation</spirit:name>
        <spirit:displayName>Implementation</spirit:displayName>
        <spirit:envIdentifier>:vivado.xilinx.com:implementation</spirit:envIdentifier>
        <spirit:fileSetRef>
          <spirit:localName>xilinx_implementation_view_fileset</spirit:localName>
        </spirit:fileSetRef>
      </spirit:view>
"""

XGUI_VIEW = """      <spirit:view>
        <spirit:name>xilinx_xpgui</spirit:name>"""


def strip_xdc_files(xml: str) -> str:
    return re.sub(
        r"\n      <spirit:file>\n        <spirit:name>xdc/[^<]+</spirit:name>.*?</spirit:file>",
        "",
        xml,
        flags=re.S,
    )


def drop_fileset(xml: str, name: str) -> str:
    return re.sub(
        rf"\n    <spirit:fileSet>\n      <spirit:name>{re.escape(name)}</spirit:name>.*?</spirit:fileSet>",
        "",
        xml,
        flags=re.S,
    )


def stamp(xml: str) -> str:
    xml = strip_xdc_files(xml)
    xml = drop_fileset(xml, "xilinx_anylanguagesynthesis_view_fileset")
    xml = drop_fileset(xml, "xilinx_implementation_view_fileset")

    if "<spirit:name>xilinx_anylanguagesynthesis</spirit:name>" not in xml:
        if XGUI_VIEW not in xml:
            raise SystemExit("component.xml missing xgui view")
        xml = xml.replace(XGUI_VIEW, VIEW_ANY + VIEW_IMPL + XGUI_VIEW, 1)

    insert = (
        "\n"
        + fileset_xml("xilinx_anylanguagesynthesis_view_fileset", SYNTH_XDCS)
        + "\n"
        + fileset_xml("xilinx_implementation_view_fileset", IMPL_XDCS)
    )
    marker = "    <spirit:fileSet>\n      <spirit:name>xilinx_xpgui_view_fileset</spirit:name>"
    if marker not in xml:
        raise SystemExit("component.xml missing xgui fileset")
    xml = xml.replace(marker, insert + "\n" + marker, 1)
    return xml


def main() -> int:
    text = XML.read_text()
    stamped = stamp(text)
    if stamped != text:
        XML.write_text(stamped)
        print(f"stamped XDC enablement in {XML}")
    else:
        print(f"XDC enablement already stamped in {XML}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
