#!/usr/bin/env python3
"""The record of a finished frame that waits to be shown: published once, matched, consumed once, or withdrawn.

The gate, RaspberryPi4/Tests/neon_vk_display_record_gate.pi4, runs the record and its bridge to the swapchain on the
driver's test backend, and once more with each of two faults in what it asks.
"""
from pathlib import Path
import tempfile

from neon_gate_run import Gates, ROOT, VULKAN

FIXTURE = ROOT / "RaspberryPi4/Tests/neon_vk_display_record_gate.pi4"
FAULTS = (
    ("a stale target accepted", "nvdPresentMatches(5, $1234) <> 0", "nvdPresentMatches(5, $1234) = 0"),
    ("a frame consumed twice", "nvdPresentConsume(4, $1234) <> 0", "nvdPresentConsume(4, $1234) = 0"),
)


def must(text: str, needle: str) -> None:
    if needle not in text:
        raise AssertionError(f"missing anchor: {needle}")


class Record:
    def __init__(self):
        self.state = 0
        self.target = 0
        self.framebuffer = 0
        self.sequence = 0

    def publish(self, target, framebuffer, sequence, width, height, pitch):
        if self.state or target < 1 or not framebuffer or sequence < 1:
            return False
        if width < 1 or height < 1 or pitch < width * 4:
            return False
        self.state, self.target, self.framebuffer, self.sequence = 1, target, framebuffer, sequence
        return True

    def matches(self, target, framebuffer):
        return self.state == 1 and self.target == target and self.framebuffer == framebuffer

    def consume(self, target, framebuffer):
        if not self.matches(target, framebuffer):
            return False
        self.state = 0
        return True

    def invalidate(self, target, framebuffer):
        if not self.state:
            return True
        if not self.matches(target, framebuffer):
            return False
        self.state = 0
        return True


def main() -> int:
    gates = Gates(__doc__)
    adapter = (VULKAN / "neon_vk_chrome.pbi").read_text(encoding="utf-8-sig")
    display = (VULKAN / "neon_vk_display.pbi").read_text(encoding="utf-8-sig")
    bridge = (VULKAN / "neon_vk_wsi_bridge.pbi").read_text(encoding="utf-8-sig")
    fixture = FIXTURE.read_text(encoding="utf-8-sig")
    if "nvcPresent" in adapter:
        raise AssertionError("adapter retains a second present authority")
    for needle in (
        'XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_display.pbi"',
        "nvcNextTargetGeneration = nvcNextTargetGeneration + 1",
        "nvcNextTargetGeneration = #NVC_MAX_GENERATION",
        "nvcTargetGeneration = nvcNextTargetGeneration",
        "nvcNextFrameSequence = nvcNextFrameSequence + 1",
        "nvdPresentPublish(nvcTargetGeneration, nvcFramebuffer",
        "nvdPresentMatches(nvcTargetGeneration, nvcFramebuffer)",
        "nvdPresentPending()",
        "nvdPresentConsume(nvcTargetGeneration, nvcFramebuffer)",
        "nvdPresentClear()",
        "nvdWsiMarkReady()", "nvdWsiReserve()", "nvdWsiCommit()", "nvdWsiRollback()",
        "NeonVkChromeWsiAttach(device.i, swapchain.i, imageIndex.i)",
    ):
        must(adapter, needle)
    for needle in (
        "frameSequence.q", "targetGeneration.i", "framebuffer.i",
        "nvdPresentPublish", "nvdPresentMatches", "nvdPresentConsume",
        "nvdPresentInvalidate",
    ):
        must(display, needle)
    for needle in (
        'XIncludeFile "Anvil/Graphics/Vulkan/vk_wsi.pbi"',
        "nvdWsiAttach", "nvdWsiMarkReady", "nvdWsiReserve", "nvdWsiCommit",
        "nvdWsiComplete", "nvdWsiRollback", "avkWsiImageKey",
        "avkWsiPresentReserve", "avkWsiPresentCommit", "avkWsiPresentComplete",
        "#NVD_WSI_RESERVED", "nvdWsiState = #NVD_WSI_RESERVED",
        "avkWsiReleaseImage",
    ):
        must(bridge, needle)
    for needle in (
        "nvdPresentPublish(4, $1234", "nvdPresentConsume(4, $1234)",
        "nvdPresentInvalidate(4, $1234)", "nvdPresentInvalidate(5, $1234)",
        "nvdPresentClear()", "NvdWsiRollbackGate()",
        "avkWsiImageState(device, swapchain, image) <> #ANVIL_VK_WSI_IMAGE_AVAILABLE",
        "nvdWsiTicket <> 0",
        "nvdWsiTicket = ticket + 1",
        "nvdPresentInvalidate(7, $5678) <> 0 Or nvdPresentPending() = 0",
    ):
        must(fixture, needle)

    rec = Record()
    assert rec.publish(4, 0x1234, 1, 640, 360, 2560)
    assert not rec.publish(4, 0x1234, 2, 640, 360, 2560)
    assert not rec.matches(5, 0x1234)
    assert not rec.consume(5, 0x1234)
    assert rec.consume(4, 0x1234)
    assert not rec.consume(4, 0x1234)
    assert rec.publish(4, 0x1234, 2, 640, 360, 2560)
    assert not rec.invalidate(4, 0x1235)
    assert rec.invalidate(4, 0x1234)
    with tempfile.TemporaryDirectory(prefix="anvil-nvd-") as temp:
        gates.judge_text("present record", "present_record", fixture, Path(temp))
        for i, (label, old, new) in enumerate(FAULTS):
            must(fixture, old)
            gates.judge_text(f"present record with {label}", f"present_record_{i + 1}", fixture.replace(old, new), Path(temp), faulty=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
