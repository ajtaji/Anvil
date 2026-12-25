"""Where a returning proof lies in each board's memory, and a check of what the linker made of it.

A proof is a program that Anvil's monitor starts and gets control back from. It is linked at `load`, its stack grows down
from `stack`, it writes what it saw to `report`, and one that brings a memory pool of its own has `heap` for it. Its variables
follow its code; the whole Vulkan driver's are 80 MB and more, which do not fit below the stack, so a program with it links
them at `bss` (--bss-addr). `windows` are the ranges the board's monitor lets a program use:

  pi4       RaspberryPi4/Board/memmap.pi4, #PAY0_* and #PAY1_*
  pi3       RaspberryPi3/Board/memmap.pi3, #PAY0_LO and #PAY1_LO; the top is the firmware's to say, and this stays below
            what any setting of it leaves
  unoq      ArduinoQ/Board/memmap_q.unoq, #PAY0_* and #PAY1_*; load and stack as in tools/a64/payload_entry_check.py
  rockpi4c  RAM behind everything of its monitor (tools/rockpi4c_mali_job_proof.py puts a program's variables there). The
            address of its upload stage is known on the live board only, so a proof linked here is compiled, not run
"""
from __future__ import annotations

import re

STACK_BYTES = 0x100000          # what is kept for a proof's stack
HEAP_BYTES = 0x100000           # the pool of the state backend's proofs
REPORT_BYTES = 0x2000           # the smallest report; a proof with a larger one says so itself

_LAYOUTS = {
    "pi4": dict(load=0x01000000, stack=0x04F00000, report=0xE1C00000, heap=0x06200000, bss=0x50000000,
                windows=[(0x00500000, 0x07EFFFFF), (0x40000000, 0xFBFFFFFF)]),
    "pi3": dict(load=0x03A00000, stack=0x07900000, report=0x08000000, heap=0x08200000, bss=0x10000000,
                windows=[(0x02E00000, 0x02FFFFFF), (0x03A00000, 0x2FFFFFFF)]),
    "unoq": dict(load=0x46200000, stack=0x4A000000, report=0x4B000000, heap=0x4C000000, bss=0x50000000,
                 windows=[(0x40000000, 0xFFFFFFFF), (0x100000000, 0x13FFFFFFF)]),
    "rockpi4c": dict(load=0x11000000, stack=0x14F00000, report=0x15000000, heap=0x16000000, bss=0x18000000,
                     windows=[(0x10000000, 0x1FFFFFFF)]),
}


def state_proof_layout(target: str) -> dict:
    """The layout of a target, a copy its caller may change."""
    if target not in _LAYOUTS:
        raise ValueError(f"no layout for {target}: {', '.join(_LAYOUTS)}")
    layout = dict(_LAYOUTS[target])
    layout["windows"] = list(layout["windows"])
    return layout


def check_linked_layout(layout: dict, log: str) -> dict[str, list[str]]:
    """The ranges of a proof from the compiler's own words, first and last byte in hex: code, bss, stack, heap, report.

    Raises when the program is not linked where the layout says, when two ranges meet, or when one leaves the windows.
    """
    code = re.findall(r"occupying \$([0-9A-Fa-f]+)\.\.\$([0-9A-Fa-f]+)", log)
    bss = re.findall(r"\bbss \$([0-9A-Fa-f]+)\.\.\$([0-9A-Fa-f]+)", log)
    stack = re.findall(r"\bstack \$([0-9A-Fa-f]+)", log)
    if len(code) != 1 or len(bss) > 1 or len(stack) != 1:
        raise AssertionError(f"the compiler's report has {len(code)} code, {len(bss)} bss and {len(stack)} stack lines")
    if int(code[0][0], 16) != layout["load"] or int(stack[0], 16) != layout["stack"]:
        raise AssertionError(f"linked at ${code[0][0]} with its stack at ${stack[0]}, not where the layout says")
    ranges = {"code": ["0x" + x for x in code[0]]}
    if bss:                                         # a program without variables has none
        ranges["bss"] = ["0x" + x for x in bss[0]]
    for name, first, size in (("stack", layout["stack"] - STACK_BYTES, STACK_BYTES), ("heap", layout["heap"], HEAP_BYTES),
                              ("report", layout["report"], REPORT_BYTES)):
        ranges[name] = [hex(first), hex(first + size - 1)]
    spans = [(name, int(first, 16), int(last, 16)) for name, (first, last) in ranges.items()]
    for i, (name, first, last) in enumerate(spans):
        if first > last:
            raise AssertionError(f"{name} ends before it begins")
        if not any(low <= first and last <= high for low, high in layout["windows"]):
            raise AssertionError(f"{name} {first:#x}..{last:#x} is outside the board's windows")
        for other, low, high in spans[i + 1:]:
            if first <= high and low <= last:
                raise AssertionError(f"{name} overlaps {other}")
    return ranges


def _self_test() -> None:
    log = "bss ${b:X}..${c:X}  sha\n target X  stack ${s:X}\nimage 9 bytes, occupying ${l:X}..${m:X} - no maximum"
    for target in _LAYOUTS:
        v = state_proof_layout(target)
        good = dict(b=v["load"] + 0x80000, c=v["load"] + 0x8FFFF, s=v["stack"], l=v["load"], m=v["load"] + 0x7FFF)
        r = check_linked_layout(v, log.format(**good))
        far = dict(good, b=v["bss"], c=v["bss"] + 0x5FFFFFF)            # as a program with the whole driver has them
        assert int(check_linked_layout(v, log.format(**far))["bss"][0], 16) == v["bss"]
        assert list(r) == ["code", "bss", "stack", "heap", "report"] and int(r["stack"][1], 16) == v["stack"] - 1
        for wrong in (dict(l=v["load"] + 16), dict(s=v["stack"] + 16), dict(b=v["load"] + 0x100), dict(c=v["stack"] - 1),
                      dict(m=v["report"]), dict(c=v["load"])):
            try:
                check_linked_layout(v, log.format(**{**good, **wrong}))
            except AssertionError:
                continue
            raise SystemExit(f"{target}: not refused: {wrong}")
    assert state_proof_layout("pi4")["windows"] is not _LAYOUTS["pi4"]["windows"]
    print("vulkan_state_proof_layouts: PASS (4 boards, 24 wrong layouts refused)")


if __name__ == "__main__":
    _self_test()
