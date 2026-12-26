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

; Each logical device may have 4096 public handles, out of one table. Driver scratch
; and shader allocations have separate slots and share the same physical heap.
#ANVIL_VK_DEVICE_MEMORY_LIMIT = 4096
#ANVIL_VK_PUBLIC_MEMORY_SLOTS = #ANVIL_VK_FULL_DEVICES * #ANVIL_VK_DEVICE_MEMORY_LIMIT
#ANVIL_VK_MAX_MEMORY = #ANVIL_VK_PUBLIC_MEMORY_SLOTS + #ANVIL_VK_DRIVER_MEMORY_SLOTS + #ANVIL_VK_SPRITE_RESOURCE_SLOTS + #ANVIL_VK_SPRITE_STAGING_SLOTS + #ANVIL_VK_RENDER_TARGET_SLOTS
CompilerIf #ANVIL_VK_GENERAL = 1
  #ANVIL_VK_MAX_IMAGES = #ANVIL_VK_GENERAL_IMAGES
CompilerElse
  #ANVIL_VK_MAX_IMAGES = 8 + #ANVIL_VK_SPRITE_RESOURCE_SLOTS + #ANVIL_VK_RENDER_TARGET_SLOTS
CompilerEndIf

; BGRA8 is four bytes per texel. This is the one format this slice knows,
; and the constant exists so the arithmetic below names it rather than
; scattering a 4 that could be anything.
#ANVIL_VK_BGRA8_TEXEL_BYTES = 4

; Freeing an allocation detaches its buffers and images. A negative offset
; distinguishes a released binding from a resource that was never bound.
#ANVIL_VK_RELEASED_BINDING = -1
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
Global Dim avkMemCount.i[#ANVIL_VK_MAX_DEVICES + 1]     ; how many a device has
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
CompilerIf #ANVIL_VK_GENERAL = 0
  ; The older path follows the layout of every layer and level.
  #ANVIL_VK_SUBRESOURCE_COUNT = (#ANVIL_VK_MAX_IMAGES + 1) * #ANVIL_VK_MAX_COLOR_LAYERS * #ANVIL_VK_MAX_MIP_LEVELS
  Global Dim avkImgLayout.l[#ANVIL_VK_SUBRESOURCE_COUNT]
CompilerEndIf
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
  If owner > 0 And avkMemLive[slot] : avkMemCount[owner] = avkMemCount[owner] - 1 : EndIf
  avkMemLive[slot] = 0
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
  If avkMemCount[d] >= #ANVIL_VK_DEVICE_MEMORY_LIMIT : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  s = avkPlace(15, @avkMemLive[0], 1, #ANVIL_VK_PUBLIC_MEMORY_SLOTS)
  If s > #ANVIL_VK_PUBLIC_MEMORY_SLOTS : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  ; A lazy object owns a handle and a size. Its first image bind commits the span.
  off=-1
  If size>avkHeapBytes : ProcedureReturn #VK_ERROR_OUT_OF_DEVICE_MEMORY : EndIf
  If (avkBackendMemoryTypeFlags(typeIndex) & #VK_MEMORY_PROPERTY_LAZILY_ALLOCATED_BIT)=0
    off = avkHeapAlloc(s, size, avkBackendImageAlignment())
    If off < 0 : ProcedureReturn #VK_ERROR_OUT_OF_DEVICE_MEMORY : EndIf
  EndIf
  avkMemCount[d] = avkMemCount[d] + 1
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
  s = #ANVIL_VK_PUBLIC_MEMORY_SLOTS + avkPlace(13, @avkMemLive[#ANVIL_VK_PUBLIC_MEMORY_SLOTS], 1, #ANVIL_VK_MAX_MEMORY - #ANVIL_VK_PUBLIC_MEMORY_SLOTS)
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

; The layouts an image may be read in: two for every image, one more since Vulkan 1.3, and those in which depth, stencil
; or both can only be read, for images that have them. The texture unit sees no difference.
Procedure.i avkSampledImageLayout(format.i,layout.i)
  Select layout
    Case #VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL, #VK_IMAGE_LAYOUT_GENERAL, #VK_IMAGE_LAYOUT_READ_ONLY_OPTIMAL
      ProcedureReturn 1
    Case #VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL, #VK_IMAGE_LAYOUT_DEPTH_READ_ONLY_STENCIL_ATTACHMENT_OPTIMAL, #VK_IMAGE_LAYOUT_DEPTH_ATTACHMENT_STENCIL_READ_ONLY_OPTIMAL, #VK_IMAGE_LAYOUT_DEPTH_READ_ONLY_OPTIMAL, #VK_IMAGE_LAYOUT_STENCIL_READ_ONLY_OPTIMAL
      ProcedureReturn Bool((avkImageAspect(format) & (#VK_IMAGE_ASPECT_DEPTH_BIT | #VK_IMAGE_ASPECT_STENCIL_BIT))<>0)
  EndSelect
  ProcedureReturn 0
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
        avkMemBinds[s] = avkMemBinds[s] - 1 : If avkMemBinds[s] < 1 : Break : EndIf
      EndIf
    Next
    For resource = 1 To #ANVIL_VK_MAX_IMAGES
      If avkMemBinds[s] < 1 : Break : EndIf
      If avkImgLive[resource] And avkImgBound[resource] And avkImgMemSlot[resource] = s
        avkImgBound[resource] = 0 : avkImgMemSlot[resource] = 0
        avkImgMemOffset[resource] = #ANVIL_VK_RELEASED_BINDING
        avkImgMemory[resource] = #VK_NULL_HANDLE
        avkMemBinds[s] = avkMemBinds[s] - 1
      EndIf
    Next
    avkMemBinds[s] = 0
  EndIf
  avkHeapRelease(s)
EndProcedure

; ----------------------------------------------------------------------
;  IMAGES.
; ----------------------------------------------------------------------

CompilerIf #ANVIL_VK_GENERAL = 0
  Procedure.i avkSubresourceIndex(s.i,layer.i,level.i)
    ProcedureReturn (level * #ANVIL_VK_MAX_COLOR_LAYERS + layer) * (#ANVIL_VK_MAX_IMAGES + 1) + s
  EndProcedure
CompilerEndIf

Procedure.i avkMipIndex(s.i,level.i)
  ProcedureReturn s * #ANVIL_VK_MAX_MIP_LEVELS + level
EndProcedure

Procedure.i avkMipDimension(extent.i,level.i)
  extent=extent >> level
  If extent<1 : ProcedureReturn 1 : EndIf
  ProcedureReturn extent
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
  CompilerIf #ANVIL_VK_GENERAL = 1
    ProcedureReturn #VK_IMAGE_LAYOUT_GENERAL                  ; nobody follows layouts here: every one is the same to the chip
  CompilerElse
    ProcedureReturn avkImgLayout[s]
  CompilerEndIf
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
  CompilerIf #ANVIL_VK_GENERAL = 1
    ; Nobody but the GPU touches such an image from here on. What the processor still
    ; holds of its memory goes out now, and never again.
    If avkImgTiling[s] = #VK_IMAGE_TILING_OPTIMAL : avkBackendProgramReady(AnvilVkImageAddress(image), avkImgSize[s]) : EndIf
  CompilerEndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

; TWO IMAGES OF THE SAME MAKE TRADE THEIR MEMORY. A display that scans an image's memory shows a finished frame
; without a copy of it: the image that was drawn and the image that is shown trade what is behind them, and the
; display is pointed at the one that was drawn. Views and framebuffers stay as they are, because they ask the
; image where it is each time they are used. This is not a call of Vulkan's: a board's display code calls it.
; Both images must belong to the device, be bound, be in no submitted work, and be alike in everything that
; says how texels lie in memory. Anything else is refused, with the reason, and nothing is traded.
Procedure.i AnvilVkImageExchangeMemory(device.i, first.i, second.i)
  Define d.i, a.i, b.i, t.i
  d = avkDevSlot(device) : a = avkImgSlot(first) : b = avkImgSlot(second)
  If d = 0 Or a = 0 Or b = 0 Or a = b
    ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "AnvilVkImageExchangeMemory was given a device or an image that is not live, or the same image twice (Anvil code -20002); nothing was traded.")
  EndIf
  If avkImgDev[a] <> d Or avkImgDev[b] <> d
    ProcedureReturn avkFault(#ANVIL_VK_ERR_OWNER, "AnvilVkImageExchangeMemory was given an image of another VkDevice (Anvil code -20003, wrong parent); nothing was traded.")
  EndIf
  If avkImgBound[a] = 0 Or avkImgBound[b] = 0 Or avkImgMemSlot[a] < 1 Or avkImgMemSlot[b] < 1
    ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "AnvilVkImageExchangeMemory was given an image with no memory bound (Anvil code -20004); nothing was traded.")
  EndIf
  If avkImgInFlight[a] <> 0 Or avkImgInFlight[b] <> 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "AnvilVkImageExchangeMemory was called while submitted work still uses one of the images (Anvil code -20004, resource in use); nothing was traded. Wait for the queue first.")
  EndIf
  If avkImgFormat[a] <> avkImgFormat[b] Or avkImgType[a] <> avkImgType[b] Or avkImgW[a] <> avkImgW[b] Or avkImgH[a] <> avkImgH[b] Or avkImgD[a] <> avkImgD[b] Or avkImgSamples[a] <> avkImgSamples[b] Or avkImgTiling[a] <> avkImgTiling[b] Or avkImgFlags[a] <> avkImgFlags[b] Or avkImgUsage[a] <> avkImgUsage[b] Or avkImgLayers[a] <> avkImgLayers[b] Or avkImgLevels[a] <> avkImgLevels[b] Or avkImgPitch[a] <> avkImgPitch[b] Or avkImgSize[a] <> avkImgSize[b] Or avkImgAlign[a] <> avkImgAlign[b]
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "AnvilVkImageExchangeMemory was given two images that were not created alike (Anvil code -20001); nothing was traded. Format, extent, samples, tiling, flags, usage, layers and levels must all be the same.")
  EndIf
  If avkMemType[avkImgMemSlot[a]] <> avkMemType[avkImgMemSlot[b]] Or (avkImgMemOffset[a] % avkImgAlign[b]) <> 0 Or (avkImgMemOffset[b] % avkImgAlign[a]) <> 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "AnvilVkImageExchangeMemory was given images whose memory is of two types (Anvil code -20001); nothing was traded.")
  EndIf
  t = avkImgMemory[a] : avkImgMemory[a] = avkImgMemory[b] : avkImgMemory[b] = t
  t = avkImgMemSlot[a] : avkImgMemSlot[a] = avkImgMemSlot[b] : avkImgMemSlot[b] = t
  t = avkImgMemOffset[a] : avkImgMemOffset[a] = avkImgMemOffset[b] : avkImgMemOffset[b] = t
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

XIncludeFile "Anvil/Graphics/Vulkan/vk_older_images.pbi"
