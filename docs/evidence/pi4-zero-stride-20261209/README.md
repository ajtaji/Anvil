# Pi 4 zero-stride vertex input

The signed Pi 4 diagnostic bound a color attribute with stride zero
alongside ordinary vertex and instance transforms. The board rendered both
separately placed instances red. The next color record was green. The raw
report confirmed the draw packet, unchanged background pixels and guards.

Monitor build 528 ran the payload from RAM. The 1,557,048-byte PMF hash was
2ac67ca0d5dc9e051ca9c26db663eb50ac771138af2fabaf0f207f4144323f9e.
The signed fixture is generated from vulkanZeroStrideInputProof.pi4.
[Physical report](readback.bin).
