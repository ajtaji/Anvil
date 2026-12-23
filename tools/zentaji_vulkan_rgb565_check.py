"""Exact R5G6B5 color targets of Zentaji's Vulkan, and copies of image rectangles, by public calls."""
# SPDX-License-Identifier: MIT
from fractions import Fraction as Q

import zentaji_vulkan_scene as S
from zentaji_vulkan_scene import LOAD, COLOR_BIT, DEPTH_BIT, LESS, RGB565, clear_rect, draw
from zentaji_vulkan_depth_check import changed, one

RED, GREEN, BLUE, WHITE = (1, 0, 0, 1), (0, 1, 0, 1), (0, 0, 1, 1), (1, 1, 1, 1)


def main():
    s, wrong = S.Scenes(), []
    full, slope = s.quad(0, 0, 16, 16), s.quad(0, 0, 16, 16, 0, 1)
    raw = [(n * 0x9E3779B1 + 0x1234567) & 0xFFFFFFFF for n in range(256)]

    def add(name, **scene):
        s.add(name, **dict(dict(format=RGB565, depth=0), **scene))

    # Twenty colors, a column each, five draws a pass: the ends, ties and the
    # values where rounding to 5 or 6 bits and cutting to them disagree.
    steps = [Q(0), Q(1), Q(1, 2), Q(1, 20), Q(1, 31), Q(30, 31), Q(1, 63), Q(62, 63), Q(1, 255), Q(7, 255),
             Q(8, 255), Q(247, 255), Q(248, 255), Q(3, 255), Q(4, 255), Q(251, 255)]
    colors = [(c, steps[-1 - n], steps[(n * 5 + 3) % 16], 1) for n, c in enumerate(steps)]
    add('sixteen colors', passes=[one(
        [draw(full, colors[n], scissor=(n, 0, 1, 16)) for n in range(k, min(16, k + 5))], load=LOAD if k else 1, clear=WHITE)
        for k in range(0, 16, 5)])
    wrong.append((s.names[-1], changed(s.scenes[-1], 0, 3, color=(Q(2, 31), *colors[3][1:]))))
    for name, c in (('a middle color', (Q(1, 20), Q(9, 20), Q(7, 10), 1)), ('a dark color', (Q(3, 100), Q(1, 100), Q(13, 50), 0))):
        add('cleared and drawn alike, %s' % name, passes=[one([draw(full, c, scissor=(3, 5, 9, 7))], clear=c)])
    add('odd edges over a clear', passes=[one([draw(full, RED, scissor=(1, 1, 13, 3)), draw(full, GREEN, scissor=(5, 2, 1, 13))], clear=BLUE)])
    wrong.append((s.names[-1], changed(s.scenes[-1], 0, 1, scissor=(5, 2, 1, 12))))
    add('kept for a second pass', color_tiling=0, passes=[
        one([draw(full, RED, scissor=(0, 0, 7, 16))], clear=WHITE), one([draw(full, GREEN, scissor=(6, 3, 4, 4))], load=LOAD)])
    wrong.append((s.names[-1], changed(s.scenes[-1], 1, 0, color=RED)))
    add('rectangles cleared between draws', passes=[one([
        draw(full, RED), clear_rect(COLOR_BIT, (3, 1, 5, 9), (Q(1, 2), Q(1, 2), Q(1, 2), 1)), draw(full, GREEN, scissor=(4, 4, 7, 2))])])
    add('with a depth image', depth=1, passes=[one([
        draw(slope, RED, LESS), clear_rect(DEPTH_BIT, (9, 0, 5, 16), 0), draw(full, BLUE, LESS, scissor=(2, 2, 13, 11))], depth_clear=Q(1, 2))])
    wrong.append((s.names[-1], changed(s.scenes[-1], 0, 0, test=None)))
    add('cleared, no draws', passes=[one([], clear=(Q(1, 3), Q(2, 3), Q(1, 5), 1))])
    add('cleared by a command', color_pre=(1, (Q(2, 5), Q(1, 7), Q(9, 10), 1), (0,) * 6), passes=[one([draw(full, WHITE, scissor=(0, 15, 16, 1))], load=LOAD)])
    # An odd rectangle from an odd place in the buffer, rows 19 texels apart.
    region = (3, 2, 11, 9, 6, 19)
    for tiling in (1, 0):
        add('uploaded rectangle, %s image' % ('linear' if tiling else 'optimal'), color_tiling=tiling, raw_upload=raw,
            color_pre=(2, GREEN, region), passes=[one([draw(full, RED, scissor=(0, 4, 5, 1))], load=LOAD)])
    wrong.append((s.names[-1], dict(s.scenes[-1], color_pre=(2, GREEN, (3, 2, 11, 9, 4, 19)))))
    wrong.append((s.names[-1], dict(s.scenes[-1], color_pre=(2, GREEN, (3, 2, 11, 9, 6, 18)))))

    add('empty fragment shader leaves every texel', raw_upload=raw, color_pre=(2, GREEN, (0, 0, 16, 16, 0, 0)),
        passes=[one([draw(full, None)], load=LOAD)])
    # The same for the common format, whose texels are four bytes.
    for tiling in (1, 0):
        s.add('uploaded rectangle, %s BGRA8 image' % ('linear' if tiling else 'optimal'), depth=0, color_tiling=tiling, raw_upload=raw,
              color_pre=(2, GREEN, (5, 1, 7, 13, 12, 9)), passes=[one([draw(full, RED, scissor=(0, 4, 6, 1))], load=LOAD)])
    wrong.append((s.names[-1], dict(s.scenes[-1], color_pre=(2, GREEN, (4, 1, 7, 13, 12, 9)))))

    body = r'''
 vkGetPhysicalDeviceFormatProperties(gPhysical,#VK_FORMAT_R5G6B5_UNORM_PACK16,@fp)
 report[0]=fp\linearTilingFeatures : report[1]=fp\optimalTilingFeatures : report[2]=fp\bufferFeatures
 vkGetPhysicalDeviceFormatProperties(gPhysical,#VK_FORMAT_A1R5G5B5_UNORM_PACK16,@fp) : report[3]=fp\linearTilingFeatures|fp\optimalTilingFeatures
 vkGetPhysicalDeviceFormatProperties(gPhysical,#VK_FORMAT_R8G8_UNORM,@fp) : report[4]=fp\linearTilingFeatures|fp\optimalTilingFeatures
 report[5]=vkGetPhysicalDeviceImageFormatProperties(gPhysical,#VK_FORMAT_R5G6B5_UNORM_PACK16,#VK_IMAGE_TYPE_2D,#VK_IMAGE_TILING_OPTIMAL,#VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT,0,@ifp)
 report[6]=ifp\maxExtent\width : report[7]=ifp\maxExtent\height : report[8]=ifp\sampleCounts : report[9]=ifp\maxMipLevels
 report[10]=ScCreateImage(#VK_FORMAT_R5G6B5_UNORM_PACK16,#VK_IMAGE_TILING_OPTIMAL,#VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT|#VK_IMAGE_USAGE_SAMPLED_BIT,#VK_SAMPLE_COUNT_1_BIT,@image)
 report[11]=ScCreateImage(#VK_FORMAT_R5G6B5_UNORM_PACK16,#VK_IMAGE_TILING_OPTIMAL,#VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT,#VK_SAMPLE_COUNT_4_BIT,@image)
 report[12]=ScCreateImage(#VK_FORMAT_A1R5G5B5_UNORM_PACK16,#VK_IMAGE_TILING_OPTIMAL,#VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT,#VK_SAMPLE_COUNT_1_BIT,@image)
 report[13]=ScCopyMismatches(#VK_FORMAT_R5G6B5_UNORM_PACK16,#VK_IMAGE_ASPECT_COLOR_BIT,#VK_IMAGE_TILING_OPTIMAL,#VK_IMAGE_TILING_LINEAR,#VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT)
 report[14]=ScCopyMismatches(#VK_FORMAT_R5G6B5_UNORM_PACK16,#VK_IMAGE_ASPECT_COLOR_BIT,#VK_IMAGE_TILING_LINEAR,#VK_IMAGE_TILING_OPTIMAL,#VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT)
 report[15]=ScCopyMismatches(#VK_FORMAT_B8G8R8A8_UNORM,#VK_IMAGE_ASPECT_COLOR_BIT,#VK_IMAGE_TILING_OPTIMAL,#VK_IMAGE_TILING_OPTIMAL,#VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT)
'''
    # SAMPLED_IMAGE with FILTER_LINEAR, COLOR_ATTACHMENT with BLEND, TRANSFER_SRC and DST; VK_ERROR_FORMAT_NOT_SUPPORTED.
    S.run(__doc__, s, (body, (0xD181, 0xD181, 0, 0, 0, 0, 16384, 16384, 1, 1, 0, -11, -11, 0, 0, 0)), wrong=wrong,
          prefix='anvil-vulkan-rgb565-')


if __name__ == '__main__':
    main()
