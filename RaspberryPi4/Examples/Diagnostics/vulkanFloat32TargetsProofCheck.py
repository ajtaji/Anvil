"""Judge the stored results of vulkanFloat32TargetsProof.pi4."""
from vulkanMixedTargetsProofCheck import main

CASES = (
    ('32-bit floats beside others', 64, 48, ('R32F', 'RG32F', 'RGBA32F', 'RGBA8'), 0),
    ('32-bit floats, red and alpha only', 64, 48, ('RG32F', 'RGBA32F', 'R32F', 'BGRA8'), 2),
    ('32-bit floats, a second pass and clears', 67, 45, ('RGBA32F', 'R32F', 'RG32F', 'SRGB'), 12),
    ('one 128-bit target, odd size', 35, 51, ('RGBA32F',), 8),
    ('four 128-bit targets', 35, 51, ('RGBA32F', 'RGBA32F', 'RGBA32F', 'RGBA32F'), 8),
    ('four samples, 32-bit floats', 64, 48, ('R32F', 'RG32F', 'RGBA32F', 'R8'), 132),
    ('four samples, one 128-bit target', 67, 45, ('RGBA32F',), 136),
    ('four samples, four 128-bit targets', 35, 51, ('RGBA32F', 'RGBA32F', 'RGBA32F', 'RGBA32F'), 128),
    ('four samples, 32-bit floats, by commands', 67, 45, ('RGBA32F', 'RG32F', 'R32F'), 384),
)

if __name__ == "__main__":
    main(CASES, "color targets of 32-bit floats")
