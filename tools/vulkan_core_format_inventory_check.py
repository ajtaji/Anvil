#!/usr/bin/env python3
"""Compare Pi 4 format readback with the two format-mask functions from Vulkan CTS 1.0.2.6.

Run with a C++11 host compiler. Inputs are a board report, Vulkan-Headers
v1.4.350 registry/vk.xml and the pinned CTS vktApiFeatureInfo.cpp. A missing
mandatory bit yields exit 1. Malformed reports or wrong inputs yield exit 2.
"""

import argparse
from collections import Counter
import hashlib
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET


REGISTRY_SHA = "50bd8c0f316eabf73d1c5fe3add2d89eaa480dbda9282c12c289e80e9d081e08"
CTS_SHA = "77c82da9080d110bbb74be409b95438319975ccf75eee22f9047d7515611754d"
FORMAT_COUNT = 185


def pinned(path, digest):
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != digest:
        raise ValueError(f"unexpected SHA-256 for {path}")
    return data


def read_report(path):
    data = path.read_bytes()
    if len(data) != 16 + FORMAT_COUNT * 16 + 4:
        raise ValueError("wrong format report size")
    if struct.unpack_from("<4I", data) != (0x56464D31, 0, FORMAT_COUNT, 16):
        raise ValueError("invalid format report header or device setup failed")
    if struct.unpack_from("<I", data, len(data) - 4)[0] != 0x46454E44:
        raise ValueError("incomplete format report")
    rows = list(struct.iter_unpack("<4I", data[16:-4]))
    for i, (fmt, linear, optimal, buffer) in enumerate(rows):
        if fmt != i or 0xFFFFFFFF in (linear, optimal, buffer):
            raise ValueError(f"incomplete query at format {i}")
    return rows


def required_masks(registry, cts, cxx):
    # Compile the original two functions verbatim. The adapter supplies only
    # registry values, the CTS array-membership helpers and a text output.
    start = cts.index("VkFormatFeatureFlags getRequiredOptimalTilingFeatures")
    end = cts.index("tcu::TestStatus formatProperties", start)
    functions = cts[start:end]
    formats = {n.attrib["name"]: int(n.attrib["value"]) for n in
               registry.findall("./enums[@name='VkFormat']/enum[@value]")}
    names = {v: k for k, v in formats.items() if 0 <= v < FORMAT_COUNT}
    if len(names) != FORMAT_COUNT:
        raise ValueError("registry does not cover the core format range")
    flags = {n.attrib["name"]: 1 << int(n.attrib["bitpos"]) for n in
             registry.findall("./enums[@name='VkFormatFeatureFlagBits']/enum[@bitpos]")}
    disjoint = registry.find(".//enum[@name='VK_FORMAT_FEATURE_DISJOINT_BIT'][@bitpos]")
    flags["VK_FORMAT_FEATURE_DISJOINT_BIT"] = 1 << int(disjoint.attrib["bitpos"])
    values = {**formats, **flags}
    tokens = sorted(set(re.findall(r"\bVK_FORMAT_[A-Za-z0-9_]+\b", functions)))
    definitions = "\n".join(f"constexpr unsigned {t} = {values[t]}u;" for t in tokens)
    source = """
#include <algorithm>
#include <cstdio>
#include <iterator>
using VkFormat = unsigned;
using VkFormatFeatureFlags = unsigned;
#define DE_ARRAY_BEGIN(a) std::begin(a)
#define DE_ARRAY_END(a) std::end(a)
namespace de {
template<class It, class T> bool contains(It first, It last, T value) {
    return std::find(first, last, value) != last;
}
}
""" + definitions + "\n" + functions + """
int main() {
    for (VkFormat f = 0; f < FORMAT_COUNT; ++f)
        std::printf("%u %u\\n", getRequiredOptimalTilingFeatures(f), getRequiredBufferFeatures(f));
}
"""
    with tempfile.TemporaryDirectory() as tmp:
        cpp = Path(tmp) / "format_masks.cpp"
        exe = Path(tmp) / "format_masks.exe"
        cpp.write_text(source, encoding="utf-8")
        subprocess.run([cxx, "-std=c++11", f"-DFORMAT_COUNT={FORMAT_COUNT}", str(cpp), "-o", str(exe)], check=True)
        output = subprocess.check_output([str(exe)], text=True)
    masks = [tuple(map(int, line.split())) for line in output.splitlines()]
    if len(masks) != FORMAT_COUNT or any(len(pair) != 2 for pair in masks):
        raise ValueError("incomplete upstream mask output")
    return names, flags, masks


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("report", type=Path)
    ap.add_argument("registry", type=Path)
    ap.add_argument("cts_source", type=Path)
    ap.add_argument("--cxx", default="c++")
    args = ap.parse_args()
    rows = read_report(args.report)
    xml = ET.fromstring(pinned(args.registry, REGISTRY_SHA))
    cts = pinned(args.cts_source, CTS_SHA).decode("utf-8")
    names, flags, masks = required_masks(xml, cts, args.cxx)
    missing_bits = Counter()
    failed = 0
    required_formats = 0
    for fmt, linear, optimal, buffer in rows[1:]:
        required_optimal, required_buffer = masks[fmt]
        required_formats += bool(required_optimal | required_buffer)
        missing = (required_optimal & ~optimal, required_buffer & ~buffer)
        disjoint = (linear | optimal | buffer) & flags["VK_FORMAT_FEATURE_DISJOINT_BIT"]
        if any(missing) or disjoint:
            failed += 1
            print(f"{names[fmt]}  missing optimal={missing[0]:#06x} buffer={missing[1]:#06x}  disjoint={disjoint:#x}")
        for field, mask in zip(("optimal", "buffer"), missing):
            for name, bit in flags.items():
                if mask & bit:
                    missing_bits[field, name] += 1
    for (field, name), count in sorted(missing_bits.items()):
        print(f"{field} {name}: absent on {count} required formats")
    print(f"{len(rows)-1} defined core formats checked, {required_formats} with nonzero required masks, {failed} failed")
    return int(bool(failed))


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        print(f"format inventory error: {error}", file=sys.stderr)
        raise SystemExit(2)
