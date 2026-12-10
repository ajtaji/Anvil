CompilerIf Defined(VIP_DEPTH_TARGET, #PB_Constant)
; Depth attachment and pixel checks shared by the returning diagnostics.
CompilerIf Defined(VIP_PACKED_DEPTH, #PB_Constant)
#VIP_Z_FORMAT=#VK_FORMAT_D24_UNORM_S8_UINT
#VIP_Z_TILING=#VK_IMAGE_TILING_OPTIMAL
#VIP_Z_ASPECTS=#VK_IMAGE_ASPECT_DEPTH_BIT | #VK_IMAGE_ASPECT_STENCIL_BIT
#VIP_CLEAR_DEPTH=$400000
CompilerElse
#VIP_Z_FORMAT=#VK_FORMAT_D16_UNORM
#VIP_Z_TILING=#VK_IMAGE_TILING_LINEAR
#VIP_Z_ASPECTS=#VK_IMAGE_ASPECT_DEPTH_BIT
#VIP_CLEAR_DEPTH=$4000
CompilerEndIf
Global Dim vipDiscardScratch.a[#DMA_SCRATCH_BYTES+256]
Global Dim vipDiscardAttachments.VkAttachmentDescription[2]
Global Dim vipDiscardViews.i[2]
Global Dim vipDiscardClears.l[8]
Global vipDiscardRef.VkAttachmentReference
Global vipDiscardImage.i, vipDiscardView.i, vipDiscardMemory.i, vipDiscardAddr.i, vipDiscardBytes.i

Procedure.i vipDiscardAddDepth(*pass.VkRenderPassCreateInfo,*sub.VkSubpassDescription,*color.VkAttachmentDescription)
  Define ci.VkImageCreateInfo, view.VkImageViewCreateInfo, req.VkMemoryRequirements, rc.i, i.i
  ci\sType=#VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO : ci\imageType=#VK_IMAGE_TYPE_2D : ci\format=#VIP_Z_FORMAT
  ci\extent\width=#VIP_W : ci\extent\height=#VIP_H : ci\extent\depth=1
  ci\mipLevels=1 : ci\arrayLayers=1 : ci\samples=1 : ci\tiling=#VIP_Z_TILING
  ci\usage=#VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT
  rc=vkCreateImage(vipDev,@ci,0,@vipDiscardImage) : If rc : ProcedureReturn rc : EndIf
  vkGetImageMemoryRequirements(vipDev,vipDiscardImage,@req)
  rc=AnvilVkMemoryAllocate(vipDev,req\size+16,0,@vipDiscardMemory) : If rc : ProcedureReturn rc : EndIf
  rc=vkBindImageMemory(vipDev,vipDiscardImage,vipDiscardMemory,0) : If rc : ProcedureReturn rc : EndIf
  vipDiscardAddr=AnvilVkImageAddress(vipDiscardImage) : vipDiscardBytes=req\size
  For i=0 To vipDiscardBytes+12 Step 4 : PokeL(vipDiscardAddr+i,#VIP_GUARD) : Next
  view\sType=#VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO : view\image=vipDiscardImage
  view\viewType=#VK_IMAGE_VIEW_TYPE_2D : view\format=#VIP_Z_FORMAT
  view\subresourceRange\aspectMask=#VIP_Z_ASPECTS : view\subresourceRange\levelCount=1 : view\subresourceRange\layerCount=1
  rc=vkCreateImageView(vipDev,@view,0,@vipDiscardView) : If rc : ProcedureReturn rc : EndIf
  For i=0 To SizeOf(VkAttachmentDescription)-4 Step 4 : PokeL(@vipDiscardAttachments[0]+i,PeekL(*color+i)) : Next
  vipDiscardAttachments[1]\format=#VIP_Z_FORMAT : vipDiscardAttachments[1]\samples=1
  vipDiscardAttachments[1]\loadOp=#VK_ATTACHMENT_LOAD_OP_CLEAR : vipDiscardAttachments[1]\storeOp=#VK_ATTACHMENT_STORE_OP_STORE
  vipDiscardAttachments[1]\stencilLoadOp=#VK_ATTACHMENT_LOAD_OP_DONT_CARE : vipDiscardAttachments[1]\stencilStoreOp=#VK_ATTACHMENT_STORE_OP_DONT_CARE
CompilerIf Defined(VIP_PACKED_DEPTH, #PB_Constant)
  vipDiscardAttachments[1]\stencilLoadOp=#VK_ATTACHMENT_LOAD_OP_CLEAR : vipDiscardAttachments[1]\stencilStoreOp=#VK_ATTACHMENT_STORE_OP_STORE
CompilerEndIf
  vipDiscardAttachments[1]\finalLayout=#VK_IMAGE_LAYOUT_GENERAL
  vipDiscardRef\attachment=1 : vipDiscardRef\layout=#VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL
  *sub\pDepthStencilAttachment=@vipDiscardRef
  *pass\attachmentCount=2 : *pass\pAttachments=@vipDiscardAttachments[0]
  ProcedureReturn #VK_SUCCESS
EndProcedure

CompilerIf Defined(VIP_PACKED_DEPTH, #PB_Constant)
Procedure vipPackedDepthRects()
  Define clear.VkClearAttachment, rect.VkClearRect
  rect\layerCount=1 : rect\rect\offset\x=4 : rect\rect\offset\y=4
  rect\rect\extent\width=7 : rect\rect\extent\height=5
  clear\aspectMask=#VK_IMAGE_ASPECT_DEPTH_BIT : clear\clearValue[0]=$3F000000
  vkCmdClearAttachments(vipCmd,1,@clear,1,@rect)
  clear\aspectMask=#VK_IMAGE_ASPECT_STENCIL_BIT : clear\clearValue[1]=$6B
  rect\rect\offset\x=7 : rect\rect\offset\y=6 : rect\rect\extent\width=5 : rect\rect\extent\height=3
  vkCmdClearAttachments(vipCmd,1,@clear,1,@rect)
EndProcedure
CompilerEndIf

Procedure.i vipDiscardCheckDepth(color.i,colorPitch.i)
  Define pitch.i=AnvilVkImageRowPitch(vipDiscardImage), x.i,y.i,errors.i,value.i, pixel.i
CompilerIf Defined(VIP_STENCIL, #PB_Constant)
  Define stencilRed.i, stencilGreen.i
CompilerEndIf
  For y=0 To #VIP_H-1
    For x=0 To #VIP_W-1
      Define expectedClear.i=#VIP_CLEAR_DEPTH
CompilerIf Defined(VIP_PACKED_DEPTH, #PB_Constant)
      value=PeekL(vipDiscardAddr+y*pitch+x*4) & $FFFFFFFF
      Define expectedStencil.i=$A5
CompilerIf Defined(VIP_STENCIL, #PB_Constant)
      pixel=PeekL(color+y*colorPitch+x*4) & $FFFFFFFF
      If pixel=#VIP_RED : expectedStencil=$36 : EndIf
      If pixel=#VIP_GREEN : expectedStencil=$A6 : EndIf
      If (value & 255)=$36 : stencilRed=stencilRed+1 : EndIf
      If (value & 255)=$A6 : stencilGreen=stencilGreen+1 : EndIf
CompilerEndIf
      If x>=7 And x<12 And y>=6 And y<9 : expectedStencil=$6B : EndIf
      If x>=4 And x<11 And y>=4 And y<9 : expectedClear=$800000 : EndIf
      If (value & 255)<>expectedStencil : errors=errors+1 : EndIf
      value=value>>8
CompilerElse
      value=PeekW(vipDiscardAddr+y*pitch+x*2) & $FFFF
CompilerEndIf
CompilerIf Defined(VIP_STATIC_VIEWPORT_DEPTH, #PB_Constant) Or Defined(VIP_DYNAMIC_VIEWPORT_DEPTH, #PB_Constant)
      pixel=PeekL(color+y*colorPitch+x*4) & $FFFFFFFF
      If pixel=#VIP_RED Or pixel=#VIP_GREEN
        CompilerIf Defined(VIP_STATIC_VIEWPORT_DEPTH, #PB_Constant)
          expectedClear = $8000
        CompilerElse
          If pixel=#VIP_RED : expectedClear=$6000 : Else : expectedClear=$E000 : EndIf
        CompilerEndIf
      EndIf
      If Abs(value - expectedClear) > 1 : errors=errors+1 : EndIf
CompilerElseIf Defined(VIP_DEPTH_BIAS, #PB_Constant)
      pixel=PeekL(color+y*colorPitch+x*4) & $FFFFFFFF
      If pixel=#VIP_RED Or pixel=#VIP_GREEN
        If value<4095 Or value>4097 : errors=errors+1 : EndIf
      ElseIf pixel<>#VIP_CLEAR Or value<>expectedClear
        errors=errors+1
      EndIf
CompilerElse
      If value<>expectedClear : errors=errors+1 : EndIf
CompilerEndIf
    Next
  Next
CompilerIf Defined(VIP_STENCIL, #PB_Constant)
  vipPut(44,stencilRed) : vipPut(45,stencilGreen)
  If stencilRed<>392 Or stencilGreen<>392 : errors=errors+1 : EndIf
CompilerEndIf
  For x=0 To 12 Step 4 : If (PeekL(vipDiscardAddr+vipDiscardBytes+x) & $FFFFFFFF)<>#VIP_GUARD : errors=errors+1 : EndIf : Next
  ProcedureReturn errors
EndProcedure

Procedure vipDiscardDestroyDepth()
  If vipDiscardView : vkDestroyImageView(vipDev,vipDiscardView,0) : EndIf
  If vipDiscardImage : vkDestroyImage(vipDev,vipDiscardImage,0) : EndIf
  If vipDiscardMemory : vkFreeMemory(vipDev,vipDiscardMemory,0) : EndIf
EndProcedure
CompilerEndIf
