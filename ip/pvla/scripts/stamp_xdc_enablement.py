#!/usr/bin/env python3
"""Keep only scoped-safe timing/impl XDCs in component.xml.

Board PACKAGE_PIN / IOSTANDARD files stay in ip/pvla/xdc/ as reference
maps. Packaging them as IP-scoped XDCs made Vivado apply get_ports
PACKAGE_PIN to internal instance pins (Netlist 29-160) and left FT601
ports unconstrained. spirit:isPresent inside spirit:file is rejected by
Vivado 2025.2 (IP_Flow 19-395).
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

IP = Path(__file__).resolve().parents[1]
XML = IP / "component.xml"

TIMING = "xdc/ftplus_ft601_timing.xdc"
IMPL = "xdc/ftplus_ft601_impl.xdc"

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


def timing_file() -> str:
    return f"""      <spirit:file>
        <spirit:name>{TIMING}</spirit:name>
        <spirit:userFileType>xdc</spirit:userFileType>
        <spirit:userFileType>USED_IN_synthesis</spirit:userFileType>
        <spirit:userFileType>USED_IN_implementation</spirit:userFileType>
        <spirit:vendorExtensions>
          <xilinx:enablement>
            <xilinx:isEnabled xilinx:resolve="dependent" xilinx:id="FILE_ENABLEMENT.ftplus_ft601_timing" xilinx:dependency="(spirit:decode(id(&apos;PARAM_VALUE.C_PHY&apos;)) = 0)">true</xilinx:isEnabled>
          </xilinx:enablement>
        </spirit:vendorExtensions>
      </spirit:file>"""


def impl_file() -> str:
    return f"""      <spirit:file>
        <spirit:name>{IMPL}</spirit:name>
        <spirit:userFileType>xdc</spirit:userFileType>
        <spirit:userFileType>USED_IN_implementation</spirit:userFileType>
        <spirit:vendorExtensions>
          <xilinx:enablement>
            <xilinx:isEnabled xilinx:resolve="dependent" xilinx:id="FILE_ENABLEMENT.ftplus_ft601_impl" xilinx:dependency="(spirit:decode(id(&apos;PARAM_VALUE.C_PHY&apos;)) = 0)">true</xilinx:isEnabled>
          </xilinx:enablement>
        </spirit:vendorExtensions>
      </spirit:file>"""


def fileset_xml(name: str, body: str) -> str:
    return (
        f"    <spirit:fileSet>\n"
        f"      <spirit:name>{name}</spirit:name>\n"
        f"{body}\n"
        f"    </spirit:fileSet>"
    )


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
    xml = xml.replace("<spirit:isPresent", "<!-- removed spirit:isPresent")

    if "<spirit:name>xilinx_anylanguagesynthesis</spirit:name>" not in xml:
        if XGUI_VIEW not in xml:
            raise SystemExit("component.xml missing xgui view")
        xml = xml.replace(XGUI_VIEW, VIEW_ANY + VIEW_IMPL + XGUI_VIEW, 1)

    insert = (
        "\n"
        + fileset_xml("xilinx_anylanguagesynthesis_view_fileset", timing_file())
        + "\n"
        + fileset_xml(
            "xilinx_implementation_view_fileset",
            timing_file() + "\n" + impl_file(),
        )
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
        print(f"stamped timing/impl XDCs in {XML}")
    else:
        print(f"timing/impl XDCs already stamped in {XML}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
