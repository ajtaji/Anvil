# Verified physical Pi 4 build 532

The Pi booted the signed 7,260,320-byte monitor. The boot-card
readback and executing image matched SHA-256
e605760d01656c461c6072123779f89e24948e29102e1a6f9ecc4c8434bdacb8.
The memory map reports the image at 00200000..008EC89F,
the firmware tree at 2EFF1000..2EFFFFFF and the staging
address at 00900000.

[Card readback](card-readback.txt), [running hash](running-hash.txt)
and [memory map](memory-map.txt). See the
[physical index-limit test](../pi4-core-index-limit-20261209/).
