"""Build the small Neon Vulkan gates and judge them: Main() returns 0, or the number of the check that failed.

A gate is a program for the Pi 4 that needs no hardware: the driver's own files between stand-ins. Without a board its
emitted code runs in tools/a64/a64_interp.py. With --images DIR nothing runs here: every gate is built as a program that
returns to Anvil's monitor, DIR/NAME/proof.img.pmf, for tools/board_run.py with --expect-x0 0. A gate with a fault put in
on purpose is DIR/NAME_faulty, and passes when it returns anything but 0.
"""
import argparse
import importlib.util
import os
from pathlib import Path
import re
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parent.parent
TESTS = ROOT / "RaspberryPi4/Tests/Vulkan"
VULKAN = ROOT / "Anvil/Graphics/Vulkan"
sys.path.insert(0, str(ROOT / "tools"))
sys.path.insert(0, str(ROOT / "tools/a64"))
from pmf_compiler import resolve_compiler  # noqa: E402

DEFAULT_COMPILER = Path(r"C:\Embedded Compiler\PureBasicCode\OpenGl Work\ArduinoBasic\PureMetalForge.exe")
LOAD = 0x00400000
STACK = 0x03000000
STACK_BYTES = 0x00100000
LOADER_LR = 0xDEAD0000
STEP_LIMIT = 2_000_000


def load_interpreter(path: Path):
    spec = importlib.util.spec_from_file_location("anvil_neon_vk_chrome_a64", path)
    if spec is None or spec.loader is None:
        raise AssertionError(f"cannot load interpreter: {path}")
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


def symbols(path: Path) -> dict[str, int]:
    pairs = (line.split("=", 1) for line in path.read_text(encoding="utf-8-sig").splitlines() if "=" in line)
    return {key.strip(): int(value.strip(), 0) for key, value in pairs if key.strip().startswith("__")}


def symbol_bounds(path: Path) -> tuple[int, int]:
    found = symbols(path)
    return found["__bss_start__"], found["__bss_end__"]


def execute(a64, image: Path, step_limit: int = STEP_LIMIT) -> tuple[int, int]:
    blob = image.read_bytes()
    found = symbols(Path(str(image) + ".sym"))
    bss = found["__bss_start__"], found["__bss_end__"]
    code = (LOAD, LOAD + len(blob))
    stack = (STACK - STACK_BYTES, STACK + 16)

    def contains(ranges, address: int, size: int) -> bool:
        return size > 0 and any(lo <= address and address + size <= hi for lo, hi in ranges)

    cpu = a64.A64()
    cpu.memory = {LOAD + i: byte for i, byte in enumerate(blob)}
    a64.attach_symbols(cpu, image, LOAD)
    cpu.pc = LOAD
    cpu.sp = STACK
    cpu.x[30] = LOADER_LR

    def load(address: int, size: int) -> int:
        cpu.align_guard(address, size, False)
        if not contains((code, bss, stack), address, size):
            raise AssertionError(f"oracle read outside image/BSS/stack: {address:#x}+{size}")
        return sum(cpu.memory.get(address + i, 0) << (8 * i) for i in range(size))

    def store(address: int, value: int, size: int) -> None:
        cpu.align_guard(address, size, True)
        if not contains((bss, stack), address, size):
            raise AssertionError(f"oracle write outside BSS/stack: {address:#x}+{size}")
        for i in range(size):
            cpu.memory[address + i] = (value >> (8 * i)) & 0xFF

    cpu.load = load
    cpu.store = store
    deadline = time.monotonic() + 300
    for steps in range(step_limit):
        if steps % 1024 == 0 and time.monotonic() > deadline:
            raise AssertionError("emitted gate exceeded its five-minute wall-clock bound")
        if cpu.pc == LOADER_LR:
            return cpu.x[0], steps
        if cpu.pc == LOAD + found["__a64_bss_zero"]:
            cpu.pc = LOAD + found["__a64_bss_done"]     # memory reads as zero here; clearing the whole driver's takes minutes
        cpu.step()
    raise AssertionError(f"emitted gate did not return within {step_limit:,} instructions")


def procedure_body(text: str, name: str) -> str:
    matches = list(re.finditer(rf"(?mi)^Procedure(?:\.[A-Za-z])?\s+{re.escape(name)}\s*\([^\r\n]*\)", text))
    if len(matches) != 1:
        raise AssertionError(f"expected one procedure owner for {name}, found {len(matches)}")
    match = matches[0]
    end = re.search(r"(?mi)^EndProcedure\s*$", text[match.end():])
    if not end:
        raise AssertionError(f"adapter procedure {name} has no EndProcedure")
    return text[match.start():match.end() + end.end()]


class Gates:
    def __init__(self, doc: str, *switches: str):
        ap = argparse.ArgumentParser(description=doc)
        for switch in switches:
            ap.add_argument(switch, action="store_true")
        ap.add_argument("--compiler", type=Path, default=DEFAULT_COMPILER)
        ap.add_argument("--images", type=Path, metavar="DIR", help="build for the board and run nothing here")
        self.options = a = ap.parse_args()
        self.compiler = resolve_compiler(a.compiler)
        self.images = a.images.resolve() if a.images else None
        self.a64 = None

    def compile(self, label: str, source: Path, image: Path, flags: list[str]) -> None:
        run = subprocess.run([str(self.compiler), "--compile", str(source), "-t", "pi4", "-s", "--entry-returns", *flags, "-o", str(image)],
                             cwd=ROOT, env=dict(os.environ, PMF_ROOT=str(ROOT)), capture_output=True, text=True)
        if run.returncode or not image.is_file():
            raise AssertionError(f"{label} compilation failed:\n{run.stdout}\n{run.stderr}")

    def compiles(self, label: str, source: Path, image: Path, flags: list[str]) -> None:
        self.compile(label, source, image, flags)
        print(f"PASS: {label}")

    def judge_text(self, label: str, name: str, text: str, work: Path, step_limit: int = 3_000_000, faulty: bool = False, whole_driver: bool = False) -> int | None:
        source = work / f"{name}.pi4"
        source.write_text(text, encoding="utf-8")
        return self.judge(label, source, work, step_limit, faulty, whole_driver)

    def judge(self, label: str, source: Path, work: Path, step_limit: int = 3_000_000, faulty: bool = False, whole_driver: bool = False) -> int | None:
        """The instructions the gate took, or None when nothing ran here. The whole driver's variables need a place of their own."""
        if self.images:
            place = self.images / (source.stem + ("_faulty" if faulty else ""))
            place.mkdir(parents=True, exist_ok=True)
            self.compile(label, source, place / "proof.img", ["--load-addr", "0x1000000", "--stack-addr", "0x4F00000", "--wants-services",
                                                               *(["--bss-addr", "0x50000000"] if whole_driver else [])])
            print(f"BUILT, not run: {label}: {place / 'proof.img.pmf'}")
            return None
        image = work / (source.stem + ".img")
        self.compile(label, source, image, ["--load-addr", "0x400000", "--bss-addr", "0x10000000" if whole_driver else "0x800000", "--stack-addr", "0x3000000"])
        if self.a64 is None:
            self.a64 = load_interpreter(ROOT / "tools/a64/a64_interp.py")
            base = self.a64.A64

            class FloatingPointA64(base):
                def __init__(self):
                    super().__init__()
                    self.enable_system_registers(el=2)

            self.a64.A64 = FloatingPointA64
        result, steps = execute(self.a64, image, step_limit)
        if faulty and not result:
            raise AssertionError(f"{label}: nothing noticed the fault")
        if result and not faulty:
            raise AssertionError(f"{label}: check {result} failed after {steps:,} instructions")
        print(f"PASS: {label} ({f'caught by check {result}' if faulty else f'{steps:,} emitted A64 instructions'})")
        return steps
