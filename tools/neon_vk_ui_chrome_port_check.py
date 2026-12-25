"""The UI chrome's drawing on the Vulkan port: its gate judged, and the whole Pi 4 Vulkan composition compiled."""
from pathlib import Path
import tempfile

from neon_gate_run import Gates, TESTS


def main() -> int:
    gates = Gates(__doc__)
    with tempfile.TemporaryDirectory(prefix="neon-vk-ui-chrome-") as temp:
        gates.judge("UI chrome drawing", TESTS / "neon_vk_ui_chrome_gate.pi4", Path(temp))
        gates.compiles("the whole Pi 4 Vulkan composition", TESTS / "neon_vk_ui_chrome_full_compile.pi4", Path(temp) / "ui_full.img",
                       ["--load-addr", "0x400000", "--bss-addr", "0x10000000", "--stack-addr", "0x3000000"])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
