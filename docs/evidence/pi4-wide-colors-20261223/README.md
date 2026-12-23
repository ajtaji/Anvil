# Wide colors, red-first targets and texel buffers on Raspberry Pi 4

Six returning programs ran on the physical board and stored raw
results. The checkers decode and encode every format from its
definition, so no expected value comes from the driver. They were
also run with deliberately wrong expectations and refused them.

| Proof | Physical result |
| --- | --- |
| [vulkanWideColorProof](../../../RaspberryPi4/Examples/Diagnostics/vulkanWideColorProof.pi4) | Eight optimal 2D formats: R8G8B8A8_SNORM, A8B8G8R8_SNORM_PACK32, A2B10G10R10_UNORM_PACK32, R16_SFLOAT, R16G16_SFLOAT, R16G16B16A16_SFLOAT, R32G32_SFLOAT and R32G32B32A32_SFLOAT. Padded upload and readback, clears of both mips, source blits from both mips, filtered blits, textured draws, and mirrored destination blits for the six formats that need them. [Result](physical-wide-colors.txt) |
| [vulkanPackedColorProof](../../../RaspberryPi4/Examples/Diagnostics/vulkanPackedColorProof.pi4) | The same steps for the ten byte, packed and sRGB formats of earlier builds, because all of them now clear and blit through one table. [Result](physical-packed-colors.txt) |
| [vulkanNativeTargetProof](../../../RaspberryPi4/Examples/Diagnostics/vulkanNativeTargetProof.pi4) | Drawing and blending into R8_UNORM, R8G8_UNORM, R5G6B5_UNORM_PACK16, A2B10G10R10_UNORM_PACK32, R16_SFLOAT, R16G16_SFLOAT and R16G16B16A16_SFLOAT: render-pass clear, plain draw, an attachment clear inside the pass, a red and blue write mask, source-over, and destination alpha with blend constants. [Result](physical-native-targets.txt) |
| [vulkanTexelBufferProof](../../../RaspberryPi4/Examples/Diagnostics/vulkanTexelBufferProof.pi4) | Uniform texel buffers in 17 formats, 2,048 texels each from a view that starts inside the buffer, and one view of 19,200 texels. Shaders use both the samplerBuffer and the textureBuffer form. [Result](physical-texel-buffers.txt) |
| [vulkanPacked10VertexProof](../../../RaspberryPi4/Examples/Diagnostics/vulkanPacked10VertexProof.pi4) | A2B10G10R10_UNORM_PACK32 as an instance attribute: two instances, all four fields. [Result](physical-packed10-vertex.txt) |
| [vulkanShaderLodBiasProof](../../../RaspberryPi4/Examples/Diagnostics/vulkanShaderLodBiasProof.pi4) | A shader's own level-of-detail bias from -14 to 14, alone and added to the sampler's: eleven draws over four mips of different color, two of them halfway between levels. maxSamplerLodBias is 14. [Result](physical-shader-lod-bias.txt) |

What the hardware does, stated in the checkers:

- The texture unit returns packed colors with binary16 precision. It
  widens five and six bit fields to a byte by repeating their upper
  bits before it reads them.
- Filter weights stayed within 1/32 of a texel. The driver reports
  four subTexelPrecisionBits, which allows 1/16.
- Texel buffers start at multiples of 64 bytes, so
  minTexelBufferOffsetAlignment is 64. It was reported as 4 before.

The 32-bit float formats with two and four components are sampled
without filtering and are not color attachments. A shader fetches
from a texel buffer in the fragment stage, as a float vector.

All of this is in signed build 585, which runs on the board:
[verification](build-585-verification.txt) and
[memory map](build-585-map.txt).

The upstream CTS was not run for this change. The last complete run
of the pinned 190 queries passed 145 on build 579.
