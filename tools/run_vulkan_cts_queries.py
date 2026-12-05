#!/usr/bin/env python3
"""Run selected Vulkan CTS device, resource and compute cases against the signed Pi 4 endpoint.

On Linux, start this program as the leased board starts vulkanCtsQueries.pi4.
Supply the built dEQP executable and transport libvulkan.so.1. Exit 1 reports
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
    ap.add_argument("--transport", type=Path, required=True, help="path to transport libvulkan.so.1")
    ap.add_argument("--registry", type=Path, required=True)
    ap.add_argument("--board", type=ipaddress.IPv4Address, required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--suite", choices=("queries", "allocations", "samplers", "buffers", "mappings", "indirect", "indirect-generated"), default="queries")
    ap.add_argument("--buffer-shard", type=int, choices=(0, 1),
                    help="run half of the buffer cases per board session")
    ap.add_argument("--indirect-group", choices=("short", "large_offset", "large_offset_multiple_invocations", "multi"),
                    help="select a group of upstream indirect dispatch cases for a bounded board run")
    args = ap.parse_args()
    if args.indirect_group and not args.suite.startswith("indirect"):
        ap.error("--indirect-group requires an indirect suite")
    if args.buffer_shard is not None and args.suite != "buffers":
        ap.error("--buffer-shard requires --suite buffers")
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
    elif args.suite == "buffers":
        cases = [f"dEQP-VK.api.object_management.{group}.buffer_{kind}_{size}"
                 for group in ("single", "multiple_unique_resources", "multiple_shared_resources")
                 for kind in ("uniform", "storage") for size in ("small", "large")]
        cases.extend(f"dEQP-VK.api.buffer.suballocation.create_buffer_{usage}_0"
                     for usage in range(1, 256))
        if args.buffer_shard is not None:
            cases = cases[args.buffer_shard::2]
    elif args.suite == "mappings":
        prefix = "dEQP-VK.memory.mapping.suballocation."
        cases = [prefix + shape + "." + operation
                 for shape in ("full.33", "full.257", "sub.257.offset_17.size_31",
                               "sub.4087.offset_129.size_255")
                 for operation in ("simple", "remap", "flush", "subflush", "subflush_separate",
                                   "subflush_overlapping", "invalidate", "subinvalidate",
                                   "subinvalidate_separate", "subinvalidate_overlapping")]
    elif args.suite.startswith("indirect"):
        groups = {"short": ("single_invocation", "multiple_groups", "multiple_groups_multiple_invocations",
                            "small_offset", "empty_command"),
                  "large_offset": ("large_offset",),
                  "large_offset_multiple_invocations": ("large_offset_multiple_invocations",),
                  "multi": ("multi_dispatch", "multi_dispatch_reuse_command")}
        path = "gen_in_compute" if args.suite == "indirect-generated" else "upload_buffer"
        cases = [f"dEQP-VK.compute.indirect_dispatch.{path}." + name
                 for group, names in groups.items() if not args.indirect_group or args.indirect_group == group
                 for name in names]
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
    if args.suite == "buffers":
        calls = re.search(r"^Anvil buffer calls: (\d+) creates, (\d+) destroys, (\d+) requirements, (\d+) binds$",
                          console_text, re.MULTILINE)
        if not calls or min(map(int, calls.groups())) == 0:
            raise ValueError("missing live buffer calls")
        print(calls.group(0))
    if args.suite == "mappings":
        calls = re.search(r"^Anvil mapping calls: (\d+) maps, (\d+) unmaps, (\d+) reads, (\d+) writes, (\d+) flushes, (\d+) invalidations$",
                          console_text, re.MULTILINE)
        if not calls or min(map(int, calls.groups())) == 0:
            raise ValueError("missing live mapping calls")
        print(calls.group(0))
    counts = summarize(log, cases)
    if args.suite.startswith("indirect"):
        calls = re.search(r"^Anvil compute calls: (\d+) shader modules, (\d+) pipelines, (\d+) indirect commands, (\d+) submits, (\d+) fence waits$",
                          console_text, re.MULTILINE)
        if not calls or min(map(int, calls.groups())) < counts["Pass"]:
            raise ValueError("missing live compute calls for passing CTS cases")
        print(calls.group(0))
    print(f"{len(cases)} CTS cases: {counts['Pass']} passed, {counts['Fail']} failed")
    return int(bool(counts["Fail"]))


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (ValueError, OSError, subprocess.TimeoutExpired, ET.ParseError) as exc:
        print(exc, file=sys.stderr)
        sys.exit(2)
