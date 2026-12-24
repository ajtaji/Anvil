; Color targets of different formats in one render pass: normalized, packed,
; sRGB, half float and integer ones, whichever holds blue or red first. Clears,
; draws, blend constants, write masks, loads and clears between draws.
; The program that includes this has the table of cases before it and its
; checker beside it.
XIncludeFile "vulkanFormatProofBody.pbi"

#CASE_WORDS = 8
#FLAG_BLEND = 1 : #FLAG_MASK = 2 : #FLAG_LOAD = 4 : #FLAG_CLEARS = 8
#FLAG_INT_A = 16 : #FLAG_INT_B = 32 : #FLAG_CORNER = 64 : #FLAG_FOUR = 128 : #FLAG_COMMANDS = 256
#F0 = 0 : #F025 = $3E800000 : #F05 = $3F000000 : #F075 = $3F400000 : #F1 = $3F800000
DataSection
vmtVertexCode:
  Data.l $07230203,$00010000,$00000000,$00000014,$00000000,$00020011,$00000001,$0003000E
  Data.l $00000000,$00000001,$0009000F,$00000000,$00000001,$6E69616D,$00000000,$00000002
  Data.l $00000003,$00000004,$00000005,$00050048,$0000000A,$00000000,$0000000B,$00000000
  Data.l $00030047,$0000000A,$00000002,$00040047,$00000002,$0000001E,$00000000,$00040047
  Data.l $00000003,$0000001E,$00000001,$00040047,$00000005,$0000001E,$00000000,$00020013
  Data.l $00000006,$00030021,$00000007,$00000006,$00030016,$00000008,$00000020,$00040017
  Data.l $00000009,$00000008,$00000004,$0003001E,$0000000A,$00000009,$00040020,$0000000B
  Data.l $00000003,$0000000A,$00040020,$0000000C,$00000001,$00000009,$00040020,$0000000D
  Data.l $00000003,$00000009,$00040015,$0000000E,$00000020,$00000001,$0004002B,$0000000E
  Data.l $0000000F,$00000000,$0004003B,$0000000C,$00000002,$00000001,$0004003B,$0000000C
  Data.l $00000003,$00000001,$0004003B,$0000000B,$00000004,$00000003,$0004003B,$0000000D
  Data.l $00000005,$00000003,$00050036,$00000006,$00000001,$00000000,$00000007,$000200F8
  Data.l $00000010,$0004003D,$00000009,$00000011,$00000002,$00050041,$0000000D,$00000013
  Data.l $00000004,$0000000F,$0003003E,$00000013,$00000011,$0004003D,$00000009,$00000012
  Data.l $00000003,$0003003E,$00000005,$00000012,$000100FD,$00010038
vmtFloatCode:
  Data.l $07230203,$00010000,$00000000,$0000001B,$00000000,$00020011,$00000001,$0003000E
  Data.l $00000000,$00000001,$000A000F,$00000004,$00000001,$6E69616D,$00000000,$00000002
  Data.l $00000003,$00000004,$00000005,$00000006,$00030010,$00000001,$00000007,$00040047
  Data.l $00000002,$0000001E,$00000000,$00040047,$00000003,$0000001E,$00000000,$00040047
  Data.l $00000004,$0000001E,$00000001,$00040047,$00000005,$0000001E,$00000002,$00040047
  Data.l $00000006,$0000001E,$00000003,$00020013,$00000007,$00030021,$00000008,$00000007
  Data.l $00030016,$00000009,$00000020,$00040017,$0000000A,$00000009,$00000004,$00040020
  Data.l $0000000B,$00000001,$0000000A,$00040020,$0000000C,$00000003,$0000000A,$0004002B
  Data.l $00000009,$0000000D,$3E4CCCCD,$0004002B,$00000009,$0000000E,$3F800000,$0004002B
  Data.l $00000009,$0000000F,$3F19999A,$0004002B,$00000009,$00000010,$3ECCCCCD,$0004002B
  Data.l $00000009,$00000011,$3F000000,$0007002C,$0000000A,$00000012,$0000000D,$0000000E
  Data.l $0000000F,$00000010,$0004003B,$0000000B,$00000002,$00000001,$0004003B,$0000000C
  Data.l $00000003,$00000003,$0004003B,$0000000C,$00000004,$00000003,$0004003B,$0000000C
  Data.l $00000005,$00000003,$0004003B,$0000000C,$00000006,$00000003,$00050036,$00000007
  Data.l $00000001,$00000000,$00000008,$000200F8,$00000013,$0004003D,$0000000A,$00000014
  Data.l $00000002,$00050051,$00000009,$00000015,$00000014,$00000000,$00050051,$00000009
  Data.l $00000016,$00000014,$00000001,$00050051,$00000009,$00000017,$00000014,$00000002
  Data.l $00050051,$00000009,$00000018,$00000014,$00000003,$00070050,$0000000A,$00000019
  Data.l $00000017,$00000016,$00000015,$00000018,$0005008E,$0000000A,$0000001A,$00000014
  Data.l $00000011,$0003003E,$00000003,$00000014,$0003003E,$00000004,$00000012,$0003003E
  Data.l $00000005,$00000019,$0003003E,$00000006,$0000001A,$000100FD,$00010038
vmtIntACode:
  Data.l $07230203,$00010000,$00000000,$00000021,$00000000,$00020011,$00000001,$0003000E
  Data.l $00000000,$00000001,$000A000F,$00000004,$00000001,$6E69616D,$00000000,$00000002
  Data.l $00000003,$00000004,$00000005,$00000006,$00030010,$00000001,$00000007,$00040047
  Data.l $00000002,$0000001E,$00000000,$00040047,$00000003,$0000001E,$00000000,$00040047
  Data.l $00000004,$0000001E,$00000001,$00040047,$00000005,$0000001E,$00000002,$00040047
  Data.l $00000006,$0000001E,$00000003,$00020013,$00000007,$00030021,$00000008,$00000007
  Data.l $00030016,$00000009,$00000020,$00040017,$0000000A,$00000009,$00000004,$00040020
  Data.l $0000000B,$00000001,$0000000A,$00040020,$0000000C,$00000003,$0000000A,$0004002B
  Data.l $00000009,$0000000D,$3F000000,$00040015,$0000000E,$00000020,$00000001,$00040017
  Data.l $0000000F,$0000000E,$00000004,$00040020,$00000010,$00000003,$0000000F,$0004002B
  Data.l $0000000E,$00000011,$FFFFFF9C,$0004002B,$0000000E,$00000012,$00000064,$0004002B
  Data.l $0000000E,$00000013,$FFFFFFFF,$0004002B,$0000000E,$00000014,$00000005,$0007002C
  Data.l $0000000F,$00000015,$00000011,$00000012,$00000013,$00000014,$00040015,$00000016
  Data.l $00000020,$00000000,$00040017,$00000017,$00000016,$00000004,$00040020,$00000018
  Data.l $00000003,$00000017,$0004002B,$00000016,$00000019,$B2D05E00,$0004002B,$00000016
  Data.l $0000001A,$00000001,$0004002B,$00000016,$0000001B,$00000002,$0004002B,$00000016
  Data.l $0000001C,$00000003,$0007002C,$00000017,$0000001D,$00000019,$0000001A,$0000001B
  Data.l $0000001C,$0004003B,$0000000B,$00000002,$00000001,$0004003B,$0000000C,$00000003
  Data.l $00000003,$0004003B,$00000018,$00000004,$00000003,$0004003B,$00000010,$00000005
  Data.l $00000003,$0004003B,$0000000C,$00000006,$00000003,$00050036,$00000007,$00000001
  Data.l $00000000,$00000008,$000200F8,$0000001F,$0004003D,$0000000A,$0000001E,$00000002
  Data.l $0005008E,$0000000A,$00000020,$0000001E,$0000000D,$0003003E,$00000003,$0000001E
  Data.l $0003003E,$00000004,$0000001D,$0003003E,$00000005,$00000015,$0003003E,$00000006
  Data.l $00000020,$000100FD,$00010038
vmtIntBCode:
  Data.l $07230203,$00010000,$00000000,$00000021,$00000000,$00020011,$00000001,$0003000E
  Data.l $00000000,$00000001,$000A000F,$00000004,$00000001,$6E69616D,$00000000,$00000002
  Data.l $00000003,$00000004,$00000005,$00000006,$00030010,$00000001,$00000007,$00040047
  Data.l $00000002,$0000001E,$00000000,$00040047,$00000003,$0000001E,$00000000,$00040047
  Data.l $00000004,$0000001E,$00000001,$00040047,$00000005,$0000001E,$00000002,$00040047
  Data.l $00000006,$0000001E,$00000003,$00020013,$00000007,$00030021,$00000008,$00000007
  Data.l $00030016,$00000009,$00000020,$00040017,$0000000A,$00000009,$00000004,$00040020
  Data.l $0000000B,$00000001,$0000000A,$00040020,$0000000C,$00000003,$0000000A,$0004002B
  Data.l $00000009,$0000000D,$3F000000,$00040015,$0000000E,$00000020,$00000000,$00040017
  Data.l $0000000F,$0000000E,$00000004,$00040020,$00000010,$00000003,$0000000F,$0004002B
  Data.l $0000000E,$00000011,$000000C8,$0004002B,$0000000E,$00000012,$00000082,$0004002B
  Data.l $0000000E,$00000013,$00000007,$0004002B,$0000000E,$00000014,$000000FF,$0007002C
  Data.l $0000000F,$00000015,$00000011,$00000012,$00000013,$00000014,$00040015,$00000016
  Data.l $00000020,$00000001,$00040017,$00000017,$00000016,$00000004,$00040020,$00000018
  Data.l $00000003,$00000017,$0004002B,$00000016,$00000019,$88CA6BFF,$0004002B,$00000016
  Data.l $0000001A,$00000001,$0004002B,$00000016,$0000001B,$00000002,$0004002B,$00000016
  Data.l $0000001C,$00000003,$0007002C,$00000017,$0000001D,$00000019,$0000001A,$0000001B
  Data.l $0000001C,$0004003B,$0000000B,$00000002,$00000001,$0004003B,$00000018,$00000003
  Data.l $00000003,$0004003B,$00000010,$00000004,$00000003,$0004003B,$0000000C,$00000005
  Data.l $00000003,$0004003B,$0000000C,$00000006,$00000003,$00050036,$00000007,$00000001
  Data.l $00000000,$00000008,$000200F8,$0000001F,$0004003D,$0000000A,$0000001E,$00000002
  Data.l $0005008E,$0000000A,$00000020,$0000001E,$0000000D,$0003003E,$00000003,$0000001D
  Data.l $0003003E,$00000004,$00000015,$0003003E,$00000005,$0000001E,$0003003E,$00000006
  Data.l $00000020,$000100FD,$00010038
; the clear colors of the four targets, then those of the two rectangles
vmtColors:
  Data.l #F025,#F05,#F075,#F1, #F1,#F0,#F05,#F1, #F0,#F1,#F025,#F05, #F05,#F05,#F1,#F1
  Data.l #F05,$3F19999A,#F0,#F1, $3DCCCCCD,#F025,$3F666666,#F025, #F1,$3E99999A,$3EB33333,#F0, $3F333333,#F1,#F075,#F1
  Data.l $3ECCCCCD,#F1,$3E19999A,#F0, #F075,#F05,#F0,#F1, $3F4CCCCD,$3F4CCCCD,#F1,#F1, #F025,$3D4CCCCD,#F05,#F075
; the same for integer targets
vmtIntegers:
  Data.l 17,250,3,99, 4000000001,5,6,7, -128,127,-2,64, 1,2,3,4
  Data.l 255,0,128,1, 77,8,9,10, -7,9,-11,13, 5,6,7,8
  Data.l -2000000000,1,1,1, 200,100,50,25, 100,-100,0,-1, 9,8,7,6
EndDataSection
#VMT_VERTEX_BYTES = 472
#VMT_FLOAT_BYTES = 668
#VMT_INTA_BYTES = 748
#VMT_INTB_BYTES = 748

Global Dim vmtShader.i[3]
Global Dim vmtImage.i[12]
Global Dim vmtMemory.i[12]
Global Dim vmtView.i[12]
Global Dim vmtFormat.i[4]
Global Dim vmtClear.l[32]
Global vmtW.i,vmtH.i,vmtTargets.i,vmtFlags.i

Procedure.i integerFormat(format.i)
  Select format
    Case #VK_FORMAT_R32_UINT,#VK_FORMAT_R32_SINT,#VK_FORMAT_R8G8B8A8_UINT,#VK_FORMAT_R8G8B8A8_SINT : ProcedureReturn 1
  EndSelect
  ProcedureReturn 0
EndProcedure

; Color `set` of target i: 0 its load clear, 1 and 2 the two rectangles.
Procedure colorWords(*out,set.i,i.i)
  Define k.i,base.i=?vmtColors
  If integerFormat(vmtFormat[i]) : base=?vmtIntegers : EndIf
  For k=0 To 12 Step 4 : PokeL(*out+k,PeekL(base+64*set+16*i+k)) : Next
EndProcedure

Procedure.i attachment(i.i,format.i,samples.i,usage.i)
  Define ci.VkImageCreateInfo,req.VkMemoryRequirements,ai.VkMemoryAllocateInfo,iv.VkImageViewCreateInfo,rc.i
  ci\sType=#VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO : ci\imageType=#VK_IMAGE_TYPE_2D : ci\format=format : ci\usage=usage : ci\samples=samples
  ci\extent\width=vmtW : ci\extent\height=vmtH : ci\extent\depth=1 : ci\mipLevels=1 : ci\arrayLayers=1 : ci\tiling=#VK_IMAGE_TILING_OPTIMAL
  rc=vkCreateImage(vfpDev,@ci,0,@vmtImage[i]) : If rc : ProcedureReturn rc : EndIf
  vkGetImageMemoryRequirements(vfpDev,vmtImage[i],@req)
  ai\sType=#VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO : ai\allocationSize=req\size
  rc=vkAllocateMemory(vfpDev,@ai,0,@vmtMemory[i]) : If rc : ProcedureReturn rc : EndIf
  rc=vkBindImageMemory(vfpDev,vmtImage[i],vmtMemory[i],0) : If rc : ProcedureReturn rc : EndIf
  iv\sType=#VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO : iv\viewType=#VK_IMAGE_VIEW_TYPE_2D : iv\image=vmtImage[i] : iv\format=format
  iv\subresourceRange\aspectMask=#VK_IMAGE_ASPECT_COLOR_BIT : iv\subresourceRange\levelCount=1 : iv\subresourceRange\layerCount=1
  ProcedureReturn vkCreateImageView(vfpDev,@iv,0,@vmtView[i])
EndProcedure

; Read a target back, or the last 67 by 45 texels of a large one.
Procedure.i readback(name.i,target.i,image.i,format.i)
  Define k.i,rc.i,copy.VkBufferImageCopy,w.i=vmtW,h.i=vmtH,texel.i=avkImageTexelBytes(format),bytes.i
  If vmtFlags & #FLAG_CORNER : w=67 : h=45 : EndIf
  bytes=(w*h*texel+2*#VFP_GUARD+3) & ~3
  For k=0 To bytes-4 Step 4 : PokeL(vfpReadBase+k,#VFP_SENTINEL) : Next
  copy\bufferOffset=#VFP_GUARD : copy\imageSubresource\aspectMask=#VK_IMAGE_ASPECT_COLOR_BIT : copy\imageSubresource\layerCount=1
  copy\imageOffset\x=vmtW-w : copy\imageOffset\y=vmtH-h
  copy\imageExtent\width=w : copy\imageExtent\height=h : copy\imageExtent\depth=1
  If vfpBegin()<>0 : ProcedureReturn vfpFail(112,0) : EndIf
  vkCmdCopyImageToBuffer(vfpCmd,image,#VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,vfpRead,1,@copy)
  rc=vfpFinish(113) : If rc : ProcedureReturn rc : EndIf
  vfpStore(1,name*16+target,w,h,w*texel,vfpReadBase,bytes,format)
  ProcedureReturn 0
EndProcedure

Procedure clearRectangle(set.i,x.i,y.i,w.i,h.i)
  Define Dim at.VkClearAttachment[4]
  Define area.VkClearRect,i.i
  For i=0 To vmtTargets-1
    at[i]\aspectMask=#VK_IMAGE_ASPECT_COLOR_BIT : at[i]\colorAttachment=i : colorWords(@at[i]\clearValue[0],set,i)
  Next
  area\rect\offset\x=x : area\rect\offset\y=y : area\rect\extent\width=w : area\rect\extent\height=h : area\layerCount=1
  vkCmdClearAttachments(vfpCmd,vmtTargets,@at[0],1,@area)
EndProcedure

Procedure layout(image.i,before.i,after.i)
  Define b.VkImageMemoryBarrier
  b\sType=#VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER : b\oldLayout=before : b\newLayout=after : b\image=image
  b\srcAccessMask=#VK_ACCESS_TRANSFER_WRITE_BIT : b\dstAccessMask=#VK_ACCESS_TRANSFER_READ_BIT | #VK_ACCESS_TRANSFER_WRITE_BIT
  b\srcQueueFamilyIndex=-1 : b\dstQueueFamilyIndex=-1
  b\subresourceRange\aspectMask=#VK_IMAGE_ASPECT_COLOR_BIT : b\subresourceRange\levelCount=1 : b\subresourceRange\layerCount=1
  vkCmdPipelineBarrier(vfpCmd,#VK_PIPELINE_STAGE_TRANSFER_BIT,#VK_PIPELINE_STAGE_TRANSFER_BIT,0,0,0,0,0,1,@b)
EndProcedure

; Clear a second image with four samples, copy a part of the drawn one into it
; and resolve a part of that into a cleared image with one.
Procedure.i commands()
  Define i.i,rc.i,copy.VkImageCopy,part.VkImageResolve,range.VkImageSubresourceRange,drawn.i,single.i,second.i
  Define Dim words.l[4]
  range\aspectMask=#VK_IMAGE_ASPECT_COLOR_BIT : range\levelCount=1 : range\layerCount=1
  copy\srcSubresource\aspectMask=#VK_IMAGE_ASPECT_COLOR_BIT : copy\srcSubresource\layerCount=1 : copy\dstSubresource\aspectMask=#VK_IMAGE_ASPECT_COLOR_BIT : copy\dstSubresource\layerCount=1
  copy\srcOffset\x=8 : copy\srcOffset\y=4 : copy\dstOffset\x=6 : copy\dstOffset\y=7 : copy\extent\width=30 : copy\extent\height=25 : copy\extent\depth=1
  part\srcSubresource\aspectMask=#VK_IMAGE_ASPECT_COLOR_BIT : part\srcSubresource\layerCount=1 : part\dstSubresource\aspectMask=#VK_IMAGE_ASPECT_COLOR_BIT : part\dstSubresource\layerCount=1
  part\srcOffset\x=3 : part\srcOffset\y=2 : part\dstOffset\x=5 : part\dstOffset\y=6 : part\extent\width=40 : part\extent\height=37 : part\extent\depth=1
  For i=0 To vmtTargets-1
    drawn=vmtImage[i] : single=vmtImage[vmtTargets+i] : second=vmtImage[2*vmtTargets+i]
    If vfpBegin()<>0 : ProcedureReturn vfpFail(120,i) : EndIf
    layout(second,#VK_IMAGE_LAYOUT_UNDEFINED,#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL)
    layout(single,#VK_IMAGE_LAYOUT_UNDEFINED,#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL)
    colorWords(@words[0],1,i) : vkCmdClearColorImage(vfpCmd,second,#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,@words[0],1,@range)
    colorWords(@words[0],2,i) : vkCmdClearColorImage(vfpCmd,single,#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,@words[0],1,@range)
    vkCmdCopyImage(vfpCmd,drawn,#VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,second,#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,1,@copy)
    layout(second,#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,#VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL)
    vkCmdResolveImage(vfpCmd,second,#VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,single,#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,1,@part)
    layout(single,#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,#VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL)
    rc=vfpFinish(121) : If rc : ProcedureReturn rc : EndIf
  Next
  ProcedureReturn 0
EndProcedure

Procedure.i pass(name.i)
  Define Dim at.VkAttachmentDescription[8]
  Define Dim color.VkAttachmentReference[4]
  Define Dim resolve.VkAttachmentReference[4]
  Define Dim stages.VkPipelineShaderStageCreateInfo[2]
  Define Dim attr.VkVertexInputAttributeDescription[2]
  Define Dim ba.VkPipelineColorBlendAttachmentState[4]
  Define Dim rp.i[2]
  Define Dim fb.i[2]
  Define sp.VkSubpassDescription,rpi.VkRenderPassCreateInfo,fc.VkFramebufferCreateInfo,bi.VkRenderPassBeginInfo
  Define bind.VkVertexInputBindingDescription,vi.VkPipelineVertexInputStateCreateInfo,ia.VkPipelineInputAssemblyStateCreateInfo
  Define vs.VkPipelineViewportStateCreateInfo,vp.VkViewport,sc.VkRect2D,rs.VkPipelineRasterizationStateCreateInfo,dy.VkPipelineDynamicStateCreateInfo
  Define ms.VkPipelineMultisampleStateCreateInfo,cb.VkPipelineColorBlendStateCreateInfo,gp.VkGraphicsPipelineCreateInfo
  Define samples.i=1,four.i,attached.i,count.i,usage.i,i.i,k.i,rc.i,pipe.i,offset.q,passes.i=1,p.i,x.i,y.i,mask.l=1,dynamic.l=#VK_DYNAMIC_STATE_SCISSOR
  Define row.i=?vmtCases+name*#CASE_WORDS*4
  vmtW=PeekL(row) : vmtH=PeekL(row+4) : vmtTargets=PeekL(row+8) : vmtFlags=PeekL(row+28)
  For i=0 To 3 : vmtFormat[i]=PeekL(row+12+4*i) : Next
  If vmtFlags & #FLAG_FOUR : samples=4 : four=1 : EndIf
  If vmtFlags & #FLAG_LOAD : passes=2 : EndIf
  If vmtFlags & #FLAG_CORNER : x=vmtW-67 : y=vmtH-45 : EndIf
  ; Targets, single-sample results, and for commands a second image with four samples.
  count=vmtTargets*(1+four+Bool(vmtFlags & #FLAG_COMMANDS)) : attached=vmtTargets*(1+Bool(four And (vmtFlags & #FLAG_COMMANDS)=0))
  For i=0 To count-1
    k=samples : If i>=vmtTargets And i<2*vmtTargets : k=1 : EndIf
    usage=#VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT
    If k=1 Or (vmtFlags & #FLAG_COMMANDS) : usage=usage | #VK_IMAGE_USAGE_TRANSFER_SRC_BIT : EndIf
    If vmtFlags & #FLAG_COMMANDS : usage=usage | #VK_IMAGE_USAGE_TRANSFER_DST_BIT : EndIf
    rc=attachment(i,vmtFormat[i%vmtTargets],k,usage)
    If rc : ProcedureReturn vfpFail(100+i,rc) : EndIf
    If i>=attached : Continue : EndIf
    at[i]\format=vmtFormat[i%vmtTargets] : at[i]\samples=k
    at[i]\stencilLoadOp=#VK_ATTACHMENT_LOAD_OP_DONT_CARE : at[i]\stencilStoreOp=#VK_ATTACHMENT_STORE_OP_DONT_CARE
  Next
  For i=0 To vmtTargets-1
    color[i]\attachment=i : color[i]\layout=#VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL
    resolve[i]\attachment=vmtTargets+i : resolve[i]\layout=#VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL
  Next
  sp\pipelineBindPoint=#VK_PIPELINE_BIND_POINT_GRAPHICS : sp\colorAttachmentCount=vmtTargets : sp\pColorAttachments=@color[0]
  If attached>vmtTargets : sp\pResolveAttachments=@resolve[0] : EndIf
  rpi\sType=#VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO : rpi\attachmentCount=attached : rpi\pAttachments=@at[0] : rpi\subpassCount=1 : rpi\pSubpasses=@sp
  fc\sType=#VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO : fc\attachmentCount=attached : fc\pAttachments=@vmtView[0] : fc\width=vmtW : fc\height=vmtH : fc\layers=1
  For p=0 To passes-1
    For i=0 To attached-1
      at[i]\loadOp=#VK_ATTACHMENT_LOAD_OP_CLEAR : at[i]\initialLayout=#VK_IMAGE_LAYOUT_UNDEFINED
      If p : at[i]\loadOp=#VK_ATTACHMENT_LOAD_OP_LOAD : at[i]\initialLayout=#VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL : EndIf
      If i>=vmtTargets : at[i]\loadOp=#VK_ATTACHMENT_LOAD_OP_DONT_CARE : at[i]\initialLayout=#VK_IMAGE_LAYOUT_UNDEFINED : EndIf
      at[i]\storeOp=#VK_ATTACHMENT_STORE_OP_STORE
      at[i]\finalLayout=#VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
      If p<passes-1 Or (attached>vmtTargets And i<vmtTargets) : at[i]\finalLayout=#VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL : EndIf
    Next
    rc=vkCreateRenderPass(vfpDev,@rpi,0,@rp[p]) : If rc : ProcedureReturn vfpFail(110,rc) : EndIf
    fc\renderPass=rp[p] : rc=vkCreateFramebuffer(vfpDev,@fc,0,@fb[p]) : If rc : ProcedureReturn vfpFail(111,rc) : EndIf
  Next

  stages[0]\sType=#VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO : stages[0]\pName="main" : stages[0]\stage=#VK_SHADER_STAGE_VERTEX_BIT : stages[0]\module=vfpVs
  stages[1]\sType=#VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO : stages[1]\pName="main" : stages[1]\stage=#VK_SHADER_STAGE_FRAGMENT_BIT : stages[1]\module=vmtShader[0]
  If vmtFlags & #FLAG_INT_A : stages[1]\module=vmtShader[1] : ElseIf vmtFlags & #FLAG_INT_B : stages[1]\module=vmtShader[2] : EndIf
  bind\stride=32 : attr[0]\format=#VK_FORMAT_R32G32B32A32_SFLOAT : attr[1]\location=1 : attr[1]\format=#VK_FORMAT_R32G32B32A32_SFLOAT : attr[1]\offset=16
  vi\sType=#VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO : vi\vertexBindingDescriptionCount=1 : vi\pVertexBindingDescriptions=@bind
  vi\vertexAttributeDescriptionCount=2 : vi\pVertexAttributeDescriptions=@attr[0]
  ia\sType=#VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO : ia\topology=#VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST
  PokeL(@vp\width,GraphicsF32RatioBits(vmtW,1)) : PokeL(@vp\height,GraphicsF32RatioBits(vmtH,1)) : PokeL(@vp\minDepth,#F0) : PokeL(@vp\maxDepth,#F1)
  sc\extent\width=vmtW : sc\extent\height=vmtH
  vs\sType=#VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO : vs\viewportCount=1 : vs\pViewports=@vp : vs\scissorCount=1 : vs\pScissors=@sc
  rs\sType=#VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO : PokeL(@rs\lineWidth,#F1)
  ms\sType=#VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO : ms\rasterizationSamples=samples
  If four : ms\pSampleMask=@mask : EndIf
  dy\sType=#VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO : dy\dynamicStateCount=1 : dy\pDynamicStates=@dynamic
  For i=0 To 3
    ba[i]\colorWriteMask=15
    If vmtFlags & #FLAG_MASK : ba[i]\colorWriteMask=#VK_COLOR_COMPONENT_R_BIT | #VK_COLOR_COMPONENT_A_BIT : EndIf
    If vmtFlags & #FLAG_BLEND
      ba[i]\blendEnable=1 : ba[i]\srcColorBlendFactor=#VK_BLEND_FACTOR_CONSTANT_COLOR : ba[i]\dstColorBlendFactor=#VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA
      ba[i]\srcAlphaBlendFactor=#VK_BLEND_FACTOR_ONE : ba[i]\dstAlphaBlendFactor=#VK_BLEND_FACTOR_ZERO
    EndIf
  Next
  cb\sType=#VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO : cb\attachmentCount=vmtTargets : cb\pAttachments=@ba[0]
  PokeL(@cb\blendConstants[0],#F025) : PokeL(@cb\blendConstants[1],#F05) : PokeL(@cb\blendConstants[2],#F075) : PokeL(@cb\blendConstants[3],#F1)
  gp\sType=#VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO : gp\stageCount=2 : gp\pStages=@stages[0]
  gp\pVertexInputState=@vi : gp\pInputAssemblyState=@ia : gp\pViewportState=@vs : gp\pRasterizationState=@rs : gp\pMultisampleState=@ms
  gp\pColorBlendState=@cb : gp\pDynamicState=@dy : gp\layout=vfpLayout : gp\renderPass=rp[0] : gp\basePipelineIndex=-1
  rc=vkCreateGraphicsPipelines(vfpDev,0,1,@gp,0,@pipe) : If rc : ProcedureReturn vfpFail(105,rc) : EndIf

  For p=0 To passes-1
    For i=0 To vmtTargets-1 : colorWords(@vmtClear[4*i],0,i) : Next
    If vfpBegin()<>0 : ProcedureReturn vfpFail(106,0) : EndIf
    bi\sType=#VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO : bi\renderPass=rp[p] : bi\framebuffer=fb[p] : bi\renderArea\extent\width=vmtW : bi\renderArea\extent\height=vmtH
    bi\clearValueCount=vmtTargets : bi\pClearValues=@vmtClear[0]
    vkCmdBeginRenderPass(vfpCmd,@bi,#VK_SUBPASS_CONTENTS_INLINE)
    If p=0 And (vmtFlags & #FLAG_CLEARS) : clearRectangle(1,x+3,y+1,19,33) : EndIf
    vkCmdBindPipeline(vfpCmd,#VK_PIPELINE_BIND_POINT_GRAPHICS,pipe)
    vkCmdBindVertexBuffers(vfpCmd,0,1,@vfpUpload,@offset)
    sc\offset\x=x+5 : sc\offset\y=y+3 : sc\extent\width=25 : sc\extent\height=29
    If p : sc\offset\x=x+21 : sc\offset\y=y+20 : sc\extent\width=13 : sc\extent\height=17 : EndIf
    vkCmdSetScissor(vfpCmd,0,1,@sc)
    vkCmdDraw(vfpCmd,3,1,0,0)
    If p=0 And (vmtFlags & #FLAG_CLEARS) : clearRectangle(2,x+17,y+9,18,11) : EndIf
    vkCmdEndRenderPass(vfpCmd)
    rc=vfpFinish(107) : If rc : ProcedureReturn rc : EndIf
  Next
  If vmtFlags & #FLAG_COMMANDS : rc=commands() : If rc : ProcedureReturn rc : EndIf : EndIf
  For i=0 To vmtTargets-1
    rc=readback(name,i,vmtImage[i+vmtTargets*four],vmtFormat[i]) : If rc : ProcedureReturn rc : EndIf
  Next
  vkDestroyPipeline(vfpDev,pipe,0)
  For p=0 To passes-1 : vkDestroyFramebuffer(vfpDev,fb[p],0) : vkDestroyRenderPass(vfpDev,rp[p],0) : Next
  For i=0 To count-1 : vkDestroyImageView(vfpDev,vmtView[i],0) : vfpDrop(vmtImage[i],vmtMemory[i]) : Next
  ProcedureReturn 0
EndProcedure

Procedure.i prove()
  Define rc.i,name.i,i.i,at.i,device.VkPhysicalDeviceProperties,format.VkFormatProperties
  rc=vfpOpen() : If rc : ProcedureReturn rc : EndIf
  ; What an application is told: the two limits, and that the widest format is a target without blending.
  vkGetPhysicalDeviceProperties(vfpPhys,@device) : vfpPut(9,device\limits\maxColorAttachments) : vfpPut(10,device\limits\maxFragmentOutputAttachments)
  vkGetPhysicalDeviceFormatProperties(vfpPhys,#VK_FORMAT_R32G32B32A32_SFLOAT,@format) : vfpPut(11,format\optimalTilingFeatures)
  rc=vfpDrawOpen(#VK_DESCRIPTOR_TYPE_UNIFORM_TEXEL_BUFFER) : If rc : ProcedureReturn rc : EndIf    ; for its pipeline layout
  rc=vfpShader(?vmtVertexCode,#VMT_VERTEX_BYTES,@vfpVs) : If rc : ProcedureReturn vfpFail(95,rc) : EndIf
  rc=vfpShader(?vmtFloatCode,#VMT_FLOAT_BYTES,@vmtShader[0]) : If rc : ProcedureReturn vfpFail(96,rc) : EndIf
  rc=vfpShader(?vmtIntACode,#VMT_INTA_BYTES,@vmtShader[1]) : If rc : ProcedureReturn vfpFail(97,rc) : EndIf
  rc=vfpShader(?vmtIntBCode,#VMT_INTB_BYTES,@vmtShader[2]) : If rc : ProcedureReturn vfpFail(98,rc) : EndIf
  ; One triangle over the whole target, its color (0.8, 0.4, 0.2, 0.6).
  For i=0 To 2
    at=vfpUploadBase+i*32
    PokeL(at,$BF800000) : If i=1 : PokeL(at,$40400000) : EndIf
    PokeL(at+4,$BF800000) : If i=2 : PokeL(at+4,$40400000) : EndIf
    PokeL(at+8,#F05) : PokeL(at+12,#F1) : PokeL(at+16,$3F4CCCCD) : PokeL(at+20,$3ECCCCCD) : PokeL(at+24,$3E4CCCCD) : PokeL(at+28,$3F19999A)
  Next
  For name=0 To #CASES-1
    vfpPut(8,name) : rc=pass(name) : If rc : ProcedureReturn rc : EndIf
  Next
  ProcedureReturn 0
EndProcedure

Procedure.i Main()
  vfpStart(9)
  prove()
  vfpClose()
  vfpPut(15,#VFP_MAGIC)
  ProcedureReturn #VFP_REPORT
EndProcedure
