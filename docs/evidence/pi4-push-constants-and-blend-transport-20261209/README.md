# Pi 4 fragment push-constant range and blend transport

On the physical board, the [range proof](range-results.txt) created 4-, 8-, 12- and 16-byte fragment push-constant ranges and recorded aligned writes. It also checked a four-byte range paired with a descriptor-set layout, an out-of-bounds write, a nonzero base offset and a non-word length.

The upstream [four-color resolve case](four-color-cts.qpa.gz) passed the previous pipeline-layout failure and accepted the vertex module. The fragment module writes four independent colors and a push-constant-driven sample mask. Anvil returned -20005 from vkCreateShaderModule before a GPU submission.

The [graphics transport check](graphics-results.txt) submitted four blend attachments to Vulkan pipeline validation. The current driver returned its multiple-color draw refusal. The same run used the original single-attachment wire request and drew with a 16-byte fragment push value. All 512 resolved pixels and eight guards matched. The [repeat CTS run](four-color-repeat.qpa.gz) reached the same fragment module refusal.

The first expanded graphics request triggered a CPU alignment exception at the address of the 32-bit-aligned blend tail. The corrected endpoint reads that record in 32-bit fields and passed the retest. An older in-pass clear fixture failed its format check on both the baseline and the candidate, so the draw check used a direct Vulkan fixture with the existing fragment push-color shader.
