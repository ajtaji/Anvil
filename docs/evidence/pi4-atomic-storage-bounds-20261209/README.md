# Pi 4 conditional atomic storage bounds

The signed 1,868,752-byte payload ran on monitor build 524 at
`00900000`, with SHA-256
`f303f23440176295503172ca0c64387b5e21a253699b7542c5e667c4ebabbbb0`.

An atomic counter outside the descriptor range stayed untouched and
its dispatch completed its fence without a GPU launch. A second shader
kept the counter inside the descriptor but shortened the comparison
range through 28, 24, 20 and 16 bytes. With all three comparison words
visible the counter stayed at 19. With each shorter range, missing
components evaluated to zero and the shader added 540. Every case
completed one compute job and left the comparison data and guards intact.
The payload repeated the static write tests and the original conditional
atomic controls.

The report has 41 little-endian 32-bit words. Word 1 is zero for success,
word 12 records the suppressed atomic, and words 36 through 40 record
four counter values and the number of completed comparison cases.
