# Monitor 591 on the Raspberry Pi 4

Physical Raspberry Pi 4, signed build 591, stamp 20261224 184516, December 24, 2026.

| | |
| --- | --- |
| size | 6,777,216 bytes, 00200000 through 0087697F |
| SHA-256 | `80f6652e367d062ae55e1843f44d0416618837b8b62ff4cd6d3ffb52c258f148` |
| checked at | the host's catalog, the staged image, the file read back from the boot stick, the running image |
| rollback | signed build 590, read back from the stick with its own SHA-256 |

New since 590: a frame of the radio found while the line is quiet starts a burst like any other, and the Vulkan driver
holds 16,384 objects of a kind at a time, with private data found by a hash.

Before it was installed the same source ran from RAM for five minutes with a restart of its own at the end. It joined
the network by itself. `speed.txt`, measured then with `tools/net_speed.py` on 5 GHz: up to 8.2 MB/s to the board and
10.5 MB/s from it, with nothing lost. `build-591-map.txt` is the memory map of the installed one.
