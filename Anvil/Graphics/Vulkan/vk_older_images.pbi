; Images of the older path (vk_sizes.pbi).
; SPDX-License-Identifier: MIT

CompilerIf #ANVIL_VK_GENERAL = 0

; The native target uses its image plan's real byte range. Other formats
; retain their backend's existing draw and clear validation.
Procedure.i avkTargetSupported(base.i,bytes.i,w.i,h.i,pitch.i,format.i,draw.i)
  If avkTiledColorTarget(format) Or avkRasterColor(format)
    Define plan.AnvilVkBackendImagePlan
    Define heapBase.i=avkBackendHeapBase(),heapBytes.i=avkBackendHeapBytes()
    If avkColorAttachmentFormat(format)=0 Or AnvilVkBackendCanDraw()=0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
    If base<heapBase Or heapBase<=0 Or bytes<1 Or bytes>heapBytes Or base-heapBase>heapBytes-bytes : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
    If w<1 Or h<1 Or pitch<>w*avkImageTexelBytes(format) : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
    If avkBackendImagePlan(w,h,format,#VK_IMAGE_TILING_OPTIMAL,#VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT,@plan)<>#VK_SUCCESS Or bytes<plan\bytes Or plan\alignment<1
      ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT
    EndIf
    If base%plan\alignment : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
    ProcedureReturn #VK_SUCCESS
  EndIf
  If draw : ProcedureReturn avkBackendDrawSupported(base,bytes,w,h,pitch) : EndIf
  ProcedureReturn avkBackendClearSupported(base,bytes,w,h,pitch)
EndProcedure

Procedure.i avkDepthAttachmentFormat(format.i)
  If format=#VK_FORMAT_D32_SFLOAT : ProcedureReturn avkD32Attachment() : EndIf
  ProcedureReturn Bool(format=#VK_FORMAT_D16_UNORM)
EndProcedure

; One owner for the creation combination shared by vkCreateImage and
; vkGetPhysicalDeviceImageFormatProperties.  The public create path keeps its
; more specific diagnostic sentences, then must still pass this closed answer;
; the query cannot drift into advertising a combination creation refuses.
Procedure.i avkNativeTiledSamplingAvailable()
  CompilerIf #PMF_CHIP = 2711
    Define required.i=#ANVIL_VK_CAP_GPU | #ANVIL_VK_CAP_IMAGE_BLIT
    If (avkBackendCaps() & required)=required
      ProcedureReturn Bool(avkBackendSampledMaxDimension2D(#VK_IMAGE_TILING_OPTIMAL)>0)
    EndIf
  CompilerEndIf
  ProcedureReturn 0
EndProcedure

Procedure.i avkImageBlitFeatures(format.i)
  Define caps.i=avkBackendCaps()
  If (caps & #ANVIL_VK_CAP_IMAGE_BLIT)=0 : ProcedureReturn 0 : EndIf
  If avkTiledTransferBytes(format) And avkNativeTiledSamplingAvailable()
    Define features.i=#VK_FORMAT_FEATURE_BLIT_SRC_BIT
    If avkUnfilteredFormat(format)=0 : features=features | #VK_FORMAT_FEATURE_SAMPLED_IMAGE_FILTER_LINEAR_BIT : EndIf
    If avkTiledBlitDestination(format) : features=features | #VK_FORMAT_FEATURE_BLIT_DST_BIT : EndIf
    ProcedureReturn features
  EndIf
  Select avkImageStorageFormat(format)
    Case #VK_FORMAT_R8G8B8A8_UNORM, #VK_FORMAT_B8G8R8A8_UNORM
      ProcedureReturn #VK_FORMAT_FEATURE_BLIT_SRC_BIT | #VK_FORMAT_FEATURE_BLIT_DST_BIT | #VK_FORMAT_FEATURE_SAMPLED_IMAGE_FILTER_LINEAR_BIT
    Case #VK_FORMAT_R32_SFLOAT
      If caps & #ANVIL_VK_CAP_BLIT_R32_SFLOAT : ProcedureReturn #VK_FORMAT_FEATURE_BLIT_SRC_BIT | #VK_FORMAT_FEATURE_BLIT_DST_BIT : EndIf
    CompilerIf Defined(PMF_CHIP,#PB_Constant)
      CompilerIf #PMF_CHIP = 2711
        Case #VK_FORMAT_E5B9G9R9_UFLOAT_PACK32, #VK_FORMAT_B10G11R11_UFLOAT_PACK32
          ProcedureReturn #VK_FORMAT_FEATURE_BLIT_SRC_BIT | #VK_FORMAT_FEATURE_SAMPLED_IMAGE_FILTER_LINEAR_BIT
        Case #VK_FORMAT_D16_UNORM
          If caps & #ANVIL_VK_CAP_D16_TRANSFER : ProcedureReturn #VK_FORMAT_FEATURE_BLIT_SRC_BIT | #VK_FORMAT_FEATURE_BLIT_DST_BIT : EndIf
        Case #VK_FORMAT_X8_D24_UNORM_PACK32, #VK_FORMAT_D24_UNORM_S8_UINT
          If caps & #ANVIL_VK_CAP_PACKED_DEPTH_TRANSFER : ProcedureReturn #VK_FORMAT_FEATURE_BLIT_SRC_BIT | #VK_FORMAT_FEATURE_BLIT_DST_BIT : EndIf
      CompilerEndIf
    CompilerEndIf
  EndSelect
  ProcedureReturn 0
EndProcedure

; All four RGBA8 integer formats store R in the least significant byte.
Procedure.i avkPackRgba8Integer(*color)
  ProcedureReturn (avkU32(*color) & 255) | ((avkU32(*color+4) & 255)<<8) | ((avkU32(*color+8) & 255)<<16) | ((avkU32(*color+12) & 255)<<24)
EndProcedure

; A single row needs no two-dimensional swizzle. Raster storage also lets
; the linear transfer engine honor texel-aligned staging-buffer offsets.
Procedure.i avkImagePlanTiling(imageType.i,tiling.i)
  If imageType=#VK_IMAGE_TYPE_1D And (avkBackendCaps() & #ANVIL_VK_CAP_LINEAR_TRANSFER)
    ProcedureReturn #VK_IMAGE_TILING_LINEAR
  EndIf
  ProcedureReturn tiling
EndProcedure

; Depth attachments use raster storage. D32_SFLOAT uses the R32F layout
; where it is not an attachment format.
Procedure.i avkRasterDepthStorage(format.i)
  If format=#VK_FORMAT_D32_SFLOAT : ProcedureReturn avkD32Attachment() : EndIf
  ProcedureReturn Bool(avkImageAspect(format) & #VK_IMAGE_ASPECT_DEPTH_BIT)
EndProcedure

; Rows in either tiling: depth attachments, raster color formats, and all
; images of a backend without tiled storage.
Procedure.i avkRasterStorage(format.i)
  If avkBackendMoreCaps() & #ANVIL_VK_MORE_RASTER_IMAGES : ProcedureReturn 1 : EndIf
  ProcedureReturn Bool(avkRasterDepthStorage(format) Or avkRasterColor(format))
EndProcedure

Procedure.i avkImageStorageTiling(img.i)
  If avkRasterStorage(avkImgFormat[img]) : ProcedureReturn #VK_IMAGE_TILING_LINEAR : EndIf
  ProcedureReturn avkImagePlanTiling(avkImgType[img],avkImgTiling[img])
EndProcedure

Procedure.i avkD16Sampled(format.i,tiling.i)
  Define plan.AnvilVkBackendImagePlan
  CompilerIf #PMF_CHIP = 2711
    If format=#VK_FORMAT_D16_UNORM And tiling=#VK_IMAGE_TILING_OPTIMAL And (avkBackendCaps() & #ANVIL_VK_CAP_D16_TRANSFER)
      ProcedureReturn Bool(avkBackendImagePlan(1,1,format,tiling,#VK_IMAGE_USAGE_SAMPLED_BIT,@plan)=#VK_SUCCESS)
    EndIf
  CompilerEndIf
  ProcedureReturn 0
EndProcedure

Procedure.i avkImageCopyAlignment(img.i)
  If avkRasterColor(avkImgFormat[img]) : ProcedureReturn avkImageTexelBytes(avkImgFormat[img]) : EndIf
  ; Linear transfer rows use the buffer-copy engine. TFU input alignment applies only to tiled uploads.
  If avkImageStorageTiling(img)=#VK_IMAGE_TILING_LINEAR And (avkBackendCaps() & #ANVIL_VK_CAP_LINEAR_TRANSFER) : ProcedureReturn 4 : EndIf
  If avkImgFormat[img] = #VK_FORMAT_D16_UNORM : ProcedureReturn 4 : EndIf
  ProcedureReturn avkBackendImageCopySourceAlignment()
EndProcedure

Procedure.i avkImageFormatAvailable(format.i)
  If avkRgba8Integer(format) : ProcedureReturn Bool(avkBackendCaps() & #ANVIL_VK_CAP_RGBA8_INTEGER_TRANSFER) : EndIf
  If avkPackedDepthFormat(format) : ProcedureReturn Bool(avkBackendCaps() & #ANVIL_VK_CAP_PACKED_DEPTH_ATTACHMENT) : EndIf
  If format = #VK_FORMAT_D16_UNORM : ProcedureReturn Bool(avkBackendCaps() & #ANVIL_VK_CAP_D16_TRANSFER) : EndIf
  If format=#VK_FORMAT_D32_SFLOAT And avkD32Attachment() : ProcedureReturn 1 : EndIf
  If avkRasterColor(format) : ProcedureReturn 1 : EndIf
  If avkR32Integer(format) : ProcedureReturn Bool(avkBackendCaps() & #ANVIL_VK_CAP_R32_INTEGER_TARGET) : EndIf
  If format=#VK_FORMAT_B8G8R8A8_UNORM : ProcedureReturn 1 : EndIf
  ProcedureReturn Bool(avkImageBlitFeatures(format)<>0)
EndProcedure

Procedure.i avkColorAttachmentFormat(format.i)
  If avkRasterColor(format) : ProcedureReturn 1 : EndIf
  If format=#VK_FORMAT_B4G4R4A4_UNORM_PACK16 Or format=#VK_FORMAT_A1R5G5B5_UNORM_PACK16 Or avkColorSrgb(format) Or avkRedFirstTarget(format) Or avkFloat32Target(format)
    ProcedureReturn Bool(avkNativeTiledSamplingAvailable() And (avkBackendCaps() & #ANVIL_VK_CAP_OPTIMAL_COLOR_ATTACHMENT))
  EndIf
  If avkRgba8Integer(format) : ProcedureReturn Bool(avkBackendCaps() & #ANVIL_VK_CAP_RGBA8_INTEGER_TARGET) : EndIf
  If avkR32Integer(format) : ProcedureReturn avkImageFormatAvailable(format) : EndIf
  If format = #VK_FORMAT_B8G8R8A8_UNORM : ProcedureReturn 1 : EndIf
  ProcedureReturn Bool(avkImageStorageFormat(format) = #VK_FORMAT_R8G8B8A8_UNORM And (avkBackendCaps() & #ANVIL_VK_CAP_RGBA_COLOR_ATTACHMENT) <> 0)
EndProcedure

Procedure.i avkTiledImageUsage(format.i)
  Define usage.i=#VK_IMAGE_USAGE_SAMPLED_BIT | #VK_IMAGE_USAGE_TRANSFER_SRC_BIT | #VK_IMAGE_USAGE_TRANSFER_DST_BIT
  If avkColorAttachmentFormat(format) : usage=usage | #VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT : EndIf
  ProcedureReturn usage
EndProcedure

; Rendering uses the logical extent. GPU addressing for an optimal image
; also needs the memory format and padded height from its storage plan.
Procedure.i avkTargetPitch(img.i)
  If avkImagePlanTiling(avkImgType[img],avkImgTiling[img]) = #VK_IMAGE_TILING_OPTIMAL : ProcedureReturn avkImgW[img] * avkImageTexelBytes(avkImgFormat[img]) : EndIf
  ProcedureReturn avkImgPitch[img]
EndProcedure

Procedure avkTargetLayout(img.i, *target.AnvilVkBackendTargetLayout)
  *target\samples = 0
  If avkImgSamples[img]>#VK_SAMPLE_COUNT_1_BIT : *target\samples=avkImgSamples[img] : EndIf
  *target\depth = 0 : *target\nativeFormat = 0 : *target\clearHigh = 0
  If avkIntegerColorClass(avkImgFormat[img]) Or avkTiledColorTarget(avkImgFormat[img]) Or avkRasterColor(avkImgFormat[img]) Or avkFloat32Target(avkImgFormat[img]) : *target\nativeFormat = avkImgFormat[img] : EndIf
  *target\memoryFormat = avkImgBackendLayout[img]
  *target\paddedHeight = avkImgPaddedH[img]
  Define storageFormat.i=avkImageStorageFormat(avkImgFormat[img])
  *target\swapRedBlue = Bool(storageFormat=#VK_FORMAT_R8G8B8A8_UNORM Or storageFormat=#VK_FORMAT_R8G8B8A8_SRGB)
EndProcedure

Procedure.i AnvilVkImageFormatSupport(format.i, imageType.i, tiling.i, usage.i, flags.i)
  If flags <> 0 : ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED : EndIf
  If imageType = #VK_IMAGE_TYPE_1D
    If (usage & (~(#VK_IMAGE_USAGE_TRANSFER_SRC_BIT | #VK_IMAGE_USAGE_TRANSFER_DST_BIT | #VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT))) Or usage = 0
      ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED
    EndIf
    If format <> #VK_FORMAT_R8G8B8A8_UNORM And format <> #VK_FORMAT_B8G8R8A8_UNORM
      ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED
    EndIf
  ElseIf imageType <> #VK_IMAGE_TYPE_2D
    ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED
  EndIf
  If avkImageFormatAvailable(format)=0 : ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED : EndIf
  If avkTiledTransferBytes(format)
    Define allowed.i=avkTiledImageUsage(format)
    If allowed & #VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT : allowed=allowed | #VK_IMAGE_USAGE_TRANSIENT_ATTACHMENT_BIT : EndIf
    If imageType<>#VK_IMAGE_TYPE_2D Or tiling<>#VK_IMAGE_TILING_OPTIMAL Or usage=0 Or (usage & (~allowed))
      ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED
    EndIf
  EndIf
  If avkPackedUfloat(format) And tiling<>#VK_IMAGE_TILING_OPTIMAL : ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED : EndIf
  If usage & #VK_IMAGE_USAGE_TRANSIENT_ATTACHMENT_BIT
    usage=usage & (~#VK_IMAGE_USAGE_TRANSIENT_ATTACHMENT_BIT)
    If usage=0 Or (usage & (~(#VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | #VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT))) : ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED : EndIf
  EndIf
  If avkPackedDepthFormat(format)
    If avkPackedDepthUsage(tiling,usage)=0 : ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED : EndIf
    ProcedureReturn #VK_SUCCESS
  EndIf
  If (usage & #VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT) And avkDepthAttachmentFormat(format)=0 : ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED : EndIf
  If usage & #VK_IMAGE_USAGE_SAMPLED_BIT
    If (format=#VK_FORMAT_D16_UNORM And avkD16Sampled(format,tiling)=0) Or (format=#VK_FORMAT_D32_SFLOAT And (tiling<>#VK_IMAGE_TILING_OPTIMAL Or avkD32Attachment())) Or avkR32Integer(format) Or avkRgba8Integer(format)
      ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED
    EndIf
  EndIf
  If avkColorAttachmentFormat(format)=0 And (usage & #VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT) : ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED : EndIf
  If usage = 0 : ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED : EndIf
  If (usage & (~(#VK_IMAGE_USAGE_TRANSFER_SRC_BIT | #VK_IMAGE_USAGE_TRANSFER_DST_BIT | #VK_IMAGE_USAGE_SAMPLED_BIT | #VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | #VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT))) <> 0
    ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED
  EndIf
  If tiling = #VK_IMAGE_TILING_LINEAR
    If (usage & #VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT) <> 0 And AnvilVkBackendCanDraw() = 0
      ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED
    EndIf
  ElseIf tiling = #VK_IMAGE_TILING_OPTIMAL
    If (usage & #VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT) <> 0
      If AnvilVkBackendCanDraw() = 0 Or (avkBackendCaps() & #ANVIL_VK_CAP_OPTIMAL_COLOR_ATTACHMENT) = 0
        ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED
      EndIf
    EndIf
  Else
    ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED
  EndIf
  If (usage & #VK_IMAGE_USAGE_SAMPLED_BIT) <> 0 And avkBackendSampledMaxDimension2D(tiling) < 1
    ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED
  EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkImageExtentLimit(tiling.i,usage.i)
  Define limit.i=avkBackendMaxImageDimension2D()
  If usage & #VK_IMAGE_USAGE_SAMPLED_BIT
    Define sampledLimit.i=avkBackendSampledMaxDimension2D(tiling)
    ; Sampled images can use the texture engine's extent. Images used as
    ; attachments must also fit the backend's render target.
    If (usage & (#VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | #VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT))=0 Or sampledLimit<limit
      limit=sampledLimit
    EndIf
  EndIf
  ProcedureReturn limit
EndProcedure

Procedure.i avkMipLevelCount(width.i,height.i)
  Define extent.i=width, count.i=0
  If height>extent : extent=height : EndIf
  While extent>0
    count=count+1 : extent=extent >> 1
  Wend
  ProcedureReturn count
EndProcedure

Procedure.i avkMipImageUsage(type.i,tiling.i,usage.i)
  If type<>#VK_IMAGE_TYPE_2D Or tiling<>#VK_IMAGE_TILING_OPTIMAL : ProcedureReturn 0 : EndIf
  ProcedureReturn Bool(usage And (usage & (~(#VK_IMAGE_USAGE_SAMPLED_BIT | #VK_IMAGE_USAGE_TRANSFER_SRC_BIT | #VK_IMAGE_USAGE_TRANSFER_DST_BIT)))=0)
EndProcedure

Procedure.i avkNativeSamplerLod()
  Define Dim levels.AnvilVkBackendImagePlan[2]
  levels[0]\mipLevels=2 : levels[0]\offset=0
  If avkBackendImagePlan(2,2,#VK_FORMAT_R8G8B8A8_UNORM,#VK_IMAGE_TILING_OPTIMAL,#VK_IMAGE_USAGE_SAMPLED_BIT | #ANVIL_VK_IMAGE_PLAN_MIP_CHAIN,@levels[0])<>#VK_SUCCESS
    ProcedureReturn 0
  EndIf
  ProcedureReturn Bool(levels[0]\offset>0)
EndProcedure

Procedure.i avkImageLayerLimit(format.i,usage.i)
  If avkTiledTransferBytes(format) And (avkBackendCaps() & #ANVIL_VK_CAP_COLOR_ARRAY) : ProcedureReturn #ANVIL_VK_MAX_COLOR_LAYERS : EndIf
  If (avkBackendCaps() & #ANVIL_VK_CAP_COLOR_ARRAY)=0 Or (usage & (~(#VK_IMAGE_USAGE_TRANSFER_SRC_BIT | #VK_IMAGE_USAGE_TRANSFER_DST_BIT | #VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | #VK_IMAGE_USAGE_TRANSIENT_ATTACHMENT_BIT)))
    ProcedureReturn 1
  EndIf
  format=avkImageStorageFormat(format)
  If format=#VK_FORMAT_R8G8B8A8_UNORM Or format=#VK_FORMAT_B8G8R8A8_UNORM : ProcedureReturn #ANVIL_VK_MAX_COLOR_LAYERS : EndIf
  ProcedureReturn 1
EndProcedure

Procedure.i avkImageSampleCounts(format.i,tiling.i,usage.i)
  If tiling=#VK_IMAGE_TILING_OPTIMAL And usage & #VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT
    If (usage & (~(#VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT | #VK_IMAGE_USAGE_TRANSIENT_ATTACHMENT_BIT | #VK_IMAGE_USAGE_TRANSFER_SRC_BIT | #VK_IMAGE_USAGE_TRANSFER_DST_BIT)))=0 And (avkBackendCaps() & #ANVIL_VK_CAP_DEPTH_ATTACHMENT_4X)
      If format=#VK_FORMAT_D16_UNORM Or avkPackedDepthFormat(format) : ProcedureReturn #VK_SAMPLE_COUNT_1_BIT | #VK_SAMPLE_COUNT_4_BIT : EndIf
    EndIf
  EndIf
  If tiling=#VK_IMAGE_TILING_OPTIMAL And usage And (usage & (~(#VK_IMAGE_USAGE_TRANSFER_SRC_BIT | #VK_IMAGE_USAGE_TRANSFER_DST_BIT | #VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | #VK_IMAGE_USAGE_TRANSIENT_ATTACHMENT_BIT)))=0
    If avkBackendCaps() & #ANVIL_VK_CAP_COLOR_RESOLVE_4X
      ; Whatever a pass can draw into, it can draw into with four samples.
      If avkColorAttachmentFormat(format) : ProcedureReturn #VK_SAMPLE_COUNT_1_BIT | #VK_SAMPLE_COUNT_4_BIT : EndIf
    EndIf
  EndIf
  ProcedureReturn #VK_SAMPLE_COUNT_1_BIT
EndProcedure

Procedure.i avkCreateImageSamples(device.i, width.i, height.i, format.i, tiling.i, usage.i, initialLayout.i, *out, samples.i,layers.i,imageType.i,mips.i)
  Define d.i
  Define s.i
  Define Dim levelPlan.AnvilVkBackendImagePlan[#ANVIL_VK_MAX_MIP_LEVELS]
  Define *plan.AnvilVkBackendImagePlan=@levelPlan[0]
  Define rc.i
  If *out = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*out, #VK_NULL_HANDLE)
  d = avkDevSlot(device)
  If d = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkEtc2BlockBytes(format) And avkDevEtc2[d]=#VK_FALSE
    ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT,"ETC2 and EAC images require the textureCompressionETC2 device feature.")
  EndIf
  If avkImageFormatAvailable(format)=0
    avkFault(#VK_ERROR_FORMAT_NOT_SUPPORTED,"The active backend does not implement this image format.")
    ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED
  EndIf
  If tiling <> #VK_IMAGE_TILING_LINEAR And tiling <> #VK_IMAGE_TILING_OPTIMAL
    avkFault(#VK_ERROR_FORMAT_NOT_SUPPORTED, "vkCreateImage was asked for an image tiling this implementation does not support (VkResult -11, VK_ERROR_FORMAT_NOT_SUPPORTED); use VK_IMAGE_TILING_LINEAR or the backend's queryable VK_IMAGE_TILING_OPTIMAL subset.")
    ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED
  EndIf
  Define limit.i=avkImageExtentLimit(tiling,usage)
  If width < 1 Or height < 1 Or width > limit Or height > limit
    avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateImage was given an extent outside this backend's supported 2D range (Anvil code -20001, invalid argument); query the exact format, tiling, usage and flags with vkGetPhysicalDeviceImageFormatProperties before choosing width and height.")
    ProcedureReturn #ANVIL_VK_ERR_ARGS
  EndIf
  If (usage & (~(#VK_IMAGE_USAGE_TRANSFER_SRC_BIT | #VK_IMAGE_USAGE_TRANSFER_DST_BIT | #VK_IMAGE_USAGE_SAMPLED_BIT | #VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | #VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT | #VK_IMAGE_USAGE_TRANSIENT_ATTACHMENT_BIT))) <> 0 Or usage = 0
    avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateImage was asked for an image usage Anvil does not implement (Anvil code -20005, unsupported usage); use VK_IMAGE_USAGE_TRANSFER_SRC_BIT, VK_IMAGE_USAGE_TRANSFER_DST_BIT, VK_IMAGE_USAGE_SAMPLED_BIT or VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT. Storage-image and input-attachment usages are not implemented.")
    ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED
  EndIf
  If (usage & #VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT) <> 0 And AnvilVkBackendCanDraw() = 0
    avkFault(#VK_ERROR_FORMAT_NOT_SUPPORTED, "vkCreateImage was asked for a colour attachment on a backend that has no graphics draw capability (VkResult -11, VK_ERROR_FORMAT_NOT_SUPPORTED); vkGetPhysicalDeviceFormatProperties reports no COLOR_ATTACHMENT feature on this backend, so use transfer usage only or select a graphics-capable physical device.")
    ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED
  EndIf
  rc = AnvilVkImageFormatSupport(format, imageType, tiling, usage, 0)
  If rc <> #VK_SUCCESS
    ProcedureReturn avkFault(#VK_ERROR_FORMAT_NOT_SUPPORTED, "vkCreateImage reached a format combination its physical-device image-format query refuses (VkResult -11, VK_ERROR_FORMAT_NOT_SUPPORTED); this is an internal validation mismatch and no image was created.")
  EndIf
  If initialLayout <> #VK_IMAGE_LAYOUT_UNDEFINED And initialLayout <> #VK_IMAGE_LAYOUT_PREINITIALIZED
    avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateImage was given an initialLayout that the specification does not permit (Anvil code -20001, invalid argument); VkImageCreateInfo.initialLayout must be VK_IMAGE_LAYOUT_UNDEFINED or VK_IMAGE_LAYOUT_PREINITIALIZED.")
    ProcedureReturn #ANVIL_VK_ERR_ARGS
  EndIf
  If layers<1 Or layers>avkImageLayerLimit(format,usage) : ProcedureReturn avkFault(#VK_ERROR_FORMAT_NOT_SUPPORTED,"Unsupported image array layer count for this format and usage.") : EndIf
  Define stride.i,layer.i
  Define planUsage.i=usage & (~#VK_IMAGE_USAGE_TRANSIENT_ATTACHMENT_BIT)
  If samples<>#VK_SAMPLE_COUNT_1_BIT
    If imageType <> #VK_IMAGE_TYPE_2D Or samples<>#VK_SAMPLE_COUNT_4_BIT Or (avkImageSampleCounts(format,tiling,usage) & samples)=0
      ProcedureReturn avkFault(#VK_ERROR_FORMAT_NOT_SUPPORTED,"The requested sample count is unavailable for this format, tiling and usage.")
    EndIf
    planUsage=planUsage | #ANVIL_VK_IMAGE_PLAN_4_SAMPLES
  EndIf
  Define storageTiling.i=avkImagePlanTiling(imageType,tiling)
  If mips<1 Or mips>#ANVIL_VK_MAX_MIP_LEVELS Or mips>avkMipLevelCount(width,height)
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS,"The mip count exceeds the complete chain for the image extent.")
  EndIf
  If mips>1
    If samples<>#VK_SAMPLE_COUNT_1_BIT Or avkMipImageUsage(imageType,tiling,usage)=0
      ProcedureReturn avkFault(#VK_ERROR_FORMAT_NOT_SUPPORTED,"This image usage combination does not support a mip chain.")
    EndIf
    planUsage=planUsage | #ANVIL_VK_IMAGE_PLAN_MIP_CHAIN
  EndIf
  *plan\mipLevels=mips : *plan\offset=0
  rc = avkBackendImagePlan(width,height,avkImageStorageFormat(format),storageTiling,planUsage,*plan)
  If mips>1 And *plan\offset=0 : ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED : EndIf
  If rc <> #VK_SUCCESS Or *plan\bytes < 1 Or *plan\alignment < 1
    ProcedureReturn avkFault(#VK_ERROR_FORMAT_NOT_SUPPORTED, "vkCreateImage could not obtain a complete physical layout plan for this format, tiling, usage and extent (VkResult -11, VK_ERROR_FORMAT_NOT_SUPPORTED); no image was created. The backend must own the byte size and alignment before the allocation can be queried.")
  EndIf
  If (storageTiling = #VK_IMAGE_TILING_LINEAR Or avkRasterStorage(format)) And *plan\rowPitch < (width * avkImageTexelBytes(format))
    ProcedureReturn avkFault(#VK_ERROR_INITIALIZATION_FAILED, "the graphics backend answered vkCreateImage with a row pitch narrower than one row of the image (VkResult -3, VK_ERROR_INITIALIZATION_FAILED); no image was created. This is a backend layout defect.")
  EndIf
  If storageTiling = #VK_IMAGE_TILING_OPTIMAL And avkRasterStorage(format)=0 And *plan\rowPitch <> 0
    ProcedureReturn avkFault(#VK_ERROR_INITIALIZATION_FAILED, "the graphics backend exposed a linear row pitch for an optimal-tiled image (VkResult -3, VK_ERROR_INITIALIZATION_FAILED); no image was created. Optimal image bytes have no public linear row layout.")
  EndIf
  Define level.i,chainBytes.i=*plan\bytes+*plan\offset
  stride=((chainBytes+*plan\alignment-1) / *plan\alignment) * *plan\alignment
  Define imageBytes.i=(layers-1)*stride+chainBytes
  If (layers>1 Or mips>1) And imageBytes>avkBackendHeapBytes() : ProcedureReturn avkFault(#VK_ERROR_OUT_OF_DEVICE_MEMORY,"The complete image exceeds the backend memory heap.") : EndIf
  s = 1
  While s <= #ANVIL_VK_MAX_IMAGES And avkImgLive[s] <> 0 : s = s + 1 : Wend
  If s > #ANVIL_VK_MAX_IMAGES : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  avkImgGen[s] = avkNextGen(avkImgGen[s])
  avkImgLive[s] = 1
  avkImgDev[s] = d
  avkImgSamples[s] = samples
  avkImgW[s] = width
  avkImgH[s] = height : avkImgD[s] = 1 : avkImgFlags[s] = 0
  avkImgFormat[s] = format
  avkImgTiling[s] = tiling
  avkImgUsage[s] = usage
  avkImgPitch[s] = *plan\rowPitch
  avkImgLayerBytes[s]=*plan\bytes
  avkImgLayerStride[s]=stride
  avkImgType[s]=imageType
  avkImgLayers[s]=layers
  avkImgSize[s]=imageBytes
  avkImgAlign[s] = *plan\alignment
  avkImgBackendLayout[s] = *plan\backendLayout
  avkImgPaddedW[s] = *plan\paddedWidth
  avkImgPaddedH[s] = *plan\paddedHeight
  avkImgMemory[s] = #VK_NULL_HANDLE
  avkImgMemSlot[s] = 0
  avkImgMemOffset[s] = 0
  avkImgBound[s] = 0
  avkImgLevels[s]=mips
  For level=0 To mips-1
    Define *saved.AnvilVkBackendImagePlan=@avkImgMipPlan[avkMipIndex(s,level)]
    *saved\bytes=levelPlan[level]\bytes : *saved\alignment=levelPlan[level]\alignment : *saved\rowPitch=levelPlan[level]\rowPitch
    *saved\backendLayout=levelPlan[level]\backendLayout : *saved\paddedWidth=levelPlan[level]\paddedWidth : *saved\paddedHeight=levelPlan[level]\paddedHeight
    *saved\offset=levelPlan[level]\offset
    For layer=0 To layers-1
      avkImgLayout[avkSubresourceIndex(s,layer,level)]=initialLayout
    Next
  Next
  avkImgOwnerQf[s] = #ANVIL_VK_QUEUE_FAMILY
  avkImgInFlight[s] = 0
  PokeI(*out, avkToken(#ANVIL_VK_TYPE_IMAGE, s, avkImgGen[s]))
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i AnvilVkImageCreate(device.i, width.i, height.i, format.i, tiling.i, usage.i, initialLayout.i, *out)
  ProcedureReturn avkCreateImageSamples(device,width,height,format,tiling,usage,initialLayout,*out,#VK_SAMPLE_COUNT_1_BIT,1,#VK_IMAGE_TYPE_2D,1)
EndProcedure

CompilerEndIf
