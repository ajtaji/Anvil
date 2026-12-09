# Pi 4 static storage-buffer bounds

On monitor build 524, the signed diagnostic from
`RaspberryPi4/Examples/Diagnostics/vulkanStaticStoreProof.pi4` ran in RAM
at `00900000` and returned the report at `06800000`. The container was
1,857,440 bytes with SHA-256
`0c244ab535b05686175b0bb6a7bd543ee0e6104ebc7e89113b0fac735caa178d`.

One SPIR-V module writes four distinct storage words, with some repeated
stores. The diagnostic records a fresh dispatch for each descriptor
size of 48, 44, 32 and 16 bytes. It waits on each fence and verifies all
12 words and two guards each time. The three dispatches with valid
stores each complete one V3D compute job. The 16-byte range contains no
written words and completes without a GPU launch.

The report contains 36 little-endian 32-bit words. Word 1 is zero for
success. Words 28, 30 and 31 give five rejected malformed shader variants,
56 checked words and four completed cases. Words 32 through 35 give
the V3D job count for each range, respectively 1, 1, 1 and 0.
