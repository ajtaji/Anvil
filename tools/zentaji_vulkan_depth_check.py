"""Exact depth attachments and depth tests of Zentaji's Vulkan, by public calls."""
# SPDX-License-Identifier: MIT
from fractions import Fraction as Q

import zentaji_vulkan_scene as S
from zentaji_vulkan_scene import (CLEAR, LOAD, COLOR_BIT, DEPTH_BIT, NEVER, LESS, EQUAL, LEQUAL, GREATER,
                                  NOTEQUAL, GEQUAL, ALWAYS, clear_rect, draw)

RED, GREEN, BLUE, WHITE = (1, 0, 0, 1), (0, 1, 0, 1), (0, 0, 1, 1), (1, 1, 1, 1)
NAMES = ('never', 'less', 'equal', 'less or equal', 'greater', 'not equal', 'greater or equal', 'always')
NEAREST_OTHER = {NEVER: EQUAL, LESS: LEQUAL, EQUAL: NEVER, LEQUAL: LESS, GREATER: GEQUAL,
                 NOTEQUAL: ALWAYS, GEQUAL: GREATER, ALWAYS: NOTEQUAL}


def one(items, **p):
    return dict(items=items, **p)


def changed(scene, pass_index, item_index, **new):
    """The same scene with one item changed: a wrong expectation."""
    passes = [dict(p, items=[dict(i) for i in p['items']]) for p in scene['passes']]
    passes[pass_index]['items'][item_index].update(new)
    return dict(scene, passes=passes)


def main():
    s = S.Scenes()
    # Across x the slope passes 1/2 exactly at the centers of column 8.
    slope = s.quad(0, 0, 16, 16, Q(15, 64), Q(47, 64))
    full = {z: s.quad(0, 0, 16, 16, z) for z in (Q(1, 4), Q(3, 4), Q(1), Q(3, 2))}
    left, right = s.quad(0, 0, 10, 16, Q(1, 4)), s.quad(6, 0, 16, 16, Q(1, 2))
    through = s.quad(0, 0, 16, 16, Q(-1, 2), Q(3, 2))       # crosses z=0 at x=4 and z=w at x=12
    to_two = s.quad(0, 0, 16, 16, 0, 2)                     # crosses z=w at x=8
    # The same crossing with w running from 1 to 2 across the target.
    p = [((Q(2 * x, 16) - 1) * w, (Q(2 * y, 16) - 1) * w, z * w, Q(w))
         for x, y, w, z in ((0, 0, 1, Q(1, 2)), (16, 0, 2, Q(3, 2)), (0, 16, 1, Q(1, 2)), (16, 16, 2, Q(3, 2)))]
    deeper = (s.triangle(p[0], p[1], p[2], p[2], p[1], p[3]), 6)

    wrong = []
    for op in range(8):
        name = 'compare %s' % NAMES[op]
        s.add(name, passes=[one([draw(slope, RED, op)], depth_clear=Q(1, 2), clear=BLUE)])
        wrong.append((name, changed(s.scenes[-1], 0, 0, test=NEAREST_OTHER[op])))

    s.add('test without write', passes=[one([draw(full[Q(1, 4)], RED, LESS, write=0), draw(full[Q(3, 4)], GREEN, LESS)])])
    wrong.append((s.names[-1], changed(s.scenes[-1], 0, 0, write=1)))
    s.add('no test, no write', passes=[one([draw(full[Q(1, 4)], RED, None, write=1), draw(slope, GREEN, GREATER)], depth_clear=Q(1, 2))])
    wrong.append((s.names[-1], changed(s.scenes[-1], 0, 0, test=ALWAYS)))
    s.add('near over far', passes=[one([draw(right, GREEN, LESS), draw(left, RED, LESS)], clear=BLUE)])
    s.add('far behind near', passes=[one([draw(left, RED, LESS), draw(right, GREEN, LESS)], clear=BLUE)])
    wrong.append((s.names[-1], changed(s.scenes[-1], 0, 1, test=ALWAYS)))
    s.add('depth kept for a second pass', passes=[
        one([draw(slope, RED, LESS)], depth_clear=Q(1, 2)),
        one([draw(full[Q(3, 4)], WHITE, LESS), draw(slope, GREEN, EQUAL, scissor=(0, 4, 16, 8))], load=LOAD, depth_load=LOAD)])
    wrong.append((s.names[-1], dict(s.scenes[-1], passes=[s.scenes[-1]['passes'][0], dict(s.scenes[-1]['passes'][1], depth_load=CLEAR)])))
    s.add('depth range 1/4 to 3/4', passes=[one([draw(slope, RED, LESS, viewport=(0, 0, 16, 16, Q(1, 4), Q(3, 4)))])])
    wrong.append((s.names[-1], changed(s.scenes[-1], 0, 0, viewport=(0, 0, 16, 16, 0, 1))))
    s.add('depth range reversed, small viewport', passes=[one([draw(slope, RED, GREATER, viewport=(4, 8, 8, 8, 1, 0))], depth_clear=Q(1, 2))])
    wrong.append((s.names[-1], changed(s.scenes[-1], 0, 0, viewport=(4, 8, 8, 8, 0, 1))))
    s.add('cut at the near and the far plane', passes=[one([draw(through, RED, ALWAYS)], clear=BLUE)])
    wrong.append((s.names[-1], changed(s.scenes[-1], 0, 0, first=slope[0])))
    s.add('cut at the far plane without depth', depth=0, passes=[one([draw(through, RED)], clear=BLUE)])
    wrong.append((s.names[-1], changed(s.scenes[-1], 0, 0, first=slope[0])))
    s.add('cut at the far plane, depth range of one value', passes=[one([draw(to_two, RED, ALWAYS, viewport=(0, 0, 16, 16, Q(1, 2), Q(1, 2)))])])
    s.add('cut at the far plane, perspective', passes=[one([draw(deeper, RED, ALWAYS)], clear=BLUE)])
    s.add('on the far plane, then beyond it', passes=[one([draw(full[Q(1)], RED, LEQUAL), draw(full[Q(3, 2)], GREEN, ALWAYS)], clear=BLUE)])
    wrong.append((s.names[-1], changed(s.scenes[-1], 0, 1, first=full[Q(1)][0])))
    s.add('clears between draws', passes=[one([
        draw(full[Q(1, 4)], RED, LESS), clear_rect(DEPTH_BIT, (2, 3, 7, 5), Q(7, 8)), clear_rect(COLOR_BIT, (5, 1, 4, 12), WHITE),
        draw(full[Q(3, 4)], GREEN, LESS), clear_rect(DEPTH_BIT, (0, 12, 16, 2), Q(1, 8))])])
    wrong.append((s.names[-1], changed(s.scenes[-1], 0, 1, rect=(2, 3, 7, 4))))
    s.add('a clear of the whole depth first', passes=[one([clear_rect(DEPTH_BIT, (0, 0, 16, 16), Q(1, 2)), draw(slope, RED, LESS)], depth_clear=0)])
    s.add('depth only, then its picture', passes=[
        one([draw(left, RED, LESS), draw(right, RED, LESS)], color=0),
        one([draw(left, RED, EQUAL), draw(right, GREEN, EQUAL)], clear=BLUE, depth_load=LOAD)])
    wrong.append((s.names[-1], changed(s.scenes[-1], 0, 0, test=NEVER)))
    s.add('depth only, no color image', format=0, passes=[one([draw(slope, RED, LESS, scissor=(3, 2, 9, 11))], color=0, depth_clear=Q(5, 8))])
    wrong.append((s.names[-1], changed(s.scenes[-1], 0, 0, scissor=(3, 2, 9, 10))))
    s.add('empty fragment shader, depth only, then its picture', passes=[
        one([draw(through, None, LESS), draw(right, None, LESS, scissor=(0, 0, 16, 9))], color=0),
        one([draw(slope, GREEN, GREATER)], clear=BLUE, depth_load=LOAD)])
    wrong.append((s.names[-1], changed(s.scenes[-1], 0, 1, scissor=(0, 0, 16, 8))))
    s.add('empty fragment shader leaves the colors', passes=[one([
        draw(full[Q(3, 4)], (Q(1, 3), Q(1, 7), Q(9, 10), Q(2, 5)), LESS, scissor=(0, 0, 16, 11)), draw(slope, None, LESS), draw(right, GREEN, LESS)], clear=BLUE)])
    wrong.append((s.names[-1], changed(s.scenes[-1], 0, 1, color=(0, 0, 0, 0))))
    s.add('cleared, no draws', passes=[one([], clear=GREEN, depth_clear=Q(5, 8))])
    s.add('depth only, cleared, no draws', format=0, passes=[one([], color=0, depth_clear=Q(3, 8))])
    s.add('cleared by a command', pre=(1, Q(3, 8)), passes=[one([draw(slope, RED, GREATER)], depth_load=LOAD)])
    wrong.append((s.names[-1], dict(s.scenes[-1], pre=(1, Q(1, 2)))))
    s.add('depths uploaded from a buffer', pre=(2, 0), upload=[Q((x * 5 + y * 3) % 64, 64) for y in range(16) for x in range(16)],
          passes=[one([draw(slope, RED, LESS)], depth_load=LOAD)])
    s.add('linear depth image, optimal color image', depth_tiling=1, color_tiling=0, passes=[one([draw(slope, RED, LEQUAL)], depth_clear=Q(1, 2))])
    s.add('a pass without the depth image', passes=[
        one([draw(slope, RED, LESS)], depth_clear=Q(1, 2)), one([draw(left, GREEN)], load=LOAD, use_depth=0)])

    body = r'''
 vkGetPhysicalDeviceFormatProperties(gPhysical,#VK_FORMAT_D32_SFLOAT,@fp)
 report[0]=fp\linearTilingFeatures : report[1]=fp\optimalTilingFeatures : report[2]=fp\bufferFeatures
 vkGetPhysicalDeviceFormatProperties(gPhysical,#VK_FORMAT_D16_UNORM,@fp) : report[3]=fp\linearTilingFeatures|fp\optimalTilingFeatures
 vkGetPhysicalDeviceFormatProperties(gPhysical,#VK_FORMAT_X8_D24_UNORM_PACK32,@fp) : report[4]=fp\linearTilingFeatures|fp\optimalTilingFeatures
 vkGetPhysicalDeviceFormatProperties(gPhysical,#VK_FORMAT_D24_UNORM_S8_UINT,@fp) : report[5]=fp\linearTilingFeatures|fp\optimalTilingFeatures
 report[6]=vkGetPhysicalDeviceImageFormatProperties(gPhysical,#VK_FORMAT_D32_SFLOAT,#VK_IMAGE_TYPE_2D,#VK_IMAGE_TILING_OPTIMAL,#VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT,0,@ifp)
 report[7]=ifp\maxExtent\width : report[8]=ifp\maxExtent\height : report[9]=ifp\sampleCounts : report[10]=ifp\maxMipLevels
 report[11]=ScCreateImage(#VK_FORMAT_D32_SFLOAT,#VK_IMAGE_TILING_OPTIMAL,#VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT|#VK_IMAGE_USAGE_SAMPLED_BIT,#VK_SAMPLE_COUNT_1_BIT,@image)
 report[12]=ScCreateImage(#VK_FORMAT_D32_SFLOAT,#VK_IMAGE_TILING_OPTIMAL,#VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT,#VK_SAMPLE_COUNT_4_BIT,@image)
 report[13]=ScCreateImage(#VK_FORMAT_D32_SFLOAT,#VK_IMAGE_TILING_OPTIMAL,#VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT,#VK_SAMPLE_COUNT_1_BIT,@image)
 report[14]=ScCreateImage(#VK_FORMAT_D16_UNORM,#VK_IMAGE_TILING_OPTIMAL,#VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT,#VK_SAMPLE_COUNT_1_BIT,@image)
 vkGetPhysicalDeviceProperties(gPhysical,@props) : report[15]=props\limits\framebufferDepthSampleCounts
 report[16]=ScCopyMismatches(#VK_FORMAT_D32_SFLOAT,#VK_IMAGE_ASPECT_DEPTH_BIT,#VK_IMAGE_TILING_OPTIMAL,#VK_IMAGE_TILING_OPTIMAL,#VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT)
'''
    # DEPTH_STENCIL_ATTACHMENT, TRANSFER_SRC, TRANSFER_DST; VK_ERROR_FORMAT_NOT_SUPPORTED.
    S.run(__doc__, s, (body, (0xC200, 0xC200, 0, 0, 0, 0, 0, 16384, 16384, 1, 1, -11, -11, -11, -11, 1, 0)), wrong=wrong,
          prefix='anvil-vulkan-depth-')


if __name__ == '__main__':
    main()
