; Native Vulkan pipeline publication and one closed draw submission.
; SPDX-License-Identifier: MIT
; Included after vk_zentaji_backend.pbi's queue, heap and polling owners.
; The shared resource engine pins all referenced allocations until retirement.
; Independently recheck required physical extents before touching the controller.
XIncludeFile "Zentaji/Lib/Vulkan/vk_zentaji_shader.pbi"
Structure AvkZenPipeline
 base.i : bytes.i : varyings.i : pushBytes.i : uniformBytes.i : sampledBinding.i : noColor.i
EndStructure
#AVK_ZEN_TEXTURE_DESCRIPTOR=2432
Global Dim avkZenPipelines.AvkZenPipeline[#ANVIL_VK_MAX_PIPELINES+1]
Global Dim avkZenAttributes.AvkZenShaderAttribute[#ANVIL_SPV_MAX_ATTRS]
Global avkZenShaderTarget.AvkZenShaderTarget,avkZenVertex.AvkZenShaderResult,avkZenFragment.AvkZenShaderResult

Procedure.i avkZenViewportFloat(value.i)
 Protected sign.i,exponent.i=127-#ANVIL_VK_VIEWPORT_FRACTION_BITS,shift.i,n.i
 ; Exact IEEE binary32 encoding of a viewport number in the portable layer's
 ; units of 1/128 pixel. Magnitudes stay below 2^24 units, so nothing is
 ; rounded and no host float mode is involved.
 If value=0 : ProcedureReturn 0 : EndIf
 If value<0 : sign=$80000000 : value=-value : EndIf
 n=value
 While n>1 : n=n>>1 : exponent=exponent+1 : shift=shift+1 : Wend
 ProcedureReturn sign|(exponent<<23)|((value<<(23-shift))&$7FFFFF)
EndProcedure
Procedure.i avkBackendPipelineBytes()
 ProcedureReturn 2*#AVK_ZEN_SHADER_CODE_BYTES
EndProcedure
Procedure.i avkBackendPipelineBuild(*build.AnvilVkBackendPipelineBuildInfo)
 Protected pipe.i,n.i,binding.i,rc.i,uniformBinding.i=-1
 If *build=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
 pipe=*build\pipeline
 If pipe<1 Or pipe>#ANVIL_VK_MAX_PIPELINES Or *build\vertexIr=0 Or *build\fragmentIr=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
 If avkZenPipelines[pipe]\base<>0 Or avkZenPending<>0 Or avkZenListActive<>0 : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
 If *build\bytes<>avkBackendPipelineBytes() Or (*build\base&4095)<>0 Or avkZenHeapRange(*build\base,*build\bytes)=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
 avkZenShaderTarget\attributeCount=AnvilVkPipelineAttrCount(pipe)
 avkZenShaderTarget\attributes=@avkZenAttributes[0] : avkZenShaderTarget\invertY=1
 avkZenShaderTarget\clipFar=1 : avkZenShaderTarget\farSlot=0 : avkZenShaderTarget\emptyFragment=0
 If avkZenShaderTarget\attributeCount<1 Or avkZenShaderTarget\attributeCount>#ANVIL_SPV_MAX_ATTRS : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 For n=0 To avkZenShaderTarget\attributeCount-1
  binding=AnvilVkPipelineAttrBinding(pipe,n)
  avkZenAttributes[n]\location=n : avkZenAttributes[n]\binding=binding
  avkZenAttributes[n]\offset=AnvilVkPipelineAttrOffset(pipe,n)
  avkZenAttributes[n]\components=AnvilVkPipelineAttrComponents(pipe,n)
  avkZenAttributes[n]\stride=AnvilVkPipelineBindingStride(pipe,binding)
  avkZenAttributes[n]\instanceRate=AnvilVkPipelineBindingRate(pipe,binding)
 Next
 avkZenShaderTarget\code=*build\base : avkZenShaderTarget\capacity=#AVK_ZEN_SHADER_CODE_BYTES
 rc=AnvilVkZentajiShaderCompile(*build\vertexIr,@avkZenShaderTarget,@avkZenVertex)
 If rc<>0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 avkZenShaderTarget\code=*build\base+#AVK_ZEN_SHADER_CODE_BYTES
 avkZenShaderTarget\clipFar=0 : avkZenShaderTarget\farSlot=avkZenVertex\farSlot
 avkZenShaderTarget\emptyFragment=Bool(*build\emptyFragment<>0)
 rc=AnvilVkZentajiShaderCompile(*build\fragmentIr,@avkZenShaderTarget,@avkZenFragment)
 If rc<>0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 If avkZenVertex\sampledBinding>=0 Or Bool(avkZenFragment\sampledBinding>=0)<>AnvilVkPipelineUsesSampledImage(pipe) : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 If avkZenFragment\sampledBinding>=0 And avkZenFragment\sampledBinding<>AnvilVkPipelineSampleBinding(pipe) : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 If avkZenVertex\uniformBytes<>0 : uniformBinding=avkZenVertex\uniformBinding : EndIf
 If avkZenFragment\uniformBytes<>0
  If uniformBinding<>-1 And uniformBinding<>avkZenFragment\uniformBinding : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 EndIf
 ; Publish only executable addresses and bounded resource requirements.
 ; Neither IR pointer nor caller-owned shader bytes survive this transaction.
 avkZenPipelines[pipe]\bytes=*build\bytes
 avkZenPipelines[pipe]\varyings=avkZenVertex\varyingCount
 avkZenPipelines[pipe]\pushBytes=avkZenVertex\pushBytes
 If avkZenFragment\pushBytes>avkZenPipelines[pipe]\pushBytes : avkZenPipelines[pipe]\pushBytes=avkZenFragment\pushBytes : EndIf
 avkZenPipelines[pipe]\uniformBytes=avkZenVertex\uniformBytes
 If avkZenFragment\uniformBytes>avkZenPipelines[pipe]\uniformBytes : avkZenPipelines[pipe]\uniformBytes=avkZenFragment\uniformBytes : EndIf
 avkZenPipelines[pipe]\sampledBinding=avkZenFragment\sampledBinding
 avkZenPipelines[pipe]\noColor=avkZenShaderTarget\emptyFragment
 avkZenPipelines[pipe]\base=*build\base
 ProcedureReturn #VK_SUCCESS
EndProcedure
Procedure avkBackendPipelineRelease(pipe.i)
 If pipe<1 Or pipe>#ANVIL_VK_MAX_PIPELINES : ProcedureReturn : EndIf
 avkZenPipelines[pipe]\base=0 : avkZenPipelines[pipe]\bytes=0
 avkZenPipelines[pipe]\varyings=0 : avkZenPipelines[pipe]\pushBytes=0 : avkZenPipelines[pipe]\uniformBytes=0
 avkZenPipelines[pipe]\sampledBinding=-1 : avkZenPipelines[pipe]\noColor=0
EndProcedure
Procedure.i avkBackendDrawSupported(base.i,bytes.i,w.i,h.i,pitch.i)
 ProcedureReturn avkBackendClearSupported(base,bytes,w,h,pitch)
EndProcedure
; A descriptor is already resolved and retained by the portable engine, but
; the native backend independently bounds every byte the ROM may read. Optimal
; images use this backend's tightly packed row-major layout. The ROM has one
; non-mipmapped filter, so differing min/mag filters are
; explicitly refused rather than choosing one silently. It reads RGB565 by
; repeating the high bits of each channel, and wraps U and V alike.
Procedure.i avkZenSampleTexel(*s.AnvilVkBackendSampledImage)
 If *s\format=#VK_FORMAT_B8G8R8A8_UNORM : ProcedureReturn 4 : EndIf
 If *s\format=#VK_FORMAT_R5G6B5_UNORM_PACK16 : ProcedureReturn 2 : EndIf
 ProcedureReturn 0
EndProcedure
; The ROM's wrap byte: 0 repeat, 1 clamp, 2 mirror. Minus one if it has none.
Procedure.i avkZenSampleWrap(*s.AnvilVkBackendSampledImage)
 If *s\hasAddressModes=0 : ProcedureReturn 1 : EndIf
 If *s\addressModeU<>*s\addressModeV : ProcedureReturn -1 : EndIf
 Select *s\addressModeU
  Case #VK_SAMPLER_ADDRESS_MODE_REPEAT : ProcedureReturn 0
  Case #VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE : ProcedureReturn 1
  Case #VK_SAMPLER_ADDRESS_MODE_MIRRORED_REPEAT : ProcedureReturn 2
 EndSelect
 ProcedureReturn -1
EndProcedure
Procedure.i avkZenSamplePitch(*s.AnvilVkBackendSampledImage)
 Protected pitch.i,span.i,texel.i
 If avkZenClientRange(*s,SizeOf(AnvilVkBackendSampledImage))=0 : ProcedureReturn 0 : EndIf
 If *s\width<1 Or *s\width>16384 Or *s\height<1 Or *s\height>16384 : ProcedureReturn 0 : EndIf
 texel=avkZenSampleTexel(*s)
 If texel=0 Or avkZenSampleWrap(*s)<0 Or *s\layout<>#VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL : ProcedureReturn 0 : EndIf
 If *s\magFilter<>*s\minFilter Or (*s\minFilter<>#VK_FILTER_NEAREST And *s\minFilter<>#VK_FILTER_LINEAR) : ProcedureReturn 0 : EndIf
 If *s\paddedWidth<>*s\width Or *s\paddedHeight<>*s\height : ProcedureReturn 0 : EndIf
 pitch=*s\pitch
 If *s\tiling=#VK_IMAGE_TILING_OPTIMAL
  If *s\backendLayout<>#AVK_ZEN_IMAGE_LAYOUT Or pitch<>*s\width*texel : ProcedureReturn 0 : EndIf
 ElseIf *s\tiling=#VK_IMAGE_TILING_LINEAR
  If *s\backendLayout<>0 : ProcedureReturn 0 : EndIf
 Else
  ProcedureReturn 0
 EndIf
 If pitch<*s\width*texel Or pitch>$FFFFFFFF Or (pitch&(texel-1))<>0 Or (*s\base&3)<>0 : ProcedureReturn 0 : EndIf
 span=(*s\height-1)*pitch+*s\width*texel
 If *s\bytes<span Or avkZenHeapRange(*s\base,*s\bytes)=0 : ProcedureReturn 0 : EndIf
 If avkZenOffscreen(*s\base,span)=0 : ProcedureReturn 0 : EndIf
 ProcedureReturn pitch
EndProcedure
; The unit names its depth tests in another order than VkCompareOp. A draw
; carries the operation plus one, and NEVER, which the unit lacks, draws nothing.
Procedure.i avkZenDepthTest(compare.i)
 Select compare-1
  Case #VK_COMPARE_OP_LESS : ProcedureReturn 1
  Case #VK_COMPARE_OP_LESS_OR_EQUAL : ProcedureReturn 2
  Case #VK_COMPARE_OP_GREATER : ProcedureReturn 3
  Case #VK_COMPARE_OP_GREATER_OR_EQUAL : ProcedureReturn 4
  Case #VK_COMPARE_OP_EQUAL : ProcedureReturn 5
  Case #VK_COMPARE_OP_NOT_EQUAL : ProcedureReturn 6
  Case #VK_COMPARE_OP_ALWAYS : ProcedureReturn 7
 EndSelect
 ProcedureReturn 0
EndProcedure
; The unit's blend byte, or -1 for an equation it does not have.
Procedure.i avkZenBlend(blendMode.i)
 Select blendMode
  Case #ANVIL_VK_BLEND_DISABLED : ProcedureReturn 0
  Case #ANVIL_VK_BLEND_ALPHA_ONE : ProcedureReturn 1
  Case #ANVIL_VK_BLEND_ADDITIVE : ProcedureReturn 2
  Case #ANVIL_VK_BLEND_MULTIPLY : ProcedureReturn 3
  Case #ANVIL_VK_BLEND_PREMULTIPLIED : ProcedureReturn 4
 EndSelect
 ProcedureReturn -1
EndProcedure
; Bytes that a draw reads must lie outside both of its targets.
Procedure.i avkZenTargetTouches(*d.AnvilVkBackendDraw,base.i,bytes.i)
 Protected *depth.AnvilVkBackendDepthTarget=*d\targetLayout\depth
 If avkZenOverlaps(*d\targetBase,*d\targetBytes,base,bytes)<>0 : ProcedureReturn 1 : EndIf
 If *depth=0 : ProcedureReturn 0 : EndIf
 ProcedureReturn avkZenOverlaps(*depth\base,*depth\bytes,base,bytes)
EndProcedure
; The surfaces of a draw or an attachment clear.
Procedure.i avkZenTargetsPreflight(*d.AnvilVkBackendDraw)
 If avkZenTargetLayoutSupported(@*d\targetLayout)=0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 If avkZenSurfaceSupported(*d\targetBase,*d\targetBytes,*d\width,*d\height,*d\pitch,avkZenTexelBytes(@*d\targetLayout))<>#VK_SUCCESS : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 ProcedureReturn avkZenDepthSupported(*d\targetLayout\depth,*d\targetBase,*d\targetBytes,*d\width,*d\height)
EndProcedure
; Begin a list, name the targets, and clear them ahead of the pass's first item.
Procedure.i avkZenBeginItem(*d.AnvilVkBackendDraw,preserve.i)
 Protected *depth.AnvilVkBackendDepthTarget=*d\targetLayout\depth
 Protected pitch.i=*d\pitch,clearDepth.i,texel.i=avkZenTexelBytes(@*d\targetLayout)
 If pitch=0 : pitch=*d\width*texel : EndIf
 If ZentajiGraphicsBegin(@avkZenQueue)=0 : ProcedureReturn 0 : EndIf
 If *depth<>0 : clearDepth=Bool(*depth\load=0 And preserve=0) : EndIf
 ProcedureReturn avkZenAppendTargets(*d\targetBase,pitch,*d\width,*d\height,texel,Bool(*d\loadColor=0 And preserve=0),*d\clearBgra,*depth,clearDepth)
EndProcedure
Procedure.i avkZenDrawPreflight(*d.AnvilVkBackendDraw)
 Protected pipe.i,n.i,width.i,maxIndex.i,last.i,indexBytes.i,value.i,bytes.i,first.i,rate.i
 Protected *bind.AnvilVkBackendBinding
 Protected *sample.AnvilVkBackendSampledImage,pitch.i
 If avkZenClientRange(*d,SizeOf(AnvilVkBackendDraw))=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
 pipe=*d\pipeline
 If pipe<1 Or pipe>#ANVIL_VK_MAX_PIPELINES : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
 If avkZenPipelines[pipe]\base=0 Or avkZenHeapRange(avkZenPipelines[pipe]\base,avkZenPipelines[pipe]\bytes)=0 : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
 If *d\kind<>#ANVIL_VK_RENDER_OP_DRAW Or (*d\loadColor<>0 And *d\loadColor<>1) Or (*d\sampleMask<>0 And *d\sampleMask<>1) : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 If avkZenBlend(*d\blendMode)<0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 If *d\cullMode<#VK_CULL_MODE_NONE Or *d\cullMode>#VK_CULL_MODE_FRONT_AND_BACK Or *d\frontFace<0 Or *d\frontFace>#VK_FRONT_FACE_CLOCKWISE : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
 If avkZenTargetsPreflight(*d)<>#VK_SUCCESS : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 If *d\depthCompare<0 Or *d\depthCompare>#VK_COMPARE_OP_ALWAYS+1 Or (*d\depthWrite<>0 And *d\depthWrite<>1) : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
 If *d\targetLayout\depth=0 And (*d\depthCompare<>0 Or *d\depthWrite<>0) : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
 If *d\stencil\enabled<>0 Or *d\depthBiasEnable<>0 Or *d\occlusionCounter<>0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 ; There is no color mask. A shader without a color output masks all four.
 n=0 : If avkZenPipelines[pipe]\noColor<>0 : n=15 : EndIf
 If *d\disabledColorComponents<>n : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 If avkZenTargetTouches(*d,*d,SizeOf(AnvilVkBackendDraw))<>0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 If avkZenTargetTouches(*d,avkZenPipelines[pipe]\base,avkZenPipelines[pipe]\bytes)<>0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 If avkZenPipelines[pipe]\sampledBinding>=0
  *sample=*d\sampledImage : pitch=avkZenSamplePitch(*sample)
  If pitch=0 Or avkZenTargetTouches(*d,*sample,SizeOf(AnvilVkBackendSampledImage))<>0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
  If avkZenTargetTouches(*d,*sample\base,(*sample\height-1)*pitch+*sample\width*avkZenSampleTexel(*sample))<>0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 ElseIf *d\sampledImage<>0
  ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT
 EndIf
 ; The unit clips to the view volume and draws only pixels of the target, so a
 ; viewport may start and end anywhere in the unit's own range.
 If *d\viewportX<-32768*#ANVIL_VK_VIEWPORT_UNITS Or *d\viewportX>32767*#ANVIL_VK_VIEWPORT_UNITS Or *d\viewportW<1 Or *d\viewportW>32767*#ANVIL_VK_VIEWPORT_UNITS : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 If *d\viewportY<-32768*#ANVIL_VK_VIEWPORT_UNITS Or *d\viewportY>32767*#ANVIL_VK_VIEWPORT_UNITS Or *d\viewportH<1 Or *d\viewportH>32767*#ANVIL_VK_VIEWPORT_UNITS : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 If *d\scissorW<0 Or *d\scissorW>$FFFFFFFF Or *d\scissorH<0 Or *d\scissorH>$FFFFFFFF Or *d\scissorX<-$80000000 Or *d\scissorX>$7FFFFFFF Or *d\scissorY<-$80000000 Or *d\scissorY>$7FFFFFFF : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 If *d\vertexCount<1 Or *d\vertexCount>$1000000 Or *d\instanceCount<1 Or *d\instanceCount>$1000000/ *d\vertexCount Or *d\firstVertex<0 Or *d\firstVertex>$FFFFFFFF-*d\vertexCount Or *d\firstInstance<0 Or *d\firstInstance>$FFFFFFFF : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 If AnvilVkPipelineTopology(pipe)<#VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST Or AnvilVkPipelineTopology(pipe)>#VK_PRIMITIVE_TOPOLOGY_TRIANGLE_FAN : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 maxIndex=*d\firstVertex+*d\vertexCount-1
 If *d\indexBase<>0
  width=0
  If *d\indexType=#VK_INDEX_TYPE_UINT16 : width=2 : EndIf
  If *d\indexType=#VK_INDEX_TYPE_UINT32 : width=4 : EndIf
  If width=0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
  last=*d\firstVertex+*d\vertexCount
  If *d\indexBytes<width Or last>*d\indexBytes/width Or avkZenHeapRange(*d\indexBase,*d\indexBytes)=0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
  If avkZenTargetTouches(*d,*d\indexBase+*d\firstVertex*width,*d\vertexCount*width)<>0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
  maxIndex=0
  For n=*d\firstVertex To last-1
   If width=2 : value=PeekU(*d\indexBase+n*2) : Else : value=PeekL(*d\indexBase+n*4)&$FFFFFFFF : EndIf
   ; The base vertex is added to the index, and may be negative.
   value=value+*d\baseVertex
   If value<0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
   If value>maxIndex : maxIndex=value : EndIf
  Next
  If maxIndex<>*d\maxVertex : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 EndIf
 If *d\bindingCount<1 Or *d\bindingCount>#ANVIL_VK_MAX_BINDINGS Or *d\bindingCount<>AnvilVkPipelineBindingCount(pipe) Or *d\bindings=0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 If avkZenClientRange(*d\bindings,*d\bindingCount*SizeOf(AnvilVkBackendBinding))=0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 If avkZenTargetTouches(*d,*d\bindings,*d\bindingCount*SizeOf(AnvilVkBackendBinding))<>0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 For n=0 To *d\bindingCount-1
  *bind=*d\bindings+n*SizeOf(AnvilVkBackendBinding)
  If *bind\stride<1 Or *bind\stride<>AnvilVkPipelineBindingStride(pipe,n) : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
  rate=AnvilVkPipelineBindingRate(pipe,n) : last=maxIndex+1 : first=0
  If *d\indexBase=0 : first=*d\firstVertex : EndIf
  If rate=#VK_VERTEX_INPUT_RATE_INSTANCE : first=*d\firstInstance : last=first+*d\instanceCount : EndIf
  If last>avkZenHeapBytes/ *bind\stride : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
  bytes=last* *bind\stride
  If avkZenHeapRange(*bind\base,bytes)=0 Or avkZenTargetTouches(*d,*bind\base+first* *bind\stride,(last-first)* *bind\stride)<>0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 Next
 bytes=avkZenPipelines[pipe]\pushBytes
 If bytes<>0
  If *d\pushBytes<bytes Or avkZenClientRange(*d\pushBase,bytes)=0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
  If avkZenTargetTouches(*d,*d\pushBase,bytes)<>0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 EndIf
 bytes=avkZenPipelines[pipe]\uniformBytes
 If bytes<>0
  If *d\uniformBytes<bytes Or avkZenHeapRange(*d\uniformBase,bytes)=0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
  If avkZenTargetTouches(*d,*d\uniformBase,bytes)<>0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 EndIf
 ProcedureReturn #VK_SUCCESS
EndProcedure
Procedure.i avkZenSubmitOne(*d.AnvilVkBackendDraw,preserve.i)
 Protected rc.i,n.i,pipe.i,meta.i,x.i,y.i,right.i,bottom.i,width.i,texture.i
 Protected *bind.AnvilVkBackendBinding
 Protected *sample.AnvilVkBackendSampledImage
 rc=avkZenDrawPreflight(*d)
 If rc<>#VK_SUCCESS : ProcedureReturn avkBackendRefuseBeforeLaunch(rc) : EndIf
 If avkZenLease<>#ANVIL_VK_GPU_LEASE_QUEUE Or avkZenPending<>0 Or avkZenQueue\state<>1 Or ZentajiGraphicsOwned(@avkZenQueue)=0 : ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_DEVICE_LOST) : EndIf
 pipe=*d\pipeline : meta=avkZenQueue\list+2112
 ; This private page is pinned until the queue retires. The resource engine
 ; retains push/UBO/binding allocations; the GPU sees no application handles.
 For n=0 To 31 : PokeQ(meta+n*8,0) : Next
 PokeQ(meta,*d\pushBase) : PokeQ(meta+8,*d\uniformBase)
 ; One frozen 32-byte ROM descriptor lives between metadata (ending2368)
 ; and GPU scratch (starting2560), in the same permanently pinned page.
 ; The ROM performs all sampling; these writes describe input storage only.
 texture=0
 If avkZenPipelines[pipe]\sampledBinding>=0
  *sample=*d\sampledImage : texture=avkZenQueue\list+#AVK_ZEN_TEXTURE_DESCRIPTOR
  For n=0 To 3 : PokeQ(texture+n*8,0) : Next
  PokeQ(texture,*sample\base) : PokeW(texture+8,*sample\width) : PokeW(texture+10,*sample\height)
  PokeL(texture+12,avkZenSamplePitch(*sample))
  PokeA(texture+16,2) : If avkZenSampleTexel(*sample)=2 : PokeA(texture+16,1) : EndIf
  PokeA(texture+17,avkZenSampleWrap(*sample)) : PokeA(texture+18,*sample\minFilter)
 EndIf
 For n=0 To *d\bindingCount-1
  *bind=*d\bindings+n*SizeOf(AnvilVkBackendBinding)
  ; The unit knows neither a first instance nor a base vertex: both move the
  ; address from which its instance numbers and indices count.
  x=*bind\base
  If AnvilVkPipelineBindingRate(pipe,n)=#VK_VERTEX_INPUT_RATE_INSTANCE
   x=x+*d\firstInstance* *bind\stride
  ElseIf *d\indexBase<>0
   x=x+*d\baseVertex* *bind\stride
  EndIf
  PokeQ(meta+32+n*8,x)
 Next
 If avkZenBeginItem(*d,preserve)=0 : ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_DEVICE_LOST) : EndIf
 avkZenBlankCommand() : avkZenCommand[0]=3
 PokeL(@avkZenCommand[0]+8,avkZenViewportFloat(*d\viewportX)) : PokeL(@avkZenCommand[0]+12,avkZenViewportFloat(*d\viewportY))
 PokeL(@avkZenCommand[0]+16,avkZenViewportFloat(*d\viewportW)) : PokeL(@avkZenCommand[0]+20,avkZenViewportFloat(*d\viewportH))
 PokeL(@avkZenCommand[0]+24,*d\viewportDepth) : PokeL(@avkZenCommand[0]+28,*d\viewportDepth>>32)
 If avkZenAppendCommand()=0 : ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_DEVICE_LOST) : EndIf
 x=*d\scissorX : y=*d\scissorY : right=x+*d\scissorW : bottom=y+*d\scissorH
 If x<0 : x=0 : EndIf : If y<0 : y=0 : EndIf
 If right>*d\width : right=*d\width : EndIf : If bottom>*d\height : bottom=*d\height : EndIf
 If right<x : right=x : EndIf : If bottom<y : bottom=y : EndIf
 avkZenBlankCommand() : avkZenCommand[0]=4
 PokeL(@avkZenCommand[0]+8,x) : PokeL(@avkZenCommand[0]+12,y)
 PokeL(@avkZenCommand[0]+16,right) : PokeL(@avkZenCommand[0]+20,bottom)
 If avkZenAppendCommand()=0 : ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_DEVICE_LOST) : EndIf
 avkZenBlankCommand() : avkZenCommand[0]=6
 avkZenCommand[1]=avkZenPipelines[pipe]\base : avkZenCommand[2]=avkZenCommand[1]+#AVK_ZEN_SHADER_CODE_BYTES
 PokeA(@avkZenCommand[0]+26,avkZenPipelines[pipe]\varyings)
 PokeA(@avkZenCommand[0]+27,avkZenDepthTest(*d\depthCompare)) : PokeA(@avkZenCommand[0]+28,*d\depthWrite)
 ; Native blend1 uses source alpha for RGB and ONE for alpha. The portable
 ; mode is deliberately distinct from SRC_ALPHA-for-alpha, which this device
 ; cannot execute. A disabled draw always clears the hardware blend byte.
 PokeA(@avkZenCommand[0]+29,avkZenBlend(*d\blendMode))
 ; A shader that writes no color returns zero. Blended as premultiplied alpha
 ; that adds nothing and keeps the stored texel to the last bit.
 If avkZenPipelines[pipe]\noColor<>0 : PokeA(@avkZenCommand[0]+29,avkZenBlend(#ANVIL_VK_BLEND_PREMULTIPLIED)) : EndIf
 ; Clockwise on the screen is front unless flag bit 1 turns it around. The
 ; unit culls one side; a draw that culls both sides submits no triangles.
 If *d\cullMode=#VK_CULL_MODE_BACK_BIT : PokeA(@avkZenCommand[0]+30,1) : EndIf
 If *d\cullMode=#VK_CULL_MODE_FRONT_BIT : PokeA(@avkZenCommand[0]+30,2) : EndIf
 If *d\frontFace=#VK_FRONT_FACE_COUNTER_CLOCKWISE : PokeA(@avkZenCommand[0]+31,2) : EndIf
 avkZenCommand[5]=avkZenQueue\list+2560 : avkZenCommand[6]=256
 If avkZenAppendCommand()=0 : ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_DEVICE_LOST) : EndIf
 avkZenBlankCommand() : avkZenCommand[0]=7 : avkZenCommand[1]=meta
 If avkZenAppendCommand()=0 : ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_DEVICE_LOST) : EndIf
 ; Reset r5's hardware texture table even for a following untextured pipeline.
 avkZenBlankCommand() : avkZenCommand[0]=8 : avkZenCommand[1]=texture
 If avkZenAppendCommand()=0 : ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_DEVICE_LOST) : EndIf
 If *d\sampleMask<>0 And *d\depthCompare<>#VK_COMPARE_OP_NEVER+1 And *d\cullMode<>#VK_CULL_MODE_FRONT_AND_BACK
  avkZenBlankCommand() : avkZenCommand[0]=9
  PokeL(@avkZenCommand[0]+16,*d\firstVertex) : PokeL(@avkZenCommand[0]+20,*d\vertexCount) : PokeL(@avkZenCommand[0]+24,*d\instanceCount)
  PokeA(@avkZenCommand[0]+28,AnvilVkPipelineTopology(pipe)-#VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST)
  avkZenCommand[4]=*d\indexBase
  width=0 : If *d\indexType=#VK_INDEX_TYPE_UINT16 : width=2 : EndIf : If *d\indexType=#VK_INDEX_TYPE_UINT32 : width=4 : EndIf
  PokeA(@avkZenCommand[0]+40,width)
  If avkZenAppendCommand()=0 : ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_DEVICE_LOST) : EndIf
 EndIf
 If ZentajiGraphicsSubmit(@avkZenQueue)=0 : ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_DEVICE_LOST) : EndIf
 avkZenPending=1 : avkZenNativeError=0
 ProcedureReturn #ANVIL_VK_JOB_PENDING
EndProcedure
