#!/usr/bin/env python3
"""Run selected Vulkan CTS device-query, allocation or sampler cases against the signed Pi 4 endpoint.

On Linux, start this program as the leased board starts vulkanCtsQueries.pi4.
Supply the built dEQP executable and query-only libvulkan.so.1. Exit 1 reports
CTS failures. Exit 2 reports a transport, coverage or infrastructure failure.
"""
import argparse
from collections import Counter
import hashlib
import ipaddress
import os
from pathlib import Path
import re
import subprocess
import sys
import xml.etree.ElementTree as ET

from vulkan_core_format_inventory_check import FORMAT_COUNT, REGISTRY_SHA


def selected_cases(registry):
    raw = registry.read_bytes()
    if hashlib.sha256(raw.replace(b"\r\n", b"\n")).hexdigest() != REGISTRY_SHA:
        raise ValueError("unexpected Vulkan-Headers registry digest")
    names = {}
    for entry in ET.fromstring(raw).findall("./enums[@name='VkFormat']/enum[@value]"):
        value = int(entry.attrib["value"])
        if 0 < value < FORMAT_COUNT:
            names[value] = entry.attrib["name"].removeprefix("VK_FORMAT_").lower()
    if set(names) != set(range(1, FORMAT_COUNT)):
        raise ValueError("registry does not contain the expected 184 defined formats")
    prefix = "dEQP-VK.api.info."
    return ([prefix + "format_properties." + names[i] for i in sorted(names)]
            + [prefix + name for name in ("device.features", "device.properties",
               "device.queue_family_properties", "device.memory_properties",
               "format_properties.depth_stencil", "format_properties.compressed_formats")])


def summarize(log, expected):
    text = log.read_text(encoding="utf-8")
    if "#endSession" not in text.splitlines():
        raise ValueError("CTS session did not finish")
    found = {}
    for chunk in re.findall(r"(?ms)^#beginTestCaseResult ([^\n]+)\n(.*?)^#endTestCaseResult$", text):
        name, xml = chunk
        root = ET.fromstring(xml.strip())
        result = root.find("Result")
        if root.get("CasePath") != name or name in found or result is None:
            raise ValueError(f"malformed or duplicate CTS result for {name}")
        found[name] = result.get("StatusCode")
    if set(found) != set(expected):
        raise ValueError(f"case coverage mismatch: {len(found)} results for {len(expected)} cases")
    counts = Counter(found.values())
    if set(counts) - {"Pass", "Fail"}:
        raise ValueError(f"unexpected CTS status: {counts}")
    return counts


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--deqp", type=Path, required=True)
    ap.add_argument("--transport", type=Path, required=True, help="path to query-only libvulkan.so.1")
    ap.add_argument("--registry", type=Path, required=True)
    ap.add_argument("--board", type=ipaddress.IPv4Address, required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--suite", choices=("queries", "allocations", "samplers"), default="queries")
    args = ap.parse_args()
    deqp = args.deqp.resolve(strict=True)
    lib = args.transport.resolve(strict=True)
    if lib.name != "libvulkan.so.1":
        raise ValueError("the CTS loads libvulkan.so.1 by name")
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    cases = selected_cases(args.registry)
    if args.suite == "allocations":
        cases = [f"dEQP-VK.memory.allocation.basic.size_{size}.{order}.count_{count}"
                 for size in ("64", "4KiB") for order in ("forward", "reverse", "mixed")
                 for count in (1, 10, 100)]
    elif args.suite == "samplers":
        cases = [f"dEQP-VK.api.object_management.{group}.sampler" for group in
                 ("single", "multiple_unique_resources", "multiple_shared_resources")]
    casefile = out / "cases.txt"
    log = out / "results.qpa"
    casefile.write_text("\n".join(cases) + "\n", encoding="utf-8")
    env = dict(os.environ, ANVIL_CTS_BOARD=str(args.board),
               LD_LIBRARY_PATH=os.pathsep.join(filter(None, (str(lib.parent), os.environ.get("LD_LIBRARY_PATH")))))
    with (out / "run.log").open("w", encoding="utf-8") as console:
        proc = subprocess.run([str(deqp), f"--deqp-caselist-file={casefile}",
                               f"--deqp-log-filename={log}"], env=env, cwd=deqp.parent,
                              stdout=console, stderr=subprocess.STDOUT, timeout=300)
    if proc.returncode != 0:
        raise ValueError(f"CTS process exited {proc.returncode}, see {out / 'run.log'}")
    console_text = (out / "run.log").read_text(encoding="utf-8")
    totals = re.search(r"^Anvil live query totals: (\d+) requests, (\d+) format queries$",
                       console_text, re.MULTILINE)
    if not totals or int(totals.group(1)) == 0 or (args.suite == "queries" and int(totals.group(2)) < FORMAT_COUNT - 1):
        raise ValueError("missing live Anvil transport totals")
    print(totals.group(0))
    if args.suite == "allocations":
        calls = re.search(r"^Anvil allocation calls: (\d+) allocations, (\d+) frees$", console_text, re.MULTILINE)
        if not calls or min(int(calls.group(1)), int(calls.group(2))) == 0:
            raise ValueError("missing live allocation or free calls")
        print(calls.group(0))
    if args.suite == "samplers":
        calls = re.search(r"^Anvil sampler calls: (\d+) creates, (\d+) destroys$", console_text, re.MULTILINE)
        if not calls or int(calls.group(1)) < len(cases):
            raise ValueError("missing live sampler creation calls")
        print(calls.group(0))
    counts = summarize(log, cases)
    print(f"{len(cases)} CTS cases: {counts['Pass']} passed, {counts['Fail']} failed")
    return int(bool(counts["Fail"]))


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (ValueError, OSError, subprocess.TimeoutExpired, ET.ParseError) as exc:
        print(exc, file=sys.stderr)
        sys.exit(2)
