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


SECONDARY_CASES = (
    "allocate_single_secondary", "allocate_many_secondary", "record_single_secondary",
    "record_many_secondary", "submit_twice_secondary", "record_one_time_submit_secondary",
    "record_simul_use_secondary", "secondary_execute", "secondary_execute_twice", "render_pass_continue",
    "record_simul_use_secondary_one_primary", "record_simul_use_secondary_two_primary",
)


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


def summarize(log, expected, allow_unsupported=False):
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
    allowed = {"Pass", "Fail"}
    if allow_unsupported:
        allowed.add("NotSupported")
    if set(counts) - allowed:
        raise ValueError(f"unexpected CTS status: {counts}")
    return counts


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--deqp", type=Path, required=True)
    ap.add_argument("--transport", type=Path, required=True, help="path to transport libvulkan.so.1")
    ap.add_argument("--registry", type=Path, required=True)
    ap.add_argument("--resolve-case", action="append", metavar="NAME",
                    help="select a resolve case by its suffix, e.g. whole.4_bit (repeatable)")
    ap.add_argument("--board", type=ipaddress.IPv4Address, required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--suite", choices=("queries", "allocations", "memory-commitment", "samplers", "pipeline-caches", "buffers", "buffer-views", "buffer-transfers", "fences-events", "semaphores", "timestamp-misc", "occlusion", "command-allocation", "queue-submissions", "descriptor-layouts", "secondary-commands", "d16-transfers", "packed-depth-transfers", "d16-attachments", "mappings", "indirect", "indirect-generated", "blits", "resolves", "clears", "renderpass-loads", "renderpass-draws"), default="queries")
    ap.add_argument("--buffer-shard", type=int, choices=(0, 1),
                    help="run half of the buffer cases per board session")
    ap.add_argument("--indirect-group", choices=("short", "large_offset", "large_offset_multiple_invocations", "multi"),
                    help="select a group of upstream indirect dispatch cases for a bounded board run")
    ap.add_argument("--clear-layers", choices=("single_layer", "multiple_layers", "remaining_array_layers", "remaining_array_layers_twostep"), default="single_layer")
    ap.add_argument("--clear-kind", choices=("image", "attachment", "partial_attachment"), default="image")
    ap.add_argument("--clear-format", choices=("r8g8b8a8_unorm", "b8g8r8a8_unorm", "a8b8g8r8_unorm_pack32", "r32_uint", "r32_sint",
                                               "r8g8b8a8_uint", "r8g8b8a8_sint", "a8b8g8r8_uint_pack32", "a8b8g8r8_sint_pack32"), default="r8g8b8a8_unorm")
    ap.add_argument("--clear-dimension", choices=("1d", "2d"), default="2d")
    ap.add_argument("--clear-tiling", choices=("optimal", "linear"), default="optimal")
    ap.add_argument("--blit-shape", choices=("whole", "mirror_x", "mirror_y", "mirror_xy", "mirror_subregions", "without_scaling_partial", "scaling_whole1", "scaling_whole2", "scaling_and_offset"), default="whole")
    ap.add_argument("--blit-case", choices=("nearest", "linear", "r32_sfloat_nearest", "r32_sfloat_linear", "b8g8r8a8_unorm_nearest", "b8g8r8a8_unorm_linear"), default="nearest")
    ap.add_argument("--blit-formats", nargs=2, metavar=("SRC", "DST"),
                    choices=("r8g8b8a8_unorm", "b8g8r8a8_unorm", "a8b8g8r8_unorm_pack32"),
                    help="run one 19-region upstream all_formats color blit")
    ap.add_argument("--blit-layouts", nargs=2, metavar=("SRC", "DST"), choices=("optimal", "general"),
                    help="layouts for --blit-formats (both default to optimal)")
    ap.add_argument("--secondary-case", nargs="+", choices=SECONDARY_CASES,
                    help="select individual cases from the secondary command buffer suite")
    args = ap.parse_args()
    if args.resolve_case and args.suite != "resolves":
        ap.error("--resolve-case requires --suite resolves")
    if args.secondary_case and args.suite != "secondary-commands":
        ap.error("--secondary-case requires --suite secondary-commands")
    if args.blit_layouts and not args.blit_formats:
        ap.error("--blit-layouts requires --blit-formats")
    if args.blit_formats and (args.suite != "blits" or args.blit_shape != "whole" or
                              args.blit_case not in ("nearest", "linear")):
        ap.error("--blit-formats requires --suite blits with a nearest or linear filter and no shape override")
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
    elif args.suite in ("samplers", "pipeline-caches"):
        object_name = "sampler" if args.suite == "samplers" else "pipeline_cache"
        cases = [f"dEQP-VK.api.object_management.{group}.{object_name}" for group in
                 ("single", "multiple_unique_resources", "multiple_shared_resources")]
    elif args.suite == "buffer-views":
        cases = [f"dEQP-VK.api.object_management.{group}.buffer_view_{kind}_r8g8b8a8_unorm"
                 for group in ("single", "multiple_unique_resources", "multiple_shared_resources")
                 for kind in ("uniform", "storage")]
    elif args.suite == "buffers":
        cases = [f"dEQP-VK.api.object_management.{group}.buffer_{kind}_{size}"
                 for group in ("single", "multiple_unique_resources", "multiple_shared_resources")
                 for kind in ("uniform", "storage") for size in ("small", "large")]
        cases.extend(f"dEQP-VK.api.buffer.suballocation.create_buffer_{usage}_0"
                     for usage in range(1, 256))
        if args.buffer_shard is not None:
            cases = cases[args.buffer_shard::2]
    elif args.suite == "d16-attachments":
        cases = [f"dEQP-VK.api.object_management.{group}.{name}"
                 for group in ("single", "multiple_unique_resources", "multiple_shared_resources")
                 for name in ("render_pass", "framebuffer")]
        for operation in ("clear_depth_stencil_attachment", "partial_clear_depth_stencil_attachment"):
            cases.append(f"dEQP-VK.api.image_clearing.core.{operation}.single_layer.d16_unorm")
    elif args.suite in ("d16-transfers", "packed-depth-transfers"):
        formats = ("d16_unorm",) if args.suite == "d16-transfers" else ("d24_unorm_s8_uint", "x8_d24_unorm_pack32")
        cases = []
        for fmt in formats:
            group = f"dEQP-VK.api.copy_and_blit.core.image_to_image.all_formats.depth_stencil.{fmt}_{fmt}."
            cases.extend(group + src + "_" + dst for src in ("optimal", "general") for dst in ("optimal", "general"))
            cases.append(f"dEQP-VK.api.image_clearing.core.clear_depth_stencil_image.single_layer.{fmt}")
    elif args.suite == "descriptor-layouts":
        cases = ["dEQP-VK.api.object_management.single." + name for name in (
            "descriptor_set_layout_empty", "descriptor_set_layout_single", "pipeline_layout_empty",
            "pipeline_layout_single", "descriptor_pool", "descriptor_pool_free_descriptor_set", "descriptor_set")]
    elif args.suite == "memory-commitment":
        cases = ["dEQP-VK.api.get_memory_commitment." + name for name in
                 ("memory_commitment_allocate_only", "memory_commitment")]
    elif args.suite == "occlusion":
        cases = [f"dEQP-VK.api.object_management.{group}.query_pool" for group in
                 ("single", "multiple_unique_resources", "multiple_shared_resources")]
        cases.append("dEQP-VK.query_pool.occlusion_query.basic_conservative")
    elif args.suite == "timestamp-misc":
        cases = ["dEQP-VK.pipeline.timestamp.misc_tests." + name for name in (
            "timestamp_only", "two_cmd_buffers_primary", "two_cmd_buffers_secondary")]
    elif args.suite == "queue-submissions":
        cases = ["dEQP-VK.api.command_buffers." + name for name in (
            "submit_twice_primary", "submit_twice_secondary", "record_simul_use_primary",
            "record_simul_use_secondary", "submit_count_non_zero", "submit_count_equal_zero",
            "submit_wait_single_semaphore", "submit_wait_many_semaphores", "submit_null_fence",
            "submit_two_buffers_one_buffer_null_with_fence", "secondary_execute_twice")]
    elif args.suite == "command-allocation":
        cases = [f"dEQP-VK.api.command_buffers.allocate_{count}_{level}"
                 for level in ("primary", "secondary") for count in ("single", "many")]
    elif args.suite == "secondary-commands":
        cases = ["dEQP-VK.api.command_buffers." + name for name in (args.secondary_case or SECONDARY_CASES)]
    elif args.suite == "semaphores":
        cases = ["dEQP-VK.synchronization.basic.semaphore." + name for name in ("one_queue", "chain")]
    elif args.suite == "fences-events":
        group = "dEQP-VK.synchronization.basic."
        cases = [group + "fence." + name for name in ("one", "multi", "empty_submit", "multi_waitall_false")]
        cases.extend(group + "event." + name for name in ("host_set_reset", "device_set_reset",
                     "host_set_device_wait", "single_submit_multi_command_buffer", "multi_submit_multi_command_buffer"))
    elif args.suite == "buffer-transfers":
        cases = [f"dEQP-VK.api.fill_and_update_buffer.suballocation.{op}_buffer_{span}"
                 for op in ("fill", "update") for span in ("whole", "first_one", "second_one", "second_part")]
        cases.extend(f"dEQP-VK.api.copy_and_blit.core.buffer_to_buffer.{span}"
                     for span in ("whole", "partial", "regions"))
    elif args.suite == "mappings":
        prefix = "dEQP-VK.memory.mapping.suballocation."
        cases = [prefix + shape + "." + operation
                 for shape in ("full.33", "full.257", "sub.257.offset_17.size_31",
                               "sub.4087.offset_129.size_255")
                 for operation in ("simple", "remap", "flush", "subflush", "subflush_separate",
                                   "subflush_overlapping", "invalidate", "subinvalidate",
                                   "subinvalidate_separate", "subinvalidate_overlapping")]
    elif args.suite == "clears":
        if args.clear_kind == "image":
            group = f"clear_color_image.{args.clear_dimension}.{args.clear_tiling}"
        else:
            if args.clear_dimension != "2d":
                ap.error("the upstream attachment clear cases use two-dimensional images")
            if args.clear_tiling != "optimal":
                ap.error("the upstream attachment clear cases use optimal tiling")
            group = "partial_clear_color_attachment" if args.clear_kind == "partial_attachment" else "clear_color_attachment"
        if args.clear_kind != "image" and args.clear_layers.startswith("remaining_"):
            ap.error("Upstream attachment cases use single_layer or multiple_layers")
        cases = [f"dEQP-VK.api.image_clearing.core.{group}.{args.clear_layers}.{args.clear_format}"]
    elif args.suite == "renderpass-draws":
        cases = [f"dEQP-VK.renderpass.suballocation.formats.{fmt}.{op}.draw"
                 for fmt in ("r8g8b8a8_unorm", "b8g8r8a8_unorm", "a8b8g8r8_unorm_pack32")
                 for op in ("load", "clear", "dont_care")]
    elif args.suite == "renderpass-loads":
        cases = [f"dEQP-VK.renderpass.suballocation.formats.{fmt}.{op}.clear"
                 for fmt in ("r8g8b8a8_unorm", "b8g8r8a8_unorm", "a8b8g8r8_unorm_pack32",
                             "r32_uint", "r32_sint", "r8g8b8a8_uint", "r8g8b8a8_sint",
                             "a8b8g8r8_uint_pack32", "a8b8g8r8_sint_pack32")
                 for op in ("load", "clear", "dont_care")]
    elif args.suite == "resolves":
        prefix = "dEQP-VK.api.copy_and_blit.core.resolve_image."
        cases = [prefix + name + ".4_bit" for name in
                 ("whole", "partial", "with_regions", "whole_copy_before_resolving",
                  "whole_array_image", "whole_array_image_one_region")]
        cases += [f"{prefix}diff_image_size.{side}_{extent}_4_bit"
                  for side in ("src", "dst") for extent in ("266_256_1", "256_512_1", "256_256_11")]
        if args.resolve_case:
            selected = [prefix + suffix for suffix in args.resolve_case]
            if set(selected) - set(cases) or len(selected) != len(set(selected)):
                ap.error("unknown or repeated --resolve-case")
            cases = selected
    elif args.suite == "blits":
        prefix = "dEQP-VK.api.copy_and_blit.core.blit_image"
        if args.blit_formats:
            src_format, dst_format = args.blit_formats
            layouts = "_".join(args.blit_layouts or ("optimal", "optimal"))
            cases = [f"{prefix}.all_formats.color.{src_format}.{dst_format}.{layouts}_{args.blit_case}"]
        else:
            cases = [f"{prefix}.simple_tests.{args.blit_shape}.{args.blit_case}"]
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
    if args.suite in ("clears", "renderpass-loads", "renderpass-draws", "occlusion", "memory-commitment", "resolves"):
        env["ANVIL_CTS_FRAME_COMPLETIONS"] = "1"
    with (out / "run.log").open("w", encoding="utf-8") as console:
        proc = subprocess.run([str(deqp), f"--deqp-caselist-file={casefile}",
                               f"--deqp-log-filename={log}"], env=env, cwd=deqp.parent,
                              stdout=console, stderr=subprocess.STDOUT, timeout=1800 if args.suite in ("semaphores", "resolves") else 300)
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
    if args.suite == "pipeline-caches":
        calls = re.search(r"^Anvil pipeline cache calls: (\d+) creates, (\d+) destroys$", console_text, re.MULTILINE)
        if not calls or int(calls.group(1)) < len(cases) or calls.group(1) != calls.group(2):
            raise ValueError("missing or unbalanced pipeline cache calls")
        print(calls.group(0))
    if args.suite == "buffer-views":
        calls = re.search(r"^Anvil buffer view calls: (\d+) creates, (\d+) destroys$", console_text, re.MULTILINE)
        if not calls or int(calls.group(1)) < len(cases) or calls.group(1) != calls.group(2):
            raise ValueError("missing or unbalanced buffer view calls")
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
    counts = summarize(log, cases, allow_unsupported=args.suite == "blits")
    if args.suite in ("d16-transfers", "packed-depth-transfers") and counts["Pass"] == len(cases):
        expected = (8, 5, 18) if args.suite == "d16-transfers" else (24, 15, 49)
        board_counts = re.search(r"^Anvil board image totals: (\d+) uploads, 0 blits, 0 regions, (\d+) readbacks, "
                                 r"(\d+) submits, 0 CSD completions$", console_text, re.MULTILINE)
        if not board_counts or tuple(map(int, board_counts.groups())) != expected:
            raise ValueError("Depth copy and clear qualification requires all uploads, submissions and readbacks")
    if args.suite == "buffer-transfers" and counts["Pass"] == len(cases):
        calls = re.search(r"^Anvil buffer transfers: (\d+) fills, (\d+) updates, (\d+) copies, (\d+) regions; "
                          r"endpoint (\d+) fills, (\d+) updates, (\d+) update bytes, (\d+) DMA operations, "
                          r"(\d+) copies, (\d+) regions$", console_text, re.MULTILINE)
        # CTS 1.1.3.0 sends a 256-byte update, two 4-byte updates and a 128-byte update.
        # Three copies comprise one whole region, one byte, and sixteen regions of 1..16 bytes.
        if not calls or tuple(map(int, calls.groups())) != (4, 4, 3, 18, 4, 4, 392, 26, 3, 18):
            raise ValueError("buffer transfer results disagree with endpoint command, byte or DMA counts")
        if not re.search(r"^Anvil compute calls: 0 shader modules, 0 pipelines, 0 indirect commands, "
                         r"11 submits, 11 fence waits$", console_text, re.MULTILINE):
            raise ValueError("buffer transfer qualification requires eleven submitted and fenced command buffers")
        print(calls.group(0))
    if args.suite == "memory-commitment" and counts["Pass"]:
        checks = re.search(r"^Anvil memory commitment calls: ([1-9]\d*)$", console_text, re.MULTILINE)
        if not checks:
            raise ValueError("the commitment suite requires a live query on lazy device memory")
        print(checks.group(0))
    if args.suite in ("occlusion", "memory-commitment", "resolves") and counts["Pass"] == len(cases):
        frames = re.search(r"^Anvil V3D frame completions: (\d+) bin, (\d+) render$", console_text, re.MULTILINE)
        if not frames or min(map(int, frames.groups())) == 0:
            raise ValueError("the render pass requires completed binning and rendering")
        print(frames.group(0))
    if args.suite in ("clears", "renderpass-loads", "renderpass-draws") and counts["Pass"] == len(cases):
        if args.suite == "renderpass-draws":
            pipelines = re.search(r"^Anvil graphics pipeline creation: (\d+) submitted, (\d+) successful$",
                                  console_text, re.MULTILINE)
            if not pipelines or tuple(map(int, pipelines.groups())) != (len(cases), len(cases)):
                raise ValueError("every draw case requires a successful graphics pipeline")
        if args.suite in ("renderpass-loads", "renderpass-draws"):
            # Each case initializes its attachment and renders a rectangle, then reads it back.
            jobs = 2 * len(cases)
            readbacks = submits = len(cases)
        elif args.clear_layers == "single_layer":
            readbacks, submits = 1, 2
            jobs = 2 if args.clear_kind == "image" else 1
        else:
            # CTS creates 16 layers, a 12-layer view and a 5-layer clear rectangle range.
            readbacks, submits = 16, 17
            if args.clear_kind == "image":
                jobs = 16 + {"multiple_layers": 5, "remaining_array_layers": 8,
                             "remaining_array_layers_twostep": 9}[args.clear_layers]
            else:
                jobs = 12 + (5 if args.clear_kind == "partial_attachment" else 0)
        frames = re.search(r"^Anvil V3D frame completions: (\d+) bin, (\d+) render$", console_text, re.MULTILINE)
        if not frames or tuple(map(int, frames.groups())) != (jobs, jobs):
            raise ValueError(f"clear qualification requires {jobs} completed bin and render jobs")
        board = re.search(rf"^Anvil board image totals: 0 uploads, 0 blits, 0 regions, {readbacks} readbacks, "
                          rf"{submits} submits, 0 CSD completions$", console_text, re.MULTILINE)
        if not board:
            raise ValueError("clear qualification requires every submitted readback")
        print(frames.group(0))
        print(board.group(0))
    if args.suite == "resolves" and counts["Pass"] == len(cases):
        totals = re.search(r"^Anvil image resolves: (\d+) commands, (\d+) regions$", console_text, re.MULTILINE)
        if not totals or int(totals[1]) < len(cases) or int(totals[2]) < int(totals[1]):
            raise ValueError("the resolve suite requires submitted resolve regions in every case")
        print(totals.group(0))
    if args.suite == "blits" and counts["Pass"]:
        calls = re.search(r"^Anvil image calls: (\d+) uploads, (\d+) blits, (\d+) blit regions, (\d+) readbacks$",
                          console_text, re.MULTILINE)
        regions = 4 if args.blit_shape == "mirror_subregions" else 1
        if args.blit_formats:
            regions = 19
        expected = (2, 1, regions, 1)
        if not calls or tuple(map(int, calls.groups())) != expected:
            raise ValueError(f"passing blit case did not execute the upstream image calls {expected}")
        print(calls.group(0))
        board = re.search(r"^Anvil board image totals: (\d+) uploads, (\d+) blits, (\d+) regions, (\d+) readbacks, (\d+) submits, (\d+) CSD completions$",
                          console_text, re.MULTILINE)
        if not board or tuple(map(int, board.groups())) != expected + (4, regions):
            raise ValueError("blit result lacks the expected board submissions and V3D completions")
        print(board.group(0))
    if args.suite == "semaphores" and counts["Pass"] == len(cases):
        calls = re.search(r"^Anvil compute calls: .*?, (\d+) submits, (\d+) fence waits$", console_text, re.MULTILINE)
        if not calls or tuple(map(int, calls.groups())) != (32770, 2):
            raise ValueError("semaphore cases require the full 32768-link chain and both fences")
        print(calls.group(0))
    if args.suite == "fences-events" and counts["Pass"] == len(cases):
        calls = re.search(r"^Anvil compute calls: .*?, (\d+) submits, (\d+) fence waits$", console_text, re.MULTILINE)
        if not calls or min(map(int, calls.groups())) < 8:
            raise ValueError("missing queue submissions or fence waits from the synchronization suite")
        print(calls.group(0))
    if args.suite.startswith("indirect"):
        calls = re.search(r"^Anvil compute calls: (\d+) shader modules, (\d+) pipelines, (\d+) indirect commands, (\d+) submits, (\d+) fence waits$",
                          console_text, re.MULTILINE)
        if not calls or min(map(int, calls.groups())) < counts["Pass"]:
            raise ValueError("missing live compute calls for passing CTS cases")
        print(calls.group(0))
    print(f"{len(cases)} CTS cases: {counts['Pass']} passed, {counts['Fail']} failed")
    if counts["NotSupported"]:
        print(f"{counts['NotSupported']} cases reported NotSupported")
    return int(bool(counts["Fail"] or counts["NotSupported"]))


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (ValueError, OSError, subprocess.TimeoutExpired, ET.ParseError) as exc:
        print(exc, file=sys.stderr)
        sys.exit(2)
