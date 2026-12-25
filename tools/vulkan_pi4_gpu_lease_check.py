#!/usr/bin/env python3
"""The Pi 4 backend's lease of the GPU: idle, its two owners, and shut after a failure."""
from pathlib import Path
import tempfile

from neon_gate_run import Gates, TESTS


def main() -> int:
    gates = Gates(__doc__)
    with tempfile.TemporaryDirectory(prefix="anvil-pi4-gpu-lease-") as temp:
        gates.judge("Pi 4 GPU lease", TESTS / "vulkan_pi4_gpu_lease_gate.pi4", Path(temp), whole_driver=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
