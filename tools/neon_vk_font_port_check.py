"""The Neon Vulkan font handle: faces, sizes, spacing, measuring, placing and carets (see neon_gate_run.py)."""
from pathlib import Path
import tempfile

from neon_gate_run import Gates, TESTS


def main() -> int:
    gates = Gates(__doc__)
    with tempfile.TemporaryDirectory(prefix="neon-vk-font-port-") as temp:
        gates.judge("Neon Vulkan font handle, metrics and placement", TESTS / "neon_vk_font_port_gate.pi4", Path(temp))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
