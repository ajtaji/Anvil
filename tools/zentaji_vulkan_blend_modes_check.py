"""Exact additive, multiply and premultiplied blending, and face culling, of Zentaji's Vulkan."""
# SPDX-License-Identifier: MIT
from fractions import Fraction as Q

import zentaji_vulkan_scene as S
from zentaji_vulkan_scene import BGRA8, LOAD, LESS, RGB565, draw, store, unorm
from zentaji_vulkan_depth_check import changed, one

ZERO, ONE, SRC_COLOR, INV_SRC_COLOR, DST_COLOR = 0, 1, 2, 3, 4
SRC_ALPHA, INV_SRC_ALPHA, DST_ALPHA = 6, 7, 8
ADD, SUBTRACT, MAX = 0, 1, 4
FRONT, BACK, BOTH = 1, 2, 3                 # VkCullModeFlagBits
COUNTER_CLOCKWISE, CLOCKWISE = 0, 1         # VkFrontFace
BLUE, WHITE = (0, 0, 1, 1), (1, 1, 1, 1)

# Every way to write the four equations of the 3D unit: color factors, then alpha factors.
ALPHA = (SRC_ALPHA, INV_SRC_ALPHA, ADD, ONE, INV_SRC_ALPHA, ADD)
ADDITIVE = (ONE, ONE, ADD, ONE, ONE, ADD)
PREMULTIPLIED = (ONE, INV_SRC_ALPHA, ADD, ONE, INV_SRC_ALPHA, ADD)
PREMULTIPLIED_2 = (ONE, INV_SRC_ALPHA, ADD, ONE, INV_SRC_COLOR, ADD)
MULTIPLY = (DST_COLOR, ZERO, ADD, DST_ALPHA, ZERO, ADD)
MULTIPLY_2 = (ZERO, SRC_COLOR, ADD, ZERO, SRC_ALPHA, ADD)
MULTIPLY_3 = (ZERO, SRC_COLOR, ADD, DST_COLOR, ZERO, ADD)


def factor(f, channel, s, d):
    """A Vulkan blend factor of one channel; s and d are RGBA in 0..1."""
    return {ZERO: Q(0), ONE: Q(1), SRC_COLOR: s[channel], INV_SRC_COLOR: 1 - s[channel], DST_COLOR: d[channel],
            SRC_ALPHA: s[3], INV_SRC_ALPHA: 1 - s[3], DST_ALPHA: d[3]}[f]


def widen(format, word):
    """The stored texel as RGBA in 0..255; R5G6B5 has alpha one."""
    if format != RGB565:
        return tuple(word >> shift & 255 for shift in (16, 8, 0, 24))
    r, g, b = word >> 11, word >> 5 & 63, word & 31
    return r << 3 | r >> 2, g << 2 | g >> 4, b << 3 | b >> 2, 255


def shade(format, item, old):
    """Vulkan's blend equation on 8-bit colors, rounded to the nearest 8-bit code."""
    s = tuple(Q(unorm(c, 8), 255) for c in item['color'])
    if item['blend'] is not None:
        d = tuple(Q(c, 255) for c in widen(format, old))
        src, dst, op, src_alpha, dst_alpha, alpha_op = item['blend']
        assert op == ADD and alpha_op == ADD
        s = tuple(min(Q(1), s[c] * factor(src if c < 3 else src_alpha, c, s, d) + d[c] * factor(dst if c < 3 else dst_alpha, c, s, d))
                  for c in range(4))
    r, g, b, a = (round(c * 255) for c in s)
    return store(format, a << 24 | r << 16 | g << 8 | b)


def main():
    s, wrong = S.Scenes(), []
    full, slope = s.quad(0, 0, 16, 16), s.quad(0, 0, 16, 16, 0, 1)
    # Four source colors in quarters, over four destination bands from the first pass.
    under = [(Q(1, 5), Q(2, 3), Q(9, 10), Q(1, 2)), (1, 0, Q(1, 3), 1), (Q(1, 255), Q(254, 255), Q(1, 2), 0), (0, 1, 1, Q(3, 4))]
    over = [(Q(1, 2), Q(1, 4), Q(1, 10), Q(1, 2)), (Q(1, 3), Q(1, 3), Q(1, 3), Q(1, 3)), (1, 1, 1, 0), (Q(3, 5), Q(1, 7), 0, 1)]
    for name, equation in (('alpha', ALPHA), ('additive', ADDITIVE), ('premultiplied', PREMULTIPLIED), ('premultiplied, by source color', PREMULTIPLIED_2),
                           ('multiply', MULTIPLY), ('multiply, by source', MULTIPLY_2), ('multiply, mixed', MULTIPLY_3)):
        for format in (BGRA8, RGB565):
            s.add('%s on %s' % (name, 'BGRA8' if format == BGRA8 else 'R5G6B5'), format=format, depth=0, passes=[
                one([draw(full, c, scissor=(0, 4 * n, 16, 4)) for n, c in enumerate(under)], clear=WHITE),
                one([draw(full, c, blend=equation, scissor=(4 * n, 0, 4, 16)) for n, c in enumerate(over)], load=LOAD)])
            other = ADDITIVE if equation in (PREMULTIPLIED, PREMULTIPLIED_2, ALPHA) else PREMULTIPLIED
            wrong.append((s.names[-1], changed(s.scenes[-1], 1, 1, blend=other)))
    s.add('blended twice in one pass, over and under depth', passes=[one([
        draw(full, (Q(1, 4), Q(1, 4), Q(1, 4), Q(1, 4)), LESS, write=0, blend=ADDITIVE, viewport=(0, 0, 16, 16, Q(1, 4), 1)),
        draw(slope, (Q(1, 2), Q(1, 8), 1, Q(1, 2)), LESS, blend=PREMULTIPLIED), draw(full, (Q(1, 2), 1, 1, 1), blend=MULTIPLY_2)],
        clear=BLUE, depth_clear=Q(1, 2))])
    wrong.append((s.names[-1], changed(s.scenes[-1], 0, 0, blend=None)))

    # Two triangles side by side, wound against each other on the screen.
    def p(x, y, z=Q(1, 2)):
        return Q(2 * x, 16) - 1, Q(2 * y, 16) - 1, z, 1
    clockwise = s.triangle(p(0, 0), p(8, 0), p(0, 8), p(16, 0), p(8, 0), p(16, 8))
    behind = s.triangle(p(0, 0, Q(-1, 2)), p(16, 0, Q(1, 2)), p(0, 16, Q(-1, 2)))   # cut by the near plane
    for front, front_name in ((COUNTER_CLOCKWISE, 'counterclockwise'), (CLOCKWISE, 'clockwise')):
        for cull, cull_name in ((0, 'nothing'), (FRONT, 'the front'), (BACK, 'the back'), (BOTH, 'both sides')):
            s.add('front is %s, cull %s' % (front_name, cull_name), passes=[one(
                [draw((clockwise, 6), WHITE, LESS, cull=cull, front=front), draw((behind, 3), (1, 0, 0, 1), LESS, cull=cull, front=front)],
                clear=BLUE)])
            wrong.append((s.names[-1], changed(s.scenes[-1], 0, 0, cull=(BOTH if cull != BOTH else 0) if cull in (0, BOTH) else 3 - cull)))

    # Equations that the unit does not have are refused, and so is a masked write.
    refused = ((SRC_ALPHA, ONE, ADD, ONE, ONE, ADD), (ONE, ONE, ADD, ONE, ZERO, ADD), (ONE, ONE, SUBTRACT, ONE, ONE, ADD),
               (ONE, ONE, ADD, ONE, ONE, MAX), (SRC_ALPHA, INV_SRC_ALPHA, ADD, SRC_ALPHA, INV_SRC_ALPHA, ADD),
               (DST_COLOR, ZERO, ADD, ONE, ZERO, ADD), (DST_COLOR, SRC_COLOR, ADD, DST_ALPHA, ZERO, ADD))
    body = r'''
 Protected cb.VkPipelineColorBlendStateCreateInfo,cba.VkPipelineColorBlendAttachmentState,mode.i,masked.i
 cb\sType=#VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO : cb\attachmentCount=1 : cb\pAttachments=@cba
 cba\colorWriteMask=15 : cba\blendEnable=1
''' + ''.join(r'''
 cba\srcColorBlendFactor=%d : cba\dstColorBlendFactor=%d : cba\colorBlendOp=%d : cba\srcAlphaBlendFactor=%d : cba\dstAlphaBlendFactor=%d : cba\alphaBlendOp=%d
 report[%d]=avkPipeCheckColorBlend(@cb,@mode,@masked,1)''' % (*e, n) for n, e in enumerate(refused)) + r'''
 cba\blendEnable=0 : cba\colorWriteMask=7 : report[%d]=avkPipeCheckColorBlend(@cb,@mode,@masked,1)
''' % len(refused)
    S.run(__doc__, s, (body, (-20005, -20005, -20005, -20005, -8, -20005, -20005, -20005)), shade=shade, wrong=wrong,
          prefix='anvil-vulkan-blend-modes-')


if __name__ == '__main__':
    main()
