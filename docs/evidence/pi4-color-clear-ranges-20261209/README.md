# Pi 4 color image clear ranges

Build 524 ran the signed `vulkanImageBlitProof.pi4` diagnostic in RAM at
`00900000`. The 1,875,020-byte container had SHA-256
`a5785d5e2156cbc93bf4460dfadb8429a98b5997ed5f2165cc4e69921a4e55b5`.

Four unsorted ranges named layers 1, 2, 4, 5 and 6. The ranges included
overlap, a gap, and the remaining-layer and remaining-mip constants.
The tests covered linear RGBA8 and optimal BGRA8. The Pi checked 31,850
texels across both seven-layer images, including untouched layers 0 and
3, and checked guards before and after each image. The driver completed
five native clear jobs per image. A range ending outside the image was
rejected during recording without submitting work.

The 160-byte report has 40 little-endian words. Word 1 is zero for success.
Words 34 through 37 contain checked texels, linear clear jobs, optimal
clear jobs and completed clear cases. Earlier words retain the existing
blit and resolve checks.
