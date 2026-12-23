"""Exact sampling of BGRA8 and R5G6B5 images by Zentaji's Vulkan: every wrap mode and both filters."""
# SPDX-License-Identifier: MIT
from fractions import Fraction as Q

import zentaji_vulkan_scene as S
from zentaji_vulkan_scene import BGRA8, LESS, LOAD, RGB565, TEXTURE, draw
from zentaji_vulkan_blend_modes_check import ADDITIVE, ALPHA, shade
from zentaji_vulkan_depth_check import changed, one

REPEAT, MIRROR, CLAMP = 0, 1, 2
NEAREST, LINEAR = 0, 1
BLUE = (0, 0, 1, 1)


def main():
    s, wrong = S.Scenes(), []
    data = [(n * 0x9E3779B1 + 0x3456789) & 0xFFFFFFFF for n in range(256)]

    def texture(format, filter, mode, **more):
        return dict(dict(format=format, width=13, height=7, filter=filter, modes=(mode, mode), data=data), **more)

    # Four and a half images across, starting left of the first; three down, upwards.
    wide = s.textured(0, 0, 16, 16, Q(-3, 2), Q(9, 4), 3, Q(-3, 4))
    exact = s.textured(0, 0, 13, 7, 0, 0, 1, 1)
    close = s.textured(1, 2, 15, 14, Q(1, 4), Q(1, 8), Q(5, 8), Q(7, 8))
    for format, format_name in ((BGRA8, 'BGRA8'), (RGB565, 'R5G6B5')):
        s.add('%s, texel for pixel' % format_name, depth=0, texture=texture(format, NEAREST, CLAMP, tiling=1), passes=[one([draw(exact, TEXTURE)], clear=BLUE)])
        for filter, filter_name in ((NEAREST, 'nearest'), (LINEAR, 'linear')):
            for mode, mode_name in ((REPEAT, 'repeat'), (MIRROR, 'mirror'), (CLAMP, 'clamp')):
                s.add('%s, %s, %s' % (format_name, filter_name, mode_name), depth=0, texture=texture(format, filter, mode), passes=[one([draw(wide, TEXTURE)])])
                wrong.append((s.names[-1], dict(s.scenes[-1], texture=texture(format, filter, (mode + 1) % 3))))
                wrong.append((s.names[-1], dict(s.scenes[-1], texture=texture(format, 1 - filter, mode))))
        s.add('%s enlarged' % format_name, depth=0, texture=texture(format, LINEAR, REPEAT), passes=[one([draw(close, TEXTURE)], clear=BLUE)])
    s.add('R5G6B5 onto R5G6B5 keeps every texel', format=RGB565, depth=0, texture=texture(RGB565, NEAREST, CLAMP), passes=[one([draw(exact, TEXTURE)], clear=BLUE)])
    s.add('BGRA8 onto R5G6B5', format=RGB565, depth=0, texture=texture(BGRA8, LINEAR, MIRROR), passes=[one([draw(wide, TEXTURE)])])
    s.add('blended by its alpha, then without a texture', depth=0, texture=texture(BGRA8, NEAREST, REPEAT), passes=[one([
        draw(wide, TEXTURE, blend=ALPHA), draw(s.quad(4, 4, 9, 13), (Q(1, 8), 0, Q(1, 4), 0), blend=ADDITIVE), draw(exact, TEXTURE, scissor=(8, 0, 5, 3))],
        clear=(Q(1, 3), Q(2, 3), 1, Q(1, 2)))])
    s.add('behind and before a depth', texture=texture(RGB565, LINEAR, REPEAT), passes=[one([
        draw(s.quad(0, 0, 16, 16, Q(15, 64), Q(47, 64)), BLUE, LESS),
        draw(wide, TEXTURE, LESS, viewport=(0, 0, 16, 16, Q(1, 2), 1))])])
    wrong.append((s.names[-1], changed(s.scenes[-1], 0, 1, test=None)))

    body = r'''
 Protected sci.VkSamplerCreateInfo,sampler.i
 vkGetPhysicalDeviceFormatProperties(gPhysical,#VK_FORMAT_R5G6B5_UNORM_PACK16,@fp) : report[0]=fp\optimalTilingFeatures : report[1]=fp\linearTilingFeatures
 vkGetPhysicalDeviceFormatProperties(gPhysical,#VK_FORMAT_B8G8R8A8_UNORM,@fp) : report[2]=fp\optimalTilingFeatures : report[3]=fp\linearTilingFeatures
 report[4]=vkGetPhysicalDeviceImageFormatProperties(gPhysical,#VK_FORMAT_R5G6B5_UNORM_PACK16,#VK_IMAGE_TYPE_2D,#VK_IMAGE_TILING_OPTIMAL,#VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT|#VK_IMAGE_USAGE_SAMPLED_BIT,0,@ifp)
 report[5]=ifp\maxExtent\width : report[6]=ifp\sampleCounts
 ; One mode for U and V is needed, W is unused, and there is no border.
 sci\sType=#VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO : sci\addressModeU=1 : sci\addressModeV=1 : sci\addressModeW=3 : report[7]=vkCreateSampler(gDevice,@sci,0,@sampler)
 sci\addressModeV=0 : report[8]=vkCreateSampler(gDevice,@sci,0,@sampler)
 sci\addressModeU=3 : sci\addressModeV=3 : report[9]=vkCreateSampler(gDevice,@sci,0,@sampler)
'''
    S.run(__doc__, s, (body, (0xD181, 0xD181, 0x1181, 0x1181, 0, 16384, 1, 0, -20005, -20005)), shade=shade, wrong=wrong,
          prefix='anvil-vulkan-texture-')


if __name__ == '__main__':
    main()
