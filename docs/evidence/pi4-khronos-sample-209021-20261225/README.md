# A sample of 209,021 Khronos tests on the Raspberry Pi 4, 2026-12-25

`tools/khronos/run_khronos.py --every 8` over the core groups of the Khronos conformance tests, with the driver of build
594: 34,593 cases pass, 174,391 are about features and extensions the device does not have, five are remarks, 32 did not
pass. With the corrections below those 32 pass too. This is a sample, and not a conformance run.

- `sample.txt`: the counts of every group, and what each of the 32 said before and after. `results.txt.gz`: every case, as
  it ran on build 594.
- `groups.txt`: whole groups around the finds, 14,805 cases, run with the corrected driver. None fails.
- `newer.txt`: `tools/vulkan_replay_newer.py`, 57 tests with 399 answers. New are the tests for the finds below; the driver
  before the corrections fails each of them.

What was wrong, all corrected:

- A device lost after many draws that make no primitive. The chip's binner stops when a long row of them (256; 200 are
  fine) follows a real draw with no state packet in between. Every such draw brings one now.
- A loop in a vertex shader that ran short of registers could run too long, and the chip had to be stopped. The unused
  lanes of a batch of vertices read their loop counter back from memory, where nothing of theirs was ever written, and kept
  the others waiting. A branch asks only the lanes that carry a vertex.
- `ldexp` was wrong for exponents whose power of two is no float by itself.
- Alpha to coverage did nothing with one sample.
- An input attachment read layer 0 in every view of a pass with several.
- A timestamp in a pass with several views left the queries of the other views unwritten, and a program that waited for
  them waited forever.
- The depth or stencil test ran against an attachment without that part, `X8_D24` for one, where Vulkan says it passes.
- A shader reads and writes up to 16 bytes at once and asks only whether the first of them is in the buffer. A buffer of 4
  bytes was said to need 4 bytes of memory, so what such a read brought along could be another buffer's. The device says
  now that a buffer needs whole pieces of 16 bytes, and then those are its own.
- Images of formats that cannot be drawn into were said to be usable as input attachments.
- The extended instructions of `NonSemantic` sets, notes for tools that a driver has to leave alone, were refused: in a
  function, and also in front of the functions, where a compiler told to help a debugger writes most of them.

Three of the 32, and two cases of the whole groups later, ended because the board was silent for 25 seconds, each at another
place and none twice; they pass when they run again. After the last of them the board had just started anew, so its watchdog
had ended the test server. Why is not known yet. The server writes down what it is at, and that is kept from now on.
