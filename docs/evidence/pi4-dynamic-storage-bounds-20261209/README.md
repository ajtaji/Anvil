# Pi 4 dynamic storage-buffer bounds

On physical build 524, the public compute projection diagnostics each
ran 20 full-range controls and 30 shortened-range dispatches. For ten
local sizes from 1 to 255, the shortened cases cover input bounds alone,
output bounds alone and both at once. They include a range ending partway
through a record and direct and indirect dispatch. Each waits on its
fence and verifies the whole output span and adjacent guards. The
seven-word shader mixes gathered input and a constant. The one-word
shader verifies a different output stride.

The Pi 4 uses a per-lane 32-bit TMU load for shortened input ranges,
redirects out-of-range lanes to an in-bounds word, and replaces those
results with zero. Stores outside the output descriptor are suppressed
before triggering a TMU write. Full-range dispatches retain vector loads.

| Diagnostic | Physical capture | PMF bytes | Signed PMF SHA-256 |
| --- | ---: | ---: | --- |
| Wide | 64 | 1881668 | `93c37cfc2724c439526c2e231beec3c2e5431bb45b6b2f0c245bb3d75b9e7e0e` |
| Scalar | 65 | 1880468 | `9a40c2a61b204365fa06a8bd12ac7b4f9bd08fa667748e0aeb223430722367c7` |

Reports contain 53 little-endian 32-bit words. Word 1 is the result,
word 29 is the number of full-range dispatches, words 30 through 39 are
local sizes, and word 48 is the number of shortened-range dispatches.
The earlier report fields also cover GPU-produced indirect arguments,
storage-to-storage chaining and invalid input tests.

The Vulkan core feature still requires the remaining atomic and buffer
access paths.
