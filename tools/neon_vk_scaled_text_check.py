"""TrueType text through the camera and the canvas, by the driver's own procedures (see neon_gate_run.py)."""
from pathlib import Path
import tempfile

from neon_gate_run import Gates, TESTS


def main() -> int:
    gates = Gates(__doc__)
    with tempfile.TemporaryDirectory(prefix="neon-vk-scaled-text-") as temp:
        gates.judge("production TrueType glyph transform and preflight", TESTS / "neon_vk_scaled_text_gate.pi4", Path(temp))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
