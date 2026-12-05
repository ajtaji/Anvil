; Image requests use local pointers and bounded arrays in the fixed-size datagram.
Global Dim cqRegionWords.q[#ANVIL_VK_MAX_OPS*SizeOf(VkImageBlit)/8]
Global cqBufferCopies.i, cqBufferRegions.i
Global cqRegionNext.i,cqRegionCount.i,cqRegionCommand.i,cqRegionOp.i
Global cqRegionSrc.i,cqRegionDst.i,cqRegionSrcLayout.i,cqRegionDstLayout.i,cqRegionFilter.i

Procedure.i cqImageRegions(op.i,cmd.i,req.i)
  Protected data.i=req+40, count.i=PeekL(req+12) & $FFFFFFFF, first.i=PeekL(req+28) & $FFFFFFFF
  Protected src.i=PeekI(data), dst.i=PeekI(data+8), sl.i=PeekL(req+16), dl.i=PeekL(req+20), filter.i=PeekL(req+24)
  Protected stride.i=SizeOf(VkBufferImageCopy), n.i, i.i, regions.i=@cqRegionWords[0]
  Protected attachment.VkClearAttachment
  If op=104 : stride=SizeOf(VkImageSubresourceRange) : EndIf
  If op=141 : stride=SizeOf(VkImageResolve) : EndIf
  If op=102 : stride=SizeOf(VkImageCopy) : EndIf
  If op=90 : stride=SizeOf(VkBufferCopy) : EndIf
  If op=67 : stride=SizeOf(VkImageBlit) : EndIf
  If op=86 : stride=SizeOf(VkClearRect) : EndIf
  If count<1 Or count>#ANVIL_VK_MAX_OPS Or first>=count Or first<>cqRegionNext : ProcedureReturn -1 : EndIf
  If first=0
    cqRegionOp=op : cqRegionCommand=cmd : cqRegionCount=count
    cqRegionSrc=src : cqRegionDst=dst : cqRegionSrcLayout=sl : cqRegionDstLayout=dl : cqRegionFilter=filter
  ElseIf op<>cqRegionOp Or cmd<>cqRegionCommand Or count<>cqRegionCount Or src<>cqRegionSrc Or dst<>cqRegionDst Or sl<>cqRegionSrcLayout Or dl<>cqRegionDstLayout Or filter<>cqRegionFilter
    ProcedureReturn -1
  EndIf
  n=(#CQ_REQUEST_BYTES-56)/stride
  If n>count-first : n=count-first : EndIf
  For i=0 To n*stride-4 Step 4
    PokeL(regions+first*stride+i,PeekL(data+16+i))
  Next
  cqRegionNext=first+n
  If cqRegionNext=count
    Select op
      Case 141
        vkCmdResolveImage(cmd,src,sl,dst,dl,count,regions)
      Case 104
        vkCmdClearDepthStencilImage(cmd,src,dl,@dst,count,regions)
      Case 102
        vkCmdCopyImage(cmd,src,sl,dst,dl,count,regions)
      Case 90
        vkCmdCopyBuffer(cmd,src,dst,count,regions)
        cqBufferCopies=cqBufferCopies+1 : cqBufferRegions=cqBufferRegions+count
      Case 86
        attachment\aspectMask=sl : attachment\colorAttachment=dl
        PokeQ(@attachment\clearValue[0],src) : PokeQ(@attachment\clearValue[2],dst)
        vkCmdClearAttachments(cmd,1,@attachment,count,regions)
      Case 65
        vkCmdCopyBufferToImage(cmd,src,dst,dl,count,regions)
        PokeL(#CQ_REPORT+120,PeekL(#CQ_REPORT+120)+1)
      Case 66
        vkCmdCopyImageToBuffer(cmd,src,sl,dst,count,regions)
        PokeL(#CQ_REPORT+124,PeekL(#CQ_REPORT+124)+1)
      Case 67
        vkCmdBlitImage(cmd,src,sl,dst,dl,count,regions,filter)
        PokeL(#CQ_REPORT+116,PeekL(#CQ_REPORT+116)+1)
        PokeL(#CQ_REPORT+128,PeekL(#CQ_REPORT+128)+count)
    EndSelect
    cqRegionNext=0
  EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i cqImageRequest(op.i,token.i,req.i,reply.i)
  Protected data.i=req+40,out.i=reply+16,rc.i,bytes.i,obj.i,slot.i,i.i,nb.i,ni.i,images.i
  Protected a.i=PeekL(req+12) & $FFFFFFFF,b.i=PeekL(req+16) & $FFFFFFFF,c.i=PeekL(req+20) & $FFFFFFFF
  Protected ci.VkImageCreateInfo,*bar.VkImageMemoryBarrier,*buf.VkBufferMemoryBarrier
  Protected sub.VkImageSubresource
  If op=59
    If token=0 Or token<>cqPhysical Or a<>5 : ProcedureReturn -1 : EndIf
    rc=vkGetPhysicalDeviceImageFormatProperties(token,PeekL(data),PeekL(data+8),PeekL(data+16),PeekL(data+24),PeekL(data+32),out)
    bytes=SizeOf(VkImageFormatProperties)
  ElseIf (op>=64 And op<=67) Or op=86 Or op=90 Or op=102 Or op=104 Or op=141
    slot=avkCmdSlot(token)
    If cqDevice=0 Or slot=0 Or avkPoolDev[avkCmdPool[slot]]<>avkDevSlot(cqDevice) : ProcedureReturn -1 : EndIf
    If op=64
      Protected counts.i = PeekL(req+24) & $FFFFFFFF
      Protected nm.i = counts >> 16, buffers.i, *memory.VkMemoryBarrier
      nb = counts & $FFFF : ni = PeekL(req+28) & $FFFFFFFF
      If nm > 8 Or nb > 8 Or ni > 224 / SizeOf(VkImageMemoryBarrier) : ProcedureReturn -1 : EndIf
      buffers = data + nm * SizeOf(VkMemoryBarrier)
      images = buffers + nb * SizeOf(VkBufferMemoryBarrier)
      If images + ni * SizeOf(VkImageMemoryBarrier) > data + 224 : ProcedureReturn -1 : EndIf
      For i=0 To nm-1
        *memory = data + i * SizeOf(VkMemoryBarrier)
        If *memory\pNext : ProcedureReturn -1 : EndIf
      Next
      For i=0 To nb-1
        *buf = buffers + i * SizeOf(VkBufferMemoryBarrier)
        If *buf\pNext : ProcedureReturn -1 : EndIf
      Next
      For i=0 To ni-1
        *bar = images + i * SizeOf(VkImageMemoryBarrier)
        If *bar\pNext : ProcedureReturn -1 : EndIf
      Next
      vkCmdPipelineBarrier(token,a,b,c,nm,data,nb,buffers,ni,images)
    Else
      If cqImageRegions(op,token,req)<>0 : ProcedureReturn -1 : EndIf
    EndIf
  Else
    If token=0 Or token<>cqDevice : ProcedureReturn -1 : EndIf
    Select op
      Case 60
        If a<>13 : ProcedureReturn -1 : EndIf
        ci\sType=#VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO : ci\flags=PeekL(data) : ci\imageType=PeekL(data+8)
        ci\format=PeekL(data+16) : ci\extent\width=PeekL(data+24) : ci\extent\height=PeekL(data+32)
        ci\extent\depth=PeekL(data+40) : ci\mipLevels=PeekL(data+48) : ci\arrayLayers=PeekL(data+56)
        ci\samples=PeekL(data+64) : ci\tiling=PeekL(data+72) : ci\usage=PeekL(data+80)
        ci\sharingMode=PeekL(data+88) : ci\initialLayout=PeekL(data+96)
        rc=vkCreateImage(token,@ci,0,@obj) : PokeI(out,obj) : bytes=8
      Case 61
        If a<>1 : ProcedureReturn -1 : EndIf
        vkDestroyImage(token,PeekI(data),0)
      Case 62
        If a<>1 : ProcedureReturn -1 : EndIf
        vkGetImageMemoryRequirements(token,PeekI(data),out) : bytes=SizeOf(VkMemoryRequirements)
      Case 63
        If a<>3 : ProcedureReturn -1 : EndIf
        rc=vkBindImageMemory(token,PeekI(data),PeekI(data+8),PeekQ(data+16))
      Case 103
        If a<>4 : ProcedureReturn -1 : EndIf
        sub\aspectMask=PeekL(data+8) : sub\mipLevel=PeekL(data+16) : sub\arrayLayer=PeekL(data+24)
        vkGetImageSubresourceLayout(token,PeekI(data),@sub,out) : bytes=SizeOf(VkSubresourceLayout)
      Case 68
        If a<1 Or a>28 : ProcedureReturn -1 : EndIf
        rc=vkResetFences(token,a,data)
      Case 85
        If a<>0 : ProcedureReturn -1 : EndIf
        PokeL(out,V3dCoreRead(#V3D_CLE_BFC) & $FF)
        PokeL(out+4,V3dCoreRead(#V3D_CLE_RFC) & $FF)
        bytes=8
      Case 69
        If a<>0 : ProcedureReturn -1 : EndIf
        PokeL(out,PeekL(#CQ_REPORT+120)) : PokeL(out+4,PeekL(#CQ_REPORT+116))
        PokeL(out+8,PeekL(#CQ_REPORT+128)) : PokeL(out+12,PeekL(#CQ_REPORT+124))
        PokeL(out+16,PeekL(#CQ_REPORT+100)) : PokeL(out+20,PeekL(#CQ_REPORT+104))
        bytes=24
      Default : ProcedureReturn -1
    EndSelect
  EndIf
  PokeL(reply+8,rc) : PokeL(reply+12,0)
  ProcedureReturn 16+bytes
EndProcedure
