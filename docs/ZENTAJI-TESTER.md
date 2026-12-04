# Local Zentaji tester bundle

`tools/zentaji_package.py` packages an existing counted Anvil image and signed
ASM `zenwin.exe`. It does not compile either program. Supply the current native
tools directory and the existing signing script explicitly:

```text
python tools/zentaji_package.py --zen-tools <tools/zentaji> --output <new-folder> --archive <new-zip> --sign-script <signing/sign.ps1>
```

Run this recipe on Windows with PowerShell 7 available as `pwsh.exe`. It verifies
the emulator signature, the monitor's six-file signed catalog, image metadata
and source hashes. It refuses existing output paths. The package and archive
receive signed catalogs, verified with the existing signing identity. It never
installs certificates or modifies trust settings. Keep tester bundles local
unless publication is explicitly requested.

Extract the archive into a writable folder and double-click `Start-Zentaji.cmd`.
The ROM loads the included Anvil image. The initial window is 1024x768 and
remains resizable. The visible machine seeds its RTC from host UTC and uses the
existing host GPU, idle waits and NAT. Python and the host compiler are not
needed for ordinary interactive use.

At the Anvil prompt, `net` and `net show` report the current guest Ethernet
lease, device counters, configured TFTP and DNS servers, and network-console
status. Both commands work over UART or the network console. After `net down`,
use UART to inspect the stopped interface or run `net up` to reopen it.

To exercise Wi-Fi recovery on a test network, start the machine with
`Start-Zentaji.cmd --radios` on Windows or `./start-zentaji.sh --radios` on
Linux. At the Anvil prompt, `wifi join <host profile>` selects a profile and
`wifi drop` asks the host to disconnect its active Wi-Fi link. A pending
command can be polled with `wifi result`. Use `wifi incidents` for observed
link transitions and `wifi health` for the automatic recovery count. The
default launcher permits radio observation and refuses the disconnect request.

The first launch copies the immutable `data-seed.img` into `data.img` without
overwriting an existing file. AnvilFS stores guest files on this persistent
64 MiB disk. Preserve `data.img` when upgrading or backing up a tester machine.
Run only one emulator per folder and use `halt` before copying the disk.
Type `programs` to list PMFs in the root of the stock disk and its immediate
folders. To launch one, enter its full name without the extension, for example
`Orbit Run`. When multiple programs share a name, Anvil prints the full
`boot` commands so you can choose the file. Built-in commands take precedence.

To select a startup program on that disk, use `autoboot file NAME.PMF`.
Quote paths containing spaces, for example `autoboot file "boot jobs/start.pmf"`.
A `data:/` path is resolved when you select it. The saved path can occupy up to 95 bytes.
Use `autoboot status` to inspect it and `autoboot 0` or `a 0` to clear it.

The existing `zen_console.py` client is included for optional Python 3
automation. The loopback UART port appears in `zentaji.log`. The launcher also
accepts `--headless` for package correctness checks; it uses the same machine
configuration with a five-minute observation limit. Headless operation retains
the fixture RTC epoch, unlike visible host-clock seeding.

At the Anvil prompt, `screen edid 0` reports the host window's advertised
modes from the guest ROM. Each row gives pixels, refresh in millihertz and a
format mask (bits 0, 1 and 2 select XRGB8888, RGB565 and indexed 8-bit).
The current output row follows the list and reflects the negotiated window
size. UART and the network console can read both while the screen is off.
Use `screen on window` to restore it. On a touch-enabled machine,
`screen keys show` and `screen kb hide` operate the on-screen keyboard.

The immutable catalog includes the seed, executable, monitor, configuration,
launcher, client, instructions and manifest. Runtime disk/log/PID/screenshot
files are excluded. No source tree, game, model or unrelated project is copied.
The current monitor includes the integer-core guest Forge. Full language
coverage and composed graphics performance remain unfinished.

Validate a newly built archive without opening a desktop window:

```text
python tools/zentaji_package_check.py --archive <new-zip> --keep <new-proof-folder> --sign-script <signing/sign.ps1>
```

The check verifies signatures before extraction/use and boots the package from
a path containing spaces, an apostrophe and an ampersand. It saves and compiles
guest source, exercises NAT, halts, then cold-boots the same disk and executes
the saved payload. A separate resident-prompt capture verifies the exact shared
header/logo before shutdown; a graceful `halt` deliberately disables scanout.
The capture deadline is an observation bound, not a performance measurement.
Logs, PNGs, the guest-built payload and results receive a verified catalog.

## Automating program discovery, memory reads and screenshots

On monitor builds with these commands, use the UART listener port printed in
`zentaji.log`. A client can keep one connection open and wait for the
`pmf> ` prompt after each command.

* `programs` lists PMF containers. Type a listed name to boot it. Built-in
  command names take precedence.
* `get "host folder/input binary.bin"` downloads a file from the configured
  TFTP server. Anvil reports its staging address and byte count. For a 1,024-byte
  upload, use `put "host folder/output binary.bin" ADDR 400`, substituting the
  hexadecimal staging address for `ADDR`. The server interprets both filenames.
* `readback <address> <length>` takes hexadecimal byte addresses and lengths.
  Pass the returned text and expected address and count to
  `tools/anvil_readback.py`'s `parse_readback` to verify the length and CRC-32.
* `screenshot` (short form `p`) sends the displayed image over the console.
  Feed its reply to `decode` and `png` in `tools/pmfshot.py`. The image uses
  the current display dimensions. Ctrl-C aborts the transfer.

For example, in Python with the package and Anvil's `tools` on the import path:

```python
from pathlib import Path
from zen_console import Console
from pmfshot import decode, png

console = Console(port, timeout=90)
try:
    console.prompt()
    print(console.command("programs").decode())
    frame = decode(console.command("screenshot").decode())
    Path("anvil.png").write_bytes(png(*frame))
finally:
    console.close()
```
