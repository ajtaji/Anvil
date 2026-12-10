# Pi 4 build 528 boot-card write

The monitor verified the upload of the signed 7,257,584-byte image, then
wrote it to the boot card. The board loaded the card image back into
memory and reproduced SHA-256
d8b6ca4038a8b0aa696748fc0f33a31bc53867aaf881123bfaf4d95d877a2a93.
After the reset, Anvil rejoined another saved network. The live image
on that connection reported build 528, the same 7,257,584-byte extent
and the same SHA-256 as the boot-card image. The map reported the
firmware tree at 2EFF1000..2EFFFFFF and stage 00900000.

[Boot-card readback](card-readback.txt).
[Driver qualification on the physical Pi](../pi4-robust-buffer-access-20261209/).

[Running hash](running-hash.txt) and [memory map](memory-map.txt).
