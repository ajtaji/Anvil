"""Transfers, clears and passes in one submission of Zentaji's Vulkan, each after the one before it.

Index values and indirect arguments are written by the same submission that draws with them,
over memory that holds no valid ones.
"""
# SPDX-License-Identifier: MIT
from fractions import Fraction as Q

import zentaji_vulkan_scene as S
from zentaji_vulkan_scene import (BASED, BGRA8, DIRECT, EMPTY, EQUAL, GREATER, INDEXED, INDEXED_INDIRECT, INDIRECT, LESS, LOAD,
                                  ONE_BUFFER, RGB565, STEPS, TEXTURE, TWO_BUFFERS, draw)
from zentaji_vulkan_depth_check import changed, one

RED, GREEN, BLUE, WHITE = (1, 0, 0, 1), (0, 1, 0, 1), (0, 0, 1, 1), (1, 1, 1, 1)
MODES = ((STEPS, 'step by step'), (ONE_BUFFER, 'one command buffer'), (TWO_BUFFERS, 'two command buffers'))


def main():
    s, wrong = S.Scenes(), []
    raw = [(n * 0x9E3779B1 + 0x1234567) & 0xFFFFFFFF for n in range(256)]
    full = s.quad(0, 0, 16, 16)
    left, middle, right = s.quad(1, 1, 7, 15, Q(1, 4)), s.quad(4, 3, 12, 13, Q(1, 2)), s.quad(9, 0, 16, 9, Q(3, 4))
    slope = s.quad(0, 0, 16, 16, Q(15, 64), Q(47, 64))
    for mode, name in MODES:
        s.add('every way to draw, %s' % name, submit=mode, passes=[one([
            draw(left, RED, LESS, via=INDEXED), draw(middle, GREEN, LESS, via=INDEXED_INDIRECT), draw(right, WHITE, LESS, via=INDIRECT),
            draw(full, GREEN, via=EMPTY), draw(right, RED, GREATER, via=BASED)], clear=BLUE)])
        wrong.append((s.names[-1], changed(s.scenes[-1], 0, 1, first=right[0])))
        wrong.append((s.names[-1], changed(s.scenes[-1], 0, 3, via=DIRECT)))
        # The second pass writes its values and arguments where the first one had its own.
        s.add('two passes, the same places, %s' % name, submit=mode, passes=[
            one([draw(left, RED, LESS, via=INDEXED_INDIRECT), draw(middle, GREEN, LESS, via=INDEXED)], clear=BLUE),
            one([draw(right, WHITE, LESS, via=INDEXED_INDIRECT), draw(left, GREEN, EQUAL, via=INDEXED, scissor=(0, 5, 16, 4))], load=LOAD, depth_load=LOAD)])
        wrong.append((s.names[-1], changed(s.scenes[-1], 1, 0, first=left[0])))
        s.add('cleared, uploaded, drawn, read, %s' % name, submit=mode, depth=0, raw_upload=raw, format=RGB565,
              color_pre=(2, GREEN, (3, 2, 11, 9, 6, 19)), passes=[one([draw(left, RED, via=INDEXED)], load=LOAD)])
        s.add('depth cleared by a command, %s' % name, submit=mode, pre=(1, Q(3, 8)), passes=[one([draw(slope, RED, GREATER, via=INDIRECT)], depth_load=LOAD)])
        for format in (BGRA8, RGB565):
            s.add('texture uploaded and drawn, %s, %s' % ('BGRA8' if format == BGRA8 else 'R5G6B5', name), submit=mode, depth=0,
                  texture=dict(format=format, width=13, height=7, filter=1, modes=(0, 0), data=raw),
                  passes=[one([draw(s.textured(0, 0, 16, 16, 0, 0, 2, 3), TEXTURE, via=INDEXED)]), one([draw(middle, WHITE, scissor=(5, 5, 3, 3))], load=LOAD)])
        s.add('only depth, then its picture, %s' % name, submit=mode, passes=[
            one([draw(left, None, LESS, via=INDEXED), draw(middle, RED, LESS, via=INDIRECT)], color=0),
            one([draw(left, RED, EQUAL), draw(middle, GREEN, EQUAL, via=INDEXED_INDIRECT)], clear=BLUE, depth_load=LOAD)])

    body = r'''
 Protected n.i
 For n=0 To 1
  gMode=n
  report[n*3]=ScCopyMismatches(#VK_FORMAT_B8G8R8A8_UNORM,#VK_IMAGE_ASPECT_COLOR_BIT,#VK_IMAGE_TILING_OPTIMAL,#VK_IMAGE_TILING_LINEAR,#VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT)
  report[n*3+1]=ScCopyMismatches(#VK_FORMAT_R5G6B5_UNORM_PACK16,#VK_IMAGE_ASPECT_COLOR_BIT,#VK_IMAGE_TILING_LINEAR,#VK_IMAGE_TILING_OPTIMAL,#VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT)
  report[n*3+2]=ScCopyMismatches(#VK_FORMAT_D32_SFLOAT,#VK_IMAGE_ASPECT_DEPTH_BIT,#VK_IMAGE_TILING_OPTIMAL,#VK_IMAGE_TILING_OPTIMAL,#VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT)
 Next
 gMode=0 : report[6]=AnvilVkFaultCount()
'''
    S.run(__doc__, s, (body, (0, 0, 0, 0, 0, 0, 0)), wrong=wrong, prefix='anvil-vulkan-ordered-')


if __name__ == '__main__':
    main()
