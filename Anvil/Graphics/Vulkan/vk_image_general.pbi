; Images of every kind Vulkan 1.0 has - one, two and three dimensions, cubes,
; layers, levels, four samples, every format the texture unit reads - and copies
; and fills of them by the driver's own compute shader.
; SPDX-License-Identifier: MIT
;
; These images have slots of their own above the older ones, whose layouts are
; tracked command by command. Here a layout is only a word: the hardware has one.
; An image that an older path can hold still goes there; attachments do too.

; What a format can do as such an image, as format feature bits.
Procedure.i avkGeneralFeatures(format.i)
  Define info.AnvilVkFormatInfo, f.i
  If (avkBackendMoreCaps() & #ANVIL_VK_MORE_GENERAL_IMAGES) = 0 Or avkBackendFormatInfo(format, @info) = 0 : ProcedureReturn 0 : EndIf
  f = #VK_FORMAT_FEATURE_SAMPLED_IMAGE_BIT | #VK_FORMAT_FEATURE_TRANSFER_SRC_BIT | #VK_FORMAT_FEATURE_TRANSFER_DST_BIT
  If info\flags & #ANVIL_VK_FORMAT_FILTER : f = f | #VK_FORMAT_FEATURE_SAMPLED_IMAGE_FILTER_LINEAR_BIT : EndIf
  ; What a shader can store to: the formats SPIR-V has a name for.
  Select format
    Case 9,10,13,14,16,17,20,21,37,38,41,42,51,52,55,56,64,68,70,71,74,75,76,77,78,81,82,83,91,92,95,96,97,98,99,100,101,102,103,107,108,109,122
      f = f | #VK_FORMAT_FEATURE_STORAGE_IMAGE_BIT
  EndSelect
  If format = #VK_FORMAT_R32_UINT Or format = #VK_FORMAT_R32_SINT : f = f | #VK_FORMAT_FEATURE_STORAGE_IMAGE_ATOMIC_BIT : EndIf
  If avkGeneralGraphics()
    f = f | #VK_FORMAT_FEATURE_BLIT_SRC_BIT : If info\flags & (#ANVIL_VK_FORMAT_TARGET | #ANVIL_VK_FORMAT_DEPTH) : f = f | #VK_FORMAT_FEATURE_BLIT_DST_BIT : EndIf
    If info\flags & #ANVIL_VK_FORMAT_TARGET : f = f | #VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BIT : If (info\flags & #ANVIL_VK_FORMAT_RAW) = 0 : f = f | #VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BLEND_BIT : EndIf : EndIf
    If info\flags & #ANVIL_VK_FORMAT_DEPTH : f = f | #VK_FORMAT_FEATURE_DEPTH_STENCIL_ATTACHMENT_BIT : EndIf
  EndIf
  ProcedureReturn f
EndProcedure

; May an image of these properties be made here? The answers go into *p.
Procedure.i avkGeneralImageLimits(format.i, type.i, tiling.i, usage.i, flags.i, *p.VkImageFormatProperties)
  Define f.i = avkGeneralFeatures(format), info.AnvilVkFormatInfo, need.i
  If f = 0 Or usage = 0 : ProcedureReturn 0 : EndIf
  need = #VK_IMAGE_USAGE_TRANSFER_SRC_BIT | #VK_IMAGE_USAGE_TRANSFER_DST_BIT | #VK_IMAGE_USAGE_SAMPLED_BIT | #VK_IMAGE_USAGE_STORAGE_BIT
  If avkGeneralGraphics() : need = need | #VK_IMAGE_USAGE_INPUT_ATTACHMENT_BIT | #VK_IMAGE_USAGE_TRANSIENT_ATTACHMENT_BIT | #VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | #VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT : EndIf
  If usage & ~need : ProcedureReturn 0 : EndIf
  ; What only a view of another format can do: every color format has one of its size that is stored to and drawn into.
  If (flags & #VK_IMAGE_CREATE_EXTENDED_USAGE_BIT) And (flags & #VK_IMAGE_CREATE_MUTABLE_FORMAT_BIT) And avkImageAspect(format) = #VK_IMAGE_ASPECT_COLOR_BIT : f = f | #VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BIT | #VK_FORMAT_FEATURE_STORAGE_IMAGE_BIT : EndIf
  If (usage & #VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT) And (f & #VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BIT) = 0 : ProcedureReturn 0 : EndIf
  If (usage & #VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT) And (f & #VK_FORMAT_FEATURE_DEPTH_STENCIL_ATTACHMENT_BIT) = 0 : ProcedureReturn 0 : EndIf
  If tiling = #VK_IMAGE_TILING_LINEAR
    ; Plain rows: to copy, to draw into, to look at. The texture unit cannot read them.
    If avkGeneralGraphics() = 0 Or type <> #VK_IMAGE_TYPE_2D Or flags Or (f & (#VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BIT | #VK_FORMAT_FEATURE_STORAGE_IMAGE_BIT)) = 0 : ProcedureReturn 0 : EndIf
    If usage & ~(#VK_IMAGE_USAGE_TRANSFER_SRC_BIT | #VK_IMAGE_USAGE_TRANSFER_DST_BIT | #VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT) : ProcedureReturn 0 : EndIf
    If *p : *p\maxExtent\width = #ANVIL_VK_MAX_IMAGE_EXTENT : *p\maxExtent\height = #ANVIL_VK_MAX_IMAGE_EXTENT : *p\maxExtent\depth = 1 : *p\maxArrayLayers = 1 : *p\maxMipLevels = 1 : *p\sampleCounts = 1 : *p\maxResourceSize = $80000000 : EndIf
    ProcedureReturn 1
  EndIf
  If flags & ~(#VK_IMAGE_CREATE_MUTABLE_FORMAT_BIT | #VK_IMAGE_CREATE_CUBE_COMPATIBLE_BIT)
    If avkGeneralGraphics() = 0 Or (flags & ~(#VK_IMAGE_CREATE_MUTABLE_FORMAT_BIT | #VK_IMAGE_CREATE_CUBE_COMPATIBLE_BIT | #VK_IMAGE_CREATE_2D_ARRAY_COMPATIBLE_BIT | #VK_IMAGE_CREATE_BLOCK_TEXEL_VIEW_COMPATIBLE_BIT | #VK_IMAGE_CREATE_EXTENDED_USAGE_BIT | #VK_IMAGE_CREATE_ALIAS_BIT)) : ProcedureReturn 0 : EndIf
  EndIf
  If (usage & #VK_IMAGE_USAGE_STORAGE_BIT) And (f & #VK_FORMAT_FEATURE_STORAGE_IMAGE_BIT) = 0 : ProcedureReturn 0 : EndIf
  If (flags & #VK_IMAGE_CREATE_CUBE_COMPATIBLE_BIT) And type <> #VK_IMAGE_TYPE_2D : ProcedureReturn 0 : EndIf
  avkBackendFormatInfo(format, @info)
  If (flags & #VK_IMAGE_CREATE_2D_ARRAY_COMPATIBLE_BIT) And type <> #VK_IMAGE_TYPE_3D : ProcedureReturn 0 : EndIf
  If (flags & #VK_IMAGE_CREATE_BLOCK_TEXEL_VIEW_COMPATIBLE_BIT) And info\blockW = 1 : ProcedureReturn 0 : EndIf
  If type <> #VK_IMAGE_TYPE_2D And (info\blockW > 1 Or (info\flags & #ANVIL_VK_FORMAT_DEPTH)) : ProcedureReturn 0 : EndIf
  If *p = 0 : ProcedureReturn 1 : EndIf
  *p\maxExtent\width = #ANVIL_VK_MAX_IMAGE_EXTENT : *p\maxExtent\height = 1 : *p\maxExtent\depth = 1 : *p\maxArrayLayers = #ANVIL_VK_MAX_IMAGE_LAYERS
  If type <> #VK_IMAGE_TYPE_1D : *p\maxExtent\height = #ANVIL_VK_MAX_IMAGE_EXTENT : EndIf
  If type = #VK_IMAGE_TYPE_3D : *p\maxExtent\depth = #ANVIL_VK_MAX_IMAGE_EXTENT : *p\maxArrayLayers = 1 : EndIf
  *p\maxMipLevels = #ANVIL_VK_MAX_MIP_LEVELS
  *p\sampleCounts = #VK_SAMPLE_COUNT_1_BIT
  If type = #VK_IMAGE_TYPE_2D And (flags & #VK_IMAGE_CREATE_CUBE_COMPATIBLE_BIT) = 0 And (usage & #VK_IMAGE_USAGE_STORAGE_BIT) = 0 And info\blockW = 1 And (info\flags & (#ANVIL_VK_FORMAT_TARGET | #ANVIL_VK_FORMAT_DEPTH)) : *p\sampleCounts = #VK_SAMPLE_COUNT_1_BIT | #VK_SAMPLE_COUNT_4_BIT : EndIf
  *p\maxResourceSize = $80000000                    ; the least the specification allows, beyond what the heap has
  ProcedureReturn 1
EndProcedure

Procedure.i avkGeneralImageCreate(d.i, *ci.VkImageCreateInfo, *out)
  Define shape.AnvilVkBackendImageShape, s.i, k.i, most.i, Dim plan.AnvilVkBackendImagePlan[#ANVIL_VK_MAX_MIP_LEVELS]
  Define limits.VkImageFormatProperties, rc.i
  shape\format = avkU32(@*ci\format) : shape\type = *ci\imageType
  shape\width = avkU32(@*ci\extent\width) : shape\height = avkU32(@*ci\extent\height) : shape\depth = avkU32(@*ci\extent\depth)
  shape\linear = Bool(*ci\tiling = #VK_IMAGE_TILING_LINEAR) : shape\layers = avkU32(@*ci\arrayLayers) : shape\levels = avkU32(@*ci\mipLevels) : shape\samples = *ci\samples
  If avkGeneralImageLimits(shape\format, shape\type, *ci\tiling, avkU32(@*ci\usage), avkU32(@*ci\flags), @limits) = 0
    ProcedureReturn avkFault(#VK_ERROR_FORMAT_NOT_SUPPORTED, "vkCreateImage was asked for a combination of format, type, tiling, usage and flags this device does not have. vkGetPhysicalDeviceImageFormatProperties says which it has.")
  EndIf
  If avkDevEtc2[d] = #VK_FALSE And avkEtc2BlockBytes(shape\format) : ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "ETC2 and EAC images require the textureCompressionETC2 device feature.") : EndIf
  If shape\width < 1 Or shape\height < 1 Or shape\depth < 1 Or shape\layers < 1 Or shape\width > limits\maxExtent\width Or shape\height > limits\maxExtent\height Or shape\depth > limits\maxExtent\depth Or shape\layers > limits\maxArrayLayers
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateImage was given an extent or layer count outside this device's limits.")
  EndIf
  If (avkU32(@*ci\flags) & #VK_IMAGE_CREATE_CUBE_COMPATIBLE_BIT) And (shape\width <> shape\height Or shape\layers < 6) : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "A cube-compatible image is square and has six layers at least.") : EndIf
  most = shape\width : If shape\height > most : most = shape\height : EndIf : If shape\depth > most : most = shape\depth : EndIf
  k = 1 : While (most >> k) > 0 : k = k + 1 : Wend
  If shape\levels < 1 Or shape\levels > k Or shape\levels > limits\maxMipLevels : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "The mip count exceeds the complete chain for the image extent.") : EndIf
  If (shape\samples & limits\sampleCounts) = 0 Or (shape\samples > 1 And shape\levels > 1) : ProcedureReturn avkFault(#VK_ERROR_FORMAT_NOT_SUPPORTED, "The requested sample count is unavailable for this format, tiling and usage.") : EndIf
  rc = avkBackendImageLayout(@shape, @plan[0]) : If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  If shape\bytes > avkBackendHeapBytes() : ProcedureReturn avkFault(#VK_ERROR_OUT_OF_DEVICE_MEMORY, "The image exceeds the device's memory heap.") : EndIf
  s = #ANVIL_VK_TRACKED_IMAGES + 1
  While s <= #ANVIL_VK_MAX_IMAGES And avkImgLive[s] <> 0 : s = s + 1 : Wend
  If s > #ANVIL_VK_MAX_IMAGES : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  avkImgGen[s] = avkNextGen(avkImgGen[s]) : avkImgLive[s] = 1 : avkImgDev[s] = d
  avkImgSamples[s] = shape\samples : avkImgW[s] = shape\width : avkImgH[s] = shape\height : avkImgD[s] = shape\depth
  avkImgFormat[s] = shape\format : avkImgTiling[s] = *ci\tiling : avkImgUsage[s] = avkU32(@*ci\usage) : avkImgFlags[s] = avkU32(@*ci\flags) : avkImgType[s] = shape\type
  avkImgPitch[s] = plan[0]\rowPitch : avkImgLayerBytes[s] = plan[0]\bytes : avkImgLayerStride[s] = shape\stride : avkImgLayers[s] = shape\layers : avkImgLevels[s] = shape\levels
  avkImgSize[s] = shape\bytes : avkImgAlign[s] = shape\alignment
  avkImgBackendLayout[s] = plan[0]\backendLayout : avkImgPaddedW[s] = plan[0]\paddedWidth : avkImgPaddedH[s] = plan[0]\paddedHeight
  avkImgMemory[s] = 0 : avkImgMemSlot[s] = 0 : avkImgMemOffset[s] = 0 : avkImgBound[s] = 0 : avkImgInFlight[s] = 0 : avkImgOwnerQf[s] = #ANVIL_VK_QUEUE_FAMILY
  For k = 0 To shape\levels - 1 : avkCopyRecordedData(@avkImgMipPlan[avkMipIndex(s, k)], @plan[k], SizeOf(AnvilVkBackendImagePlan)) : Next
  PokeI(*out, avkToken(#ANVIL_VK_TYPE_IMAGE, s, avkImgGen[s]))
  ProcedureReturn #VK_SUCCESS
EndProcedure
Procedure.i avkIsGeneral(img.i)
  ProcedureReturn Bool(img > #ANVIL_VK_TRACKED_IMAGES)
EndProcedure

; Does an older path hold the image as well? Those are tried first.
Procedure.i avkTrackedImageTakes(*ci.VkImageCreateInfo)
  If avkGeneralGraphics() : ProcedureReturn 0 : EndIf
  Define format.i = avkU32(@*ci\format), usage.i = avkU32(@*ci\usage), type.i = *ci\imageType, levels.i = avkU32(@*ci\mipLevels), layers.i = avkU32(@*ci\arrayLayers)
  If (avkBackendMoreCaps() & #ANVIL_VK_MORE_GENERAL_IMAGES) = 0 : ProcedureReturn 1 : EndIf
  If *ci\flags <> 0 Or (type <> #VK_IMAGE_TYPE_1D And type <> #VK_IMAGE_TYPE_2D) : ProcedureReturn 0 : EndIf
  If AnvilVkImageFormatSupport(format, type, *ci\tiling, usage, 0) <> #VK_SUCCESS : ProcedureReturn 0 : EndIf
  ; A depth image that is only sampled does not need the rows a depth buffer has.
  If (format = #VK_FORMAT_D16_UNORM Or format = #VK_FORMAT_D32_SFLOAT) And (usage & #VK_IMAGE_USAGE_SAMPLED_BIT) And (usage & #VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT) = 0 And *ci\tiling = #VK_IMAGE_TILING_OPTIMAL : ProcedureReturn 0 : EndIf
  If layers > avkImageLayerLimit(format, usage) Or (levels > 1 And avkMipImageUsage(type, *ci\tiling, usage) = 0) : ProcedureReturn 0 : EndIf
  If type = #VK_IMAGE_TYPE_1D And (usage & #VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT) = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn 1
EndProcedure

; ----------------------------------------------------------------------
;  VIEWS
; ----------------------------------------------------------------------
; A mapping of components as the backend's swizzle, 0 for the plain order.
Procedure.i avkViewSwizzle(*c)
  Define k.i, v.i, w.i, plain.i = 1
  For k = 0 To 3
    v = PeekL(*c + k * 4)
    Select v
      Case #VK_COMPONENT_SWIZZLE_IDENTITY : v = 2 + k
      Case #VK_COMPONENT_SWIZZLE_ZERO : v = 0
      Case #VK_COMPONENT_SWIZZLE_ONE : v = 1
      Case #VK_COMPONENT_SWIZZLE_R To #VK_COMPONENT_SWIZZLE_A : v = v - #VK_COMPONENT_SWIZZLE_R + 2
      Default : ProcedureReturn -1
    EndSelect
    If v <> 2 + k : plain = 0 : EndIf
    w = w | (v << (k * 3))
  Next
  If plain : ProcedureReturn 0 : EndIf
  ProcedureReturn w
EndProcedure

Procedure.i avkGeneralViewCheck(img.i, type.i, format.i, layer.i, count.i, baseMip.i, mips.i)
  Define own.AnvilVkFormatInfo, other.AnvilVkFormatInfo, ok.i, layers.i = avkImgLayers[img], cube.i = Bool(avkImgFlags[img] & #VK_IMAGE_CREATE_CUBE_COMPATIBLE_BIT)
  If avkImgType[img] = #VK_IMAGE_TYPE_3D And type <> #VK_IMAGE_VIEW_TYPE_3D And baseMip >= 0 And baseMip < avkImgLevels[img] : layers = avkMipDimension(avkImgD[img], baseMip) : EndIf
  If layer < 0 Or count < 1 Or count > layers - layer Or baseMip < 0 Or mips < 1 Or mips > avkImgLevels[img] - baseMip
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "The image view's level or layer range exceeds the image.")
  EndIf
  Select avkImgType[img]
    Case #VK_IMAGE_TYPE_1D : ok = Bool((type = #VK_IMAGE_VIEW_TYPE_1D And count = 1) Or type = #VK_IMAGE_VIEW_TYPE_1D_ARRAY)
    Case #VK_IMAGE_TYPE_2D : ok = Bool((type = #VK_IMAGE_VIEW_TYPE_2D And count = 1) Or type = #VK_IMAGE_VIEW_TYPE_2D_ARRAY Or (cube And type = #VK_IMAGE_VIEW_TYPE_CUBE And count = 6) Or (cube And type = #VK_IMAGE_VIEW_TYPE_CUBE_ARRAY And count % 6 = 0))
    Default
      ok = Bool(type = #VK_IMAGE_VIEW_TYPE_3D)
      If (avkImgFlags[img] & #VK_IMAGE_CREATE_2D_ARRAY_COMPATIBLE_BIT) And mips = 1 : ok = Bool(ok Or type = #VK_IMAGE_VIEW_TYPE_2D_ARRAY Or (type = #VK_IMAGE_VIEW_TYPE_2D And count = 1)) : EndIf
  EndSelect
  If ok = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "The view type does not fit the image's type, layers or creation flags.") : EndIf
  If format <> avkImgFormat[img]
    If (avkImgFlags[img] & #VK_IMAGE_CREATE_MUTABLE_FORMAT_BIT) = 0 Or avkBackendFormatInfo(format, @other) = 0 Or avkBackendFormatInfo(avkImgFormat[img], @own) = 0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "A view of another format than its image's needs an image made with VK_IMAGE_CREATE_MUTABLE_FORMAT_BIT.")
    EndIf
    If (avkImgFlags[img] & #VK_IMAGE_CREATE_BLOCK_TEXEL_VIEW_COMPATIBLE_BIT) And other\blockW = 1 And mips = 1 And count = 1 : own\blockW = 1 : own\blockH = 1 : EndIf
    If own\bytes <> other\bytes Or own\blockW <> other\blockW Or own\blockH <> other\blockH : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "The view's format is not compatible with the image's.") : EndIf
  EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

; The first level's extent before it is rounded up for the levels below: they follow the next power of two.
Procedure.i avkLevelRound(n.i)
  Define p.i = 1 : While p < n >> 1 : p = p << 1 : Wend : ProcedureReturn p
EndProcedure
; An image of blocks seen as one of numbers, a number a block: how wide its first level
; has to be said to be, so that level is as wide as it is and lies where it does. 0: never.
Procedure.i avkBlocksWide(texels.i, level.i, block.i)
  Define need.i = texels >> level, n.i, want.i = avkLevelRound(texels) / block
  If need < 1 : need = 1 : EndIf : need = (need + block - 1) / block
  If level = 0 : ProcedureReturn need : EndIf
  If want < 1 : want = 1 : EndIf
  n = need << level : If need = 1 : n = 1 : EndIf                       ; one block also stands for less than one
  For n = n To (need << level) + (1 << level) - 1 : If avkLevelRound(n) = want : ProcedureReturn n : EndIf : Next
  ProcedureReturn 0
EndProcedure
; How many texels of its own format a view is wide (0) or high (1).
Procedure.i avkViewExtent(iv.i, high.i)
  Define img.i = avkIvImgSlot[iv], info.AnvilVkFormatInfo, other.AnvilVkFormatInfo, n.i = avkMipDimension(avkImgW[img], avkIvBaseMip[iv]), block.i = 1
  If high : n = avkMipDimension(avkImgH[img], avkIvBaseMip[iv]) : EndIf
  If avkIvFormat[iv] <> avkImgFormat[img] And avkBackendFormatInfo(avkImgFormat[img], @info) And avkBackendFormatInfo(avkIvFormat[iv], @other)
    If other\blockW = 1 : block = info\blockW : If high : block = info\blockH : EndIf : EndIf
  EndIf
  ProcedureReturn (n + block - 1) / block
EndProcedure

; The description a texture record is made from, for a view of such an image.
Procedure avkGeneralSnapshot(iv.i, *out.AnvilVkBackendSampledImage)
  Define img.i = avkIvImgSlot[iv], *plan.AnvilVkBackendImagePlan = @avkImgMipPlan[avkMipIndex(img, 0)], scale.i = 1
  If avkImgSamples[img] = #VK_SAMPLE_COUNT_4_BIT : scale = 2 : EndIf
  *out\width = avkImgW[img] * scale : *out\height = avkImgH[img] * scale : *out\format = avkIvFormat[iv]
  *out\tiling = #VK_IMAGE_TILING_OPTIMAL : *out\backendLayout = *plan\backendLayout : *out\pad = *plan\pad
  If avkImgType[img] = #VK_IMAGE_TYPE_3D : *out\depth = avkImgD[img] : EndIf
  If avkIvFormat[iv] <> avkImgFormat[img] And (avkImgFlags[img] & #VK_IMAGE_CREATE_BLOCK_TEXEL_VIEW_COMPATIBLE_BIT)
    Define info.AnvilVkFormatInfo, other.AnvilVkFormatInfo
    avkBackendFormatInfo(avkImgFormat[img], @info) : avkBackendFormatInfo(avkIvFormat[iv], @other)
    If other\blockW = 1
      *out\width = avkBlocksWide(avkImgW[img], avkIvBaseMip[iv], info\blockW) : *out\height = avkBlocksWide(avkImgH[img], avkIvBaseMip[iv], info\blockH)
      If *out\width = 0 Or *out\height = 0 : *out\format = 0 : EndIf
    EndIf
  EndIf
  *out\oneRow = Bool(avkImgType[img] = #VK_IMAGE_TYPE_1D)
  If avkIvType[iv] = #VK_IMAGE_VIEW_TYPE_CUBE : *out\cube = 1 : ElseIf avkIvType[iv] = #VK_IMAGE_VIEW_TYPE_CUBE_ARRAY : *out\cube = 2 : EndIf
  *out\cacheBytes = 0                                                 ; the processor holds nothing of it
  If avkIvFormat[iv] = #VK_FORMAT_D24_UNORM_S8_UINT And avkIvAspect[iv] = #VK_IMAGE_ASPECT_STENCIL_BIT
    *out\format = #VK_FORMAT_R8G8B8A8_UINT : *out\swizzle = 2 | (1 << 9)         ; the stencil is the lowest byte
  EndIf
EndProcedure

; ----------------------------------------------------------------------
;  COPIES AND FILLS
; ----------------------------------------------------------------------
#ANVIL_VK_WORK_UPLOAD = 0 : #ANVIL_VK_WORK_READBACK = 1 : #ANVIL_VK_WORK_COPY = 2 : #ANVIL_VK_WORK_FILL = 3

; Which part of a depth and stencil texel a copy is about: 0 all of it, 1 the depth
; as the low 24 bits of a word, 2 the stencil as a byte.
Procedure.i avkWorkAspect(format.i, mask.i)
  If format = #VK_FORMAT_X8_D24_UNORM_PACK32 : ProcedureReturn 1 : EndIf
  If format <> #VK_FORMAT_D24_UNORM_S8_UINT Or mask = 6 : ProcedureReturn 0 : EndIf
  If mask = #VK_IMAGE_ASPECT_STENCIL_BIT : ProcedureReturn 2 : EndIf
  ProcedureReturn 1
EndProcedure

; One side of a copy in blocks: where a level begins and how its layers follow.
Structure AnvilVkSurface Align #PB_Structure_AlignC
  base.i
  width.i : height.i                   ; what the level's memory holds
  stride.i                             ; from a layer or a slice to the next
  layout.i
  pitch.i                              ; bytes from row to row, 0 unless its rows lie one after another
EndStructure
Procedure.i avkSurfaceOf(image.i, level.i, *s.AnvilVkSurface)
  Define img.i = avkImgSlot(image), *plan.AnvilVkBackendImagePlan
  If img = 0 Or avkImgBound[img] = 0 : ProcedureReturn 0 : EndIf
  *plan = @avkImgMipPlan[avkMipIndex(img, level)]
  *s\base = avkImageSubresourceAddress(image, 0, level)
  *s\stride = avkImgLayerStride[img] : *s\layout = *plan\backendLayout : *s\pitch = *plan\rowPitch
  *s\width = *plan\paddedWidth : *s\height = *plan\paddedHeight
  If avkIsGeneral(img)
    If avkImgType[img] = #VK_IMAGE_TYPE_3D : *s\stride = *plan\bytes : EndIf
  ElseIf avkImageStorageTiling(img) = #VK_IMAGE_TILING_LINEAR Or avkRasterStorage(avkImgFormat[img])
    *s\pitch = avkImgPitch[img]
  Else
    *s\pitch = 0
  EndIf
  ProcedureReturn Bool(*s\base <> 0)
EndProcedure

Procedure.i avkWorkShift(bytes.i)
  Define k.i
  While (1 << k) < bytes : k = k + 1 : Wend
  ProcedureReturn k
EndProcedure

; The size of a level in blocks and how many layers or slices it has.
Procedure avkLevelBlocks(img.i, level.i, *info.AnvilVkFormatInfo, *wide, *high, *count)
  Define w.i = avkImgW[img] >> level, h.i = avkImgH[img] >> level, n.i = avkImgLayers[img]
  If w < 1 : w = 1 : EndIf : If h < 1 : h = 1 : EndIf
  If avkIsGeneral(img) And avkImgType[img] = #VK_IMAGE_TYPE_3D : n = avkImgD[img] >> level : If n < 1 : n = 1 : EndIf : EndIf
  If avkImgSamples[img] = #VK_SAMPLE_COUNT_4_BIT : w = w * 2 : h = h * 2 : EndIf
  PokeI(*wide, (w + *info\blockW - 1) / *info\blockW) : PokeI(*high, (h + *info\blockH - 1) / *info\blockH) : PokeI(*count, n)
EndProcedure

; Where a region stands in an image: blocks, and its first layer or slice.
Procedure.i avkRegionPlace(img.i, *info.AnvilVkFormatInfo, *sub.VkImageSubresourceLayers, *at.VkOffset3D, *ext.VkExtent3D, *to, *size)
  Define w.i, h.i, n.i, level.i = avkU32(@*sub\mipLevel), layer.i = avkU32(@*sub\baseArrayLayer), count.i = avkU32(@*sub\layerCount), scale.i = 1, x.i = *at\x, y.i = *at\y, ew.i = avkU32(@*ext\width), eh.i = avkU32(@*ext\height)
  If level >= avkImgLevels[img] Or x < 0 Or y < 0 Or *at\z < 0 : ProcedureReturn 0 : EndIf
  If avkImgSamples[img] = #VK_SAMPLE_COUNT_4_BIT : scale = 2 : EndIf
  If avkIsGeneral(img) And avkImgType[img] = #VK_IMAGE_TYPE_3D : layer = *at\z : count = avkU32(@*ext\depth) : EndIf
  avkLevelBlocks(img, level, *info, @w, @h, @n)
  If x % *info\blockW Or y % *info\blockH : ProcedureReturn 0 : EndIf
  x = x * scale / *info\blockW : y = y * scale / *info\blockH
  ew = (ew * scale + *info\blockW - 1) / *info\blockW : eh = (eh * scale + *info\blockH - 1) / *info\blockH
  If ew < 1 Or eh < 1 Or count < 1 Or x > w - ew Or y > h - eh Or layer > n - count : ProcedureReturn 0 : EndIf
  PokeI(*to, x) : PokeI(*to + 8, y) : PokeI(*to + 16, layer) : PokeI(*size, ew) : PokeI(*size + 8, eh) : PokeI(*size + 16, count)
  ProcedureReturn 1
EndProcedure

; An image of the older kind in such a copy keeps its place in the layout tracking.
Procedure.i avkWorkClaim(c.i, image.i, *sub.VkImageSubresourceLayers, layout.i)
  Define img.i = avkImgSlot(image), k.i
  If avkIsGeneral(img) : ProcedureReturn 1 : EndIf
  For k = 0 To avkU32(@*sub\layerCount) - 1
    If avkMipTransferRef(c, image, img, *sub, k, layout) < 0 : ProcedureReturn 0 : EndIf
  Next
  ProcedureReturn 1
EndProcedure

Procedure.i avkWorkAppend(c.i, *w.AnvilVkImageWork)
  Define o.i = avkOpAppend(c, #ANVIL_VK_OP_IMAGE_WORK)
  If o = 0 : avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "The command operation pool is full.") : ProcedureReturn 0 : EndIf
  avkCopyRecordedData(@avkWork[o], *w, SizeOf(AnvilVkImageWork))
  ProcedureReturn o
EndProcedure
; Is a copy allowed here at all?
Procedure.i avkWorkOpen(c.i, count.i, *regions, *name)
  If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING Or avkCbRpActive[c] <> 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "An image copy or clear requires a recording command buffer outside a render pass.") : ProcedureReturn 0
  EndIf
  If count < 1 Or *regions = 0 : avkCbFail(c, #ANVIL_VK_ERR_ARGS, *name) : ProcedureReturn 0 : EndIf
  ProcedureReturn 1
EndProcedure

Procedure avkGeneralBufferCopy(c.i, buffer.i, image.i, layout.i, count.i, *regions, upload.i)
  Define img.i = avkImgSlot(image), info.AnvilVkFormatInfo, w.AnvilVkImageWork, *r.VkBufferImageCopy, i.i, d.i = avkPoolDev[avkCmdPool[c]], need.i, row.i, rows.i, usage.i = #VK_BUFFER_USAGE_TRANSFER_DST_BIT, s.AnvilVkSurface
  If avkWorkOpen(c, count, *regions, "A copy between a buffer and an image needs regions.") = 0 : ProcedureReturn : EndIf
  If img = 0 Or avkImgDev[img] <> d Or avkImgBound[img] = 0 Or avkBackendFormatInfo(avkImgFormat[img], @info) = 0
    avkCbFail(c, #ANVIL_VK_ERR_HANDLE, "A copy between a buffer and an image names an image that is not live, not bound or of another device.") : ProcedureReturn
  EndIf
  If upload : usage = #VK_BUFFER_USAGE_TRANSFER_SRC_BIT : EndIf
  For i = 0 To count - 1
    *r = *regions + i * SizeOf(VkBufferImageCopy)
    w\mode = #ANVIL_VK_WORK_UPLOAD : w\target = image : w\source = 0 : w\buffer = buffer : w\shift = avkWorkShift(info\bytes)
    w\aspect = avkWorkAspect(avkImgFormat[img], avkU32(@*r\imageSubresource\aspectMask)) : If w\aspect = 2 : info\bytes = 1 : Else : info\bytes = 1 << w\shift : EndIf
    If upload = 0 : w\mode = #ANVIL_VK_WORK_READBACK : w\source = image : w\target = 0 : EndIf
    w\targetLevel = avkU32(@*r\imageSubresource\mipLevel) : w\sourceLevel = w\targetLevel
    If avkRegionPlace(img, @info, @*r\imageSubresource, @*r\imageOffset, @*r\imageExtent, @w\to[0], @w\size[0]) = 0
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "A region of a copy between a buffer and an image reaches outside the image.") : ProcedureReturn
    EndIf
    w\from[0] = w\to[0] : w\from[1] = w\to[1] : w\from[2] = w\to[2]
    row = avkU32(@*r\bufferRowLength) : rows = avkU32(@*r\bufferImageHeight)
    If row = 0 : row = w\size[0] : Else : row = (row + info\blockW - 1) / info\blockW : EndIf
    If rows = 0 : rows = w\size[1] : Else : rows = (rows + info\blockH - 1) / info\blockH : EndIf
    w\line[0] = *r\bufferOffset : w\line[1] = row : w\line[2] = rows
    need = (((w\size[2] - 1) * rows + w\size[1] - 1) * row + w\size[0]) * info\bytes
    If row < w\size[0] Or rows < w\size[1] Or w\line[0] < 0 Or w\line[0] % info\bytes Or ((w\line[0] & 3) And (avkImageAspect(avkImgFormat[img]) & #VK_IMAGE_ASPECT_COLOR_BIT) = 0) Or avkTransferBufferResolve(buffer, d, usage, w\line[0], need, 0) = 0
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "A region of a copy between a buffer and an image has a bad offset, too short rows, or reaches outside the buffer.") : ProcedureReturn
    EndIf
    If avkWorkClaim(c, image, @*r\imageSubresource, layout) = 0 : avkCbFail(c, #ANVIL_VK_ERR_STATE, "A copied image is in another layout than the copy says.") : ProcedureReturn : EndIf
    If avkWorkAppend(c, @w) = 0 : ProcedureReturn : EndIf
  Next
EndProcedure

Procedure avkGeneralImageCopy(c.i, source.i, sourceLayout.i, target.i, targetLayout.i, count.i, *regions)
  Define a.i = avkImgSlot(source), b.i = avkImgSlot(target), from.AnvilVkFormatInfo, into.AnvilVkFormatInfo, w.AnvilVkImageWork, *r.VkImageCopy, i.i, d.i = avkPoolDev[avkCmdPool[c]], Dim other.i[3], ext.VkExtent3D
  If avkWorkOpen(c, count, *regions, "vkCmdCopyImage needs regions.") = 0 : ProcedureReturn : EndIf
  If a = 0 Or b = 0 Or avkImgDev[a] <> d Or avkImgDev[b] <> d Or avkImgBound[a] = 0 Or avkImgBound[b] = 0 Or avkBackendFormatInfo(avkImgFormat[a], @from) = 0 Or avkBackendFormatInfo(avkImgFormat[b], @into) = 0
    avkCbFail(c, #ANVIL_VK_ERR_HANDLE, "vkCmdCopyImage names an image that is not live, not bound or of another device.") : ProcedureReturn
  EndIf
  If from\bytes <> into\bytes Or avkImgSamples[a] <> avkImgSamples[b] : avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdCopyImage needs images whose texels or blocks have the same size, with the same number of samples.") : ProcedureReturn : EndIf
  For i = 0 To count - 1
    *r = *regions + i * SizeOf(VkImageCopy)
    w\aspect = avkWorkAspect(avkImgFormat[a], avkU32(@*r\srcSubresource\aspectMask)) : If avkImgFormat[a] = #VK_FORMAT_X8_D24_UNORM_PACK32 : w\aspect = 0 : EndIf
    w\mode = #ANVIL_VK_WORK_COPY : w\source = source : w\target = target : w\buffer = 0 : w\shift = avkWorkShift(from\bytes)
    w\sourceLevel = avkU32(@*r\srcSubresource\mipLevel) : w\targetLevel = avkU32(@*r\dstSubresource\mipLevel)
    ; The extent is in the source's texels; the target counts the same blocks.
    ext\width = (avkU32(@*r\extent\width) + from\blockW - 1) / from\blockW * into\blockW : ext\height = (avkU32(@*r\extent\height) + from\blockH - 1) / from\blockH * into\blockH : ext\depth = *r\extent\depth
    If from\blockW = into\blockW : ext\width = *r\extent\width : ext\height = *r\extent\height : EndIf
    ; Slices of a 3D image and layers may stand for each other.
    If avkRegionPlace(a, @from, @*r\srcSubresource, @*r\srcOffset, @*r\extent, @w\from[0], @w\size[0]) = 0
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "A region of vkCmdCopyImage reaches outside its source.") : ProcedureReturn
    EndIf
    If avkImgType[b] = #VK_IMAGE_TYPE_3D And avkImgType[a] <> #VK_IMAGE_TYPE_3D : ext\depth = w\size[2] : EndIf
    If avkRegionPlace(b, @into, @*r\dstSubresource, @*r\dstOffset, @ext, @w\to[0], @other[0]) = 0 Or other[0] <> w\size[0] Or other[1] <> w\size[1] Or other[2] <> w\size[2]
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "A region of vkCmdCopyImage reaches outside its destination, or has another number of layers there.") : ProcedureReturn
    EndIf
    If avkWorkClaim(c, source, @*r\srcSubresource, sourceLayout) = 0 Or avkWorkClaim(c, target, @*r\dstSubresource, targetLayout) = 0
      avkCbFail(c, #ANVIL_VK_ERR_STATE, "A copied image is in another layout than the copy says.") : ProcedureReturn
    EndIf
    If avkWorkAppend(c, @w) = 0 : ProcedureReturn : EndIf
  Next
EndProcedure

; Position and width of red, green, blue and alpha in the packed 16-bit formats,
; R4G4B4A4 (2) to A1R5G5B5 (8).
DataSection
avkPacked16:
  Data.a 12,4,8,4,4,4,0,4, 4,4,8,4,12,4,0,4, 11,5,5,6,0,5,0,0, 0,5,5,6,11,5,0,0, 11,5,6,5,1,5,0,1, 1,5,6,5,11,5,0,1, 10,5,5,5,0,5,15,1
EndDataSection
; The words of a texel of format from the four words of a clear value.
Procedure avkClearTexel(format.i, *value, *out)
  Define n.i, bits.i, how.i, k.i, v.i, x.i, order.i, at.i
  PokeI(*out, 0) : PokeI(*out + 8, 0)
  Select format
    Case 122, 123 : PokeL(*out, avkPackUfloatColor(format, *value)) : ProcedureReturn
    Case 2 To 8                                        ; 16 bits a texel
      For k = 0 To 3
        at = PeekA(?avkPacked16 + (format - 2) * 8 + k * 2) : bits = PeekA(?avkPacked16 + (format - 2) * 8 + k * 2 + 1)
        If bits : x = x | (avkUnormFromF32Bits(PeekL(*value + k * 4), (1 << bits) - 1) << at) : EndIf
      Next
      PokeL(*out, x) : ProcedureReturn
    Case 58 To 69                                      ; 10, 10, 10 and 2 bits
      For k = 0 To 3
        bits = 10 : If k = 3 : bits = 2 : EndIf
        v = PeekL(*value + k * 4) & $FFFFFFFF : If format = 58 Or format = 64 : v = avkUnormFromF32Bits(v, (1 << bits) - 1) : EndIf
        order = k : If format < 64 And k < 3 : order = 2 - k : EndIf
        x = x | ((v & ((1 << bits) - 1)) << (order * 10))
      Next
      PokeL(*out, x) : ProcedureReturn
    Case #VK_FORMAT_D16_UNORM : PokeL(*out, avkUnormFromF32Bits(PeekL(*value), $FFFF)) : ProcedureReturn
    Case #VK_FORMAT_D32_SFLOAT : PokeL(*out, PeekL(*value)) : ProcedureReturn
    Case 9 To 15 : n = 1 : bits = 8 : how = format - 9
    Case 16 To 22 : n = 2 : bits = 8 : how = format - 16
    Case 37 To 43 : n = 4 : bits = 8 : how = format - 37
    Case 44 To 50 : n = 4 : bits = 8 : how = format - 44
    Case 51 To 57 : n = 4 : bits = 8 : how = format - 51
    Case 70 To 76 : n = 1 : bits = 16 : how = format - 70 + 16
    Case 77 To 83 : n = 2 : bits = 16 : how = format - 77 + 16
    Case 91 To 97 : n = 4 : bits = 16 : how = format - 91 + 16
    Default                                            ; 32-bit components as they are
      For k = 0 To 3 : PokeL(*out + k * 4, PeekL(*value + k * 4)) : Next : ProcedureReturn
  EndSelect
  For k = 0 To n - 1
    v = PeekL(*value + k * 4) & $FFFFFFFF
    Select how
      Case 0, 16 : v = avkUnormFromF32Bits(v, (1 << bits) - 1)
      Case 1, 17 : v = avkSnormFromF32Bits(v, bits)
      Case 6 : If k < 3 : v = avkSrgbFromF32Bits(v) : Else : v = avkUnormFromF32Bits(v, 255) : EndIf
      Case 22 : v = avkF16FromF32Bits(v)
    EndSelect
    order = k : If format >= 44 And format <= 50 And k < 3 : order = 2 - k : EndIf
    at = order * bits : v = (v & ((1 << bits) - 1)) << (at & 31)
    PokeL(*out + (at >> 5) * 4, PeekL(*out + (at >> 5) * 4) | v)
  Next
EndProcedure

Procedure avkGeneralClear(c.i, image.i, *value, count.i, *ranges)
  Define img.i = avkImgSlot(image), info.AnvilVkFormatInfo, w.AnvilVkImageWork, *r.VkImageSubresourceRange, i.i, level.i, first.i, levels.i, layer.i, layers.i, n.i, texel.i
  If avkWorkOpen(c, count, *ranges, "Clearing an image needs a range.") = 0 : ProcedureReturn : EndIf
  If avkImgDev[img] <> avkPoolDev[avkCmdPool[c]] Or avkImgBound[img] = 0 Or *value = 0 Or avkBackendFormatInfo(avkImgFormat[img], @info) = 0 Or info\blockW > 1
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "The image to clear is not bound, of another device or compressed.") : ProcedureReturn
  EndIf
  w\mode = #ANVIL_VK_WORK_FILL : w\target = image : w\shift = avkWorkShift(info\bytes)
  If avkImgFormat[img] = #VK_FORMAT_X8_D24_UNORM_PACK32 Or avkImgFormat[img] = #VK_FORMAT_D24_UNORM_S8_UINT
    w\value[0] = (avkUnormFromF32Bits(PeekL(*value), $FFFFFF) << 8) | (PeekL(*value + 4) & 255)
  Else : avkClearTexel(avkImgFormat[img], *value, @w\value[0]) : EndIf
  texel = w\value[0] & $FFFFFFFF
  For i = 0 To count - 1
    *r = *ranges + i * SizeOf(VkImageSubresourceRange)
    w\aspect = 0 : If avkImgFormat[img] = #VK_FORMAT_D24_UNORM_S8_UINT : w\aspect = avkWorkAspect(avkImgFormat[img], avkU32(@*r\aspectMask)) : EndIf
    w\value[0] = texel : If w\aspect = 1 : w\value[0] = texel >> 8 : ElseIf w\aspect = 2 : w\value[0] = texel & 255 : EndIf
    first = avkU32(@*r\baseMipLevel) : levels = avkU32(@*r\levelCount) : layer = avkU32(@*r\baseArrayLayer) : layers = avkU32(@*r\layerCount)
    If levels = #VK_REMAINING_MIP_LEVELS : levels = avkImgLevels[img] - first : EndIf
    If layers = #VK_REMAINING_ARRAY_LAYERS : layers = avkImgLayers[img] - layer : EndIf
    If levels < 1 Or first > avkImgLevels[img] - levels Or layers < 1 Or layer > avkImgLayers[img] - layers : avkCbFail(c, #ANVIL_VK_ERR_ARGS, "A range to clear exceeds the image.") : ProcedureReturn : EndIf
    For level = first To first + levels - 1
      w\targetLevel = level : avkLevelBlocks(img, level, @info, @w\size[0], @w\size[1], @n)
      w\to[2] = layer : w\size[2] = layers : If avkImgType[img] = #VK_IMAGE_TYPE_3D : w\to[2] = 0 : w\size[2] = n : EndIf
      If avkWorkAppend(c, @w) = 0 : ProcedureReturn : EndIf
    Next
  Next
EndProcedure

; ----------------------------------------------------------------------
;  RUNNING THEM: the driver's compute shader, compiled when first needed for
;  each kind of source and target and each texel size.
; ----------------------------------------------------------------------
XIncludeFile "Anvil/Graphics/Vulkan/vk_internal_shaders.pbi"
#ANVIL_VK_FROM_WORDS = 0 : #ANVIL_VK_FROM_IMAGE = 1 : #ANVIL_VK_FROM_VALUE = 2
Global Dim avkOwnProgram.AnvilVkComputeProgram[90]
Global Dim avkOwnCode.i[90]

Procedure.i avkOwnShader(n.i)
  Define job.AnvilVkBackendProgram, rc.i, k.i, shift.i = n % 5, Dim map.l[16], Dim data.l[4]
  If avkOwnCode[n] : ProcedureReturn #VK_SUCCESS : EndIf
  For k = 0 To 3 : map[k * 4] = k : map[k * 4 + 1] = k * 4 : map[k * 4 + 2] = 4 : map[k * 4 + 3] = 0 : Next
  data[0] = (n % 30) / 10 : data[1] = ((n % 30) / 5) & 1 : data[2] = shift : data[3] = n / 30
  job\stage = #SpvExecutionModelGLCompute : job\code = ?avkShader_transfer : job\codeBytes = #ANVIL_VK_TRANSFER_BYTES : job\entry = "main"
  job\specMap = @map[0] : job\specCount = 4 : job\specData = @data[0] : job\specBytes = 16
  job\rawWords = 1 : If shift > 2 : job\rawWords = 1 << (shift - 2) : EndIf
  rc = avkBackendProgramCompile(@job) : If rc <> #VK_SUCCESS : ProcedureReturn avkFault(rc, job\error) : EndIf
  rc = avkHeapBind() : If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  k = avkInternalAlloc(job\programBytes) : If k = 0 : ProcedureReturn #VK_ERROR_OUT_OF_DEVICE_MEMORY : EndIf
  avkCopyRecordedData(avkInternalBase(k), job\program, job\programBytes) : avkBackendProgramReady(avkInternalBase(k), job\programBytes)
  rc = avkProgramKeep(@avkOwnProgram[n], -1, @job, #VK_SHADER_STAGE_COMPUTE_BIT)
  If rc <> #VK_SUCCESS : avkInternalFree(k) : ProcedureReturn rc : EndIf
  avkOwnCode[n] = k
  ProcedureReturn #VK_SUCCESS
EndProcedure

; Which of them a copy needs: 30 for the part, 10 for the source, 5 for the target, texel size.
Procedure.i avkWorkProgram(*w.AnvilVkImageWork, *from.AnvilVkSurface, *into.AnvilVkSurface)
  Define n.i = *w\shift + 30 * *w\aspect
  If *w\mode = #ANVIL_VK_WORK_FILL : n = n + 10 * #ANVIL_VK_FROM_VALUE : ElseIf *w\source And *from\pitch = 0 : n = n + 10 * #ANVIL_VK_FROM_IMAGE : EndIf
  If *w\target And *into\pitch = 0 : n = n + 5 : EndIf
  ProcedureReturn n
EndProcedure
Procedure.i avkWorkCheck(d.i, op.i, *bytes)
  Define *w.AnvilVkImageWork = @avkWork[op], from.AnvilVkSurface, into.AnvilVkSurface, rc.i, n.i
  If *w\mode > #ANVIL_VK_WORK_FILL : ProcedureReturn avkPictureCheck(d, op, *bytes) : EndIf
  If (*w\source And avkSurfaceOf(*w\source, *w\sourceLevel, @from) = 0) Or (*w\target And avkSurfaceOf(*w\target, *w\targetLevel, @into) = 0) Or (*w\buffer And avkDescBufferLive(*w\buffer) = 0)
    ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "A recorded image copy names a buffer or image that is gone or not bound.")
  EndIf
  n = avkWorkProgram(*w, @from, @into) : rc = avkOwnShader(n) : If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  PokeI(*bytes, avkDispatchBytes(@avkOwnProgram[n]))
  ProcedureReturn #VK_SUCCESS
EndProcedure
Procedure avkWorkImageRefs(image.i, delta.i)
  Define s.i = avkImgSlot(image)
  If s : avkImgInFlight[s] = avkImgInFlight[s] + delta : If avkImgMemSlot[s] : avkMemInFlight[avkImgMemSlot[s]] = avkMemInFlight[avkImgMemSlot[s]] + delta : EndIf : EndIf
EndProcedure
Procedure avkWorkRefs(op.i, delta.i)
  Define *w.AnvilVkImageWork = @avkWork[op]
  avkWorkImageRefs(*w\source, delta) : avkWorkImageRefs(*w\target, delta) : avkBatchBufferRefs(*w\buffer, delta)
EndProcedure

; The level at *s as an image of whole numbers that begins with its layer first.
Procedure avkWorkBind(*b.AnvilVkOwnBinding, *s.AnvilVkSurface, first.i, count.i, shift.i)
  Define format.i
  Select shift
    Case 0 : format = #VK_FORMAT_R8_UINT
    Case 1 : format = #VK_FORMAT_R16_UINT
    Case 2 : format = #VK_FORMAT_R32_UINT
    Case 3 : format = #VK_FORMAT_R32G32_UINT
    Default : format = #VK_FORMAT_R32G32B32A32_UINT
  EndSelect
  *b\image\base = *s\base + first * *s\stride : *b\image\layerStride = *s\stride : *b\image\layers = count
  *b\image\width = *s\width : *b\image\height = *s\height : *b\image\format = format
  *b\image\tiling = #VK_IMAGE_TILING_OPTIMAL : *b\image\backendLayout = *s\layout
EndProcedure
; Rows as words: from byte at on, row and layer bytes apart. *line takes where the
; first texel is in the binding, which begins on 16 bytes.
Procedure avkWorkRows(*b.AnvilVkOwnBinding, at.i, row.i, layer.i, *w.AnvilVkImageWork, *line, shift.i)
  *b\base = at & ~15
  *b\bytes = (((*w\size[2] - 1) * layer + (*w\size[1] - 1) * row + (*w\size[0] << shift) + (at & 15)) + 3) & ~3
  PokeL(*line, at & 15) : PokeL(*line + 4, row) : PokeL(*line + 8, layer)
EndProcedure

Procedure.i avkFlightImageWork(d.i, op.i)
  Define *w.AnvilVkImageWork = @avkWork[op], from.AnvilVkSurface, into.AnvilVkSurface, k.i, n.i, row.i, shift.i = *w\shift
  Define Dim b.AnvilVkOwnBinding[5], Dim push.l[#ANVIL_VK_PUSH_WORDS], Dim groups.i[3]
  If *w\mode > #ANVIL_VK_WORK_FILL : ProcedureReturn avkFlightPicture(d, op) : EndIf
  If *w\source : avkSurfaceOf(*w\source, *w\sourceLevel, @from) : EndIf
  If *w\target : avkSurfaceOf(*w\target, *w\targetLevel, @into) : EndIf
  If *w\aspect = 2 : shift = 0 : EndIf                       ; a stencil's bytes
  n = avkWorkProgram(*w, @from, @into) : row = *w\line[1] << shift
  For k = 0 To 1 : push[k] = *w\to[k] : push[4 + k] = *w\from[k] : Next      ; the first layer is the binding's
  For k = 0 To 2 : push[8 + k] = *w\size[k] : Next
  For k = 0 To 3 : push[20 + k] = *w\value[k] : Next
  If *w\target = 0
    avkWorkRows(@b[3], AnvilVkBufferAddress(*w\buffer) + *w\line[0], row, row * *w\line[2], *w, @push[12], shift)
  ElseIf into\pitch
    avkWorkRows(@b[3], into\base + *w\to[2] * into\stride + *w\to[1] * into\pitch + (*w\to[0] << *w\shift), into\pitch, into\stride, *w, @push[12], shift)
  Else
    avkWorkBind(@b[0], @into, *w\to[2], *w\size[2], *w\shift) : avkCopyRecordedData(@b[4], @b[0], SizeOf(AnvilVkOwnBinding))
  EndIf
  If *w\source = 0
    If *w\buffer : avkWorkRows(@b[2], AnvilVkBufferAddress(*w\buffer) + *w\line[0], row, row * *w\line[2], *w, @push[16], shift) : EndIf
  ElseIf from\pitch
    avkWorkRows(@b[2], from\base + *w\from[2] * from\stride + *w\from[1] * from\pitch + (*w\from[0] << *w\shift), from\pitch, from\stride, *w, @push[16], shift)
  Else
    avkWorkBind(@b[1], @from, *w\from[2], *w\size[2], *w\shift)
  EndIf
  groups[0] = (*w\size[0] + 7) / 8 : groups[1] = (*w\size[1] + 7) / 8 : groups[2] = *w\size[2]
  ProcedureReturn avkLaunch(d, @avkOwnProgram[n], avkInternalBase(avkOwnCode[n]), 0, @b[0], @push[0], @groups[0])
EndProcedure
