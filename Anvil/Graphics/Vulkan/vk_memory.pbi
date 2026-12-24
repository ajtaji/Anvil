; ======================================================================
;  Vulkan device memory and images -- the portable resource engine
; ======================================================================
; SPDX-License-Identifier: MIT
;
; Target-neutral. Nothing here knows a V3D register, a packet, a tiling or
; a display. Every physical fact it needs - where the device heap is, what
; a row pitch has to be, what alignment an image needs - is asked of the
; backend seam declared in vk_foundation.pbi.
;
; Semantics are the Vulkan specification's:
;   https://docs.vulkan.org/spec/latest/chapters/memory.html
;   https://docs.vulkan.org/spec/latest/chapters/resources.html
; read for the allocation, requirements, binding and layout rules. No
; implementation source was consulted or translated.
;
; WHAT THIS SLICE IMPLEMENTS is one bounded family of image shapes:
;   VK_IMAGE_TYPE_2D, VK_FORMAT_B8G8R8A8_UNORM, VK_IMAGE_TILING_LINEAR,
;   one mip level, one array layer, VK_SAMPLE_COUNT_1_BIT,
;   VK_SHARING_MODE_EXCLUSIVE, usage within TRANSFER_SRC | TRANSFER_DST |
;   SAMPLED | COLOR_ATTACHMENT, with width and height limited by the backend
;   and row pitch derived by that same backend. The public image-format query enters
;   the same combination and limit owners used by creation.
; Everything else is refused with a real error code and a whole sentence.

XIncludeFile "Anvil/Graphics/Vulkan/vk_foundation.pbi"

; Each logical device has its own 4096 public handles. Driver scratch and
; shader allocations have separate slots and share the same physical heap.
#ANVIL_VK_DEVICE_MEMORY_LIMIT = 4096
#ANVIL_VK_PUBLIC_MEMORY_SLOTS = #ANVIL_VK_MAX_DEVICES * #ANVIL_VK_DEVICE_MEMORY_LIMIT
; Every pipeline's code, the driver's own shaders, query pools and tile memory.
#ANVIL_VK_DRIVER_MEMORY_SLOTS = 640
#ANVIL_VK_MAX_MEMORY = #ANVIL_VK_PUBLIC_MEMORY_SLOTS + #ANVIL_VK_DRIVER_MEMORY_SLOTS + #ANVIL_VK_SPRITE_RESOURCE_SLOTS + #ANVIL_VK_SPRITE_STAGING_SLOTS + #ANVIL_VK_RENDER_TARGET_SLOTS
; Images whose layouts are tracked, and above them the general ones of
; vk_image_general.pbi.
#ANVIL_VK_TRACKED_IMAGES = 8 + #ANVIL_VK_SPRITE_RESOURCE_SLOTS + #ANVIL_VK_RENDER_TARGET_SLOTS
#ANVIL_VK_MAX_IMAGES = #ANVIL_VK_TRACKED_IMAGES + 192

; BGRA8 is four bytes per texel. This is the one format this slice knows,
; and the constant exists so the arithmetic below names it rather than
; scattering a 4 that could be anything.
#ANVIL_VK_BGRA8_TEXEL_BYTES = 4

; Freeing an allocation detaches its buffers and images. A negative offset
; distinguishes a released binding from a resource that was never bound.
#ANVIL_VK_RELEASED_BINDING = -1
#ANVIL_VK_MAX_BUFFERS = 8
#ANVIL_VK_MAX_BUFFER_VIEWS = 32
#ANVIL_VK_MAX_TEXEL_BUFFER_ELEMENTS = 65536
; The texture unit takes the first texel's address in units of 64 bytes.
#ANVIL_VK_TEXEL_BUFFER_ALIGNMENT = 64

Structure AnvilVkBufferView
  generation.i
  device.i
  buffer.i
  format.i
  offset.i
  bytes.i
EndStructure
Global Dim avkBufferViews.AnvilVkBufferView[#ANVIL_VK_MAX_BUFFER_VIEWS + 1]

Global Dim avkBufLive.a[#ANVIL_VK_MAX_BUFFERS + 1]
Global Dim avkBufGen.i[#ANVIL_VK_MAX_BUFFERS + 1]
Global Dim avkBufDev.i[#ANVIL_VK_MAX_BUFFERS + 1]
Global Dim avkBufSize.i[#ANVIL_VK_MAX_BUFFERS + 1]
Global Dim avkBufUsage.i[#ANVIL_VK_MAX_BUFFERS + 1]
Global Dim avkBufMemSlot.i[#ANVIL_VK_MAX_BUFFERS + 1]
Global Dim avkBufMemOffset.i[#ANVIL_VK_MAX_BUFFERS + 1]
Global Dim avkBufBound.a[#ANVIL_VK_MAX_BUFFERS + 1]
Global Dim avkBufInFlight.i[#ANVIL_VK_MAX_BUFFERS + 1]

Global Dim avkMemLive.a[#ANVIL_VK_MAX_MEMORY + 1]
Global Dim avkMemGen.u[#ANVIL_VK_MAX_MEMORY + 1]
Global Dim avkMemDev.u[#ANVIL_VK_MAX_MEMORY + 1]
Global Dim avkMemType.u[#ANVIL_VK_MAX_MEMORY + 1]
Global Dim avkMemOffset.i[#ANVIL_VK_MAX_MEMORY + 1]
Global Dim avkMemSize.i[#ANVIL_VK_MAX_MEMORY + 1]
Global Dim avkMemBinds.l[#ANVIL_VK_MAX_MEMORY + 1]
Global Dim avkMemInFlight.l[#ANVIL_VK_MAX_MEMORY + 1]
Global Dim avkMemMapped.a[#ANVIL_VK_MAX_MEMORY + 1]
Global Dim avkMemMapOffset.i[#ANVIL_VK_MAX_MEMORY + 1]
Global Dim avkMemMapSize.i[#ANVIL_VK_MAX_MEMORY + 1]
; 1 for an allocation this implementation made for itself - a compiled
; pipeline's shaders and records. No handle names one; see INTERNAL
; ALLOCATIONS below.
Global Dim avkMemInternal.a[#ANVIL_VK_MAX_MEMORY + 1]

; Address-ordered live spans. Slot zero links the first and last spans.
Global Dim avkMemPrev.u[#ANVIL_VK_MAX_MEMORY + 1]
Global Dim avkMemNext.u[#ANVIL_VK_MAX_MEMORY + 1]
Global Dim avkMemNextPublic.i[#ANVIL_VK_MAX_DEVICES + 1]
Global avkHeapHasHoles.i

Global Dim avkImgLive.a[#ANVIL_VK_MAX_IMAGES + 1]
Global Dim avkImgGen.i[#ANVIL_VK_MAX_IMAGES + 1]
Global Dim avkImgDev.i[#ANVIL_VK_MAX_IMAGES + 1]
Global Dim avkImgSamples.i[#ANVIL_VK_MAX_IMAGES + 1]
Global Dim avkImgType.i[#ANVIL_VK_MAX_IMAGES + 1]
Global Dim avkImgW.i[#ANVIL_VK_MAX_IMAGES + 1]
Global Dim avkImgH.i[#ANVIL_VK_MAX_IMAGES + 1]
Global Dim avkImgD.i[#ANVIL_VK_MAX_IMAGES + 1]
Global Dim avkImgFlags.l[#ANVIL_VK_MAX_IMAGES + 1]
Global Dim avkImgFormat.i[#ANVIL_VK_MAX_IMAGES + 1]
Global Dim avkImgTiling.i[#ANVIL_VK_MAX_IMAGES + 1]
Global Dim avkImgUsage.i[#ANVIL_VK_MAX_IMAGES + 1]
Global Dim avkImgPitch.i[#ANVIL_VK_MAX_IMAGES + 1]
Global Dim avkImgSize.i[#ANVIL_VK_MAX_IMAGES + 1]
Global Dim avkImgAlign.i[#ANVIL_VK_MAX_IMAGES + 1]
Global Dim avkImgMemory.i[#ANVIL_VK_MAX_IMAGES + 1]
Global Dim avkImgMemSlot.i[#ANVIL_VK_MAX_IMAGES + 1]
Global Dim avkImgMemOffset.i[#ANVIL_VK_MAX_IMAGES + 1]
Global Dim avkImgBound.a[#ANVIL_VK_MAX_IMAGES + 1]
#ANVIL_VK_MAX_COLOR_LAYERS = 256
Global Dim avkImgLayers.i[#ANVIL_VK_MAX_IMAGES + 1]
Global Dim avkImgLayerBytes.i[#ANVIL_VK_MAX_IMAGES + 1]
Global Dim avkImgLayerStride.i[#ANVIL_VK_MAX_IMAGES + 1]
Global Dim avkImgLevels.a[#ANVIL_VK_MAX_IMAGES + 1]
Global Dim avkImgMipPlan.AnvilVkBackendImagePlan[(#ANVIL_VK_MAX_IMAGES + 1) * #ANVIL_VK_MAX_MIP_LEVELS]
#ANVIL_VK_SUBRESOURCE_COUNT = (#ANVIL_VK_TRACKED_IMAGES + 1) * #ANVIL_VK_MAX_COLOR_LAYERS * #ANVIL_VK_MAX_MIP_LEVELS
Global Dim avkImgLayout.l[#ANVIL_VK_SUBRESOURCE_COUNT]
Global Dim avkImgOwnerQf.i[#ANVIL_VK_MAX_IMAGES + 1]
Global Dim avkImgInFlight.i[#ANVIL_VK_MAX_IMAGES + 1]
Global Dim avkImgBackendLayout.i[#ANVIL_VK_MAX_IMAGES + 1]
Global Dim avkImgPaddedW.i[#ANVIL_VK_MAX_IMAGES + 1]
Global Dim avkImgPaddedH.i[#ANVIL_VK_MAX_IMAGES + 1]

Global avkHeapReady.i = 0
Global avkHeapBase.i = 0
Global avkHeapBytes.i = 0

Procedure.i avkMemSlot(h.i)
  Define s.i
  s = avkTokenShape(h, #ANVIL_VK_TYPE_DEVICE_MEMORY, #ANVIL_VK_MAX_MEMORY)
  If s = 0 Or avkMemLive[s] = 0 Or avkMemGen[s] <> avkTokenGen(h) : ProcedureReturn 0 : EndIf
  ; An internal allocation has no handle, so a token that reaches one is
  ; a forgery or a slot reused after a pipeline took it. Either way it is
  ; not this caller's memory and it is refused here rather than in every
  ; entry point that takes a VkDeviceMemory.
  If avkMemInternal[s] <> 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure

Procedure.i avkImgSlot(h.i)
  Define s.i
  s = avkTokenShape(h, #ANVIL_VK_TYPE_IMAGE, #ANVIL_VK_MAX_IMAGES)
  If s = 0 Or avkImgLive[s] = 0 Or avkImgGen[s] <> avkTokenGen(h) : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure

; ----------------------------------------------------------------------
;  THE DEVICE HEAP.
;
;  One heap, taken whole from the backend, suballocated here. The search
;  is first fit over the LIVE allocations rather than a bump pointer, so
;  a freed allocation is reusable immediately and in any order - which is
;  the property "resource reuse" actually means, and a bump allocator
;  does not have it.
; ----------------------------------------------------------------------
Procedure.i avkHeapBind()
  If avkHeapReady <> 0 : ProcedureReturn #VK_SUCCESS : EndIf
  avkHeapBase = avkBackendHeapBase()
  avkHeapBytes = avkBackendHeapBytes()
  If avkHeapBase <= 0 Or avkHeapBytes <= 0
    avkHeapBase = 0
    avkHeapBytes = 0
    ProcedureReturn #VK_ERROR_INITIALIZATION_FAILED
  EndIf
  avkHeapReady = 1
  ProcedureReturn #VK_SUCCESS
EndProcedure

; First fit in address order. While the heap is packed, start at its tail.
; Moving the cursor past an occupied span never requires a second scan.
Procedure.i avkHeapAlloc(slot.i, bytes.i, align.i)
  Protected before.i, after.i, off.i, pad.i
  If bytes <= 0 Or align <= 0 : ProcedureReturn -1 : EndIf
  If avkHeapHasHoles = 0 : before = avkMemPrev[0] : EndIf
  Repeat
    If before <> 0 : off = avkMemOffset[before] + avkMemSize[before] : EndIf
    pad = (align - off % align) % align
    If pad > avkHeapBytes - off : ProcedureReturn -1 : EndIf
    off = off + pad
    If bytes > avkHeapBytes - off : ProcedureReturn -1 : EndIf
    after = avkMemNext[before]
    If after = 0 : Break : EndIf
    If bytes <= avkMemOffset[after] - off : Break : EndIf
    before = after
  ForEver
  avkMemPrev[slot] = before : avkMemNext[slot] = after
  avkMemNext[before] = slot : avkMemPrev[after] = slot
  ProcedureReturn off
EndProcedure

Procedure avkHeapRelease(slot.i)
  Protected before.i = avkMemPrev[slot], after.i = avkMemNext[slot]
  Protected owner.i = avkMemDev[slot]
  If avkMemOffset[slot]>=0
    avkMemNext[before] = after : avkMemPrev[after] = before
    If after <> 0 : avkHeapHasHoles = 1 : EndIf
    If avkMemNext[0] = 0 : avkHeapHasHoles = 0 : EndIf
  EndIf
  If owner > 0 And slot < avkMemNextPublic[owner] : avkMemNextPublic[owner] = slot : EndIf
  avkMemLive[slot] = 0
EndProcedure

; ----------------------------------------------------------------------
;  MEMORY TYPES.
;
;  The backend enumerates them; this layer checks indices, host visibility
;  for mapping, and the memoryTypeBits an image asks for. A backend may
;  expose device-local-only types beside its host-visible ones.
; ----------------------------------------------------------------------
Procedure.i AnvilVkMemoryTypeCount()
  ProcedureReturn avkBackendMemoryTypeCount()
EndProcedure

Procedure.i AnvilVkMemoryTypeFlags(index.i)
  If index < 0 Or index >= avkBackendMemoryTypeCount() : ProcedureReturn 0 : EndIf
  ProcedureReturn avkBackendMemoryTypeFlags(index)
EndProcedure

Procedure.i avkResourceMemoryTypeBits(imageUsage.i)
  Define i.i, bits.i
  For i=0 To avkBackendMemoryTypeCount()-1
    If (imageUsage & #VK_IMAGE_USAGE_TRANSIENT_ATTACHMENT_BIT) Or (avkBackendMemoryTypeFlags(i) & #VK_MEMORY_PROPERTY_LAZILY_ALLOCATED_BIT)=0
      bits=bits | (1<<i)
    EndIf
  Next
  ProcedureReturn bits
EndProcedure

Procedure.i AnvilVkMemoryAllocate(device.i, size.i, typeIndex.i, *out)
  Define d.i
  Define s.i
  Define off.i
  Define last.i
  Define rc.i
  If *out = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*out, #VK_NULL_HANDLE)
  d = avkDevSlot(device)
  If d = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If size <= 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkAllocateMemory was asked for an allocation of zero or negative bytes (Anvil code -20001, invalid argument); VkMemoryAllocateInfo.allocationSize must be greater than zero, so check the size the caller computed from vkGetImageMemoryRequirements.")
  EndIf
  If typeIndex < 0 Or typeIndex >= avkBackendMemoryTypeCount()
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkAllocateMemory was given a memory type index this device does not have (Anvil code -20001, invalid argument); call vkGetPhysicalDeviceMemoryProperties and choose an index below memoryTypeCount before allocating.")
  EndIf
  rc = avkHeapBind()
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  last = d * #ANVIL_VK_DEVICE_MEMORY_LIMIT
  s = avkMemNextPublic[d]
  If s = 0 : s = last - #ANVIL_VK_DEVICE_MEMORY_LIMIT + 1 : EndIf
  While s <= last And avkMemLive[s] <> 0 : s = s + 1 : Wend
  If s > last : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  ; A lazy object owns a handle and a size. Its first image bind commits the span.
  off=-1
  If size>avkHeapBytes : ProcedureReturn #VK_ERROR_OUT_OF_DEVICE_MEMORY : EndIf
  If (avkBackendMemoryTypeFlags(typeIndex) & #VK_MEMORY_PROPERTY_LAZILY_ALLOCATED_BIT)=0
    off = avkHeapAlloc(s, size, avkBackendImageAlignment())
    If off < 0 : ProcedureReturn #VK_ERROR_OUT_OF_DEVICE_MEMORY : EndIf
  EndIf
  avkMemNextPublic[d] = s + 1
  avkMemGen[s] = avkNextGen(avkMemGen[s])
  avkMemLive[s] = 1
  avkMemDev[s] = d
  avkMemType[s] = typeIndex
  avkMemOffset[s] = off
  avkMemSize[s] = size
  avkMemBinds[s] = 0
  avkMemInFlight[s] = 0
  avkMemMapped[s] = 0
  avkMemMapOffset[s] = 0
  avkMemMapSize[s] = 0
  avkMemInternal[s] = 0
  PokeI(*out, avkToken(#ANVIL_VK_TYPE_DEVICE_MEMORY, s, avkMemGen[s]))
  ProcedureReturn #VK_SUCCESS
EndProcedure

; ----------------------------------------------------------------------
;  INTERNAL ALLOCATIONS.
;
;  A pipeline's compiled shaders, its shader record and its uniform
;  blocks have to live in memory the GPU can reach, which on this device
;  is the same heap the application allocates from. They are NOT a
;  VkDeviceMemory: no handle names one, vkFreeMemory cannot reach one and
;  vkGetPhysicalDeviceMemoryProperties does not hide one - the heap size
;  it reports is the whole window, and an internal allocation is simply
;  part of it that is in use, the way a driver's own objects always are.
;
;  They take ordinary slots in the same table so that avkHeapAlloc's
;  overlap search sees them. That is the whole reason they are here and
;  not in a table of their own: two allocators over one heap is a bug
;  waiting for the day the two ranges meet.
; ----------------------------------------------------------------------
; Returns a memory slot, or 0. The caller has already called avkHeapBind.
Procedure.i avkInternalAlloc(bytes.i)
  Define s.i
  Define off.i
  If bytes <= 0 : ProcedureReturn 0 : EndIf
  If avkHeapReady = 0 : ProcedureReturn 0 : EndIf
  s = #ANVIL_VK_PUBLIC_MEMORY_SLOTS + 1
  While s <= #ANVIL_VK_MAX_MEMORY And avkMemLive[s] <> 0 : s = s + 1 : Wend
  If s > #ANVIL_VK_MAX_MEMORY : ProcedureReturn 0 : EndIf
  off = avkHeapAlloc(s, bytes, avkBackendImageAlignment())
  If off < 0 : ProcedureReturn 0 : EndIf
  avkMemGen[s] = avkNextGen(avkMemGen[s])
  avkMemLive[s] = 1
  avkMemDev[s] = 0
  avkMemType[s] = 0
  avkMemOffset[s] = off
  avkMemSize[s] = bytes
  avkMemBinds[s] = 0
  avkMemInFlight[s] = 0
  avkMemMapped[s] = 0
  avkMemMapOffset[s] = 0
  avkMemMapSize[s] = 0
  avkMemInternal[s] = 1
  ProcedureReturn s
EndProcedure

Procedure avkInternalFree(s.i)
  If s < 1 Or s > #ANVIL_VK_MAX_MEMORY
    ProcedureReturn
  EndIf
  If avkMemInternal[s] = 0
    ProcedureReturn
  EndIf
  avkHeapRelease(s)
  avkMemMapped[s] = 0
  avkMemInternal[s] = 0
EndProcedure

Procedure.i avkInternalBase(s.i)
  If s < 1 Or s > #ANVIL_VK_MAX_MEMORY : ProcedureReturn 0 : EndIf
  If avkMemInternal[s] = 0 Or avkHeapReady = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkHeapBase + avkMemOffset[s]
EndProcedure

; The ARM address of an allocation's first byte. This remains an internal
; Anvil diagnostic answer; applications use vkMapMemory so host visibility,
; range and one-active-mapping rules are checked.
Procedure.i AnvilVkMemoryAddress(memory.i)
  Define s.i
  s = avkMemSlot(memory)
  If s = 0 : ProcedureReturn 0 : EndIf
  If avkHeapReady = 0 Or avkMemOffset[s]<0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkHeapBase + avkMemOffset[s]
EndProcedure

Procedure.i AnvilVkMemorySize(memory.i)
  Define s.i
  s = avkMemSlot(memory)
  If s = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkMemSize[s]
EndProcedure

; Some depth units render D32_SFLOAT. Their images are rows of binary32.
; Elsewhere D32_SFLOAT is a transfer and sampling format in R32F storage.
Procedure.i avkD32Attachment()
  ProcedureReturn Bool(avkBackendMoreCaps() & #ANVIL_VK_MORE_D32_ATTACHMENT)
EndProcedure

Procedure.i avkDepthAttachmentFormat(format.i)
  If format=#VK_FORMAT_D32_SFLOAT : ProcedureReturn avkD32Attachment() : EndIf
  ProcedureReturn Bool(format=#VK_FORMAT_D16_UNORM)
EndProcedure

; PACK32 stores R in bits 0..7 and A in bits 24..31. On Anvil's
; little-endian targets it uses the same image storage and operations as RGBA8.
; Keep the original VkFormat on the image for view and render pass matching.
Procedure.i avkImageStorageFormat(format.i)
  If format = #VK_FORMAT_A8B8G8R8_UNORM_PACK32 : ProcedureReturn #VK_FORMAT_R8G8B8A8_UNORM : EndIf
  If format = #VK_FORMAT_A8B8G8R8_SRGB_PACK32 : ProcedureReturn #VK_FORMAT_R8G8B8A8_SRGB : EndIf
  ; This depth format shares the UIF and TMU representation of R32F.
  If format = #VK_FORMAT_D32_SFLOAT And avkD32Attachment()=0 : ProcedureReturn #VK_FORMAT_R32_SFLOAT : EndIf
  ProcedureReturn format
EndProcedure

; Convert binary32 to an unsigned 5-bit exponent with five or six fraction
; bits. Round once, including subnormals and the carry into the exponent.
Procedure.i avkPackSmallUfloat(bits.i,fractionBits.i)
  If bits & $80000000 : ProcedureReturn 0 : EndIf
  Define exponent.i=(bits>>23) & 255
  Define fraction.i=bits & $7FFFFF
  If exponent=255 And fraction
    ProcedureReturn (31<<fractionBits) | (1<<(fractionBits-1))
  EndIf
  If exponent>=143 : ProcedureReturn 31<<fractionBits : EndIf
  Define shift.i=23-fractionBits, encodedExponent.i
  If exponent<113
    shift=shift+113-exponent
  Else
    encodedExponent=exponent-113
  EndIf
  If shift>24 : ProcedureReturn 0 : EndIf
  Define significand.i=$800000 | fraction
  Define rounded.i=(significand+(1<<(shift-1))-1+((significand>>shift) & 1))>>shift
  ProcedureReturn (encodedExponent<<fractionBits)+rounded
EndProcedure

Procedure.i avkRgb9e5Clamp(bits.i)
  If (bits & $80000000) Or bits>$7F800000 : ProcedureReturn 0 : EndIf
  If bits>$477F8000 : ProcedureReturn $477F8000 : EndIf ; 65408
  ProcedureReturn bits
EndProcedure

; RGB9E5 represents each mantissa times 2^(exponent - 24).
Procedure.i avkRgb9e5Mantissa(bits.i,exponent.i)
  Define shift.i=126+exponent-(bits>>23)
  If shift>24 : ProcedureReturn 0 : EndIf
  ProcedureReturn (($800000 | (bits & $7FFFFF))+(1<<(shift-1)))>>shift
EndProcedure

Procedure.i avkPackUfloatColor(format.i,*color)
  Define red.i=avkU32(*color), green.i=avkU32(*color+4), blue.i=avkU32(*color+8)
  If format=#VK_FORMAT_B10G11R11_UFLOAT_PACK32
    ProcedureReturn avkPackSmallUfloat(red,6) | (avkPackSmallUfloat(green,6)<<11) | (avkPackSmallUfloat(blue,5)<<22)
  EndIf
  red=avkRgb9e5Clamp(red) : green=avkRgb9e5Clamp(green) : blue=avkRgb9e5Clamp(blue)
  Define largest.i=red
  If green>largest : largest=green : EndIf
  If blue>largest : largest=blue : EndIf
  Define exponent.i=(largest>>23)-111
  If exponent<0 : exponent=0 : EndIf
  If avkRgb9e5Mantissa(largest,exponent)=512 : exponent=exponent+1 : EndIf
  ProcedureReturn (exponent<<27) | (avkRgb9e5Mantissa(blue,exponent)<<18) | (avkRgb9e5Mantissa(green,exponent)<<9) | avkRgb9e5Mantissa(red,exponent)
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

Procedure.i avkImageAspect(format.i)
  If format=#VK_FORMAT_D24_UNORM_S8_UINT : ProcedureReturn #VK_IMAGE_ASPECT_DEPTH_BIT | #VK_IMAGE_ASPECT_STENCIL_BIT : EndIf
  If format=#VK_FORMAT_D16_UNORM Or format=#VK_FORMAT_X8_D24_UNORM_PACK32 Or format=#VK_FORMAT_D32_SFLOAT : ProcedureReturn #VK_IMAGE_ASPECT_DEPTH_BIT : EndIf
  ProcedureReturn #VK_IMAGE_ASPECT_COLOR_BIT
EndProcedure

Procedure.i avkImageTexelBytes(format.i)
  Define bytes.i=avkTiledColorTexelBytes(format)
  If bytes : ProcedureReturn bytes : EndIf
  If format = #VK_FORMAT_D16_UNORM : ProcedureReturn 2 : EndIf
  ProcedureReturn #ANVIL_VK_BGRA8_TEXEL_BYTES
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

; The layouts an image may be read in. The texture unit sees no difference.
Procedure.i avkSampledImageLayout(format.i,layout.i)
  If layout=#VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL Or layout=#VK_IMAGE_LAYOUT_GENERAL : ProcedureReturn 1 : EndIf
  ProcedureReturn Bool(layout=#VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL And (avkImageAspect(format) & #VK_IMAGE_ASPECT_DEPTH_BIT)<>0)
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

; Largest byte extent named by the same scalar geometry and row-pitch owners
; used by image creation.  It is a resource limit, not a promise that this much
; memory is currently free in the application's selected heap window.
Procedure.i AnvilVkImageMaxResourceSize()
  Define limit.i
  Define pitch.i
  limit = avkBackendMaxImageDimension2D()
  If limit < 1 : ProcedureReturn 0 : EndIf
  pitch = avkBackendRowPitchFor(limit)
  If pitch < (limit * #ANVIL_VK_BGRA8_TEXEL_BYTES) : ProcedureReturn 0 : EndIf
  ProcedureReturn pitch * limit
EndProcedure

; Map one range of one HOST_VISIBLE allocation. The backend heap is already
; present in the host address space, so mapping allocates no shadow storage:
; it validates the Vulkan range and returns the identity-mapped address.
Procedure.i AnvilVkMemoryMap(device.i, memory.i, offset.i, size.i, flags.i, *out)
  Define d.i
  Define s.i
  Define bytes.i
  If *out = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*out, 0)
  d = avkDevSlot(device)
  If d = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "vkMapMemory was given a VkDevice handle that is not live (Anvil code -20002, stale or foreign device); no host pointer was returned.")
  EndIf
  s = avkMemSlot(memory)
  If s = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "vkMapMemory was given a VkDeviceMemory handle that is not live (Anvil code -20002, stale or foreign memory); allocate a new memory object before mapping it.")
  EndIf
  If avkMemDev[s] <> d
    ProcedureReturn avkFault(#ANVIL_VK_ERR_OWNER, "vkMapMemory was called through a device that does not own this allocation (Anvil code -20003, wrong parent); call vkMapMemory through the same VkDevice that allocated it.")
  EndIf
  If flags <> 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkMapMemory was given non-zero VkMemoryMapFlags (Anvil code -20001, invalid flags); core Vulkan 1.0 defines no map flag bits, so pass zero.")
  EndIf
  If (avkBackendMemoryTypeFlags(avkMemType[s]) & #VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT) = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkMapMemory was given memory whose type is not HOST_VISIBLE (Anvil code -20001, unmappable memory type); choose a memory type carrying VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT before allocation.")
  EndIf
  If avkMemMapped[s] <> 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkMapMemory was called on an allocation that is already host mapped (Anvil code -20004, duplicate mapping); call vkUnmapMemory before mapping it again.")
  EndIf
  If offset < 0 Or offset >= avkMemSize[s]
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkMapMemory was given an offset outside the allocation (Anvil code -20001, invalid map offset); offset must be less than the allocation size.")
  EndIf
  If size = #VK_WHOLE_SIZE
    bytes = avkMemSize[s] - offset
  Else
    If size <= 0 Or size > (avkMemSize[s] - offset)
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkMapMemory was given a zero, negative or out-of-range size (Anvil code -20001, invalid map size); use VK_WHOLE_SIZE or a positive size no greater than allocationSize minus offset.")
    EndIf
    bytes = size
  EndIf
  If avkHeapReady = 0
    ProcedureReturn avkFault(#VK_ERROR_MEMORY_MAP_FAILED, "vkMapMemory found that the device heap is no longer available (VkResult -5, VK_ERROR_MEMORY_MAP_FAILED); recreate the device before trying to map this allocation.")
  EndIf
  avkMemMapped[s] = 1
  avkMemMapOffset[s] = offset
  avkMemMapSize[s] = bytes
  PokeI(*out, avkHeapBase + avkMemOffset[s] + offset)
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure AnvilVkMemoryUnmap(device.i, memory.i)
  Define d.i
  Define s.i
  d = avkDevSlot(device)
  s = avkMemSlot(memory)
  If d = 0 Or s = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkUnmapMemory was given a device or memory handle that is not live (Anvil code -20002, stale or foreign handle); no mapping state was changed.")
    ProcedureReturn
  EndIf
  If avkMemDev[s] <> d
    avkFault(#ANVIL_VK_ERR_OWNER, "vkUnmapMemory was called through a device that does not own this allocation (Anvil code -20003, wrong parent); call vkUnmapMemory through the same VkDevice that allocated it.")
    ProcedureReturn
  EndIf
  If avkMemMapped[s] = 0
    avkFault(#ANVIL_VK_ERR_STATE, "vkUnmapMemory was called on an allocation that is not host mapped (Anvil code -20004, no active mapping); call vkMapMemory successfully before calling vkUnmapMemory exactly once.")
    ProcedureReturn
  EndIf
  avkMemMapped[s] = 0
  avkMemMapOffset[s] = 0
  avkMemMapSize[s] = 0
EndProcedure

; vkFreeMemory returns void, so a refusal cannot be a return value. It is
; recorded as a fault and the allocation is LEFT ALONE - the one thing
; that must never happen is releasing memory an image still points at.
Procedure AnvilVkMemoryFree(device.i, memory.i)
  Define d.i
  Define s.i
  d = avkDevSlot(device)
  s = avkMemSlot(memory)
  If s = 0
    If memory <> #VK_NULL_HANDLE
      avkFault(#ANVIL_VK_ERR_HANDLE, "vkFreeMemory was given a VkDeviceMemory handle that is not live on this device (Anvil code -20002, stale or foreign handle); the allocation was left untouched. A handle that has already been freed does not come back, so check for a double free.")
    EndIf
    ProcedureReturn
  EndIf
  If d = 0 Or avkMemDev[s] <> d
    avkFault(#ANVIL_VK_ERR_OWNER, "vkFreeMemory was called with a device that does not own this allocation (Anvil code -20003, wrong parent); the allocation was left untouched. Free memory through the same VkDevice that vkAllocateMemory returned it from.")
    ProcedureReturn
  EndIf
  If avkMemInFlight[s] <> 0
    avkFault(#ANVIL_VK_ERR_STATE, "vkFreeMemory was called while a submitted command buffer still reads or writes this allocation (Anvil code -20004, resource in use); the allocation was left untouched. Wait on the submission's fence with vkWaitForFences, or call vkDeviceWaitIdle, before freeing.")
    ProcedureReturn
  EndIf
  avkMemMapped[s] = 0 : avkMemMapOffset[s] = 0 : avkMemMapSize[s] = 0
  If avkMemBinds[s] <> 0
    Define resource.i
    For resource = 1 To #ANVIL_VK_MAX_BUFFERS
      If avkBufLive[resource] And avkBufBound[resource] And avkBufMemSlot[resource] = s
        avkBufBound[resource] = 0 : avkBufMemSlot[resource] = 0
        avkBufMemOffset[resource] = #ANVIL_VK_RELEASED_BINDING
      EndIf
    Next
    For resource = 1 To #ANVIL_VK_MAX_IMAGES
      If avkImgLive[resource] And avkImgBound[resource] And avkImgMemSlot[resource] = s
        avkImgBound[resource] = 0 : avkImgMemSlot[resource] = 0
        avkImgMemOffset[resource] = #ANVIL_VK_RELEASED_BINDING
        avkImgMemory[resource] = #VK_NULL_HANDLE
      EndIf
    Next
    avkMemBinds[s] = 0
  EndIf
  avkHeapRelease(s)
EndProcedure

; ----------------------------------------------------------------------
;  IMAGES.
; ----------------------------------------------------------------------
Procedure.i avkSubresourceIndex(s.i,layer.i,level.i)
  ProcedureReturn (level * #ANVIL_VK_MAX_COLOR_LAYERS + layer) * (#ANVIL_VK_TRACKED_IMAGES + 1) + s
EndProcedure

Procedure.i avkMipIndex(s.i,level.i)
  ProcedureReturn s * #ANVIL_VK_MAX_MIP_LEVELS + level
EndProcedure

Procedure.i avkMipDimension(extent.i,level.i)
  extent=extent >> level
  If extent<1 : ProcedureReturn 1 : EndIf
  ProcedureReturn extent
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
  While s <= #ANVIL_VK_TRACKED_IMAGES And avkImgLive[s] <> 0 : s = s + 1 : Wend
  If s > #ANVIL_VK_TRACKED_IMAGES : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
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

Procedure.i AnvilVkImageSize(image.i)
  Define s.i
  s = avkImgSlot(image)
  If s = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkImgSize[s]
EndProcedure

Procedure.i AnvilVkImageAlignment(image.i)
  Define s.i
  s = avkImgSlot(image)
  If s = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkImgAlign[s]
EndProcedure

Procedure.i AnvilVkImageRowPitch(image.i)
  Define s.i
  s = avkImgSlot(image)
  If s = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkImgPitch[s]
EndProcedure

Procedure.i AnvilVkImageLayout(image.i)
  Define s.i
  s = avkImgSlot(image)
  If s = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  ProcedureReturn avkImgLayout[s]
EndProcedure

Procedure.i AnvilVkImageQueueFamily(image.i)
  Define s.i
  s = avkImgSlot(image)
  If s = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  ProcedureReturn avkImgOwnerQf[s]
EndProcedure

; The ARM address of the image's first texel, or 0 while it is unbound.
Procedure.i AnvilVkImageAddress(image.i)
  Define s.i
  s = avkImgSlot(image)
  If s = 0 Or avkImgBound[s] = 0 : ProcedureReturn 0 : EndIf
  If avkHeapReady = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkHeapBase + avkMemOffset[avkImgMemSlot[s]] + avkImgMemOffset[s]
EndProcedure

Procedure.i AnvilVkImageBindMemory(device.i, image.i, memory.i, memoryOffset.i)
  Define d.i
  Define s.i
  Define m.i
  d = avkDevSlot(device)
  s = avkImgSlot(image)
  m = avkMemSlot(memory)
  If d = 0 Or s = 0 Or m = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkImgDev[s] <> d Or avkMemDev[m] <> d
    ProcedureReturn avkFault(#ANVIL_VK_ERR_OWNER, "vkBindImageMemory was given an image and an allocation that do not both belong to the VkDevice it was called on (Anvil code -20003, wrong parent); bind an image to memory allocated from the same device.")
  EndIf
  If avkImgBound[s] <> 0 Or avkImgMemOffset[s] = #ANVIL_VK_RELEASED_BINDING
    ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkBindImageMemory was called on an image that is already bound (Anvil code -20004, already bound); a non-sparse image may be bound exactly once, and rebinding is not a way to move it. Create a second image if a second allocation is wanted.")
  EndIf
  If (avkImgAlign[s] < 1) Or ((memoryOffset % avkImgAlign[s]) <> 0)
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkBindImageMemory was given a memoryOffset that is not a multiple of the alignment vkGetImageMemoryRequirements reported (Anvil code -20001, misaligned bind); round the offset up to VkMemoryRequirements.alignment before binding.")
  EndIf
  If memoryOffset < 0 Or memoryOffset > avkMemSize[m]
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkBindImageMemory was given a memoryOffset outside the allocation (Anvil code -20001, offset out of range); the offset must be inside the VkDeviceMemory it names.")
  EndIf
  ; Written as a difference so an offset plus size that wraps cannot pass.
  If (avkMemSize[m] - memoryOffset) < avkImgSize[s]
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkBindImageMemory was asked to place an image past the end of its allocation (Anvil code -20001, allocation too small); VkMemoryRequirements.size bytes must fit between memoryOffset and the end of the VkDeviceMemory.")
  EndIf
  If (avkResourceMemoryTypeBits(avkImgUsage[s]) & (1 << avkMemType[m])) = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkBindImageMemory was given memory of a type this image cannot use (Anvil code -20001, incompatible memory type); the allowed indices are the set bits of VkMemoryRequirements.memoryTypeBits.")
  EndIf
  If avkMemOffset[m]<0
    Define off.i=avkHeapAlloc(m,avkMemSize[m],avkBackendImageAlignment())
    If off<0 : ProcedureReturn #VK_ERROR_OUT_OF_DEVICE_MEMORY : EndIf
    avkMemOffset[m]=off
  EndIf
  avkImgMemory[s] = memory
  avkImgMemSlot[s] = m
  avkImgMemOffset[s] = memoryOffset
  avkImgBound[s] = 1
  avkMemBinds[m] = avkMemBinds[m] + 1
  ; Nobody but the GPU touches such an image from here on. What the processor still
  ; holds of its memory goes out now, and never again.
  If s > #ANVIL_VK_TRACKED_IMAGES And avkImgTiling[s] = #VK_IMAGE_TILING_OPTIMAL : avkBackendProgramReady(AnvilVkImageAddress(image), avkImgSize[s]) : EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

; vkDestroyImage returns void; a refusal is recorded and the image stays.
Procedure.i avkImageSubresourceAddress(image.i,layer.i,level.i)
  Define base.i=AnvilVkImageAddress(image), img.i=avkImgSlot(image)
  If base=0 : ProcedureReturn 0 : EndIf
  ProcedureReturn base+layer*avkImgLayerStride[img]+avkImgMipPlan[avkMipIndex(img,level)]\offset
EndProcedure

Procedure AnvilVkImageDestroy(device.i, image.i)
  Define d.i
  Define s.i
  d = avkDevSlot(device)
  s = avkImgSlot(image)
  If s = 0
    If image <> #VK_NULL_HANDLE
      avkFault(#ANVIL_VK_ERR_HANDLE, "vkDestroyImage was given a VkImage handle that is not live on this device (Anvil code -20002, stale or foreign handle); nothing was destroyed. An image handle does not come back after it is destroyed, so check for a double destroy.")
    EndIf
    ProcedureReturn
  EndIf
  If d = 0 Or avkImgDev[s] <> d
    avkFault(#ANVIL_VK_ERR_OWNER, "vkDestroyImage was called with a device that does not own this image (Anvil code -20003, wrong parent); nothing was destroyed. Destroy an image through the VkDevice that created it.")
    ProcedureReturn
  EndIf
  If avkImgInFlight[s] <> 0
    avkFault(#ANVIL_VK_ERR_STATE, "vkDestroyImage was called while a submitted command buffer still references this image (Anvil code -20004, resource in use); nothing was destroyed. Wait on the submission's fence with vkWaitForFences, or call vkDeviceWaitIdle, before destroying it.")
    ProcedureReturn
  EndIf
  If avkImgBound[s] <> 0
    avkMemBinds[avkImgMemSlot[s]] = avkMemBinds[avkImgMemSlot[s]] - 1
  EndIf
  avkImgLive[s] = 0
  avkImgBound[s] = 0
EndProcedure
