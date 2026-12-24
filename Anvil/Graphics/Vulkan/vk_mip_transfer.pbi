; SPDX-License-Identifier: MIT

; Mip transfers share the queue and memory ownership of other transfer jobs.
; The core records coordinates and refs, and the backend interprets tiling.

CompilerIf #ANVIL_VK_GENERAL = 0

Procedure.i avkMipTransferLayer(*sub.VkImageSubresourceLayers,*pos.VkOffset3D,*size.VkExtent3D,img.i)
  Define layer.i=avkU32(@*sub\baseArrayLayer),count.i=avkU32(@*sub\layerCount),level.i=avkU32(@*sub\mipLevel)
  If level>=avkImgLevels[img] Or layer>=avkImgLayers[img] Or count<1 Or count>avkImgLayers[img]-layer : ProcedureReturn 0 : EndIf
  If *sub\aspectMask<>avkImageAspect(avkImgFormat[img]) Or *pos\z<>0 Or *size\depth<>1 : ProcedureReturn 0 : EndIf
  If *pos\x<0 Or *pos\y<0 Or *size\width<1 Or *size\height<1 : ProcedureReturn 0 : EndIf
  Define right.i=avkMipDimension(avkImgW[img],level),bottom.i=avkMipDimension(avkImgH[img],level)
  If *pos\x>right-*size\width Or *pos\y>bottom-*size\height : ProcedureReturn 0 : EndIf
  If avkEtc2BlockBytes(avkImgFormat[img])
    If ((*pos\x | *pos\y) & 3) Or ((*size\width & 3) And *pos\x+*size\width<>right) Or ((*size\height & 3) And *pos\y+*size\height<>bottom)
      ProcedureReturn 0
    EndIf
  EndIf
  ProcedureReturn 1
EndProcedure

Procedure.i avkMipTransferSurface(index.i,*surface.AnvilVkColorCopySurface)
  Define img.i=avkRefSlot[index]
  Define *slice.AnvilVkBackendImagePlan=@avkImgMipPlan[avkMipIndex(img,avkRefMip[index])]
  *surface\base=avkImageSubresourceAddress(avkRefImage[index],avkRefLayer[index],avkRefMip[index])
  *surface\bytes=*slice\bytes : *surface\pitch=*slice\rowPitch
  *surface\layout=*slice\backendLayout : *surface\paddedHeight=*slice\paddedHeight
  ProcedureReturn Bool(*surface\base>0 And *surface\bytes>0)
EndProcedure

Procedure.i avkMipTransferResolve(c.i,o.i)
  Define *p.AnvilVkBackendColorCopy=@avkOpMipTransfer[o], span.i
  Define copy.AnvilVkBackendImageCopy, d.i=avkPoolDev[avkCmdPool[c]]
  If *p\kind=#ANVIL_VK_MIP_UPLOAD
    span=(*p\height-1)* *p\source\pitch+*p\width* *p\blockBytes
    If avkTransferBufferResolve(avkOpBuffer[o],d,#VK_BUFFER_USAGE_TRANSFER_SRC_BIT,avkOpBufferOffset[o],span,@*p\source\base)=0 : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
    *p\source\bytes=span
  ElseIf *p\kind<>#ANVIL_VK_MIP_CLEAR
    If avkMipTransferSurface(avkRefIndex(c,avkOpRef[o]),@*p\source)=0 : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
  EndIf
  If *p\kind=#ANVIL_VK_MIP_READBACK
    span=(*p\height-1)* *p\destination\pitch+*p\width* *p\blockBytes
    If avkTransferBufferResolve(avkOpBuffer[o],d,#VK_BUFFER_USAGE_TRANSFER_DST_BIT,avkOpBufferOffset[o],span,@*p\destination\base)=0 : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
    *p\destination\bytes=span
  Else
    If avkMipTransferSurface(avkRefIndex(c,avkOpDstRef[o]),@*p\destination)=0 : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
  EndIf
  copy\colorCopy=*p
  ProcedureReturn avkBackendImageCopyValidate(@copy)
EndProcedure

Procedure.i avkMipTransferRef(c.i,image.i,img.i,*sub.VkImageSubresourceLayers,layerOffset.i,layout.i)
  Define ref.i=avkCbMipRef(c,image,img, *sub\baseArrayLayer+layerOffset,*sub\mipLevel)
  If ref<0 : ProcedureReturn ref : EndIf
  If avkRefClaim(c,ref,layout)=0 : ProcedureReturn -1 : EndIf
  ProcedureReturn ref
EndProcedure

; Region geometry has already been checked. Compare the source and
; destination unions so an earlier write cannot overwrite a later read.
Procedure.i avkMipSameImageCopyDisjoint(*regions.VkImageCopy,count.i)
  Define i.i,j.i,*source.VkImageCopy,*dest.VkImageCopy
  For i=0 To count-1
    *source=*regions+i*SizeOf(VkImageCopy)
    For j=0 To count-1
      *dest=*regions+j*SizeOf(VkImageCopy)
      If *source\srcSubresource\mipLevel<>*dest\dstSubresource\mipLevel : Continue : EndIf
      If *source\srcSubresource\baseArrayLayer>=*dest\dstSubresource\baseArrayLayer+*dest\dstSubresource\layerCount : Continue : EndIf
      If *dest\dstSubresource\baseArrayLayer>=*source\srcSubresource\baseArrayLayer+*source\srcSubresource\layerCount : Continue : EndIf
      If *source\srcOffset\x>=*dest\dstOffset\x+*dest\extent\width Or *dest\dstOffset\x>=*source\srcOffset\x+*source\extent\width : Continue : EndIf
      If *source\srcOffset\y<*dest\dstOffset\y+*dest\extent\height And *dest\dstOffset\y<*source\srcOffset\y+*source\extent\height
        ProcedureReturn 0
      EndIf
    Next
  Next
  ProcedureReturn 1
EndProcedure

Procedure.i avkMipTransferRegions(c.i,kind.i,srcImage.i,srcLayout.i,dstImage.i,dstLayout.i,buffer.i,count.i,*regions)
  Define src.i=avkImgSlot(srcImage),dst.i=avkImgSlot(dstImage),d.i=avkPoolDev[avkCmdPool[c]]
  Define *srcSub.VkImageSubresourceLayers,*dstSub.VkImageSubresourceLayers,*size.VkExtent3D
  Define *srcPos.VkOffset3D,*dstPos.VkOffset3D,*r.VkBufferImageCopy,*im.VkImageCopy,*p.AnvilVkBackendColorCopy
  Define i.i,layer.i,layerCount.i,ref.i,op.i,pitch.i,imageHeight.i,layerStride.i
  Define blockExtent.i=1,blockBytes.i=4
  Define srcBytes.i=avkTiledTransferBytes(avkImgFormat[src]),dstBytes.i=avkTiledTransferBytes(avkImgFormat[dst])
  If avkEtc2BlockBytes(avkImgFormat[src]) Or avkEtc2BlockBytes(avkImgFormat[dst]) : blockExtent=4 : EndIf
  If srcBytes : blockBytes=srcBytes : ElseIf dstBytes : blockBytes=dstBytes : EndIf
  ; An image copy takes four samples as the two by two texels that hold them.
  Define samples.i=#VK_SAMPLE_COUNT_1_BIT,scale.i=1
  If kind=#ANVIL_VK_MIP_IMAGE_COPY And src : samples=avkImgSamples[src] : EndIf
  If samples=#VK_SAMPLE_COUNT_4_BIT : scale=2 : EndIf
  If kind<>#ANVIL_VK_MIP_UPLOAD
    If src=0 Or avkImgDev[src]<>d Or avkImgBound[src]=0 Or avkImgSamples[src]<>samples Or (srcBytes=0 And avkImageTexelBytes(avkImgFormat[src])<>4) Or (avkImgUsage[src] & #VK_IMAGE_USAGE_TRANSFER_SRC_BIT)=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    If srcLayout<>#VK_IMAGE_LAYOUT_GENERAL And srcLayout<>#VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  EndIf
  If kind<>#ANVIL_VK_MIP_READBACK
    If dst=0 Or avkImgDev[dst]<>d Or avkImgBound[dst]=0 Or avkImgSamples[dst]<>samples Or (dstBytes=0 And avkImageTexelBytes(avkImgFormat[dst])<>4) Or (avkImgUsage[dst] & #VK_IMAGE_USAGE_TRANSFER_DST_BIT)=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    If dstLayout<>#VK_IMAGE_LAYOUT_GENERAL And dstLayout<>#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  EndIf
  If kind=#ANVIL_VK_MIP_IMAGE_COPY
    If srcBytes<>dstBytes
      If blockExtent<>1 Or avkImageTexelBytes(avkImgFormat[src])<>avkImageTexelBytes(avkImgFormat[dst])
        ProcedureReturn #ANVIL_VK_ERR_ARGS
      EndIf
    EndIf
    If (avkImageAspect(avkImgFormat[src])<>#VK_IMAGE_ASPECT_COLOR_BIT Or avkImageAspect(avkImgFormat[dst])<>#VK_IMAGE_ASPECT_COLOR_BIT) And avkImgFormat[src]<>avkImgFormat[dst]
      ProcedureReturn #ANVIL_VK_ERR_ARGS
    EndIf
  EndIf
  For i=0 To count-1
    If kind=#ANVIL_VK_MIP_IMAGE_COPY
      *im=*regions+i*SizeOf(VkImageCopy) : *size=@*im\extent
      *srcSub=@*im\srcSubresource : *srcPos=@*im\srcOffset
      *dstSub=@*im\dstSubresource : *dstPos=@*im\dstOffset
      layerCount=avkU32(@*srcSub\layerCount)
      If layerCount<>avkU32(@*dstSub\layerCount) : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    Else
      *r=*regions+i*SizeOf(VkBufferImageCopy) : *size=@*r\imageExtent
      If *size\width<1 Or *size\height<1 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
      If *r\bufferOffset<0 Or (*r\bufferOffset & (blockBytes-1)) : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
      pitch=avkU32(@*r\bufferRowLength) : imageHeight=avkU32(@*r\bufferImageHeight)
      If (pitch | imageHeight) & (blockExtent-1) : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
      If pitch=0 : pitch=*size\width : EndIf
      If imageHeight=0 : imageHeight=*size\height : EndIf
      If pitch<*size\width Or imageHeight<*size\height Or pitch>$3FFFFFFF : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
      pitch=((pitch+blockExtent-1)/blockExtent)*blockBytes
      imageHeight=(imageHeight+blockExtent-1)/blockExtent
      layerStride=0
      layerCount=avkU32(@*r\imageSubresource\layerCount)
      If layerCount>1
        Define bufferSize.i=avkBufSize[avkBufSlot(buffer)]
        If *r\bufferOffset>=bufferSize Or imageHeight>(bufferSize-1-*r\bufferOffset)/(layerCount-1)/pitch : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
        layerStride=pitch*imageHeight
      EndIf
      If kind=#ANVIL_VK_MIP_UPLOAD
        *dstSub=@*r\imageSubresource : *dstPos=@*r\imageOffset
      Else
        *srcSub=@*r\imageSubresource : *srcPos=@*r\imageOffset
      EndIf
    EndIf
    If *srcSub
      If avkMipTransferLayer(*srcSub,*srcPos,*size,src)=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    EndIf
    If *dstSub
      If avkMipTransferLayer(*dstSub,*dstPos,*size,dst)=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    EndIf
    For layer=0 To layerCount-1
      op=avkOpAppend(c,#ANVIL_VK_OP_MIP_TRANSFER)
      If op=0 : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
      *p=@avkOpMipTransfer[op] : *p\kind=kind : *p\blockBytes=blockBytes
      *p\width=scale*((*size\width+blockExtent-1)/blockExtent) : *p\height=scale*((*size\height+blockExtent-1)/blockExtent)
      If *srcSub
        ref=avkMipTransferRef(c,srcImage,src,*srcSub,layer,srcLayout)
        If ref<0 : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
        avkOpRef[op]=ref : *p\source\x=scale*(*srcPos\x/blockExtent) : *p\source\y=scale*(*srcPos\y/blockExtent)
      EndIf
      If *dstSub
        ref=avkMipTransferRef(c,dstImage,dst,*dstSub,layer,dstLayout)
        If ref<0 : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
        avkOpDstRef[op]=ref : *p\destination\x=scale*(*dstPos\x/blockExtent) : *p\destination\y=scale*(*dstPos\y/blockExtent)
      EndIf
      If kind<>#ANVIL_VK_MIP_IMAGE_COPY
        avkOpBuffer[op]=buffer : avkOpBufferOffset[op]=*r\bufferOffset+layer*layerStride
        If kind=#ANVIL_VK_MIP_UPLOAD
          *p\source\pitch=pitch : *p\source\layout=0 : *p\source\x=0 : *p\source\y=0
        Else
          *p\destination\pitch=pitch : *p\destination\layout=0 : *p\destination\x=0 : *p\destination\y=0
        EndIf
      EndIf
      If avkMipTransferResolve(c,op)<>#VK_SUCCESS : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    Next
  Next
  If kind=#ANVIL_VK_MIP_IMAGE_COPY And srcImage=dstImage And count>1
    If avkMipSameImageCopyDisjoint(*regions,count)=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure avkRecordMipTransfer(c.i,kind.i,srcImage.i,srcLayout.i,dstImage.i,dstLayout.i,buffer.i,count.i,*regions)
  Define rc.i=avkMipTransferRegions(c,kind,srcImage,srcLayout,dstImage,dstLayout,buffer,count,*regions)
  If rc<>#VK_SUCCESS : avkCbFail(c,rc,"The mip image transfer has an invalid region, layout or memory span.") : EndIf
EndProcedure

; The pattern is sixteen bytes of repeated texels in the image's storage format.
Procedure avkRecordMipClearRanges(c.i,image.i,img.i,layout.i,*pattern,count.i,*ranges.VkImageSubresourceRange)
  Define i.i,layer.i,level.i,baseLayer.i,layers.i,baseLevel.i,levels.i,k.i,op.i,word.i
  Define *p.AnvilVkBackendColorCopy,*range.VkImageSubresourceRange
  Define blockBytes.i=avkImageTexelBytes(avkImgFormat[img])
  For i=0 To count-1
    *range=*ranges+i*SizeOf(VkImageSubresourceRange)
    baseLayer=avkU32(@*range\baseArrayLayer) : layers=avkU32(@*range\layerCount)
    baseLevel=avkU32(@*range\baseMipLevel) : levels=avkU32(@*range\levelCount)
    If layers=#VK_REMAINING_ARRAY_LAYERS : layers=avkImgLayers[img]-baseLayer : EndIf
    If levels=#VK_REMAINING_MIP_LEVELS : levels=avkImgLevels[img]-baseLevel : EndIf
    If *range\aspectMask<>avkImageAspect(avkImgFormat[img]) Or baseLayer>=avkImgLayers[img] Or layers<1 Or layers>avkImgLayers[img]-baseLayer Or baseLevel>=avkImgLevels[img] Or levels<1 Or levels>avkImgLevels[img]-baseLevel
      avkCbFail(c,#ANVIL_VK_ERR_ARGS,"The clear range exceeds the image subresources.") : ProcedureReturn
    EndIf
    For level=baseLevel To baseLevel+levels-1
      For layer=baseLayer To baseLayer+layers-1
        k=avkCbMipRef(c,image,img,layer,level)
        If k<0
          avkCbFail(c,#VK_ERROR_OUT_OF_HOST_MEMORY,"The clear exhausted image references.") : ProcedureReturn
        EndIf
        If avkRefClaim(c,k,layout)=0
          avkCbFail(c,#ANVIL_VK_ERR_STATE,"The selected mip level is in a different layout.") : ProcedureReturn
        EndIf
        op=avkOpAppend(c,#ANVIL_VK_OP_MIP_TRANSFER)
        If op=0
          avkCbFail(c,#VK_ERROR_OUT_OF_HOST_MEMORY,"The clear exhausted command storage.") : ProcedureReturn
        EndIf
        avkOpDstRef[op]=k
        *p=@avkOpMipTransfer[op] : *p\kind=#ANVIL_VK_MIP_CLEAR : *p\blockBytes=blockBytes
        For word=0 To 3 : *p\pattern[word]=PeekL(*pattern+4*word) : Next
        *p\width=avkMipDimension(avkImgW[img],level) : *p\height=avkMipDimension(avkImgH[img],level)
        *p\destination\x=0 : *p\destination\y=0
      Next
    Next
  Next
EndProcedure

CompilerEndIf
