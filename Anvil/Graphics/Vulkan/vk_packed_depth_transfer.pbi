CompilerIf #ANVIL_VK_GENERAL = 0

; Transfers between a packed attachment and the depth or stencil plane of
; a Vulkan buffer have distinct pitches and texel sizes on the two sides.
Procedure.i avkPackedRowBytes(*p.AnvilVkBackendPackedCopy,source.i)
  If *p\aspects=#VK_IMAGE_ASPECT_STENCIL_BIT
    If (source And *p\kind=#ANVIL_VK_PACKED_UPLOAD) Or (source=0 And *p\kind=#ANVIL_VK_PACKED_READBACK)
      ProcedureReturn *p\width
    EndIf
  EndIf
  ProcedureReturn *p\width*4
EndProcedure

Procedure.i avkPackedResolve(c.i,o.i)
  Define *p.AnvilVkBackendPackedCopy=@avkOpPacked[o], copy.AnvilVkBackendImageCopy
  Define d.i=avkPoolDev[avkCmdPool[c]], image.i,img.i,span.i
  If (avkBackendCaps() & #ANVIL_VK_CAP_PACKED_DEPTH_TRANSFER)=0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
  span=(*p\height-1) * *p\sourcePitch+avkPackedRowBytes(*p,1)
  If *p\kind=#ANVIL_VK_PACKED_UPLOAD
    If avkTransferBufferResolve(avkOpBuffer[o],d,#VK_BUFFER_USAGE_TRANSFER_SRC_BIT,avkOpBufferOffset[o],span,@*p\sourceBase)=0 : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
  Else
    image=avkRefImage[avkRefIndex(c,avkOpRef[o])] : img=avkImgSlot(image)
    If img=0 Or avkImgBound[img]=0 Or avkOpBufferOffset[o]>avkImgSize[img]-span : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
    *p\sourceBase=AnvilVkImageAddress(image)+avkOpBufferOffset[o]
  EndIf
  span=(*p\height-1) * *p\destinationPitch+avkPackedRowBytes(*p,0)
  If *p\kind=#ANVIL_VK_PACKED_READBACK
    If avkTransferBufferResolve(avkOpBuffer[o],d,#VK_BUFFER_USAGE_TRANSFER_DST_BIT,avkOpDstOffset[o],span,@*p\destinationBase)=0 : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
  Else
    image=avkRefImage[avkRefIndex(c,avkOpDstRef[o])] : img=avkImgSlot(image)
    If img=0 Or avkImgBound[img]=0 Or avkOpDstOffset[o]>avkImgSize[img]-span : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
    *p\destinationBase=AnvilVkImageAddress(image)+avkOpDstOffset[o]
  EndIf
  copy\packed=*p
  ProcedureReturn avkBackendImageCopyValidate(@copy)
EndProcedure

Procedure.i avkPackedImageOffset(img.i,*sub.VkImageSubresourceLayers,*pos.VkOffset3D,*size.VkExtent3D)
  If *sub\mipLevel Or *sub\baseArrayLayer Or *sub\layerCount<>1 Or *pos\z Or *size\depth<>1 : ProcedureReturn -1 : EndIf
  If *size\width<1 Or *size\height<1 Or *pos\x<0 Or *pos\y<0 : ProcedureReturn -1 : EndIf
  If *pos\x>avkImgW[img]-*size\width Or *pos\y>avkImgH[img]-*size\height : ProcedureReturn -1 : EndIf
  If *sub\aspectMask=0 Or (*sub\aspectMask & (~avkImageAspect(avkImgFormat[img]))) : ProcedureReturn -1 : EndIf
  Define scale.i=1
  If avkImgSamples[img]=#VK_SAMPLE_COUNT_4_BIT : scale=2 : EndIf
  ProcedureReturn (*pos\y*avkImgPitch[img]+*pos\x*4)*scale
EndProcedure

Procedure.i avkPackedOverlap(*source.AnvilVkBackendPackedCopy,*destination.AnvilVkBackendPackedCopy)
  ProcedureReturn avkImageRowsOverlap(*source\sourceBase,*source\sourcePitch,avkPackedRowBytes(*source,1),*source\height,*destination\destinationBase,*destination\destinationPitch,avkPackedRowBytes(*destination,0),*destination\height)
EndProcedure

Procedure.i avkPackedCopyRegions(c.i,kind.i,srcImage.i,srcLayout.i,dstImage.i,dstLayout.i,buffer.i,count.i,*regions)
  Define src.i=avkImgSlot(srcImage),dst.i=avkImgSlot(dstImage),d.i=avkPoolDev[avkCmdPool[c]]
  Define srcRef.i,dstRef.i,i.i,o.i,prior.i,first.i,srcOffset.i,dstOffset.i,bufferPitch.i,unit.i
  Define *p.AnvilVkBackendPackedCopy,*r.VkBufferImageCopy,*im.VkImageCopy,*extent.VkExtent3D,aspects.i
  If kind<>#ANVIL_VK_PACKED_UPLOAD
    If src=0 Or avkImgDev[src]<>d Or avkImgBound[src]=0 Or (avkImgUsage[src] & #VK_IMAGE_USAGE_TRANSFER_SRC_BIT)=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    If srcLayout<>#VK_IMAGE_LAYOUT_GENERAL And srcLayout<>#VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    srcRef=avkCbRef(c,srcImage,src)
    If srcRef<0 : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
    If avkRefClaim(c,srcRef,srcLayout)=0 : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
  EndIf
  If kind<>#ANVIL_VK_PACKED_READBACK
    If dst=0 Or avkImgDev[dst]<>d Or avkImgBound[dst]=0 Or (avkImgUsage[dst] & #VK_IMAGE_USAGE_TRANSFER_DST_BIT)=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    If dstLayout<>#VK_IMAGE_LAYOUT_GENERAL And dstLayout<>#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    dstRef=avkCbRef(c,dstImage,dst)
    If dstRef<0 : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
    If avkRefClaim(c,dstRef,dstLayout)=0 : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
  EndIf
  Define scale.i=1
  If kind=#ANVIL_VK_PACKED_IMAGE_COPY
    If avkImgFormat[src]<>avkImgFormat[dst] Or avkImgSamples[src]<>avkImgSamples[dst] : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    If avkImgSamples[src]=#VK_SAMPLE_COUNT_4_BIT : scale=2 : EndIf
  ElseIf avkImgSamples[src]=#VK_SAMPLE_COUNT_4_BIT Or avkImgSamples[dst]=#VK_SAMPLE_COUNT_4_BIT
    ProcedureReturn #ANVIL_VK_ERR_ARGS
  EndIf
  For i=0 To count-1
    If kind=#ANVIL_VK_PACKED_IMAGE_COPY
      *im=*regions+i*SizeOf(VkImageCopy) : *extent=@*im\extent : aspects=*im\srcSubresource\aspectMask
      If aspects<>*im\dstSubresource\aspectMask : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
      srcOffset=avkPackedImageOffset(src,@*im\srcSubresource,@*im\srcOffset,*extent)
      dstOffset=avkPackedImageOffset(dst,@*im\dstSubresource,@*im\dstOffset,*extent)
    Else
      *r=*regions+i*SizeOf(VkBufferImageCopy) : *extent=@*r\imageExtent : aspects=*r\imageSubresource\aspectMask
      If aspects<>#VK_IMAGE_ASPECT_DEPTH_BIT And aspects<>#VK_IMAGE_ASPECT_STENCIL_BIT : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
      If *r\bufferOffset<0 Or (*r\bufferOffset & 3) : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
      unit=4 : If aspects=#VK_IMAGE_ASPECT_STENCIL_BIT : unit=1 : EndIf
      bufferPitch=*extent\width*unit
      If *r\bufferRowLength
        If avkU32(@*r\bufferRowLength)<avkU32(@*extent\width) : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
        bufferPitch=avkU32(@*r\bufferRowLength)*unit
      EndIf
      If *r\bufferImageHeight And avkU32(@*r\bufferImageHeight)<avkU32(@*extent\height) : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
      If kind=#ANVIL_VK_PACKED_UPLOAD
        srcOffset=*r\bufferOffset : dstOffset=avkPackedImageOffset(dst,@*r\imageSubresource,@*r\imageOffset,*extent)
      Else
        srcOffset=avkPackedImageOffset(src,@*r\imageSubresource,@*r\imageOffset,*extent) : dstOffset=*r\bufferOffset
      EndIf
    EndIf
    If srcOffset<0 Or dstOffset<0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    o=avkOpAppend(c,#ANVIL_VK_OP_PACKED_COPY) : If o=0 : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
    If i=0 : first=o : EndIf
    avkOpRef[o]=srcRef : avkOpDstRef[o]=dstRef : avkOpBuffer[o]=buffer
    avkOpBufferOffset[o]=srcOffset : avkOpDstOffset[o]=dstOffset
    *p=@avkOpPacked[o] : *p\kind=kind : *p\aspects=aspects : *p\width=*extent\width*scale : *p\height=*extent\height*scale
    *p\sourcePitch=avkImgPitch[src] : *p\destinationPitch=avkImgPitch[dst]
    If kind=#ANVIL_VK_PACKED_UPLOAD : *p\sourcePitch=bufferPitch : EndIf
    If kind=#ANVIL_VK_PACKED_READBACK : *p\destinationPitch=bufferPitch : EndIf
    If avkPackedResolve(c,o)<>#VK_SUCCESS : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    prior=first
    While prior<>0
      If avkPackedOverlap(*p,@avkOpPacked[prior]) Or avkPackedOverlap(@avkOpPacked[prior],*p) : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
      prior=avkOpNext[prior]
    Wend
  Next
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure avkPackedRecordCopy(c.i,kind.i,srcImage.i,srcLayout.i,dstImage.i,dstLayout.i,buffer.i,count.i,*regions)
  Define rc.i=avkPackedCopyRegions(c,kind,srcImage,srcLayout,dstImage,dstLayout,buffer,count,*regions)
  If rc<>#VK_SUCCESS : avkCbFail(c,rc,"Invalid or unavailable packed depth/stencil transfer.") : EndIf
EndProcedure

CompilerEndIf
