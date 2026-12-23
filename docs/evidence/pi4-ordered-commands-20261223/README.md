# Commands of one submission in order on Raspberry Pi 4

Transfers, clears, blits, readbacks and render passes may share a command
buffer, or the command buffers of one submission, in any order.

[vulkanOrderedCommandsProof](../../../RaspberryPi4/Examples/Diagnostics/vulkanOrderedCommandsProof.pi4)
ran on the physical board from RAM. One command buffer writes the vertices,
the index values and the indirect arguments, clears and uploads an image,
draws two passes, copies the image, blits it to half its size, draws a third
pass and reads all three images back. The second pass finds its indices and
arguments where the first had its own. The buffers hold no valid values
before the submission. The same commands ran step by step, in one command
buffer and in two command buffers of one submission, and every texel is exact:
[result](physical-ordered-commands.txt).

Every pass of a command buffer is closed before its first command runs. The
CPU reads index values and indirect arguments then. A pass that an earlier
command may give new ones is closed again when its turn comes.

If a pass is refused after earlier commands have run, the submission fails
with VK_ERROR_DEVICE_LOST. It is no longer reported as rolled back.

The upstream CTS was not run for this change.
