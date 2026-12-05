CompilerIf Defined(VIP_DEPTH_TARGET, #PB_Constant)
; D16 attachment and pixel checks for the returning discard and depth-bias proofs.
Global Dim vipDiscardScratch.a[#DMA_SCRATCH_BYTES+256]
Global Dim vipDiscardAttachments.VkAttachmentDescription[2]
Global Dim vipDiscardViews.i[2]
Global Dim vipDiscardClears.l[8]
Global vipDiscardRef.VkAttachmentReference
Global vipDiscardImage.i, vipDiscardView.i, vipDiscardMemory.i, vipDiscardAddr.i, vipDiscardBytes.i

Procedure.i vipDiscardAddDepth(*pass.VkRenderPassCreateInfo,*sub.VkSubpassDescription,*color.VkAttachmentDescription)
  Define ci.VkImageCreateInfo, view.VkImageViewCreateInfo, req.VkMemoryRequirements, rc.i, i.i
  ci\sType=#VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO : ci\imageType=#VK_IMAGE_TYPE_2D : ci\format=#VK_FORMAT_D16_UNORM
  ci\extent\width=#VIP_W : ci\extent\height=#VIP_H : ci\extent\depth=1
  ci\mipLevels=1 : ci\arrayLayers=1 : ci\samples=1 : ci\tiling=#VK_IMAGE_TILING_LINEAR
  ci\usage=#VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT
  rc=vkCreateImage(vipDev,@ci,0,@vipDiscardImage) : If rc : ProcedureReturn rc : EndIf
  vkGetImageMemoryRequirements(vipDev,vipDiscardImage,@req)
  rc=AnvilVkMemoryAllocate(vipDev,req\size+16,0,@vipDiscardMemory) : If rc : ProcedureReturn rc : EndIf
  rc=vkBindImageMemory(vipDev,vipDiscardImage,vipDiscardMemory,0) : If rc : ProcedureReturn rc : EndIf
  vipDiscardAddr=AnvilVkImageAddress(vipDiscardImage) : vipDiscardBytes=req\size
  For i=0 To vipDiscardBytes+12 Step 4 : PokeL(vipDiscardAddr+i,#VIP_GUARD) : Next
  view\sType=#VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO : view\image=vipDiscardImage
  view\viewType=#VK_IMAGE_VIEW_TYPE_2D : view\format=#VK_FORMAT_D16_UNORM
  view\subresourceRange\aspectMask=#VK_IMAGE_ASPECT_DEPTH_BIT : view\subresourceRange\levelCount=1 : view\subresourceRange\layerCount=1
  rc=vkCreateImageView(vipDev,@view,0,@vipDiscardView) : If rc : ProcedureReturn rc : EndIf
  For i=0 To SizeOf(VkAttachmentDescription)-4 Step 4 : PokeL(@vipDiscardAttachments[0]+i,PeekL(*color+i)) : Next
  vipDiscardAttachments[1]\format=#VK_FORMAT_D16_UNORM : vipDiscardAttachments[1]\samples=1
  vipDiscardAttachments[1]\loadOp=#VK_ATTACHMENT_LOAD_OP_CLEAR : vipDiscardAttachments[1]\storeOp=#VK_ATTACHMENT_STORE_OP_STORE
  vipDiscardAttachments[1]\stencilLoadOp=#VK_ATTACHMENT_LOAD_OP_DONT_CARE : vipDiscardAttachments[1]\stencilStoreOp=#VK_ATTACHMENT_STORE_OP_DONT_CARE
  vipDiscardAttachments[1]\finalLayout=#VK_IMAGE_LAYOUT_GENERAL
  vipDiscardRef\attachment=1 : vipDiscardRef\layout=#VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL
  *sub\pDepthStencilAttachment=@vipDiscardRef
  *pass\attachmentCount=2 : *pass\pAttachments=@vipDiscardAttachments[0]
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i vipDiscardCheckDepth(color.i,colorPitch.i)
  Define pitch.i=AnvilVkImageRowPitch(vipDiscardImage), x.i,y.i,errors.i,value.i, pixel.i
  For y=0 To #VIP_H-1
    For x=0 To #VIP_W-1
      value=PeekW(vipDiscardAddr+y*pitch+x*2) & $FFFF
CompilerIf Defined(VIP_DEPTH_BIAS, #PB_Constant)
      pixel=PeekL(color+y*colorPitch+x*4) & $FFFFFFFF
      If pixel=#VIP_RED Or pixel=#VIP_GREEN
        If value<4095 Or value>4097 : errors=errors+1 : EndIf
      ElseIf pixel<>#VIP_CLEAR Or value<>$4000
        errors=errors+1
      EndIf
CompilerElse
      If value<>$4000 : errors=errors+1 : EndIf
CompilerEndIf
    Next
  Next
  For x=0 To 12 Step 4 : If (PeekL(vipDiscardAddr+vipDiscardBytes+x) & $FFFFFFFF)<>#VIP_GUARD : errors=errors+1 : EndIf : Next
  ProcedureReturn errors
EndProcedure

Procedure vipDiscardDestroyDepth()
  If vipDiscardView : vkDestroyImageView(vipDev,vipDiscardView,0) : EndIf
  If vipDiscardImage : vkDestroyImage(vipDev,vipDiscardImage,0) : EndIf
  If vipDiscardMemory : vkFreeMemory(vipDev,vipDiscardMemory,0) : EndIf
EndProcedure
CompilerEndIf
