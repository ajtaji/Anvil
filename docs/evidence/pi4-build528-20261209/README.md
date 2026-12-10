# Pi 4 build 528 boot-card write

The monitor verified the upload of the signed 7,257,584-byte image, then
wrote it to the boot card. The board loaded the card image back into
memory and reproduced SHA-256
d8b6ca4038a8b0aa696748fc0f33a31bc53867aaf881123bfaf4d95d877a2a93.
The console acknowledged the reset and then became unreachable over
the existing connection. The running version and memory map remain
unconfirmed after that reset.

[Boot-card readback](card-readback.txt).
[Driver qualification on the physical Pi](../pi4-robust-buffer-access-20261209/).
