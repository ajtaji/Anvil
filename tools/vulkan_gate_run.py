#!/usr/bin/env python3
"""Compile a Pi 4 test gate and run it on the A64 interpreter: what the Vulkan
gate checks share. No GPU and no MMIO; a gate that touches either is stopped."""

from __future__ import annotations

import importlib.util
import os
import pathlib
import subprocess
import sys
import tempfile

from pmf_compiler import resolve_compiler as _pmf_resolve_compiler

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent
GATES = ROOT / "RaspberryPi4" / "Tests" / "Vulkan"
RUN_DIR = pathlib.Path(tempfile.mkdtemp(prefix="anvil_vk_gate_"))
LOAD = 0x00400000
STACK = 0x03000000
LOADER_LR = 0xDEAD0000
STEP_LIMIT = 200_000_000
MMIO = 0xFC000000


def locate_compiler(explicit) -> pathlib.Path:
    """The one compiler.

    `PMF_COMPILER` is the name the toolchain uses now that PureMetalForge
    builds from the command line and pmfc is retired; `PMFC` is still
    accepted so a transcript written before the rename runs unchanged.
    Whatever was named is routed through the shared, validating resolver
    (tools/pmf_compiler.py); the bare repo-root fallback below is
    unchanged (forum 977).
    """
    requested = explicit or os.environ.get("PMF_COMPILER") or os.environ.get("PMFC")
    if requested:
        return pathlib.Path(_pmf_resolve_compiler(requested))
    fallback = ROOT / "PureMetalForge.exe"
    if fallback.is_file():
        return fallback.resolve()
    raise SystemExit("set PMF_COMPILER to PureMetalForge.exe, or pass --compiler")


def load_interpreter(path: pathlib.Path):
    spec = importlib.util.spec_from_file_location("anvil_vkpg_a64_interp", path)
    if spec is None or spec.loader is None:
        raise SystemExit(f"vulkan_gate_run: cannot load {path}")
    mod = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = mod
    spec.loader.exec_module(mod)
    return mod


def compile_one(compiler: pathlib.Path, source: pathlib.Path, name: str,
                load: int = LOAD, stack: int = STACK) -> pathlib.Path:
    # Every checker process owns its artifacts. A fixed %TEMP% name let a
    # concurrent gate replace another process's image/debug sidecar between
    # compile and interpretation, producing shifting false results.
    image = RUN_DIR / name
    command = [
        str(compiler), "--compile", source.relative_to(ROOT).as_posix(),
        "-t", "pi4", "--load-addr", hex(load), "--stack-addr", hex(stack),
        "--entry-returns", "-o", str(image),
    ]
    env = os.environ.copy()
    env["PMF_ROOT"] = str(ROOT)
    run = subprocess.run(command, cwd=ROOT, env=env, text=True,
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT, check=False)
    if run.returncode or "pmfc: OK" not in run.stdout:
        raise SystemExit("vulkan_gate_run: %s failed to compile\n%s"
                         % (source.name, run.stdout))
    return image


def execute(a64, image: pathlib.Path):
    cpu = a64.A64()
    for i, byte in enumerate(image.read_bytes()):
        cpu.memory[LOAD + i] = byte
    a64.attach_symbols(cpu, image, LOAD)
    cpu.pc, cpu.sp, cpu.x[30] = LOAD, STACK, LOADER_LR
    seen = []

    def guard(addr: int, write: bool) -> None:
        if addr >= MMIO:
            seen.append((addr, write))
            kind = "write" if write else "read"
            raise SystemExit(
                f"vulkan_gate_run: MMIO {kind} at ${addr:08X}, so this image is not safe "
                "to run on a desk")

    def load(addr: int, size: int) -> int:
        cpu.align_guard(addr, size, False)
        guard(addr, False)
        return sum(cpu.memory.get(addr + i, 0) << (8 * i) for i in range(size))

    def store(addr: int, value: int, size: int) -> None:
        cpu.align_guard(addr, size, True)
        guard(addr, True)
        for i in range(size):
            cpu.memory[addr + i] = (value >> (8 * i)) & 0xFF

    cpu.load = load
    cpu.store = store
    for steps in range(STEP_LIMIT):
        if cpu.pc == LOADER_LR:
            return cpu, cpu.x[0] & 0xFFFFFFFFFFFFFFFF, steps
        cpu.step()
    raise SystemExit(f"vulkan_gate_run: the probe did not return in {STEP_LIMIT} steps")
