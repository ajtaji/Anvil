#CQ_COLOR_TARGET_MAX = 4
#CQ_PASS_ATTACHMENT_MAX = 2*#CQ_COLOR_TARGET_MAX+1
Global Dim cqPassAttachments.VkAttachmentDescription[#CQ_PASS_ATTACHMENT_MAX]
Global cqPassAttachmentCount.i, cqPassAttachmentTotal.i, cqPassAttachmentDevice.i

Procedure.i cqDrawRequest(op.i, token.i, req.i, reply.i)
  Protected data.i=req+40, n.i=PeekL(req+12), obj.i, rc.i, bytes.i
  Protected view.VkImageViewCreateInfo, pass.VkRenderPassCreateInfo, fb.VkFramebufferCreateInfo
  Protected Dim att.VkAttachmentDescription[2]
  Protected depthRef.VkAttachmentReference, sub.VkSubpassDescription, ref.VkAttachmentReference
  Protected begin.VkRenderPassBeginInfo, range.VkImageSubresourceRange, rect.VkClearRect, clear.VkClearAttachment
  Protected Dim rgba.l[8]
  Protected Dim views.i[#CQ_PASS_ATTACHMENT_MAX]
  Protected c.i, i.i, count.i
  If cqDevice=0 : ProcedureReturn -1 : EndIf
  If op>=77 And op<>143 And op<>144 And op<>145
    c=avkCmdSlot(token)
    If c=0 Or avkPoolDev[avkCmdPool[c]]<>avkDevSlot(cqDevice) : ProcedureReturn -1 : EndIf
  ElseIf token<>cqDevice
    ProcedureReturn -1
  EndIf
  Select op
    Case 71
      If n<>13 : ProcedureReturn -1 : EndIf
      view\sType=#VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO : view\flags=PeekL(data)
      view\image=PeekI(data+8) : view\viewType=PeekL(data+16) : view\format=PeekL(data+24)
      view\components\r=PeekL(data+32) : view\components\g=PeekL(data+40)
      view\components\b=PeekL(data+48) : view\components\a=PeekL(data+56)
      view\subresourceRange\aspectMask=PeekL(data+64) : view\subresourceRange\baseMipLevel=PeekL(data+72)
      view\subresourceRange\levelCount=PeekL(data+80) : view\subresourceRange\baseArrayLayer=PeekL(data+88)
      view\subresourceRange\layerCount=PeekL(data+96)
      rc=vkCreateImageView(token,@view,0,@obj) : bytes=8
    Case 73
      If n<>14 And n<>16 And n<>25 And n<>26 : ProcedureReturn -1 : EndIf
      If n=26 And PeekI(data+200)<>1 : ProcedureReturn -1 : EndIf
      pass\sType=#VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO : pass\flags=PeekL(data)
      pass\attachmentCount=1 : pass\pAttachments=@att[0] : pass\subpassCount=1 : pass\pSubpasses=@sub
      For i=0 To 8 : PokeL(@att[0]+i*4,PeekL(data+8+i*8)) : Next
      If n=25 Or n=26
        For i=0 To 8 : PokeL(@att[1]+i*4,PeekL(data+112+i*8)) : Next
        depthRef\attachment=PeekL(data+184) : depthRef\layout=PeekL(data+192)
        If n=26
          sub\pResolveAttachments=@depthRef
        Else
          sub\pDepthStencilAttachment=@depthRef
        EndIf
        pass\attachmentCount=2
      EndIf
      sub\flags=PeekL(data+80) : sub\pipelineBindPoint=PeekL(data+88) : sub\colorAttachmentCount=1 : sub\pColorAttachments=@ref
      ref\attachment=PeekL(data+96) : ref\layout=PeekL(data+104)
      If n=16
        sub\colorAttachmentCount=0 : sub\pColorAttachments=0
        depthRef\attachment=PeekL(data+112) : depthRef\layout=PeekL(data+120)
        sub\pDepthStencilAttachment=@depthRef
      EndIf
      rc=vkCreateRenderPass(token,@pass,0,@obj) : bytes=8
    Case 142 ; vkCmdNextSubpass
      If n<>1 : ProcedureReturn -1 : EndIf
      vkCmdNextSubpass(token,PeekL(data))
    Case 143 ; attachments, pointer-free subpass records, then dependencies
      Protected phases.i=avkU32(req+16),deps.i=avkU32(req+20),cursor.i
      Protected Dim sections.VkSubpassDescription[7]
      If n<0 Or n>2 Or phases<1 Or phases>6 Or deps>6 : ProcedureReturn -1 : EndIf
      If n*SizeOf(VkAttachmentDescription)+(phases+deps)*28>224 : ProcedureReturn -1 : EndIf
      pass\sType=#VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO : pass\flags=PeekL(req+24)
      pass\attachmentCount=n : cursor=data+n*SizeOf(VkAttachmentDescription)
      If n : pass\pAttachments=data : EndIf
      pass\subpassCount=phases : pass\pSubpasses=@sections[0]
      For i=0 To phases-1
        sections[i]\flags=PeekL(cursor) : sections[i]\pipelineBindPoint=PeekL(cursor+4)
        sections[i]\colorAttachmentCount=PeekL(cursor+8)
        If sections[i]\colorAttachmentCount>1 Or sections[i]\colorAttachmentCount<0 : ProcedureReturn -1 : EndIf
        If sections[i]\colorAttachmentCount : sections[i]\pColorAttachments=cursor+12 : EndIf
        If avkU32(cursor+20)<>$FFFFFFFF : sections[i]\pDepthStencilAttachment=cursor+20 : EndIf
        cursor=cursor+28
      Next
      pass\dependencyCount=deps : pass\pDependencies=cursor
      rc=vkCreateRenderPass(token,@pass,0,@obj) : bytes=8
    Case 144 ; staged VkAttachmentDescription records for one request
      Protected offset.i=avkU32(req+16), total.i=avkU32(req+20)
      If offset=0
        cqPassAttachmentCount=0 : cqPassAttachmentTotal=total : cqPassAttachmentDevice=token
      EndIf
      If token<>cqPassAttachmentDevice Or total<>cqPassAttachmentTotal Or offset<>cqPassAttachmentCount
        ProcedureReturn -1
      EndIf
      If n<1 Or n*SizeOf(VkAttachmentDescription)>224 Or total>#CQ_PASS_ATTACHMENT_MAX Or offset+n>total
        ProcedureReturn -1
      EndIf
      For i=0 To n*SizeOf(VkAttachmentDescription)-4 Step 4
        PokeL(@cqPassAttachments[offset]+i,PeekL(data+i))
      Next
      cqPassAttachmentCount=offset+n
    Case 145 ; consume staged descriptions and ordered color and resolve references
      Protected targets.i=avkU32(req+16), attached.i=cqPassAttachmentCount
      cqPassAttachmentCount=0
      If n<1 Or n<>attached Or n<>cqPassAttachmentTotal Or token<>cqPassAttachmentDevice
        ProcedureReturn -1
      EndIf
      If targets<1 Or targets>#CQ_COLOR_TARGET_MAX : ProcedureReturn -1 : EndIf
      pass\sType=#VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO : pass\flags=PeekL(req+20)
      pass\attachmentCount=n : pass\pAttachments=@cqPassAttachments[0]
      pass\subpassCount=1 : pass\pSubpasses=@sub
      sub\flags=PeekL(data) : sub\pipelineBindPoint=PeekL(data+4)
      sub\colorAttachmentCount=targets : sub\pColorAttachments=data+8
      sub\pResolveAttachments=data+8+8*#CQ_COLOR_TARGET_MAX
      sub\pDepthStencilAttachment=data+8+16*#CQ_COLOR_TARGET_MAX
      rc=vkCreateRenderPass(token,@pass,0,@obj) : bytes=8
    Case 75
      If n<5 Or n>5+#CQ_PASS_ATTACHMENT_MAX : ProcedureReturn -1 : EndIf
      fb\sType=#VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO : fb\flags=PeekL(data)
      fb\renderPass=PeekI(data+8) : fb\attachmentCount=n-5
      Define extentOffset.i=16
      If n>5
        fb\pAttachments=@views[0] : views[0]=PeekI(data+16)
        For i=1 To n-6 : views[i]=PeekI(data+(5+i)*8) : Next
        extentOffset=24
      EndIf
      fb\width=PeekL(data+extentOffset) : fb\height=PeekL(data+extentOffset+8) : fb\layers=PeekL(data+extentOffset+16)
      rc=vkCreateFramebuffer(token,@fb,0,@obj) : bytes=8
    Case 72,74,76
      If n<>1 : ProcedureReturn -1 : EndIf
      Select op
        Case 72 : vkDestroyImageView(token,PeekI(data),0)
        Case 74 : vkDestroyRenderPass(token,PeekI(data),0)
        Case 76 : vkDestroyFramebuffer(token,PeekI(data),0)
      EndSelect
    Case 77
      If n<>11 : ProcedureReturn -1 : EndIf
      For i=0 To 3 : rgba[i]=PeekL(data+16+i*8) : Next
      range\aspectMask=PeekL(data+48) : range\baseMipLevel=PeekL(data+56) : range\levelCount=PeekL(data+64)
      range\baseArrayLayer=PeekL(data+72) : range\layerCount=PeekL(data+80)
      vkCmdClearColorImage(token,PeekI(data),PeekL(data+8),@rgba[0],1,@range)
    Case 78
      If (n<>12 And n<>16) Or (PeekL(data+56) & $FFFFFFFF)>2 Or (PeekL(data+56)=2 And n<>16) : ProcedureReturn -1 : EndIf
      begin\sType=#VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO : begin\renderPass=PeekI(data) : begin\framebuffer=PeekI(data+8)
      begin\renderArea\offset\x=PeekL(data+16) : begin\renderArea\offset\y=PeekL(data+24)
      begin\renderArea\extent\width=PeekL(data+32) : begin\renderArea\extent\height=PeekL(data+40)
      begin\clearValueCount=PeekL(data+56)
      If begin\clearValueCount
        For i=0 To begin\clearValueCount*4-1 : rgba[i]=PeekL(data+64+i*8) : Next
        begin\pClearValues=@rgba[0]
      EndIf
      vkCmdBeginRenderPass(token,@begin,PeekL(data+48))
    Case 146 ; packed VkClearValue words for three or more attachments
      If n<3 Or n>#CQ_PASS_ATTACHMENT_MAX : ProcedureReturn -1 : EndIf
      begin\sType=#VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO : begin\renderPass=PeekI(data) : begin\framebuffer=PeekI(data+8)
      begin\renderArea\offset\x=PeekL(data+16) : begin\renderArea\offset\y=PeekL(data+24)
      begin\renderArea\extent\width=PeekL(data+32) : begin\renderArea\extent\height=PeekL(data+40)
      begin\clearValueCount=n : begin\pClearValues=data+56
      vkCmdBeginRenderPass(token,@begin,PeekL(data+48))
    Case 147 ; layout handle and packed push-constant bytes
      If n<1 Or n>216 : ProcedureReturn -1 : EndIf
      vkCmdPushConstants(token,PeekI(data),avkU32(req+20),avkU32(req+16),n,data+8)
    Case 79
      If n<>0 : ProcedureReturn -1 : EndIf
      vkCmdEndRenderPass(token)
    Case 80
      If n<>12 : ProcedureReturn -1 : EndIf
      clear\aspectMask=PeekL(data) : clear\colorAttachment=PeekL(data+8)
      For i=0 To 3 : clear\clearValue[i]=PeekL(data+16+i*8) : Next
      rect\rect\offset\x=PeekL(data+48) : rect\rect\offset\y=PeekL(data+56)
      rect\rect\extent\width=PeekL(data+64) : rect\rect\extent\height=PeekL(data+72)
      rect\baseArrayLayer=PeekL(data+80) : rect\layerCount=PeekL(data+88)
      vkCmdClearAttachments(token,1,@clear,1,@rect)
    Case 81
      count=PeekL(data+8) & $FFFFFFFF
      If count<1 Or count>4 Or n<>2+2*count : ProcedureReturn -1 : EndIf
      vkCmdBindVertexBuffers(token,PeekL(data),count,data+16,data+16+count*8)
    Case 82
      If n<>3 : ProcedureReturn -1 : EndIf
      vkCmdBindIndexBuffer(token,PeekI(data),PeekI(data+8),PeekL(data+16))
    Case 95 ; vkCmdDraw
      If n <> 4 : ProcedureReturn -1 : EndIf
      vkCmdDraw(token, PeekL(data) & $FFFFFFFF, PeekL(data+8) & $FFFFFFFF, PeekL(data+16) & $FFFFFFFF, PeekL(data+24) & $FFFFFFFF)
    Case 106 ; vkCmdSetViewport
      Define viewport.VkViewport
      If n<>8 Or PeekI(data+8)<>1 : ProcedureReturn -1 : EndIf
      For i=0 To 5 : PokeL(@viewport+i*4,PeekL(data+16+i*8)) : Next
      vkCmdSetViewport(token,PeekL(data) & $FFFFFFFF,1,@viewport)
    Case 107 ; vkCmdSetScissor
      Define scissor.VkRect2D
      If n<>6 Or PeekI(data+8)<>1 : ProcedureReturn -1 : EndIf
      For i=0 To 3 : PokeL(@scissor+i*4,PeekL(data+16+i*8)) : Next
      vkCmdSetScissor(token,PeekL(data) & $FFFFFFFF,1,@scissor)
    Case 110 ; vkCmdSetDepthBounds
      If n<>2 : ProcedureReturn -1 : EndIf
      avkRecordDepthBoundsBits(token,PeekL(data),PeekL(data+8))
    Case 111,112,113
      If n<>2 : ProcedureReturn -1 : EndIf
      Select op
        Case 111 : vkCmdSetStencilCompareMask(token,PeekL(data),PeekL(data+8))
        Case 112 : vkCmdSetStencilWriteMask(token,PeekL(data),PeekL(data+8))
        Case 113 : vkCmdSetStencilReference(token,PeekL(data),PeekL(data+8))
      EndSelect
    Case 109 ; vkCmdSetDepthBias
      Define constantFactor.f, clamp.f, slope.f
      If n<>3 : ProcedureReturn -1 : EndIf
      PokeL(@constantFactor,PeekL(data)) : PokeL(@clamp,PeekL(data+8)) : PokeL(@slope,PeekL(data+16))
      vkCmdSetDepthBias(token,constantFactor,clamp,slope)
    Case 108 ; vkCmdSetBlendConstants
      If n<>4 : ProcedureReturn -1 : EndIf
      For i=0 To 3 : rgba[i]=PeekL(data+i*8) : Next
      vkCmdSetBlendConstants(token,@rgba[0])
    Case 105 ; vkCmdSetLineWidth
      Define width.f
      If n<>1 : ProcedureReturn -1 : EndIf
      PokeL(@width,PeekL(data)) : vkCmdSetLineWidth(token,width)
    Case 96 ; vkCmdDrawIndexed
      If n <> 5 : ProcedureReturn -1 : EndIf
      vkCmdDrawIndexed(token, PeekL(data) & $FFFFFFFF, PeekL(data+8) & $FFFFFFFF, PeekL(data+16) & $FFFFFFFF, PeekL(data+24), PeekL(data+32) & $FFFFFFFF)
    Case 83,84
      If n<>4 : ProcedureReturn -1 : EndIf
      If op=83
        vkCmdDrawIndirect(token,PeekI(data),PeekI(data+8),PeekL(data+16),PeekL(data+24))
      Else
        vkCmdDrawIndexedIndirect(token,PeekI(data),PeekI(data+8),PeekL(data+16),PeekL(data+24))
      EndIf
    Default : ProcedureReturn -1
  EndSelect
  If bytes=8 : PokeI(reply+16,obj) : EndIf
  PokeL(reply+8,rc) : PokeL(reply+12,0)
  ProcedureReturn 16+bytes
EndProcedure
