# Monitor 595 on the Raspberry Pi 4

Physical Raspberry Pi 4 with the DSI panel, December 25, 2026. Stamp 20261225 071625, 6,871,792 bytes, SHA-256
`47ece687edc7186919080005dfee53699e9330a4414556d01d06035de06cbfb3`, signed, and checked as the staged image, as the file on
the boot stick and as the image running after the restart. Signed build 594 is the one backup on the stick.

It carries TCP and SHA-256 [at the speed of the network](../pi4-tcp-sha256-20261225/) and the driver after the
[Khronos sample of 209,021 cases](../pi4-khronos-sample-209021-20261225/).

Not right in it:

- Sixteen visitors of the web server who say more than it reads close it for four minutes. Corrected after this build.
- About ten minutes after its start, a second or two after a transfer over IPv6 that had ended well, the board answered nobody any
  more, and nothing brought it back. Something like it happened to build 594 inside a program, whose watchdog restarted the
  board. The cause is not known yet.
