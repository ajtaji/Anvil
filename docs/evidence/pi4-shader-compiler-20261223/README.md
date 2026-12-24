# The general shader compiler on a Raspberry Pi 4, 2026-12-23

`RaspberryPi4/Examples/Diagnostics/vulkanShaderCompilerProof.pi4` as a returning RAM program on
Anvil build 587. The board compiled all 27 shaders of `tools/vulkan_shader_cases.py` itself,
ran each on the graphics processor through the compute unit, and returned every buffer.
`vulkanShaderCompilerProofCheck.py` computed the same shaders with
`tools/spirv_reference.py` and compared: whole numbers exactly, floats within each
shader's tolerance. 27 of 27 are right; the lines are in `judged.txt`.

- Program: SHA-256 `665a594f0f434d6fec1971b11f7971fd7ef1a7665847fca1f6f96234b7e2492f`
- Returned results: SHA-256 `a84e678185fde7751c4a26ba41ba7f176fa6fca23a6875421563123aa53836df`

The compile times are those of a loaded program, which runs with the processor's cache
off. They are not what the monitor needs.

What the chip answered that no document at hand did: a compare and swap takes two words,
the one to compare with first, as a two-word operation, and gives one word back. Handed
over as a one-word operation it stores the wrong word, whichever comes first.
