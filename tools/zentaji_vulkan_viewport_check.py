"""Exact viewports of Zentaji's Vulkan at any position and size, fixed in the pipeline or set by commands."""
# SPDX-License-Identifier: MIT
from fractions import Fraction as Q

import zentaji_vulkan_scene as S
from zentaji_vulkan_scene import LESS, LOAD, RGB565, TEXTURE, draw
from zentaji_vulkan_depth_check import changed, one

RED, GREEN, BLUE, WHITE = (1, 0, 0, 1), (0, 1, 0, 1), (0, 0, 1, 1), (1, 1, 1, 1)
AREAS = (('fractions of a pixel', (Q(5, 2), Q(13, 4), Q(33, 4), Q(61, 8))),
         ('narrower than a pixel', (Q(33, 8), 3, Q(1, 2), 9)),
         ('over the left and the top edge', (-5, Q(-7, 2), 16, 16)),
         ('over the right and the bottom edge', (Q(21, 2), 9, 16, 32)),
         ('wider than the image', (-24, -8, 64, 32)),
         ('thousands of pixels wide', (-4096, -8192, 8192, 16384)),
         ('at the ends of the range', (-32768, 0, 32767, 16384)),
         ('beside the image', (16, 0, 16, 16)),
         ('above the image', (0, -40, 16, 32)))


def main():
    s, wrong = S.Scenes(), []
    slope, full = s.quad(0, 0, 16, 16, 0, 1), s.quad(0, 0, 16, 16)
    # Three times the view volume each way: cut at the viewport's edges, not at the scissor's.
    # The depths at the cuts are 3/8 and 5/8, which binary32 holds.
    beyond = s.quad(-16, -16, 32, 32, Q(1, 8), Q(7, 8))
    corner = s.triangle((-1, -1, Q(1, 4), 1), (1, -1, Q(1, 2), 1), (-1, 1, Q(3, 4), 1)), 3
    for dynamic, how in ((0, 'fixed'), (1, 'set by a command')):
        for name, area in AREAS:
            s.add('%s, %s' % (name, how), dynamic=dynamic, passes=[one([
                draw(slope, RED, LESS, viewport=(*area, 0, 1)), draw(corner, GREEN, LESS, viewport=(*area, 0, Q(1, 2)), scissor=(2, 1, 12, 13))], clear=BLUE)])
        for shift in (Q(1, 2), Q(1, 128)):
            wrong.append((s.names[-9], changed(s.scenes[-9], 0, 0, viewport=(Q(5, 2) + shift, Q(13, 4) + shift, Q(33, 4), Q(61, 8), 0, 1))))
        wrong.append((s.names[-7], changed(s.scenes[-7], 0, 0, viewport=(0, 0, 16, 16, 0, 1))))
        s.add('cut at the edges of the area, %s' % how, dynamic=dynamic, format=RGB565, passes=[one([
            draw(beyond, WHITE, LESS, viewport=(3, 2, Q(17, 2), 10, 0, 1)), draw(beyond, RED, LESS, viewport=(-3, 9, 10, 12, 0, Q(1, 2)))], clear=GREEN)])
        wrong.append((s.names[-1], changed(s.scenes[-1], 0, 0, viewport=(0, 0, 16, 16, 0, 1))))
    # 3/10 is no multiple of 1/128: it goes to the nearest one, 38/128.
    s.add('between two steps of the grid', passes=[one([draw(slope, RED, LESS, viewport=(Q(3, 10), Q(27, 10), Q(127, 10), Q(83, 10), 0, 1))])])
    raw = [(n * 0x9E3779B1 + 0x1234567) & 0xFFFFFFFF for n in range(256)]
    s.add('a texture through a moved area', depth=0, texture=dict(format=RGB565, width=16, height=8, filter=0, modes=(0, 0), data=raw),
          passes=[one([draw(s.textured(0, 0, 16, 16, 0, 0, 1, 2), TEXTURE, viewport=(-4, 4, 16, 16, 0, 1))], clear=BLUE)])
    s.add('four areas in one pass, set by commands', dynamic=1, passes=[
        one([draw(full, WHITE, viewport=(0, 0, 8, 8, 0, 1)), draw(full, RED, viewport=(8, 0, 9, 8, 0, 1)), draw(full, GREEN, viewport=(-1, 8, 9, 8, 0, 1))], clear=BLUE),
        one([draw(full, RED, viewport=(Q(19, 2), Q(19, 2), 4, 4, 0, 1))], load=LOAD, depth_load=LOAD)])

    body = r'''
 vkGetPhysicalDeviceProperties(gPhysical,@props)
 report[0]=props\limits\maxViewportDimensions[0]&$FFFFFFFF : report[1]=props\limits\maxViewportDimensions[1]&$FFFFFFFF
 report[2]=PeekL(@props\limits\viewportBoundsRange[0])&$FFFFFFFF : report[3]=PeekL(@props\limits\viewportBoundsRange[1])&$FFFFFFFF
 report[4]=props\limits\viewportSubPixelBits : report[5]=props\limits\maxViewports
'''
    S.run(__doc__, s, (body, (16384, 16384, S.f32(-32768), S.f32(32767), 7, 1)), wrong=wrong, prefix='anvil-vulkan-viewport-')


if __name__ == '__main__':
    main()
