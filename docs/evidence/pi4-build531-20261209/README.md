# Verified physical Pi 4 build 531

The signed 7,260,192-byte image matched SHA-256
915a3eee050218a45d6c50816515b864b331825f389833e6f8a0ddae7c71ee3c
on the boot card and in running memory. The board reported build 531
after reboot. The image occupies 00200000..008EC81F. The map still
reports the firmware device tree at 2EFF1000..2EFFFFFF and RAM
staging at 00900000.

This build carries the tested vertex offset and stride changes, the
zero-stride input path, and the named Wi-Fi selection command.

[Boot-card readback](card-readback.txt), [running hash](running-hash.txt)
and [memory map](memory-map.txt).

The armstub handoff word at F8 held 2EFF1D00. Its FDT header had magic
D0 0D FE ED and total size E23B. That fits the page-rounded range in
the map. [Firmware handoff and FDT header](firmware-device-tree.txt).
