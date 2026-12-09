#!/usr/bin/env python3
"""Registry, source, public emitted-code and mutation gate for semaphores.

This checks the binary transaction engine, exact core-1.0 entry points,
VkSubmitInfo wait/signal adaptation, immediate and polled queue completion,
failure rollback, dispatch exposure, and generation-safe device teardown.
"""

from __future__ import annotations

import argparse
import contextlib
import importlib.util
import os
import pathlib
import sys
import tempfile
import xml.etree.ElementTree as ET
import pathlib as _pmfpath
from pmf_compiler import resolve_compiler

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCE = ROOT / "Anvil" / "Graphics" / "Vulkan" / "vk_semaphore.pbi"
API = ROOT / "Anvil" / "Graphics" / "Vulkan" / "vk_api.pbi"
COMMAND = ROOT / "Anvil" / "Graphics" / "Vulkan" / "vk_command.pbi"
CORE = ROOT / "Anvil" / "Graphics" / "Vulkan" / "vk_core_1_0.pbi"
BACKEND = ROOT / "Anvil" / "Graphics" / "Vulkan" / "vk_backend_test.pbi"
DISPATCH = ROOT / "Anvil" / "Graphics" / "Vulkan" / "vk_dispatch.pbi"
GATE = ROOT / 'RaspberryPi4/Tests/Vulkan/vulkan_semaphore_gate.pi4'
RESOURCE_CHECK = ROOT / "tools" / "vulkan_resource_check.py"
MAGIC = 0x564B534D
OUT = 0x06000000
ROWS = 0x06000100

MUTATIONS = (
    (
        "unsignaled wait accepted",
        SOURCE,
        "If (repeatedUses=0 And avkSemTxSawWait[x]<>0) Or avkSemTxFinal[x] <> #ANVIL_VK_SEM_SIGNALED",
        "If (repeatedUses=0 And avkSemTxSawWait[x]<>0) Or avkSemTxFinal[x] < 0",
    ),
    (
        "signal of signaled payload accepted",
        SOURCE,
        "If (repeatedUses=0 And avkSemTxSawSignal[x]<>0) Or avkSemTxFinal[x] <> #ANVIL_VK_SEM_UNSIGNALED",
        "If (repeatedUses=0 And avkSemTxSawSignal[x]<>0) Or avkSemTxFinal[x] < 0",
    ),
    (
        "cross-device semaphore accepted",
        SOURCE,
        "If avkSemDev[s] <> d Or avkSemDevGen[s] <> avkTokenGen(device)\n      avkSemaphoreClearReservation(t)",
        "If avkSemDev[s] < 0 Or avkSemDevGen[s] <> avkTokenGen(device)\n      avkSemaphoreClearReservation(t)",
    ),
    (
        "completion ignores consumed final state",
        SOURCE,
        "avkSemSignaled[s] = avkSemTxFinal[x]\n      avkSemPendingSignal[s] = 0",
        "avkSemSignaled[s] = #ANVIL_VK_SEM_SIGNALED\n      avkSemPendingSignal[s] = 0",
    ),
    (
        "rollback restores final instead of prior state",
        SOURCE,
        "avkSemSignaled[s] = avkSemTxPrior[x]\n        avkSemPendingSignal[s] = 0",
        "avkSemSignaled[s] = avkSemTxFinal[x]\n        avkSemPendingSignal[s] = 0",
    ),
    (
        "destroy ignores pending signal",
        SOURCE,
        "If avkSemPendingSignal[s] <> 0 Or avkSemPendingWait[s] <> 0 Or avkSemaphoreReservedByAny(s) <> 0\n    ProcedureReturn avkFault",
        "If avkSemPendingSignal[s] < 0 Or avkSemPendingWait[s] <> 0 Or avkSemaphoreReservedByAny(s) <> 0\n    ProcedureReturn avkFault",
    ),
    (
        "destroy ignores uncommitted reservation",
        SOURCE,
        "If avkSemPendingSignal[s] <> 0 Or avkSemPendingWait[s] <> 0 Or avkSemaphoreReservedByAny(s) <> 0\n    ProcedureReturn avkFault",
        "If avkSemPendingSignal[s] <> 0 Or avkSemPendingWait[s] <> 0 Or avkSemaphoreReservedByAny(s) < 0\n    ProcedureReturn avkFault",
    ),
    (
        "second reservation steals a payload",
        SOURCE,
        "If avkSemPendingSignal[s] <> 0 Or avkSemPendingWait[s] <> 0 Or avkSemaphoreReservedByAny(s) <> 0\n      avkSemaphoreClearReservation(t)",
        "If avkSemPendingSignal[s] <> 0 Or avkSemPendingWait[s] <> 0 Or avkSemaphoreReservedByAny(s) < 0\n      avkSemaphoreClearReservation(t)",
    ),
    (
        "reused device generation inherits reservation authority",
        SOURCE,
        "If avkSemDev[s] <> d Or avkSemDevGen[s] <> avkTokenGen(device)\n      avkSemaphoreClearReservation(t)",
        "If avkSemDev[s] <> d Or avkSemDevGen[s] < 0\n      avkSemaphoreClearReservation(t)",
    ),
    (
        "failed reservation leaves staged transaction active",
        SOURCE,
        "avkSemTxStage[t] = #ANVIL_VK_SEM_TX_FREE\nEndProcedure",
        "avkSemTxStage[t] = #ANVIL_VK_SEM_TX_RESERVED\nEndProcedure",
    ),
    (
        "flight drops semaphore ownership",
        COMMAND,
        "avkFlightFence = f\n  avkFlightSemaphoreReservation = semaphoreReservation\n  avkFlightGpuLeaseHeld = leaseRequired",
        "avkFlightFence = f\n  avkFlightSemaphoreReservation = #VK_NULL_HANDLE\n  avkFlightGpuLeaseHeld = leaseRequired",
    ),
    (
        "successful flight rolls semaphore state back",
        COMMAND,
        "semRc = avkSemaphoreComplete(avkFlightSemaphoreReservation)",
        "semRc = avkSemaphoreRollback(avkFlightSemaphoreReservation)",
    ),
    (
        "failed flight publishes semaphore signal",
        COMMAND,
        "Else\n      avkSemaphoreRollback(avkFlightSemaphoreReservation)\n    EndIf",
        "Else\n      avkSemaphoreComplete(avkFlightSemaphoreReservation)\n    EndIf",
    ),
    (
        "public waits encoded as signals",
        API,
        "ops[opCount]\\operation=#ANVIL_VK_SEM_OP_WAIT",
        "ops[opCount]\\operation=#ANVIL_VK_SEM_OP_SIGNAL",
    ),
    (
        "unsupported wait stage accepted",
        API,
        "If stage=0 Or (stage & (~allowedStages))",
        "If stage<0 Or (stage & (~allowedStages))<0",
    ),
    (
        "device teardown skips semaphore reset",
        COMMAND,
        "rc = avkSemaphoreResetDevice(device)",
        "rc = #VK_SUCCESS",
    ),
    (
        "deferred backend fault is reported as completion",
        BACKEND,
        "ProcedureReturn -1\n  EndIf\n  If avkTbBusy <> 0",
        "ProcedureReturn 1\n  EndIf\n  If avkTbBusy <> 0",
    ),
    (
        "vkGetFenceStatus hides deferred device loss",
        API,
        "pollResult = avkFlightPoll()\n  If pollResult < 0 : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf\n  ProcedureReturn AnvilVkFenceStatus",
        "pollResult = avkFlightPoll()\n  If pollResult < -1 : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf\n  ProcedureReturn AnvilVkFenceStatus",
    ),
    (
        "vkWaitForFences hides deferred device loss",
        COMMAND,
        "pollResult = avkFlightPoll()\n    If pollResult < 0 : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf\n    signalled = 0",
        "pollResult = avkFlightPoll()\n    If pollResult < -1 : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf\n    signalled = 0",
    ),
    (
        "vkDeviceWaitIdle hides deferred device loss",
        COMMAND,
        "While avkFlightActive <> 0\n    pollResult = avkFlightPoll()\n    If pollResult < 0 : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf",
        "While avkFlightActive <> 0\n    pollResult = avkFlightPoll()\n    If pollResult < -1 : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf",
    ),
)


def load_harness():
    spec = importlib.util.spec_from_file_location("anvil_vksem_resource_gate", RESOURCE_CHECK)
    if spec is None or spec.loader is None:
        raise RuntimeError("cannot load emitted-gate harness")
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    module.GATE = GATE
    return module


def u64(cpu, address: int) -> int:
    return sum(cpu.memory.get(address + i, 0) << (8 * i) for i in range(8))


def emitted(harness, compiler: pathlib.Path, interpreter: pathlib.Path,
            mutation: tuple[pathlib.Path, str, str] | None = None):
    a64 = harness.load_interpreter(interpreter)
    sources: dict[str, str] = {}
    if mutation:
        path, before, after = mutation
        original = path.read_text(encoding="utf-8")
        if original.count(before) != 1:
            raise AssertionError("mutant anchor count is not one: " + before)
        sources[path.name] = original.replace(before, after, 1)
    cpu, rc, steps = harness.run_once(a64, compiler, sources)
    magic = u64(cpu, OUT)
    count = u64(cpu, OUT + 8)
    failures = u64(cpu, OUT + 16)
    failed_rows = [i + 1 for i in range(count) if u64(cpu, ROWS + i * 8) == 0]
    return rc, steps, magic, count, failures, failed_rows


def locate(value: str | None, choices: list[pathlib.Path], label: str) -> pathlib.Path:
    if value:
        choices.insert(0, pathlib.Path(value))
    for path in choices:
        if path.is_file():
            return path.resolve()
    raise RuntimeError(label + " not found")


def registry_contract(registry: pathlib.Path) -> int:
    data = registry.read_bytes().replace(b"\r\n", b"\n")
    root = ET.fromstring(data)
    required = {
        "vkCreateSemaphore": ("VkResult", "VkDevice"),
        "vkDestroySemaphore": ("void", "VkDevice"),
    }
    found: dict[str, tuple[str, str]] = {}
    for command in root.findall("./commands/command"):
        proto = command.find("proto")
        if proto is None or proto.find("name") is None or proto.find("type") is None:
            continue
        name = proto.find("name").text or ""
        if name not in required:
            continue
        first = command.find("param/type")
        found[name] = (proto.find("type").text or "", "" if first is None else first.text or "")
    if found != required:
        raise AssertionError(f"pinned registry semaphore prototypes drifted: {found!r}")
    features = root.findall("./feature[@number='1.0']")
    if not features:
        raise AssertionError("pinned registry has no core version 1.0 feature")
    names = {node.get("name") for feature in features
             for node in feature.findall("./require/command")}
    if set(required) - names:
        raise AssertionError("semaphore commands are no longer core Vulkan 1.0")
    return 5


def source_contract(text: str, api: str, command: str, core: str,
                    backend: str, dispatch: str) -> int:
    required = (
        "#ANVIL_VK_SEM_UNSIGNALED = 0",
        "#ANVIL_VK_SEM_SIGNALED = 1",
        "#ANVIL_VK_SEM_TX_RESERVED = 1",
        "#ANVIL_VK_SEM_TX_COMMITTED = 2",
        "Procedure.i avkSemaphoreReserve(",
        "Procedure.i avkSemaphoreCommit(",
        "Procedure.i avkSemaphoreComplete(",
        "Procedure.i avkSemaphoreRollback(",
        "Procedure.i avkSemaphoreResetDevice(",
        "avkSemTxPrior[x] = avkSemSignaled[s]",
        "avkSemSignaled[s] = avkSemTxFinal[x]",
        "avkSemSignaled[s] = avkSemTxPrior[x]",
        "avkSemPendingSignal[s] = avkSemTxSawSignal[x]",
        "avkSemPendingWait[s] = avkSemTxSawWait[x]",
        "avkSemaphoreReservedByAny(s)",
        "avkSemDevGen[s] = avkTokenGen(device)",
        "avkSemTxDevGen[t] = avkTokenGen(device)",
        "avkDevGen[avkSemTxDev[t]] <> avkSemTxDevGen[t]",
    )
    for token in required:
        if token not in text:
            raise AssertionError("source contract token missing: " + token)
    forbidden = (
        "VK_SEMAPHORE_TYPE_TIMELINE",
        "vkSignalSemaphore",
        "vkWaitSemaphores",
    )
    for token in forbidden:
        if token in text:
            raise AssertionError("unintegrated binary module makes unsupported claim: " + token)
    # Reservation validates projected payloads before publishing any change.
    reserve = text.split("Procedure.i avkSemaphoreReserveSequence(", 1)[1].split(
        "Procedure.i avkSemaphoreCommit(", 1)[0]
    if any(name + "[s]=" in reserve.replace(" ", "") for name in
           ("avkSemSignaled", "avkSemPendingSignal", "avkSemPendingWait")):
        raise AssertionError("reserve mutates externally visible semaphore state")
    integrated = {
        "api": (api, (
            "Procedure.i vkCreateSemaphore(device.i, *pCreateInfo.VkSemaphoreCreateInfo, *pAllocator, *pSemaphore)",
            "Procedure vkDestroySemaphore(device.i, semaphore.i, *pAllocator)",
            "ops[opCount]\\operation=#ANVIL_VK_SEM_OP_WAIT",
            "ops[opCount]\\operation=#ANVIL_VK_SEM_OP_SIGNAL",
            "stage=0 Or (stage & (~allowedStages))",
            "rc=AnvilVkQueueSubmitOne(queue,buffers[0],fence,reservation)",
            "avkSemaphoreRollback(reservation)",
            "avkSemaphoreReserveSequence(device,opCount,@ops[0],@reservation,Bool(submitCount>1))",
            "avkSubmitBatch(queue,commandCount,@buffers[0],fence,reservation,opCount,@boundaries[0])",
        )),
        "command": (command, (
            'XIncludeFile "Anvil/Graphics/Vulkan/vk_semaphore.pbi"',
            "Global avkFlightSemaphoreReservation.i = 0",
            "job = avkSemaphoreCommit(semaphoreReservation)",
            "semRc = avkSemaphoreComplete(avkFlightSemaphoreReservation)",
            "avkSemaphoreRollback(avkFlightSemaphoreReservation)",
            "avkFlightSemaphoreReservation = semaphoreReservation",
            "rc = avkSemaphoreResetDevice(device)",
            "If pollResult < 0 : ProcedureReturn #VK_ERROR_DEVICE_LOST : EndIf",
        )),
        "core": (core, (
            "#VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO = 9",
            "Structure VkSemaphoreCreateInfo Align #PB_Structure_AlignC",
        )),
        "backend": (backend, (
            "Procedure AnvilVkTestBackendFailPollNext(code.i)",
            "avkTbPollFail = 0",
            "ProcedureReturn -1",
        )),
        "dispatch": (dispatch, (
            'avkDispatchName(*pName, "vkCreateSemaphore")',
            'avkDispatchName(*pName, "vkDestroySemaphore")',
        )),
    }
    added = 0
    for label, (body, tokens) in integrated.items():
        for token in tokens:
            if token not in body:
                raise AssertionError(f"{label} integration token missing: {token}")
            added += 1
    return len(required) + len(forbidden) + 1 + added


@contextlib.contextmanager
def checker_lock():
    """Serialize Vulkan gates that share the compiler and staged sources."""
    lock_path = pathlib.Path(tempfile.gettempdir()) / "anvil_vk_pipeline_check.lock"
    with lock_path.open("a+b") as stream:
        stream.seek(0, os.SEEK_END)
        if stream.tell() == 0:
            stream.write(b"0")
            stream.flush()
        stream.seek(0)
        if os.name == "nt":
            import msvcrt
            msvcrt.locking(stream.fileno(), msvcrt.LK_LOCK, 1)
            try:
                yield
            finally:
                stream.seek(0)
                msvcrt.locking(stream.fileno(), msvcrt.LK_UNLCK, 1)
        else:
            import fcntl
            fcntl.flock(stream.fileno(), fcntl.LOCK_EX)
            try:
                yield
            finally:
                fcntl.flock(stream.fileno(), fcntl.LOCK_UN)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--registry", required=True, type=pathlib.Path)
    parser.add_argument("--compiler")
    parser.add_argument("--interp")
    parser.add_argument("--mutate", action="store_true")
    args = parser.parse_args(argv); args.compiler = _pmfpath.Path(resolve_compiler(args.compiler)) if args.compiler else args.compiler
    try:
        with checker_lock():
            checks = registry_contract(args.registry)
            source = SOURCE.read_text(encoding="utf-8")
            checks += source_contract(
                source, API.read_text(encoding="utf-8"),
                COMMAND.read_text(encoding="utf-8"), CORE.read_text(encoding="utf-8"),
                BACKEND.read_text(encoding="utf-8"), DISPATCH.read_text(encoding="utf-8"))
            harness = load_harness()
            compiler = locate(args.compiler, [ROOT / "PureMetalForge.exe",
                pathlib.Path(r"C:\Embedded Compiler\PureBasicCode\OpenGl Work\ArduinoBasic\PureMetalForge.exe")], "PureMetalForge")
            interpreter = locate(args.interp, [ROOT / "tools" / "a64" / "a64_interp.py"], "A64 interpreter")
            rc, steps, magic, count, failures, failed_rows = emitted(harness, compiler, interpreter)
            if (rc, magic, failures) != (0, MAGIC, 0) or count < 245:
                raise AssertionError(
                    f"emitted gate rc={rc} magic={magic:#x} rows={count} "
                    f"failures={failures} bad={failed_rows}")
            checks += count + 3
            print(f"PASS: {checks} semaphore registry/source/emitted checks; "
                  f"{count} emitted rows, {steps:,} A64 instructions")
            if args.mutate:
                for label, path, before, after in MUTATIONS:
                    mrc, _, mmagic, _, mfails, _ = emitted(
                        harness, compiler, interpreter, (path, before, after))
                    if mrc == 0 and mmagic == MAGIC and mfails == 0:
                        raise AssertionError(label + " mutant survived")
                    print("RED:", label)
        return 0
    except (AssertionError, OSError, RuntimeError, ET.ParseError) as exc:
        print("FAIL:", exc, file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
