# Pi 4 robust buffer access

The physical Raspberry Pi 4 ran signed RAM diagnostics under monitor build 525.
The driver reported and accepted the core `robustBufferAccess` feature on V3D.

| Report | Physical result | Signed payload SHA-256 |
| --- | --- | --- |
| [Direct draws](vertex.bin) | One complete instance record produced red. The out-of-range instance and a binding containing no complete record supplied zero. Guards and V3D MMU checks passed. | `6dc6560d8524cf2c3981e4bd20d682278a9e79b1b34b2989b9b3159d5da802ac` |
| [Indexed draws](indexed.bin) | The indexed draw repeated the instance check. A signed base vertex of −1 also produced an out-of-range vertex without an MMU fault. | `cbed60ed6b5e79ab9020358b417600b9654071d10739db6689eb2c2f73538dd6` |
| [Compute storage](storage.bin) | Twenty full-range controls and fifty shortened-range checks passed, including trailing bytes and descriptors shorter than a word. | `c94212827a6b33a49ec742772baa4b9db7f419abcf7d030f7b84af2e76f99e57` |
| [Uniform draws](uniform.txt) ([board report](uniform.bin)) | Ranges of 16, 7, 3 and 1 bytes matched all 6,144 expected pixels. There were nine fence waits, four image readbacks and 18 bin and 18 render completions. | `687d692fef89a55f339307dd1a8f514e15c74b04950768d435bee3765ea0bc7b` |
| [Upstream Vulkan CTS 1.0.2.6 device queries](queries.qpa.gz) | 139 of 190 passed. The feature query passed on the earlier candidate with the same feature bit. Device limits and required format capabilities still have failures. | `4d072657de89f602e7c84b0f1a3a11685c524e825030a2a9d992df058ddb2782` |

The native fixtures are `vulkanRobustVertexInputProof.pi4`,
`vulkanRobustIndexedInputProof.pi4` and `vulkanComputeProjectionProof.pi4`.
Uniform readback used the Vulkan query transport and a fragment shader that
copies one uniform `vec4` to the render target. The test compared the result
and adjacent attachment layers with their original guard colors. The
shader buffer support here covers the implemented storage and uniform forms.
Texel-buffer shader operations and the broader robustness CTS remain open.
