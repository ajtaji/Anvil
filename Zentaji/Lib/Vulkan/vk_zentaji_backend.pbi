; Native Zentaji Vulkan backend. Requires vk_api.pbi, prompt_idle.pbi and
; graphics_queue.pbi, explicitly included before this file by the composition.
; The boot owner supplies an already protected, permanently pinned RAM window.
; Its first #AVK_ZEN_PRIVATE_BYTES belong to this backend; the rest is Vulkan memory.
; Hardware completion orders coherent RAM writes before fences/status. No CPU
; pixel fallback is used. Draw uses typed-IR native shader lowering and the
; real ROM TEX2D sampler. DMA owns transfers. This backend does not own display.
XIncludeFile "Zentaji/Board/dma_transfer.pbi"
#ANVIL_VULKAN_BACKEND_PRESENT=3
#AVK_ZEN_IMAGE_LAYOUT=3
; The private area, by offset. DMA descriptors take the first 2048 bytes.
#AVK_ZEN_FENCE=2048
#AVK_ZEN_SCRATCH=2560 : #AVK_ZEN_SCRATCH_BYTES=256
#AVK_ZEN_LIST=4096 : #AVK_ZEN_LIST_BYTES=32768
; One record a list item: 256 bytes of draw metadata, then a texture descriptor.
#AVK_ZEN_ITEMS=36864 : #AVK_ZEN_ITEM_BYTES=320 : #AVK_ZEN_ITEM_TEXTURE=256 : #AVK_ZEN_MAX_ITEMS=128
#AVK_ZEN_PRIVATE_BYTES=81920
#AVK_ZEN_DISPLAY=$FFFF0000000C0000
Global avkZenQueue.ZentajiGraphicsQueue
Global avkZenDma.ZentajiDmaTransfer
Global avkZenUp.i,avkZenHeapBase.i,avkZenHeapBytes.i,avkZenLease.i,avkZenPending.i,avkZenNativeError.i
Global avkZenPollNoSleep.i
Global avkZenPrivate.i
; avkZenListIndex counts the finished items of the pass, also while the unit is
; still working through a command list of several.
Global avkZenListActive.i,avkZenListBase.i,avkZenListCount.i,avkZenListIndex.i
Global Dim avkZenCommand.q[8]

; The queue over the private area at the window's start. The board binds it
; again after it lent the hardware to a program.
Procedure.i AnvilVkZentajiQueueBind(base.i)
 ProcedureReturn ZentajiGraphicsBind(@avkZenQueue,15,base,#AVK_ZEN_PRIVATE_BYTES,base+#AVK_ZEN_LIST,#AVK_ZEN_LIST_BYTES,base+#AVK_ZEN_FENCE)
EndProcedure

Procedure.i AnvilVkZentajiWindow(base.i,bytes.i)
 Protected ram.i=PeekQ($FFFF000000010018)
 If avkZenUp<>0 Or avkZenQueue\state<>0 : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
 If base<1 Or (base&4095)<>0 Or bytes<#AVK_ZEN_PRIVATE_BYTES+4096 Or (bytes&4095)<>0 Or base>ram Or bytes>ram-base : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
 If AnvilVkZentajiQueueBind(base)=0 : ProcedureReturn #VK_ERROR_INITIALIZATION_FAILED : EndIf
 avkZenPrivate=base
 avkZenHeapBase=base+#AVK_ZEN_PRIVATE_BYTES : avkZenHeapBytes=bytes-#AVK_ZEN_PRIVATE_BYTES
 ; The unit ends every list with DONE or ERROR, so a wait needs no poll limit.
 avkBackendTimedWaits=1 : avkZenUp=1
 ; A foreign DMA channel leaves graphics usable with transfer caps absent.
 ; Leave the retired GPU fence at +2048 intact for display provenance.
 ZentajiDmaBind(@avkZenDma,base,2048)
 ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkZenOffscreen(base.i,bytes.i)
 Protected n.i,buffer.i,pitch.i,height.i,span.i
 If (PeekQ(#AVK_ZEN_DISPLAY+$10)&1)=0 : ProcedureReturn 1 : EndIf
 pitch=PeekQ(#AVK_ZEN_DISPLAY+$70) : height=PeekQ(#AVK_ZEN_DISPLAY+$58)
 If pitch<1 Or height<1 Or height>$7FFFFFFFFFFFFFFF/pitch : ProcedureReturn 0 : EndIf
 span=pitch*height
 For n=0 To 2
  buffer=PeekQ(#AVK_ZEN_DISPLAY+$78+n*8)
  If buffer<0 Or buffer>avkZenQueue\ram : ProcedureReturn 0 : EndIf
  If span>avkZenQueue\ram-buffer : ProcedureReturn 0 : EndIf
  If buffer<>0 And buffer<=base+bytes-1 And (buffer>base Or span>base-buffer) : ProcedureReturn 0 : EndIf
 Next
 ProcedureReturn 1
EndProcedure

Procedure.i avkBackendCaps()
 Protected transfer.i
 If avkZenDma\state=1 And avkZenDma\lost=0 : transfer=#ANVIL_VK_CAP_BUFFER_TRANSFER|#ANVIL_VK_CAP_LINEAR_TRANSFER : EndIf
 If avkZenUp=0 Or avkZenQueue\lost<>0 : ProcedureReturn 0 : EndIf
 ProcedureReturn transfer | #ANVIL_VK_CAP_DEVICE | #ANVIL_VK_CAP_VIEWPORT_DEPTH_RANGE | #ANVIL_VK_CAP_FACE_CULL | #ANVIL_VK_CAP_ORDERED_RENDER_TRANSFERS | #ANVIL_VK_CAP_FRACTIONAL_VIEWPORT | #ANVIL_VK_CAP_VIEWPORT_OUTSIDE_FRAMEBUFFER | #ANVIL_VK_CAP_CLEAR_COLOR | #ANVIL_VK_CAP_GPU | #ANVIL_VK_CAP_DRAW | #ANVIL_VK_CAP_ATTACHMENT_LOAD | #ANVIL_VK_CAP_OPTIMAL_COLOR_ATTACHMENT | #ANVIL_VK_CAP_BLEND_ALPHA_ONE | #ANVIL_VK_CAP_DRAW_LIST | #ANVIL_VK_CAP_CLEAR_ATTACHMENT_RECT
EndProcedure

Procedure.i avkBackendMoreCaps()
 If avkZenUp=0 Or avkZenQueue\lost<>0 : ProcedureReturn 0 : EndIf
 ProcedureReturn #ANVIL_VK_MORE_D32_ATTACHMENT | #ANVIL_VK_MORE_R5G6B5_TARGET | #ANVIL_VK_MORE_RASTER_IMAGES | #ANVIL_VK_MORE_NAMED_BLENDS | #ANVIL_VK_MORE_SAMPLED_LINEAR | #ANVIL_VK_MORE_EQUAL_ADDRESS_MODES | #ANVIL_VK_MORE_WIDE_VIEWPORT
EndProcedure

Procedure.i avkBackendName()
 ProcedureReturn "Zentaji native 3D command backend"
EndProcedure

Procedure.i avkBackendPrepare()
 If avkZenUp=0 Or ZentajiGraphicsOwned(@avkZenQueue)=0 : ProcedureReturn #VK_ERROR_INITIALIZATION_FAILED : EndIf
 ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkBackendProgramCompile(*job.AnvilVkBackendProgram)
  *job\error = "This device compiles no shaders of this kind."
  ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT
EndProcedure
Procedure.i avkBackendTextureRecord(at.i,*s.AnvilVkBackendSampledImage)
  ProcedureReturn 0
EndProcedure
Procedure avkBackendSamplerRecord(at.i,*s.AnvilVkBackendSampledImage)
EndProcedure
Procedure.i avkBackendFormatInfo(format.i,*info.AnvilVkFormatInfo)
  ProcedureReturn 0
EndProcedure
Procedure.i avkBackendImageLayout(*shape.AnvilVkBackendImageShape,*levels)
  ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED
EndProcedure
Procedure avkBackendProgramReady(base.i, bytes.i)
EndProcedure
Procedure.i avkBackendSubmitDispatch(*job.AnvilVkBackendDispatch)
  ProcedureReturn -1
EndProcedure

Procedure.i avkBackendGpuLeaseAcquire(owner.i)
 If (owner<>#ANVIL_VK_GPU_LEASE_QUEUE And owner<>#ANVIL_VK_GPU_LEASE_EXTERNAL) Or avkZenLease<>0 Or avkZenPending<>0 Or avkZenListActive<>0 Or avkZenQueue\state<>1 : ProcedureReturn 0 : EndIf
 If ZentajiGraphicsOwned(@avkZenQueue)=0 : ProcedureReturn 0 : EndIf
 avkZenLease=owner : ProcedureReturn 1
EndProcedure

Procedure.i avkBackendGpuLeaseRelease(owner.i)
 If avkZenDma\state=3 Or avkZenDma\lost<>0 : ProcedureReturn 0 : EndIf
 If owner<1 Or avkZenLease<>owner Or avkZenPending<>0 Or avkZenListActive<>0 Or avkZenQueue\state<>1 Or avkZenQueue\lost<>0 : ProcedureReturn 0 : EndIf
 If ZentajiGraphicsOwned(@avkZenQueue)=0 : ProcedureReturn 0 : EndIf
 avkZenLease=0 : ProcedureReturn 1
EndProcedure

Procedure.i avkBackendGpuLeaseQuarantine(owner.i)
 If owner<1 Or avkZenLease<>owner : ProcedureReturn 0 : EndIf
 avkZenLease=-owner : ProcedureReturn 1
EndProcedure

Procedure.i avkBackendGpuLeaseState()
 ProcedureReturn avkZenLease
EndProcedure

Procedure.i avkBackendGpuLeaseRequired()
 ProcedureReturn 1
EndProcedure

Procedure.i avkBackendHeapBase()
 ProcedureReturn avkZenHeapBase
EndProcedure

Procedure.i avkBackendHeapBytes()
 ProcedureReturn avkZenHeapBytes
EndProcedure

Procedure.i avkBackendMemoryTypeCount()
 ProcedureReturn Bool(avkZenUp<>0)
EndProcedure

Procedure.i avkBackendMemoryTypeFlags(index.i)
 If index<>0 Or avkZenUp=0 : ProcedureReturn 0 : EndIf
 ProcedureReturn #VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT | #VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | #VK_MEMORY_PROPERTY_HOST_COHERENT_BIT
EndProcedure

Procedure.i avkBackendMemoryTypeHeap(index.i)
 ProcedureReturn 0
EndProcedure

Procedure.i avkBackendHeapCount()
 ProcedureReturn Bool(avkZenUp<>0)
EndProcedure

Procedure.i avkBackendHeapSizeOf(index.i)
 If index<>0 : ProcedureReturn 0 : EndIf
 ProcedureReturn avkZenHeapBytes
EndProcedure

Procedure.i avkBackendHeapFlagsOf(index.i)
 If index<>0 Or avkZenUp=0 : ProcedureReturn 0 : EndIf
 ProcedureReturn #VK_MEMORY_HEAP_DEVICE_LOCAL_BIT
EndProcedure

Procedure.i avkBackendImageAlignment()
  ProcedureReturn 4096
EndProcedure

Procedure.i avkBackendImageCopySourceAlignment()
  ProcedureReturn 1
EndProcedure

Procedure.i avkBackendRowPitchFor(width.i)
 If width<1 Or width>16384 : ProcedureReturn 0 : EndIf
 ProcedureReturn width*4
EndProcedure

Procedure.i avkBackendMaxImageDimension2D()
 ProcedureReturn 16384
EndProcedure

Procedure avkBackendRenderAreaGranularity(*out.VkExtent2D)
  *out\width = 1
  *out\height = 1
EndProcedure

Procedure.i avkBackendSampledMaxDimension2D(tiling.i)
  If tiling=#VK_IMAGE_TILING_LINEAR Or tiling=#VK_IMAGE_TILING_OPTIMAL : ProcedureReturn 16384 : EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i avkBackendImagePlan(width.i, height.i, format.i, tiling.i, usage.i, *plan.AnvilVkBackendImagePlan)
 If *plan=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
 *plan\bytes=0 : *plan\alignment=0 : *plan\rowPitch=0
 *plan\backendLayout=0 : *plan\paddedWidth=0 : *plan\paddedHeight=0
 If width<1 Or height<1 Or width>16384 Or height>16384 : ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED : EndIf
 If tiling<>#VK_IMAGE_TILING_LINEAR And tiling<>#VK_IMAGE_TILING_OPTIMAL : ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED : EndIf
 If format=#VK_FORMAT_D32_SFLOAT
  ; Depth is rows in either tiling. The sampler has no depth format.
  If (usage&~(#VK_IMAGE_USAGE_TRANSFER_DST_BIT|#VK_IMAGE_USAGE_TRANSFER_SRC_BIT|#VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT))<>0 : ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED : EndIf
  *plan\bytes=width*height*4 : *plan\alignment=4096 : *plan\rowPitch=width*4
  *plan\paddedWidth=width : *plan\paddedHeight=height
  ProcedureReturn #VK_SUCCESS
 EndIf
 If format=#VK_FORMAT_R5G6B5_UNORM_PACK16
  If (usage&~(#VK_IMAGE_USAGE_TRANSFER_DST_BIT|#VK_IMAGE_USAGE_TRANSFER_SRC_BIT|#VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT|#VK_IMAGE_USAGE_SAMPLED_BIT))<>0 : ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED : EndIf
  *plan\bytes=width*height*2 : *plan\alignment=4096 : *plan\rowPitch=width*2
  *plan\paddedWidth=width : *plan\paddedHeight=height
  If tiling=#VK_IMAGE_TILING_OPTIMAL : *plan\backendLayout=#AVK_ZEN_IMAGE_LAYOUT : EndIf
  ProcedureReturn #VK_SUCCESS
 EndIf
 If format<>#VK_FORMAT_B8G8R8A8_UNORM : ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED : EndIf
 If (usage&~(#VK_IMAGE_USAGE_TRANSFER_DST_BIT|#VK_IMAGE_USAGE_TRANSFER_SRC_BIT|#VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT|#VK_IMAGE_USAGE_SAMPLED_BIT))<>0 : ProcedureReturn #VK_ERROR_FORMAT_NOT_SUPPORTED : EndIf
 *plan\bytes=width*height*4 : *plan\alignment=4096
 *plan\paddedWidth=width : *plan\paddedHeight=height
 *plan\rowPitch=width*4
 If tiling=#VK_IMAGE_TILING_OPTIMAL : *plan\backendLayout=#AVK_ZEN_IMAGE_LAYOUT : EndIf
 ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkBackendTiledRectCopyValidate(*copy.AnvilVkBackendTiledRectCopy)
    ProcedureReturn -1
  EndProcedure

Procedure.i avkBackendSubmitTiledRectCopy(*copy.AnvilVkBackendTiledRectCopy)
 ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_FEATURE_NOT_PRESENT)
EndProcedure

Procedure.i avkBackendTiledEdgeTailCopyValidate(*copy.AnvilVkBackendTiledRectCopy)
    ProcedureReturn -1
  EndProcedure

Procedure.i avkBackendSubmitTiledEdgeTailCopy(*copy.AnvilVkBackendTiledRectCopy)
 ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_FEATURE_NOT_PRESENT)
EndProcedure

Procedure.i avkBackendTiledMicroCopyValidate(*copy.AnvilVkBackendTiledRectCopy)
    ProcedureReturn -1
  EndProcedure

Procedure.i avkBackendSubmitTiledMicroCopy(*copy.AnvilVkBackendTiledRectCopy)
 ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_FEATURE_NOT_PRESENT)
EndProcedure

Procedure.i avkBackendLinearTiledRectCopyValidate(*copy.AnvilVkBackendLinearTiledRectCopy)
    ProcedureReturn -1
  EndProcedure

Procedure.i avkBackendSubmitLinearTiledRectCopy(*copy.AnvilVkBackendLinearTiledRectCopy)
 ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_FEATURE_NOT_PRESENT)
EndProcedure

Procedure.i avkBackendLinearTiledMicroCopyValidate(*copy.AnvilVkBackendLinearTiledRectCopy)
    ProcedureReturn -1
  EndProcedure

Procedure.i avkBackendSubmitLinearTiledMicroCopy(*copy.AnvilVkBackendLinearTiledRectCopy)
 ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_FEATURE_NOT_PRESENT)
EndProcedure

Procedure.i avkBackendLinearTiledGridCopyValidate(*copy.AnvilVkBackendLinearTiledRectCopy)
    ProcedureReturn -1
  EndProcedure

Procedure.i avkBackendSubmitLinearTiledGridCopy(*copy.AnvilVkBackendLinearTiledRectCopy)
 ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_FEATURE_NOT_PRESENT)
EndProcedure

Procedure.i avkBackendTiledReadbackValidate(*copy.AnvilVkBackendTiledReadback)
    ProcedureReturn -1
  EndProcedure

Procedure.i avkBackendSubmitTiledReadback(*copy.AnvilVkBackendTiledReadback)
 ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_FEATURE_NOT_PRESENT)
EndProcedure

Procedure.i avkBackendTiledMicroReadbackValidate(*copy.AnvilVkBackendTiledReadback)
    ProcedureReturn -1
  EndProcedure

Procedure.i avkBackendSubmitTiledMicroReadback(*copy.AnvilVkBackendTiledReadback)
 ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_FEATURE_NOT_PRESENT)
EndProcedure

XIncludeFile "Zentaji/Lib/Vulkan/vk_zentaji_target.pbi"

Procedure.i avkBackendClearSupported(base.i, bytes.i, w.i, h.i, pitch.i)
 ProcedureReturn avkZenSurfaceSupported(base,bytes,w,h,pitch,4)
EndProcedure

Procedure.i avkZenSubmitTargets(base.i,bytes.i,w.i,h.i,pitch.i,texel.i,bgra.i,loadColor.i,*depth.AnvilVkBackendDepthTarget)
 Protected result.i,clearDepth.i
 If pitch=0 : pitch=w*texel : EndIf
 result=avkZenSurfaceSupported(base,bytes,w,h,pitch,texel)
 If result=#VK_SUCCESS : result=avkZenDepthSupported(*depth,base,bytes,w,h) : EndIf
 If result<>#VK_SUCCESS : ProcedureReturn avkBackendRefuseBeforeLaunch(result) : EndIf
 If (loadColor<>0 And loadColor<>1) Or avkZenLease<>#ANVIL_VK_GPU_LEASE_QUEUE Or avkZenPending<>0 Or avkZenQueue\state<>1
  ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_INITIALIZATION_FAILED)
 EndIf
 If ZentajiGraphicsBegin(@avkZenQueue)=0 : ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_DEVICE_LOST) : EndIf
 If *depth<>0 : clearDepth=Bool(*depth\load=0) : EndIf
 If avkZenAppendTargets(base,pitch,w,h,texel,Bool(loadColor=0),bgra,*depth,clearDepth)=0 : ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_DEVICE_LOST) : EndIf
 If ZentajiGraphicsSubmit(@avkZenQueue)=0 : ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_DEVICE_LOST) : EndIf
 avkZenPending=1 : avkZenNativeError=0
 ProcedureReturn #ANVIL_VK_JOB_PENDING
EndProcedure

Procedure.i avkBackendSubmitClear(base.i, bytes.i, w.i, h.i, pitch.i, bgra.i, loadColor.i)
 ProcedureReturn avkZenSubmitTargets(base,bytes,w,h,pitch,4,bgra,loadColor,0)
EndProcedure

; The clear of a render pass: one color surface and, for some, one depth surface.
Procedure.i avkBackendSubmitTargetClear(base.i, bytes.i, w.i, h.i, pitch.i, bgra.i, loadColor.i, *target.AnvilVkBackendTargetLayout)
 If *target=0 : ProcedureReturn avkBackendSubmitClear(base,bytes,w,h,pitch,bgra,loadColor) : EndIf
 If avkZenTargetLayoutSupported(*target)=0 : ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_FEATURE_NOT_PRESENT) : EndIf
 ProcedureReturn avkZenSubmitTargets(base,bytes,w,h,pitch,avkZenTexelBytes(*target),bgra,loadColor,*target\depth)
EndProcedure

; Several color targets, and #ANVIL_VK_CAP_COLOR_TARGET_PASS with them, are
; not offered by avkBackendCaps(): the controller has one.
Procedure.i avkBackendColorPassValidate(*pass.AnvilVkBackendColorPass)
 ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT
EndProcedure

Procedure.i avkBackendSubmitColorPass(*pass.AnvilVkBackendColorPass)
 ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_FEATURE_NOT_PRESENT)
EndProcedure

Procedure.i avkZenPollOne()
 Protected result.i
 If avkZenPending=0 : ProcedureReturn 1 : EndIf
 result=ZentajiGraphicsPoll(@avkZenQueue)
 If result=0 And avkZenPollNoSleep=0 And HwPromptIdleReady()<>0
  ZentajiGraphicsIdleWait(@avkZenQueue)
  result=ZentajiGraphicsPoll(@avkZenQueue)
 EndIf
 If result<0
  avkZenNativeError=(avkZenQueue\error<<32)|(avkZenQueue\deviceStatus&$FFFFFFFF)
  If avkZenQueue\state=1 : avkZenPending=0 : EndIf
 ElseIf result>0
  avkZenPending=0 : avkZenNativeError=0
 EndIf
 ProcedureReturn result
EndProcedure

Procedure.i avkBackendLastNativeError()
 ProcedureReturn avkZenNativeError
EndProcedure

Procedure.i avkBackendTicksUs()
 ProcedureReturn HwMicros()
EndProcedure

XIncludeFile "Zentaji/Lib/Vulkan/vk_zentaji_draw.pbi"
XIncludeFile "Zentaji/Lib/Vulkan/vk_zentaji_list.pbi"

XIncludeFile "Zentaji/Lib/Vulkan/vk_zentaji_transfer.pbi"
