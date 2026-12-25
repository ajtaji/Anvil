# Monitor 594 on the Raspberry Pi 4

Physical Raspberry Pi 4 with the DSI panel, December 24, 2026. Stamp 20261224 233014, 6,850,112 bytes, SHA-256
`aac89c101e79150c1b6f8de63fcf619cd4069fa4c7c642251d0454cd93bdc06e`, signed, and checked as the staged image, as the file on
the boot stick and as the image running after the restart. Signed build 593 is the one backup on the stick.

It carries the driver of the [Khronos sample of 50,672 cases](../pi4-khronos-sample-50672-20261224/), which also draws the
monitor's own screen, and maps the files of ext2 and ext3 volumes without reading their tables to the end. In the file
system bench that brought the mount of an ext3 volume that had been pulled out from 474 ms to 2.7. The panel is lit 0.75 s after the monitor's first moment, and the prompt with Wi-Fi
joined comes after 12.6 s, as in 593.

`map.txt` is the memory map as the image measures it.
