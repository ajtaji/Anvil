"""Draw described scenes through public Vulkan on Zentaji, and compute what they must show.

A scene is data: images, passes, draws, clears. The guest program below executes every
scene of a check in one boot, by public vk* calls only, and leaves each scene's stored
colors and depths in memory. expect() computes the same images from the Vulkan rules
in exact rational arithmetic; it shares no code with the driver or the 3D unit.
"""
# SPDX-License-Identifier: MIT
import argparse
from fractions import Fraction as Q
import json
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

from pmf_compiler import resolve_compiler
import zentaji_boot_image as B

ROOT = Path(__file__).resolve().parents[1]
W = H = 16
BGRA8, RGB565, D32 = 44, 4, 126
LOAD, CLEAR, DONT_CARE = 0, 1, 2
NEVER, LESS, EQUAL, LEQUAL, GREATER, NOTEQUAL, GEQUAL, ALWAYS = range(8)
COLOR_BIT, DEPTH_BIT = 1, 2

GUEST = r'''EnableFloatingPoint
XIncludeFile "Zentaji/Board/console.pbi"
XIncludeFile "Anvil/Hal/hal.pbi"
XIncludeFile "Anvil/Core/format.pbi"
XIncludeFile "Zentaji/Board/memory.pbi"
XIncludeFile "Anvil/Core/state.pbi"
XIncludeFile "Anvil/Core/memrange.pbi"
XIncludeFile "Zentaji/Board/graphics_queue.pbi"
XIncludeFile "Zentaji/Board/graphics_display.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_api.pbi"
XIncludeFile "Zentaji/Lib/Vulkan/vk_zentaji_backend.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_spirv_fixtures.pbi"
#ANVIL_VULKAN_BACKEND=3
XIncludeFile "Anvil/Graphics/Vulkan/vk_backend_select.pbi"
Global sceneCount.i,vertexWords.i,vsBytes.i,at.i
Global gPhysical.i,gDevice.i,gQueue.i,gPool.i,gCmd.i,gFence.i,gVs.i,gFs.i,gEmptyFs.i,emptyBytes.i,gTexVs.i,gTexFs.i,gTexLayout.i,gTexSet.i,imageWidth.i=16,imageHeight.i=16,gLayout.i,gVb.i,gStage.i,gStageAddress.i
Global gLastResult.i,gBack.i,gBackAddress.i,gIndex.i,gIndexAddress.i,gArgs.i,gArgsAddress.i
; How a scene is submitted: 0 step by step, 1 in one command buffer, 2 in two
; command buffers of one submission, the second beginning at the first pass.
Global gDynamic.i
Global gMode.i,gOpen.i,gSecond.i,gDeadPipes.i,gDeadPasses.i
Global Dim gCmds.i[2]
Global Dim deadPipes.i[5]
Global Dim deadPasses.i[4]
Global Dim deadFramebuffers.i[4]
Global Dim words.l[16]
Global Dim scene.l[16384]
Global Dim sceneStart.l[64]
Global Dim vertexData.l[8192]
Global Dim vsWords.l[256]
Global Dim emptyWords.l[64]
Global Dim upload.l[256]
Global Dim outCode.q[64]
Global Dim outResult.q[64]
Global Dim outFaults.q[64]
Global Dim outColor.l[16384]
Global Dim outDepth.l[16384]
Global Dim outRead.l[16384]
Global Dim outColorRead.l[16384]
Global Dim report.q[64]
Global Dim entry.a[5]
Global Dim stages.VkPipelineShaderStageCreateInfo[2]
Global Dim atts.VkAttachmentDescription[2]
Global Dim clears.l[8]
Global Dim views.i[2]
Global Dim pipes.i[5]
Global Dim push.l[4]
Procedure.i ScNext()
 at=at+1
 ProcedureReturn scene[at-1]
EndProcedure
Procedure.i ScBegin()
 Protected bi.VkCommandBufferBeginInfo
 If vkResetCommandBuffer(gCmd,0)<>0 : ProcedureReturn 1 : EndIf
 bi\sType=#VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO
 gLastResult=vkBeginCommandBuffer(gCmd,@bi)
 ProcedureReturn gLastResult
EndProcedure
Procedure.i ScOpen()
 If gOpen<>0 : ProcedureReturn 0 : EndIf
 gOpen=1
 ProcedureReturn ScBegin()
EndProcedure
Procedure.i ScFinish()
 Protected submit.VkSubmitInfo
 If gOpen=0 : ProcedureReturn 0 : EndIf
 gOpen=0
 gLastResult=vkEndCommandBuffer(gCmd)
 If gLastResult<>0 : ProcedureReturn gLastResult : EndIf
 submit\sType=#VK_STRUCTURE_TYPE_SUBMIT_INFO : submit\commandBufferCount=1+gSecond : submit\pCommandBuffers=@gCmds[0]
 gCmd=gCmds[0] : gSecond=0
 gLastResult=vkQueueSubmit(gQueue,1,@submit,gFence)
 If gLastResult<>0 : ProcedureReturn gLastResult : EndIf
 gLastResult=vkWaitForFences(gDevice,1,@gFence,1,250000000)
 If gLastResult<>0 : ProcedureReturn gLastResult : EndIf
 gLastResult=vkResetFences(gDevice,1,@gFence)
 ProcedureReturn gLastResult
EndProcedure
; The end of a step. A scene of one submission runs with its last step.
Procedure.i ScRun()
 If gMode<>0 : ProcedureReturn 0 : EndIf
 ProcedureReturn ScFinish()
EndProcedure
Procedure.i ScAccess(layout.i)
 Select layout
  Case #VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL : ProcedureReturn #VK_ACCESS_TRANSFER_WRITE_BIT
  Case #VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL : ProcedureReturn #VK_ACCESS_TRANSFER_READ_BIT
  Case #VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL : ProcedureReturn #VK_ACCESS_SHADER_READ_BIT
  Case #VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL : ProcedureReturn #VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT
  Case #VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL : ProcedureReturn #VK_ACCESS_DEPTH_STENCIL_ATTACHMENT_WRITE_BIT
 EndSelect
 ProcedureReturn 0
EndProcedure
Procedure ScBarrier(image.i,aspect.i,before.i,after.i)
 Protected b.VkImageMemoryBarrier
 b\sType=#VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER : b\oldLayout=before : b\newLayout=after
 b\srcQueueFamilyIndex=#VK_QUEUE_FAMILY_IGNORED : b\dstQueueFamilyIndex=#VK_QUEUE_FAMILY_IGNORED : b\image=image
 b\subresourceRange\aspectMask=aspect : b\subresourceRange\levelCount=1 : b\subresourceRange\layerCount=1
 b\srcAccessMask=ScAccess(before) : b\dstAccessMask=ScAccess(after)
 vkCmdPipelineBarrier(gCmd,#VK_PIPELINE_STAGE_ALL_COMMANDS_BIT,#VK_PIPELINE_STAGE_ALL_COMMANDS_BIT,0,0,0,0,0,1,@b)
EndProcedure
Procedure ScRegion(*r.VkBufferImageCopy,aspect.i)
 *r\imageSubresource\aspectMask=aspect : *r\imageSubresource\layerCount=1
 *r\imageExtent\width=16 : *r\imageExtent\height=16 : *r\imageExtent\depth=1
EndProcedure
Procedure.i ScCreateImage(format.i,tiling.i,usage.i,samples.i,*image)
 Protected ii.VkImageCreateInfo
 ii\sType=#VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO : ii\imageType=#VK_IMAGE_TYPE_2D : ii\format=format
 ii\extent\width=imageWidth : ii\extent\height=imageHeight : ii\extent\depth=1 : ii\mipLevels=1 : ii\arrayLayers=1 : ii\samples=samples
 ii\tiling=tiling : ii\usage=usage : ii\sharingMode=#VK_SHARING_MODE_EXCLUSIVE : ii\initialLayout=#VK_IMAGE_LAYOUT_UNDEFINED
 gLastResult=vkCreateImage(gDevice,@ii,0,*image)
 ProcedureReturn gLastResult
EndProcedure
Procedure.i ScImage(format.i,tiling.i,usage.i,aspect.i,*image,*mem,*view)
 Protected req.VkMemoryRequirements,alloc.VkMemoryAllocateInfo,iv.VkImageViewCreateInfo
 If ScCreateImage(format,tiling,usage,#VK_SAMPLE_COUNT_1_BIT,*image)<>0 : ProcedureReturn 1 : EndIf
 vkGetImageMemoryRequirements(gDevice,PeekI(*image),@req)
 alloc\sType=#VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO : alloc\allocationSize=req\size
 gLastResult=vkAllocateMemory(gDevice,@alloc,0,*mem) : If gLastResult<>0 : ProcedureReturn 2 : EndIf
 gLastResult=vkBindImageMemory(gDevice,PeekI(*image),PeekI(*mem),0) : If gLastResult<>0 : ProcedureReturn 3 : EndIf
 iv\sType=#VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO : iv\image=PeekI(*image) : iv\viewType=#VK_IMAGE_VIEW_TYPE_2D : iv\format=format
 iv\subresourceRange\aspectMask=aspect : iv\subresourceRange\levelCount=1 : iv\subresourceRange\layerCount=1
 gLastResult=vkCreateImageView(gDevice,@iv,0,*view) : If gLastResult<>0 : ProcedureReturn 4 : EndIf
 ProcedureReturn 0
EndProcedure
; One draw's pipeline, from the scene words of that draw. Leaves the cursor at
; the draw's push color.
Procedure.i ScPipeline(renderPass.i,useColor.i,useDepth.i,*pipeline)
 Protected dyn.VkPipelineDynamicStateCreateInfo
 Protected Dim states.l[2]
 Protected Dim attributes.VkVertexInputAttributeDescription[2]
 Protected binding.VkVertexInputBindingDescription,vi.VkPipelineVertexInputStateCreateInfo
 Protected ia.VkPipelineInputAssemblyStateCreateInfo,vp.VkViewport,sc.VkRect2D,vps.VkPipelineViewportStateCreateInfo
 Protected rs.VkPipelineRasterizationStateCreateInfo,ms.VkPipelineMultisampleStateCreateInfo,cba.VkPipelineColorBlendAttachmentState
 Protected vertex.i,fragment.i,layout.i,kind.i,cb.VkPipelineColorBlendStateCreateInfo,ds.VkPipelineDepthStencilStateCreateInfo,gp.VkGraphicsPipelineCreateInfo
 binding\stride=16 : binding\inputRate=#VK_VERTEX_INPUT_RATE_VERTEX
 attributes[0]\format=#VK_FORMAT_R32G32B32A32_SFLOAT
 vi\sType=#VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO : vi\vertexBindingDescriptionCount=1 : vi\pVertexBindingDescriptions=@binding
 vi\vertexAttributeDescriptionCount=1 : vi\pVertexAttributeDescriptions=@attributes[0]
 ia\sType=#VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO : ia\topology=#VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST
 ds\sType=#VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO
 ds\depthTestEnable=ScNext() : ds\depthCompareOp=ScNext() : ds\depthWriteEnable=ScNext()
 cba\colorWriteMask=15 : cba\blendEnable=ScNext()
 cba\srcColorBlendFactor=ScNext() : cba\dstColorBlendFactor=ScNext() : cba\colorBlendOp=ScNext()
 cba\srcAlphaBlendFactor=ScNext() : cba\dstAlphaBlendFactor=ScNext() : cba\alphaBlendOp=ScNext()
 cb\sType=#VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO : cb\attachmentCount=useColor : cb\pAttachments=@cba
 rs\sType=#VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO : rs\polygonMode=#VK_POLYGON_MODE_FILL
 rs\cullMode=ScNext() : rs\frontFace=ScNext() : PokeL(@rs\lineWidth,$3F800000)
 vertex=gVs : fragment=gFs : layout=gLayout : kind=ScNext()
 ScNext()
 If kind=1 : fragment=gEmptyFs : EndIf
 If kind=2
  ; The same sixteen bytes a vertex: its position, then its place in the texture.
  vertex=gTexVs : fragment=gTexFs : layout=gTexLayout : vi\vertexAttributeDescriptionCount=2
  attributes[0]\format=#VK_FORMAT_R32G32_SFLOAT : attributes[1]\format=#VK_FORMAT_R32G32_SFLOAT
  attributes[1]\location=1 : attributes[1]\offset=8
 EndIf
 PokeL(@vp\x,ScNext()) : PokeL(@vp\y,ScNext()) : PokeL(@vp\width,ScNext()) : PokeL(@vp\height,ScNext())
 PokeL(@vp\minDepth,ScNext()) : PokeL(@vp\maxDepth,ScNext())
 sc\offset\x=ScNext() : sc\offset\y=ScNext() : sc\extent\width=ScNext() : sc\extent\height=ScNext()
 vps\sType=#VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO : vps\viewportCount=1 : vps\pViewports=@vp : vps\scissorCount=1 : vps\pScissors=@sc
 states[0]=#VK_DYNAMIC_STATE_VIEWPORT : states[1]=#VK_DYNAMIC_STATE_SCISSOR
 dyn\sType=#VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO : dyn\dynamicStateCount=2 : dyn\pDynamicStates=@states[0]
 ms\sType=#VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO : ms\rasterizationSamples=#VK_SAMPLE_COUNT_1_BIT
 PokeL(@entry[0],$6E69616D)
 stages[0]\sType=#VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO : stages[0]\stage=#VK_SHADER_STAGE_VERTEX_BIT : stages[0]\module=vertex : stages[0]\pName=@entry[0]
 stages[1]\sType=#VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO : stages[1]\stage=#VK_SHADER_STAGE_FRAGMENT_BIT : stages[1]\module=fragment : stages[1]\pName=@entry[0]
 gp\sType=#VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO : gp\stageCount=2 : gp\pStages=@stages[0]
 gp\pVertexInputState=@vi : gp\pInputAssemblyState=@ia : gp\pViewportState=@vps : gp\pRasterizationState=@rs : gp\pMultisampleState=@ms
 gp\pColorBlendState=@cb
 If useDepth<>0 : gp\pDepthStencilState=@ds : EndIf
 If gDynamic<>0 : gp\pDynamicState=@dyn : EndIf
 gp\layout=layout : gp\renderPass=renderPass : gp\basePipelineIndex=-1
 gLastResult=vkCreateGraphicsPipelines(gDevice,0,1,@gp,0,*pipeline)
 ProcedureReturn gLastResult
EndProcedure
; Write the index values and arguments that the pass's draws name, by commands
; ahead of the pass and over whatever an earlier pass had there.
Procedure ScDrawInputs(items.i)
 Protected n.i,i.i,k.i,draws.i,first.i,count.i,via.i,wide.i,b.VkMemoryBarrier
 For n=1 To items
  If ScNext()=0
   first=ScNext() : count=ScNext() : via=scene[at+13] : at=at+28 : wide=draws&1
   If via=1 Or via=3 Or via=5
    k=first : If via=3 : k=0 : EndIf : If via=5 : k=first+7 : EndIf
    For i=0 To count-1
     If wide<>0 : words[i]=k+i : Else : PokeW(@words[0]+i*2,k+i) : EndIf
    Next
    vkCmdUpdateBuffer(gCmd,gIndex,draws*64,(count*(2+wide*2)+3)&-4,@words[0])
   EndIf
   If via>=2 And via<=4
    words[0]=count : words[1]=1 : If via=4 : words[1]=0 : EndIf
    words[2]=first : words[3]=0 : words[4]=0
    If via=3 : words[2]=0 : words[3]=first : EndIf
    vkCmdUpdateBuffer(gCmd,gArgs,draws*32,20,@words[0])
   EndIf
   draws=draws+1
  Else
   at=at+9
  EndIf
 Next
 b\sType=#VK_STRUCTURE_TYPE_MEMORY_BARRIER : b\srcAccessMask=#VK_ACCESS_TRANSFER_WRITE_BIT
 b\dstAccessMask=#VK_ACCESS_INDEX_READ_BIT|#VK_ACCESS_INDIRECT_COMMAND_READ_BIT
 vkCmdPipelineBarrier(gCmd,#VK_PIPELINE_STAGE_TRANSFER_BIT,#VK_PIPELINE_STAGE_DRAW_INDIRECT_BIT|#VK_PIPELINE_STAGE_VERTEX_INPUT_BIT,0,1,@b,0,0,0,0)
EndProcedure
Procedure.i ScPass(colorView.i,colorFormat.i,*colorLayout,depthView.i,*depthLayout)
 Protected aref.VkAttachmentReference,dref.VkAttachmentReference,sub.VkSubpassDescription,rpci.VkRenderPassCreateInfo
 Protected fbci.VkFramebufferCreateInfo,rpbi.VkRenderPassBeginInfo,ca.VkClearAttachment,cr.VkClearRect
 Protected useColor.i,useDepth.i,n.i,items.i,draws.i,first.i,count.i,start.i,rp.i,fb.i,rc.i,kind.i,offset.q=0,slot.i,shader.i,via.i
 useColor=ScNext() : useDepth=ScNext()
 For n=0 To 7 : clears[n]=0 : Next
 sub\pipelineBindPoint=#VK_PIPELINE_BIND_POINT_GRAPHICS
 n=ScNext()
 If useColor<>0
  atts[0]\format=colorFormat : atts[0]\loadOp=n : views[0]=colorView
  atts[0]\initialLayout=#VK_IMAGE_LAYOUT_UNDEFINED : If n=#VK_ATTACHMENT_LOAD_OP_LOAD : atts[0]\initialLayout=PeekI(*colorLayout) : EndIf
  atts[0]\finalLayout=#VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL : PokeI(*colorLayout,atts[0]\finalLayout)
  aref\layout=#VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL : sub\colorAttachmentCount=1 : sub\pColorAttachments=@aref
 EndIf
 For n=0 To 3 : clears[n]=ScNext() : Next
 n=ScNext()
 If useDepth<>0
  atts[useColor]\format=#VK_FORMAT_D32_SFLOAT : atts[useColor]\loadOp=n : views[useColor]=depthView
  atts[useColor]\initialLayout=#VK_IMAGE_LAYOUT_UNDEFINED : If n=#VK_ATTACHMENT_LOAD_OP_LOAD : atts[useColor]\initialLayout=PeekI(*depthLayout) : EndIf
  atts[useColor]\finalLayout=#VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL : PokeI(*depthLayout,atts[useColor]\finalLayout)
  dref\attachment=useColor : dref\layout=#VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL : sub\pDepthStencilAttachment=@dref
  clears[useColor*4]=ScNext()
 Else
  ScNext()
 EndIf
 For n=0 To 1
  atts[n]\samples=#VK_SAMPLE_COUNT_1_BIT : atts[n]\storeOp=#VK_ATTACHMENT_STORE_OP_STORE
  atts[n]\stencilLoadOp=#VK_ATTACHMENT_LOAD_OP_DONT_CARE : atts[n]\stencilStoreOp=#VK_ATTACHMENT_STORE_OP_DONT_CARE
 Next
 rpci\sType=#VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO : rpci\attachmentCount=useColor+useDepth : rpci\pAttachments=@atts[0] : rpci\subpassCount=1 : rpci\pSubpasses=@sub
 gLastResult=vkCreateRenderPass(gDevice,@rpci,0,@rp) : If gLastResult<>0 : ProcedureReturn 20 : EndIf
 fbci\sType=#VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO : fbci\renderPass=rp : fbci\attachmentCount=useColor+useDepth : fbci\pAttachments=@views[0]
 fbci\width=16 : fbci\height=16 : fbci\layers=1
 gLastResult=vkCreateFramebuffer(gDevice,@fbci,0,@fb) : If gLastResult<>0 : ProcedureReturn 21 : EndIf
 items=ScNext() : start=at
 ; Pipelines first, then the recording walks the same words again.
 For n=1 To items
  kind=ScNext()
  If kind=0
   ScNext() : ScNext()
   If ScPipeline(rp,useColor,useDepth,@pipes[draws])<>0 : ProcedureReturn 22 : EndIf
   draws=draws+1 : at=at+4
  Else
   at=at+9
  EndIf
 Next
 at=start : draws=0
 If ScOpen()<>0 : ProcedureReturn 23 : EndIf
 ScDrawInputs(items) : at=start
 If gMode=2 And gSecond=0
  gLastResult=vkEndCommandBuffer(gCmd) : If gLastResult<>0 : ProcedureReturn 25 : EndIf
  gSecond=1 : gCmd=gCmds[1] : If ScBegin()<>0 : ProcedureReturn 26 : EndIf
 EndIf
 rpbi\sType=#VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO : rpbi\renderPass=rp : rpbi\framebuffer=fb
 rpbi\renderArea\extent\width=16 : rpbi\renderArea\extent\height=16 : rpbi\clearValueCount=useColor+useDepth : rpbi\pClearValues=@clears[0]
 vkCmdBeginRenderPass(gCmd,@rpbi,#VK_SUBPASS_CONTENTS_INLINE)
 vkCmdBindVertexBuffers(gCmd,0,1,@gVb,@offset)
 For n=1 To items
  kind=ScNext()
  If kind=0
   first=ScNext() : count=ScNext() : shader=scene[at+12] : via=scene[at+13] : slot=at+14 : at=at+24
   If gDynamic<>0
    vkCmdSetViewport(gCmd,0,1,@scene[slot]) : vkCmdSetScissor(gCmd,0,1,@scene[slot+6])
   EndIf
   For slot=0 To 3 : push[slot]=ScNext() : Next
   vkCmdBindPipeline(gCmd,#VK_PIPELINE_BIND_POINT_GRAPHICS,pipes[draws]) : draws=draws+1
   If shader=2
    vkCmdBindDescriptorSets(gCmd,#VK_PIPELINE_BIND_POINT_GRAPHICS,gTexLayout,0,1,@gTexSet,0,0)
   Else
    vkCmdPushConstants(gCmd,gLayout,#VK_SHADER_STAGE_FRAGMENT_BIT,0,16,@push[0])
   EndIf
   ; Each draw has its own place; odd ones have indices of 32 bits.
   If via=1 Or via=3 Or via=5 : vkCmdBindIndexBuffer(gCmd,gIndex,(draws-1)*64,(draws-1)&1) : EndIf
   Select via
    Case 0 : vkCmdDraw(gCmd,count,1,first,0)
    Case 1 : vkCmdDrawIndexed(gCmd,count,1,0,0,0)
    Case 5 : vkCmdDrawIndexed(gCmd,count,1,0,-7,0)
    Case 3 : vkCmdDrawIndexedIndirect(gCmd,gArgs,(draws-1)*32,1,20)
    Default : vkCmdDrawIndirect(gCmd,gArgs,(draws-1)*32,1,16)
   EndSelect
  Else
   ca\aspectMask=ScNext() : ca\colorAttachment=0
   cr\rect\offset\x=ScNext() : cr\rect\offset\y=ScNext() : cr\rect\extent\width=ScNext() : cr\rect\extent\height=ScNext() : cr\layerCount=1
   For slot=0 To 3 : ca\clearValue[slot]=ScNext() : Next
   vkCmdClearAttachments(gCmd,1,@ca,1,@cr)
  EndIf
 Next
 vkCmdEndRenderPass(gCmd)
 rc=ScRun()
 If gMode=0
  For n=0 To draws-1 : vkDestroyPipeline(gDevice,pipes[n],0) : Next
  vkDestroyFramebuffer(gDevice,fb,0) : vkDestroyRenderPass(gDevice,rp,0)
 Else
  For n=0 To draws-1 : deadPipes[gDeadPipes]=pipes[n] : gDeadPipes=gDeadPipes+1 : Next
  deadPasses[gDeadPasses]=rp : deadFramebuffers[gDeadPasses]=fb : gDeadPasses=gDeadPasses+1
 EndIf
 If rc<>0 : ProcedureReturn 24 : EndIf
 ProcedureReturn 0
EndProcedure
; The scene's texture: uploaded from its rows, then bound with its sampler.
Procedure.i ScTexture(*image,*mem,*view,*sampler)
 Protected format.i,tiling.i,filter.i,modeU.i,modeV.i,n.i,region.VkBufferImageCopy
 Protected sci.VkSamplerCreateInfo,di.VkDescriptorImageInfo,write.VkWriteDescriptorSet
 format=ScNext() : tiling=ScNext() : imageWidth=ScNext() : imageHeight=ScNext()
 filter=ScNext() : modeU=ScNext() : modeV=ScNext()
 n=0
 If format<>0 : n=ScImage(format,tiling,#VK_IMAGE_USAGE_SAMPLED_BIT|#VK_IMAGE_USAGE_TRANSFER_DST_BIT,#VK_IMAGE_ASPECT_COLOR_BIT,*image,*mem,*view) : EndIf
 region\imageExtent\width=imageWidth : region\imageExtent\height=imageHeight : region\imageExtent\depth=1
 imageWidth=16 : imageHeight=16
 If n<>0 Or format=0 : ProcedureReturn n : EndIf
 For n=0 To 255 : PokeL(gStageAddress+n*4,upload[n]) : Next
 region\imageSubresource\aspectMask=#VK_IMAGE_ASPECT_COLOR_BIT : region\imageSubresource\layerCount=1
 If ScOpen()<>0 : ProcedureReturn 5 : EndIf
 ScBarrier(PeekI(*image),#VK_IMAGE_ASPECT_COLOR_BIT,#VK_IMAGE_LAYOUT_UNDEFINED,#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL)
 vkCmdCopyBufferToImage(gCmd,gStage,PeekI(*image),#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,1,@region)
 ScBarrier(PeekI(*image),#VK_IMAGE_ASPECT_COLOR_BIT,#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,#VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL)
 If ScRun()<>0 : ProcedureReturn 6 : EndIf
 sci\sType=#VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO : sci\minFilter=filter : sci\magFilter=filter
 sci\addressModeU=modeU : sci\addressModeV=modeV
 gLastResult=vkCreateSampler(gDevice,@sci,0,*sampler) : If gLastResult<>0 : ProcedureReturn 7 : EndIf
 di\sampler=PeekI(*sampler) : di\imageView=PeekI(*view) : di\imageLayout=#VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL
 write\sType=#VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET : write\dstSet=gTexSet : write\descriptorCount=1
 write\descriptorType=#VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER : write\pImageInfo=@di
 vkUpdateDescriptorSets(gDevice,1,@write,0,0)
 ProcedureReturn 0
EndProcedure
Procedure.i ScScene(index.i)
 Protected format.i,depth.i,colorTiling.i,depthTiling.i,pre.i,value.i,passes.i,n.i,rc.i,base.i
 Protected colorPre.i,colorAt.i,texImage.i,texMem.i,texView.i,sampler.i
 Protected colorImage.i,colorMem.i,colorView.i,colorLayout.i,depthImage.i,depthMem.i,depthView.i,depthLayout.i
 Protected ds.VkClearDepthStencilValue,range.VkImageSubresourceRange,region.VkBufferImageCopy
 at=sceneStart[index]
 gMode=ScNext() : gDynamic=ScNext()
 avkZenListItems=ScNext() : If avkZenListItems=0 : avkZenListItems=#AVK_ZEN_MAX_ITEMS : EndIf
 For n=0 To 255 : PokeL(gBackAddress+n*4,$DEADBEEF) : PokeL(gBackAddress+2048+n*4,$DEADBEEF) : Next
 For n=0 To 79 : PokeL(gIndexAddress+n*4,$FFFFFFFF) : Next
 For n=0 To 39 : PokeL(gArgsAddress+n*4,$FFFFFFFF) : Next
 rc=ScTexture(@texImage,@texMem,@texView,@sampler) : If rc<>0 : ProcedureReturn 30+rc : EndIf
 colorPre=ScNext() : colorAt=at : at=at+10
 format=ScNext() : colorTiling=ScNext() : depth=ScNext() : depthTiling=ScNext() : pre=ScNext() : value=ScNext() : passes=ScNext()
 If format<>0
  rc=ScImage(format,colorTiling,#VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT|#VK_IMAGE_USAGE_TRANSFER_SRC_BIT|#VK_IMAGE_USAGE_TRANSFER_DST_BIT,#VK_IMAGE_ASPECT_COLOR_BIT,@colorImage,@colorMem,@colorView)
  If rc<>0 : ProcedureReturn rc : EndIf
 EndIf
 If depth<>0
  rc=ScImage(#VK_FORMAT_D32_SFLOAT,depthTiling,#VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT|#VK_IMAGE_USAGE_TRANSFER_SRC_BIT|#VK_IMAGE_USAGE_TRANSFER_DST_BIT,#VK_IMAGE_ASPECT_DEPTH_BIT,@depthImage,@depthMem,@depthView)
  If rc<>0 : ProcedureReturn 10+rc : EndIf
 EndIf
 ; Colors written ahead of the first pass: a clear command, then an upload of one region.
 If colorPre<>0
  If ScOpen()<>0 : ProcedureReturn 5 : EndIf
  range\aspectMask=#VK_IMAGE_ASPECT_COLOR_BIT : range\levelCount=1 : range\layerCount=1
  ScBarrier(colorImage,#VK_IMAGE_ASPECT_COLOR_BIT,#VK_IMAGE_LAYOUT_UNDEFINED,#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL)
  For n=0 To 3 : clears[n]=scene[colorAt+n] : Next
  vkCmdClearColorImage(gCmd,colorImage,#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,@clears[0],1,@range)
  colorLayout=#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL
  If ScRun()<>0 : ProcedureReturn 6 : EndIf
  If colorPre=2
   For n=0 To 255 : PokeL(gStageAddress+n*4,upload[n]) : Next
   region\imageSubresource\aspectMask=#VK_IMAGE_ASPECT_COLOR_BIT : region\imageSubresource\layerCount=1
   region\imageOffset\x=scene[colorAt+4] : region\imageOffset\y=scene[colorAt+5]
   region\imageExtent\width=scene[colorAt+6] : region\imageExtent\height=scene[colorAt+7] : region\imageExtent\depth=1
   region\bufferOffset=scene[colorAt+8] : region\bufferRowLength=scene[colorAt+9]
   If ScOpen()<>0 : ProcedureReturn 7 : EndIf
   vkCmdCopyBufferToImage(gCmd,gStage,colorImage,#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,1,@region)
   If ScRun()<>0 : ProcedureReturn 8 : EndIf
   region\imageOffset\x=0 : region\imageOffset\y=0 : region\bufferOffset=0 : region\bufferRowLength=0
  EndIf
 EndIf
 ; Depths written ahead of the first pass: by a clear command, or by an upload.
 If pre<>0
  If ScOpen()<>0 : ProcedureReturn 15 : EndIf
  ScBarrier(depthImage,#VK_IMAGE_ASPECT_DEPTH_BIT,#VK_IMAGE_LAYOUT_UNDEFINED,#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL)
  If pre=1
   PokeL(@ds\depth,value) : range\aspectMask=#VK_IMAGE_ASPECT_DEPTH_BIT : range\levelCount=1 : range\layerCount=1
   vkCmdClearDepthStencilImage(gCmd,depthImage,#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,@ds,1,@range)
  Else
   For n=0 To 255 : PokeL(gStageAddress+n*4,upload[n]) : Next
   ScRegion(@region,#VK_IMAGE_ASPECT_DEPTH_BIT)
   vkCmdCopyBufferToImage(gCmd,gStage,depthImage,#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,1,@region)
  EndIf
  ScBarrier(depthImage,#VK_IMAGE_ASPECT_DEPTH_BIT,#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,#VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL)
  depthLayout=#VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL
  If ScRun()<>0 : ProcedureReturn 16 : EndIf
 EndIf
 For n=1 To passes
  rc=ScPass(colorView,format,@colorLayout,depthView,@depthLayout)
  If rc<>0 : ProcedureReturn rc : EndIf
 Next
 ; The stored texels through copies, R5G6B5 at a buffer offset of one texel.
 If format<>0
  If ScOpen()<>0 : ProcedureReturn 9 : EndIf
  ScBarrier(colorImage,#VK_IMAGE_ASPECT_COLOR_BIT,colorLayout,#VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL)
  ScRegion(@region,#VK_IMAGE_ASPECT_COLOR_BIT)
  If format=#VK_FORMAT_R5G6B5_UNORM_PACK16 : region\bufferOffset=2 : EndIf
  vkCmdCopyImageToBuffer(gCmd,colorImage,#VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,gBack,1,@region)
  If ScRun()<>0 : ProcedureReturn 9 : EndIf
 EndIf
 If depth<>0
  If ScOpen()<>0 : ProcedureReturn 17 : EndIf
  ScBarrier(depthImage,#VK_IMAGE_ASPECT_DEPTH_BIT,depthLayout,#VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL)
  ScRegion(@region,#VK_IMAGE_ASPECT_DEPTH_BIT) : region\bufferOffset=2048
  vkCmdCopyImageToBuffer(gCmd,depthImage,#VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,gBack,1,@region)
  If ScRun()<>0 : ProcedureReturn 18 : EndIf
 EndIf
 rc=ScFinish() : gMode=0
 If rc<>0 : ProcedureReturn 19 : EndIf
 While gDeadPipes>0 : gDeadPipes=gDeadPipes-1 : vkDestroyPipeline(gDevice,deadPipes[gDeadPipes],0) : Wend
 While gDeadPasses>0
  gDeadPasses=gDeadPasses-1
  vkDestroyFramebuffer(gDevice,deadFramebuffers[gDeadPasses],0) : vkDestroyRenderPass(gDevice,deadPasses[gDeadPasses],0)
 Wend
 If format<>0
  base=AnvilVkImageAddress(colorImage)
  For n=0 To 255
   If format=#VK_FORMAT_R5G6B5_UNORM_PACK16
    outColor[index*256+n]=PeekU(base+n*2) : outColorRead[index*256+n]=PeekU(gBackAddress+2+n*2)
   Else
    outColor[index*256+n]=PeekL(base+n*4) : outColorRead[index*256+n]=PeekL(gBackAddress+n*4)
   EndIf
  Next
 EndIf
 If depth<>0
  base=AnvilVkImageAddress(depthImage)
  For n=0 To 255 : outDepth[index*256+n]=PeekL(base+n*4) : outRead[index*256+n]=PeekL(gBackAddress+2048+n*4) : Next
  vkDestroyImageView(gDevice,depthView,0) : vkDestroyImage(gDevice,depthImage,0) : vkFreeMemory(gDevice,depthMem,0)
 EndIf
 If format<>0 : vkDestroyImageView(gDevice,colorView,0) : vkDestroyImage(gDevice,colorImage,0) : vkFreeMemory(gDevice,colorMem,0) : EndIf
 If texImage<>0 : vkDestroySampler(gDevice,sampler,0) : vkDestroyImageView(gDevice,texView,0) : vkDestroyImage(gDevice,texImage,0) : vkFreeMemory(gDevice,texMem,0) : EndIf
 ProcedureReturn 0
EndProcedure
Procedure.i ScTextureSetup()
 Protected smci.VkShaderModuleCreateInfo,dsb.VkDescriptorSetLayoutBinding,dlci.VkDescriptorSetLayoutCreateInfo,plci.VkPipelineLayoutCreateInfo
 Protected dpci.VkDescriptorPoolCreateInfo,dps.VkDescriptorPoolSize,dsai.VkDescriptorSetAllocateInfo,dsl.i,pool.i
 smci\sType=#VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO : smci\codeSize=vtpBuildVsD() : smci\pCode=@vtpVsD[0]
 If vkCreateShaderModule(gDevice,@smci,0,@gTexVs)<>0 : ProcedureReturn 1 : EndIf
 smci\codeSize=vtpBuildFsD() : smci\pCode=@vtpFsD[0]
 If vkCreateShaderModule(gDevice,@smci,0,@gTexFs)<>0 : ProcedureReturn 2 : EndIf
 dsb\descriptorType=#VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER : dsb\descriptorCount=1 : dsb\stageFlags=#VK_SHADER_STAGE_FRAGMENT_BIT
 dlci\sType=#VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO : dlci\bindingCount=1 : dlci\pBindings=@dsb
 If vkCreateDescriptorSetLayout(gDevice,@dlci,0,@dsl)<>0 : ProcedureReturn 3 : EndIf
 plci\sType=#VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO : plci\setLayoutCount=1 : plci\pSetLayouts=@dsl
 If vkCreatePipelineLayout(gDevice,@plci,0,@gTexLayout)<>0 : ProcedureReturn 4 : EndIf
 dps\type=#VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER : dps\descriptorCount=1
 dpci\sType=#VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO : dpci\maxSets=1 : dpci\poolSizeCount=1 : dpci\pPoolSizes=@dps
 If vkCreateDescriptorPool(gDevice,@dpci,0,@pool)<>0 : ProcedureReturn 5 : EndIf
 dsai\sType=#VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO : dsai\descriptorPool=pool : dsai\descriptorSetCount=1 : dsai\pSetLayouts=@dsl
 If vkAllocateDescriptorSets(gDevice,@dsai,@gTexSet)<>0 : ProcedureReturn 6 : EndIf
 ProcedureReturn 0
EndProcedure
Procedure.i ScBuffer(bytes.i,usage.i,*buffer)
 Protected bci.VkBufferCreateInfo,req.VkMemoryRequirements,alloc.VkMemoryAllocateInfo,mem.i
 bci\sType=#VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO : bci\size=bytes : bci\usage=usage : bci\sharingMode=#VK_SHARING_MODE_EXCLUSIVE
 If vkCreateBuffer(gDevice,@bci,0,*buffer)<>0 : ProcedureReturn 0 : EndIf
 vkGetBufferMemoryRequirements(gDevice,PeekI(*buffer),@req)
 alloc\sType=#VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO : alloc\allocationSize=req\size
 If vkAllocateMemory(gDevice,@alloc,0,@mem)<>0 Or vkBindBufferMemory(gDevice,PeekI(*buffer),mem,0)<>0 : ProcedureReturn 0 : EndIf
 ProcedureReturn AnvilVkBufferAddress(PeekI(*buffer))
EndProcedure
; An odd rectangle from one image to another of the format: every texel of the
; second is counted that is neither the copied one nor the clear's. Minus the
; step where a call failed.
Procedure.i ScCopyMismatches(format.i,aspect.i,sourceTiling.i,destinationTiling.i,usage.i)
 Protected a.i,aMem.i,aView.i,b.i,bMem.i,bView.i,region.VkBufferImageCopy,copy.VkImageCopy,range.VkImageSubresourceRange
 Protected ds.VkClearDepthStencilValue,x.i,y.i,texel.i=4,got.i,want.i,background.i,bad.i,bBase.i
 usage=usage|#VK_IMAGE_USAGE_TRANSFER_SRC_BIT|#VK_IMAGE_USAGE_TRANSFER_DST_BIT
 If ScImage(format,sourceTiling,usage,aspect,@a,@aMem,@aView)<>0 Or ScImage(format,destinationTiling,usage,aspect,@b,@bMem,@bView)<>0 : ProcedureReturn -1 : EndIf
 For x=0 To 255 : PokeL(gStageAddress+x*4,x*$01030507+$11) : Next
 If ScOpen()<>0 : ProcedureReturn -2 : EndIf
 ScBarrier(a,aspect,#VK_IMAGE_LAYOUT_UNDEFINED,#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL) : ScRegion(@region,aspect)
 vkCmdCopyBufferToImage(gCmd,gStage,a,#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,1,@region)
 If ScRun()<>0 : ProcedureReturn -3 : EndIf
 If ScOpen()<>0 : ProcedureReturn -4 : EndIf
 ScBarrier(b,aspect,#VK_IMAGE_LAYOUT_UNDEFINED,#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL)
 range\aspectMask=aspect : range\levelCount=1 : range\layerCount=1
 clears[0]=0 : clears[1]=$3F800000 : clears[2]=0 : clears[3]=0
 If aspect=#VK_IMAGE_ASPECT_DEPTH_BIT
  PokeL(@ds\depth,$3F800000) : vkCmdClearDepthStencilImage(gCmd,b,#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,@ds,1,@range)
 Else
  vkCmdClearColorImage(gCmd,b,#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,@clears[0],1,@range)
 EndIf
 If ScRun()<>0 : ProcedureReturn -5 : EndIf
 If ScOpen()<>0 : ProcedureReturn -6 : EndIf
 ScBarrier(a,aspect,#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,#VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL)
 copy\srcSubresource\aspectMask=aspect : copy\srcSubresource\layerCount=1 : copy\srcOffset\x=3 : copy\srcOffset\y=1
 copy\dstSubresource\aspectMask=aspect : copy\dstSubresource\layerCount=1 : copy\dstOffset\x=6 : copy\dstOffset\y=5
 copy\extent\width=9 : copy\extent\height=7 : copy\extent\depth=1
 vkCmdCopyImage(gCmd,a,#VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,b,#VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,1,@copy)
 If ScFinish()<>0 : ProcedureReturn -7 : EndIf
 background=$0000FF00
 If format=#VK_FORMAT_R5G6B5_UNORM_PACK16 : texel=2 : background=$07E0 : EndIf
 If format=#VK_FORMAT_D32_SFLOAT : background=$3F800000 : EndIf
 bBase=AnvilVkImageAddress(b)
 For y=0 To 15
  For x=0 To 15
   want=background
   If x>=6 And x<15 And y>=5 And y<12
    want=PeekL(gStageAddress+((y-4)*16+x-3)*4)&$FFFFFFFF : If texel=2 : want=PeekU(gStageAddress+((y-4)*16+x-3)*2) : EndIf
   EndIf
   got=PeekL(bBase+(y*16+x)*4)&$FFFFFFFF : If texel=2 : got=PeekU(bBase+(y*16+x)*2) : EndIf
   If got<>want : bad=bad+1 : EndIf
  Next
 Next
 vkDestroyImageView(gDevice,aView,0) : vkDestroyImage(gDevice,a,0) : vkFreeMemory(gDevice,aMem,0)
 vkDestroyImageView(gDevice,bView,0) : vkDestroyImage(gDevice,b,0) : vkFreeMemory(gDevice,bMem,0)
 ProcedureReturn bad
EndProcedure
; What the device says about itself: @ANSWERS@
Procedure ScAnswers()
 Protected fp.VkFormatProperties,image.i,ifp.VkImageFormatProperties,props.VkPhysicalDeviceProperties
@ANSWERS_BODY@
EndProcedure
Procedure.i Main(table.i,source.i,context.i)
 Protected ici.VkInstanceCreateInfo,qci.VkDeviceQueueCreateInfo,dci.VkDeviceCreateInfo,pci.VkCommandPoolCreateInfo
 Protected cbai.VkCommandBufferAllocateInfo,fci.VkFenceCreateInfo,smci.VkShaderModuleCreateInfo,plci.VkPipelineLayoutCreateInfo,pcr.VkPushConstantRange
 Protected instance.i,count.l=1,priority.l=0,n.i,address.i
 If ZentajiMemoryBind(context)<>1 Or ZentajiMemoryGraphicsInit($400000)<>1 : ProcedureReturn 1 : EndIf
 If AnvilVkZentajiWindow(zenMemoryGraphicsBase,zenMemoryGraphicsBytes)<>0 : ProcedureReturn 2 : EndIf
 PokeQ(#ZEN_IDLE_INTC+$120,3) : PokeQ(#ZEN_IDLE_INTC+$F008,2)
 If ZentajiPromptIdlePrepare(1000)<>1 : ProcedureReturn 3 : EndIf
 ici\sType=#VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO
 If vkCreateInstance(@ici,0,@instance)<>0 : ProcedureReturn 4 : EndIf
 If vkEnumeratePhysicalDevices(instance,@count,@gPhysical)<>0 Or count<>1 : ProcedureReturn 5 : EndIf
 qci\sType=#VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO : qci\queueCount=1 : qci\pQueuePriorities=@priority
 dci\sType=#VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO : dci\queueCreateInfoCount=1 : dci\pQueueCreateInfos=@qci
 If vkCreateDevice(gPhysical,@dci,0,@gDevice)<>0 : ProcedureReturn 6 : EndIf
 vkGetDeviceQueue(gDevice,0,0,@gQueue)
 pci\sType=#VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO : pci\flags=#VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT
 If vkCreateCommandPool(gDevice,@pci,0,@gPool)<>0 : ProcedureReturn 7 : EndIf
 cbai\sType=#VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO : cbai\commandPool=gPool : cbai\level=#VK_COMMAND_BUFFER_LEVEL_PRIMARY : cbai\commandBufferCount=2
 If vkAllocateCommandBuffers(gDevice,@cbai,@gCmds[0])<>0 : ProcedureReturn 8 : EndIf
 gCmd=gCmds[0]
 fci\sType=#VK_STRUCTURE_TYPE_FENCE_CREATE_INFO
 If vkCreateFence(gDevice,@fci,0,@gFence)<>0 : ProcedureReturn 9 : EndIf
 address=ScBuffer(vertexWords*4,#VK_BUFFER_USAGE_VERTEX_BUFFER_BIT,@gVb)
 If address=0 : ProcedureReturn 10 : EndIf
 For n=0 To vertexWords-1 : PokeL(address+n*4,vertexData[n]) : Next
 gStageAddress=ScBuffer(1024,#VK_BUFFER_USAGE_TRANSFER_SRC_BIT|#VK_BUFFER_USAGE_TRANSFER_DST_BIT,@gStage)
 gBackAddress=ScBuffer(4096,#VK_BUFFER_USAGE_TRANSFER_DST_BIT,@gBack)
 gIndexAddress=ScBuffer(320,#VK_BUFFER_USAGE_TRANSFER_DST_BIT|#VK_BUFFER_USAGE_INDEX_BUFFER_BIT,@gIndex)
 gArgsAddress=ScBuffer(160,#VK_BUFFER_USAGE_TRANSFER_DST_BIT|#VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT,@gArgs)
 If gStageAddress=0 Or gBackAddress=0 Or gIndexAddress=0 Or gArgsAddress=0 : ProcedureReturn 11 : EndIf
 smci\sType=#VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO : smci\codeSize=vsBytes : smci\pCode=@vsWords[0]
 If vkCreateShaderModule(gDevice,@smci,0,@gVs)<>0 : ProcedureReturn 12 : EndIf
 smci\codeSize=vtpBuildFsA() : smci\pCode=@vtpFsA[0]
 If vkCreateShaderModule(gDevice,@smci,0,@gFs)<>0 : ProcedureReturn 13 : EndIf
 smci\codeSize=emptyBytes : smci\pCode=@emptyWords[0]
 If vkCreateShaderModule(gDevice,@smci,0,@gEmptyFs)<>0 : ProcedureReturn 17 : EndIf
 pcr\stageFlags=#VK_SHADER_STAGE_FRAGMENT_BIT : pcr\size=16
 plci\sType=#VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO : plci\pushConstantRangeCount=1 : plci\pPushConstantRanges=@pcr
 If vkCreatePipelineLayout(gDevice,@plci,0,@gLayout)<>0 : ProcedureReturn 14 : EndIf
 n=ScTextureSetup() : If n<>0 : report[62]=n : report[63]=AnvilVkFaultText() : ProcedureReturn 18 : EndIf
 For n=0 To sceneCount-1
  gLastResult=0 : outCode[n]=ScScene(n) : outResult[n]=gLastResult : outFaults[n]=AnvilVkFaultCount()
  If outCode[n]<>0 : report[62]=avkBackendLastNativeError() : report[63]=AnvilVkFaultText() : ProcedureReturn 15 : EndIf
 Next
 ScAnswers()
 vkDeviceWaitIdle(gDevice)
 If ZentajiPromptIdleRelease()<>1 : ProcedureReturn 16 : EndIf
 ProcedureReturn 42
EndProcedure
'''


def f32(value):
    """The bits of a rational rounded to binary32, ties to even."""
    return struct.unpack('<I', struct.pack('<f', nearest32(Q(value))))[0]


def nearest32(value):
    if value == 0:
        return 0.0
    sign, value = (-1.0, -value) if value < 0 else (1.0, value)
    e = 0
    while value >= Q(2) ** (e + 1):
        e += 1
    while value < Q(2) ** e:
        e -= 1
    e = max(e, -126)
    scaled = value / Q(2) ** (e - 23)
    whole = round(scaled)               # Fraction rounds half to even
    return sign * float(Q(whole) * Q(2) ** (e - 23))


def bits32(bits):
    return Q(struct.unpack('<f', struct.pack('<I', bits))[0])


def vertex_shader():
    """layout(location=0) in vec4 p; void main() { gl_Position = p; }"""
    words = [0x07230203, 0x00010000, 0, 21, 0]

    def ins(op, *args):
        words.append(((len(args) + 1) << 16) | op)
        words.extend(args)
    ins(17, 1); ins(14, 0, 1); ins(15, 0, 16, 0x6E69616D, 0, 13, 14)
    ins(72, 8, 0, 11, 0); ins(71, 8, 2); ins(71, 13, 30, 0)
    ins(19, 1); ins(33, 2, 1); ins(22, 3, 32); ins(23, 5, 3, 4)
    ins(32, 6, 1, 5); ins(30, 8, 5); ins(32, 9, 3, 8); ins(32, 7, 3, 5)
    ins(21, 10, 32, 1); ins(43, 10, 11, 0)
    ins(59, 6, 13, 1); ins(59, 9, 14, 3)
    ins(54, 1, 16, 0, 2); ins(248, 17); ins(61, 5, 18, 13)
    ins(65, 7, 19, 14, 11); ins(62, 19, 18); ins(253); ins(56)
    return words


def empty_fragment_shader():
    """void main() { }"""
    return [0x07230203, 0x00010000, 0, 5, 0, 2 << 16 | 17, 1, 3 << 16 | 14, 0, 1, 5 << 16 | 15, 4, 3, 0x6E69616D, 0,
            3 << 16 | 16, 3, 7, 2 << 16 | 19, 1, 3 << 16 | 33, 2, 1, 5 << 16 | 54, 1, 3, 0, 2, 2 << 16 | 248, 4, 1 << 16 | 253, 1 << 16 | 56]


class Scenes:
    """Scene words, shared vertices, and the exact picture of each scene."""

    def __init__(self):
        self.names, self.scenes, self.vertices = [], [], []

    def add(self, name, **scene):
        self.names.append(name)
        self.scenes.append(scene)

    def triangle(self, *points):
        first = len(self.vertices)
        self.vertices += [tuple(Q(c) for c in p) for p in points]
        return first

    def quad(self, x0, y0, x1, y1, z=0, right=None, w=1, turn=False):
        """Two triangles over the pixels x0..x1, y0..y1; z runs to `right` across x."""
        right = z if right is None else right
        w = Q(w)

        def p(x, y):
            depth = Q(z) if x == x0 else Q(right)
            return ((Q(2 * x, W) - 1) * w, (Q(2 * y, H) - 1) * w, depth * w, w)
        a, b, c, d = p(x0, y0), p(x1, y0), p(x0, y1), p(x1, y1)
        order = (a, c, b, b, c, d) if turn else (a, b, c, c, b, d)
        return self.triangle(*order), 6

    def textured(self, x0, y0, x1, y1, u0, v0, u1, v1):
        """The same rectangle for a textured draw; a vertex is x, y, u, v."""
        def p(x, y):
            return Q(2 * x, W) - 1, Q(2 * y, H) - 1, Q(u0 if x == x0 else u1), Q(v0 if y == y0 else v1)
        a, b, c, d = p(x0, y0), p(x1, y0), p(x0, y1), p(x1, y1)
        return self.triangle(a, b, c, c, b, d), 6

    def words(self):
        out, starts = [], []
        for s in self.scenes:
            starts.append(len(out))
            passes = s['passes']
            out += [s.get('submit', 0), s.get('dynamic', 0), s.get('items', 0)]
            t = s.get('texture')
            out += [0] * 7 if t is None else [t['format'], t.get('tiling', 0), t['width'], t['height'], t['filter'], *t['modes']]
            pre, rgba, region = s.get('color_pre', (0, (0, 0, 0, 0), (0, 0, 0, 0, 0, 0)))
            out += [pre, *(f32(c) for c in rgba), *region]
            out += [s.get('format', BGRA8), s.get('color_tiling', 1), s.get('depth', 1), s.get('depth_tiling', 0),
                    s.get('pre', (0, 0))[0], f32(s.get('pre', (0, 0))[1]), len(passes)]
            for p in passes:
                out += [p.get('color', 1), p.get('use_depth', s.get('depth', 1)), p.get('load', CLEAR)]
                out += [f32(c) for c in p.get('clear', (0, 0, 0, 0))]
                out += [p.get('depth_load', CLEAR), f32(p.get('depth_clear', 1)), len(p['items'])]
                for i in p['items']:
                    out += item_words(i)
        return out, starts


# A color of None draws with a fragment shader that writes nothing, and TEXTURE
# with one that returns the sampled texel.
TEXTURE = 'texture'
# How a draw gets its vertices; an EMPTY indirect draw has no instances.
# BASED indices are seven too high, and the draw's base vertex is minus seven.
DIRECT, INDEXED, INDIRECT, INDEXED_INDIRECT, EMPTY, BASED = range(6)
# How a scene is submitted.
STEPS, ONE_BUFFER, TWO_BUFFERS = range(3)


def draw(quad, color, test=None, write=1, blend=None, cull=0, front=0,
         viewport=(0, 0, W, H, 0, 1), scissor=(0, 0, W, H), via=0):
    return dict(kind='draw', first=quad[0], count=quad[1], color=color, test=test, write=write, blend=blend,
                cull=cull, front=front, viewport=viewport, scissor=scissor, via=via)


def clear_rect(aspect, rect, value):
    return dict(kind='clear', aspect=aspect, rect=rect, value=value)


def item_words(i):
    if i['kind'] == 'clear':
        value = i['value'] if i['aspect'] == COLOR_BIT else (i['value'], 0, 0, 0)
        return [1, i['aspect'], *i['rect'], *(f32(c) for c in value)]
    blend = i['blend'] or (0, 0, 0, 0, 0, 0)
    return [0, i['first'], i['count'], int(i['test'] is not None), i['test'] or 0, i['write'],
            int(i['blend'] is not None), *blend, i['cull'], i['front'], 2 if i['color'] is TEXTURE else int(i['color'] is None), i['via'],
            *(f32(c) for c in i['viewport']), *i['scissor'], *(f32(c) for c in ((0, 0, 0, 0) if i['color'] in (None, TEXTURE) else i['color']))]


def clip(polygon):
    """Vulkan's view volume: -w <= x, y <= w and 0 <= z <= w."""
    planes = (lambda p: p[2], lambda p: p[3] - p[2], lambda p: p[3] + p[0], lambda p: p[3] - p[0],
              lambda p: p[3] + p[1], lambda p: p[3] - p[1])
    for plane in planes:
        out = []
        for n, a in enumerate(polygon):
            b = polygon[(n + 1) % len(polygon)]
            da, db = plane(a), plane(b)
            if da >= 0:
                out.append(a)
            if (da < 0) != (db < 0):
                t = da / (da - db)
                out.append(tuple(p + t * (q - p) for p, q in zip(a, b)))
        polygon = out
    return polygon


def fragments(vertices, d):
    """(x, y, depth, uv) of every covered pixel, in primitive order."""
    textured = d['color'] is TEXTURE
    # Vulkan lets a device place viewports on a grid of its own; this one is 1/128 pixel.
    vx, vy, vw, vh = (Q(round(Q(nearest32(Q(c))) * 128), 128) for c in d['viewport'][:4])
    near, far = (Q(c) for c in d['viewport'][4:])
    sx, sy, sw, sh = d['scissor']
    for t in range(d['first'], d['first'] + d['count'], 3):
        window = []
        corners = [(x, y, Q(0), Q(1), u, v) for x, y, u, v in vertices[t:t + 3]] if textured else list(vertices[t:t + 3])
        for x, y, z, w, *uv in clip(corners):
            p = (vx + (x / w + 1) * vw / 2, vy + (y / w + 1) * vh / 2, near + z / w * (far - near))
            assert all((c * 256).denominator == 1 for c in p[:2]), 'a scene vertex must lie on the 1/256 pixel grid'
            window.append((*p, *uv))
        for n in range(1, len(window) - 1):
            a, b, c = window[0], window[n], window[n + 1]
            area = (b[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (b[1] - a[1])
            if area == 0:
                continue
            clockwise = area > 0            # y points down
            is_front = clockwise == bool(d['front'])
            if (d['cull'] & 1 and is_front) or (d['cull'] & 2 and not is_front):
                continue
            if area < 0:
                b, c, area = c, b, -area
            for y in range(max(0, sy), min(H, sy + sh)):
                for x in range(max(0, sx), min(W, sx + sw)):
                    px, py = x + Q(1, 2), y + Q(1, 2)
                    values, inside = [Q(0)] * (len(a) - 2), True
                    for p, q, r in ((b, c, a), (c, a, b), (a, b, c)):
                        dx, dy = q[0] - p[0], q[1] - p[1]
                        e = dx * (py - p[1]) - dy * (px - p[0])
                        if e < 0 or (e == 0 and not (dy < 0 or (dy == 0 and dx > 0))):
                            inside = False
                            break
                        values = [v + e / area * w for v, w in zip(values, r[2:])]
                    if inside:
                        yield x, y, f32(values[0]), values[1:]


def texel(t, x, y):
    """One texel as B, G, R, A in 0..255, by the wrap mode of each axis: 0 repeat, 1 mirror, 2 clamp."""
    def wrap(i, n, mode):
        if mode == 2:
            return min(max(i, 0), n - 1)
        if mode == 0:
            return i % n
        i %= 2 * n
        return i if i < n else 2 * n - 1 - i
    at = wrap(y, t['height'], t['modes'][1]) * t['width'] + wrap(x, t['width'], t['modes'][0])
    data = struct.pack('<256I', *t['data'])
    if t['format'] != RGB565:
        return tuple(data[at * 4:at * 4 + 4])
    word = data[at * 2] | data[at * 2 + 1] << 8
    r, g, b = word >> 11, word >> 5 & 63, word & 31
    return b << 3 | b >> 2, g << 2 | g >> 4, r << 3 | r >> 2, 255


def sample(t, u, v):
    """The texture as RGBA in 0..1: nearest, or linear with weights of 8 bits."""
    x, y = u * t['width'], v * t['height']
    if t['filter'] == 0:
        b, g, r, a = texel(t, x.__floor__(), y.__floor__())
    else:
        fx, fy = ((x - Q(1, 2)) * 256).__floor__(), ((y - Q(1, 2)) * 256).__floor__()
        x, y, wx, wy = fx >> 8, fy >> 8, fx & 255, fy & 255
        taps = [(texel(t, x + i, y + j), (wx if i else 256 - wx) * (wy if j else 256 - wy)) for j in (0, 1) for i in (0, 1)]
        b, g, r, a = (sum(c[k] * w for c, w in taps) + 32768 >> 16 for k in range(4))
    return Q(r, 255), Q(g, 255), Q(b, 255), Q(a, 255)


COMPARE = (lambda f, s: False, lambda f, s: f < s, lambda f, s: f == s, lambda f, s: f <= s,
           lambda f, s: f > s, lambda f, s: f != s, lambda f, s: f >= s, lambda f, s: True)


def unorm(value, bits):
    """The binary32 that the shader is given, rounded half to even as the 3D unit's specification says."""
    return round(min(max(Q(nearest32(Q(value))), Q(0)), Q(1)) * ((1 << bits) - 1))


def pack(format, color):
    """RGBA in 0..1 to the stored word."""
    r, g, b, a = (unorm(c, 8) for c in color)
    return store(format, a << 24 | r << 16 | g << 8 | b, color)


def store(format, argb, exact=None):
    """An 8-bit-a-channel color as stored. R5G6B5 keeps the high bits of each channel."""
    if format != RGB565:
        return argb
    fields = (argb >> 19 & 31, argb >> 10 & 63, argb >> 3 & 31)
    # Vulkan allows either of the two codes around the exact value, and no other.
    for code, bits, value in zip(fields, (5, 6, 5), exact or ()):
        assert abs(code - min(max(Q(value), Q(0)), Q(1)) * ((1 << bits) - 1)) < 1
    return fields[0] << 11 | fields[1] << 5 | fields[2]


def expect(scenes, scene, shade=None):
    """The stored colors and depths of one scene, as two lists of 256 words."""
    format, has_depth = scene.get('format', BGRA8), scene.get('depth', 1)
    shade = shade or (lambda f, d, old: pack(f, d['color']))
    color, depth = [None] * (W * H), [None] * (W * H)
    pre, rgba, (x0, y0, w, h, offset, row) = scene.get('color_pre', (0, None, (0, 0, 0, 0, 0, 0)))
    if pre:
        color = [pack(format, rgba)] * (W * H)
    if pre == 2:
        size = 2 if format == RGB565 else 4
        data = struct.pack('<256I', *scene['raw_upload'])
        for y in range(h):
            for x in range(w):
                at = offset + (y * (row or w) + x) * size
                color[(y0 + y) * W + x0 + x] = int.from_bytes(data[at:at + size], 'little')
    if scene.get('pre', (0, 0))[0] == 1:
        depth = [f32(scene['pre'][1])] * (W * H)
    if scene.get('pre', (0, 0))[0] == 2:
        depth = [f32(v) for v in scene['upload']]
    for p in scene['passes']:
        use_color, use_depth = p.get('color', 1), p.get('use_depth', has_depth)
        if use_color and p.get('load', CLEAR) == CLEAR:
            color = [pack(format, p.get('clear', (0, 0, 0, 0)))] * (W * H)
        if use_depth and p.get('depth_load', CLEAR) == CLEAR:
            depth = [f32(p.get('depth_clear', 1))] * (W * H)
        for i in p['items']:
            if i['kind'] == 'clear':
                x0, y0, w, h = i['rect']
                for y in range(y0, y0 + h):
                    for x in range(x0, x0 + w):
                        if i['aspect'] == COLOR_BIT:
                            color[y * W + x] = pack(format, i['value'])
                        else:
                            depth[y * W + x] = f32(i['value'])
                continue
            for x, y, z, uv in () if i['via'] == EMPTY else fragments(scenes.vertices, i):
                at = y * W + x
                pixel = dict(i, color=sample(scene['texture'], *uv)) if i['color'] is TEXTURE else i
                if use_depth and i['test'] is not None:
                    if not COMPARE[i['test']](bits32(z), bits32(depth[at])):
                        continue
                    if i['write']:
                        depth[at] = z
                if use_color and i['color'] is not None:
                    color[at] = shade(format, pixel, color[at])
    return color, depth


def run(description, scenes, answers, shade=None, wrong=(), prefix='anvil-vulkan-scene-'):
    """Compile, execute and compare every scene.

    `answers` is (guest statements that fill report[], expected values). `wrong` holds
    (scene name, changed scene): expectations that must NOT match what was drawn, so a
    comparison that cannot fail is itself a failure.
    """
    ap = argparse.ArgumentParser(description=description)
    ap.add_argument('--compiler')
    ap.add_argument('--zen-tools', type=Path, required=True)
    ap.add_argument('--keep', type=Path)
    a = ap.parse_args()
    cc = resolve_compiler(a.compiler)
    zt = a.zen_tools.resolve()
    sys.path.insert(0, str(zt))
    import zen_native_fixture as F
    import zasm_ref as A
    import zexpack

    def execute(argv):
        p = subprocess.run([str(x) for x in argv], cwd=ROOT, env=dict(os.environ, PMF_ROOT=str(ROOT)),
                           capture_output=True, text=True, encoding='utf-8', errors='replace', timeout=300)
        assert p.returncode == 0, (p.returncode, p.stdout[-3000:], p.stderr)
        return p.stdout

    body, expected_answers = answers
    source = GUEST.replace('@ANSWERS_BODY@', body).replace('@ANSWERS@', 'report[] holds the answers.')
    words, starts = scenes.words()
    shader, empty = vertex_shader(), empty_fragment_shader()
    corners = [f32(c) for v in scenes.vertices for c in v]
    assert len(words) <= 16384 and len(starts) <= 64 and len(corners) <= 8192
    with tempfile.TemporaryDirectory(prefix=prefix) as tmp:
        td = a.keep.resolve() if a.keep else Path(tmp)
        td.mkdir(parents=True, exist_ok=True)
        src, image = td / 'probe.zentaji', td / 'probe.zex'
        src.write_text(source, encoding='utf-8')
        execute([cc, '--compile', src, '-o', image])
        print('Compiled the scene program', flush=True)
        ref = A.Asm()
        org, data = ref.assemble(Path(str(image) + '.asm').read_text(encoding='utf-8-sig'))
        assert image.read_bytes() == zexpack.header(org, org, data) + data
        wrapped, _, _, _ = B.pack(image.read_bytes(), zt / 'zasm.exe',
                                  source_map=json.loads(Path(str(image) + '.zmap').read_text(encoding='utf-8-sig')))
        print('Verified independent assembly and owned startup wrapper', flush=True)
        m = F.Fixture(ram_size=64 << 20, cores=2, display_modes=[(W, H, 60000)])
        m.load_image(wrapped)

        def put(name, values):
            struct.pack_into('<%dI' % len(values), m.ram, ref.sym['GLOBAL_' + name], *(v & 0xFFFFFFFF for v in values))
        for name, value in (('SCENECOUNT', len(starts)), ('VERTEXWORDS', len(corners)), ('VSBYTES', len(shader) * 4),
                            ('EMPTYBYTES', len(empty) * 4)):
            struct.pack_into('<q', m.ram, ref.sym['GLOBAL_' + name], value)
        put('SCENE', words); put('SCENESTART', starts); put('VERTEXDATA', corners); put('VSWORDS', shader)
        put('EMPTYWORDS', empty)
        uploads = [[f32(v) for v in s['upload']] for s in scenes.scenes if 'upload' in s]
        uploads += [s['raw_upload'] for s in scenes.scenes if 'raw_upload' in s]
        uploads += [s['texture']['data'] for s in scenes.scenes if 'texture' in s]
        assert all(u == uploads[0] for u in uploads), 'one upload pattern a check'
        if uploads:
            put('UPLOAD', uploads[0])
        assert not F.capture(m, str(td))
        out = execute([zt / 'zenemu.exe', td / 'machine.txt', '--max', '4000000000', '--ram', td / 'final.bin'])
        final = (td / 'final.bin').read_bytes()

    def words_of(name, first, count, form='I'):
        size = struct.calcsize('<' + form)
        return struct.unpack_from('<%d%s' % (count, form), final, ref.sym['GLOBAL_' + name] + first * size)
    end = next(x for x in out.splitlines() if x.startswith('END '))
    codes = words_of('OUTCODE', 0, len(starts), 'q')
    if ' exit=2A ' not in end:
        bad = next((n for n, c in enumerate(codes) if c), None)
        native, text = words_of('REPORT', 62, 2, 'q')
        text = final[text:final.index(b'\0', text)].decode('ascii', 'replace') if text else ''
        raise AssertionError((end, None if bad is None else (scenes.names[bad], 'step %d' % codes[bad], words_of('OUTRESULT', bad, 1, 'q')), native, text))
    got = {}
    for n, name in enumerate(scenes.names):
        scene = scenes.scenes[n]
        color, depth = expect(scenes, scene, shade)
        real = (list(words_of('OUTCOLOR', n * 256, 256)), list(words_of('OUTDEPTH', n * 256, 256)), list(words_of('OUTREAD', n * 256, 256)),
                list(words_of('OUTCOLORREAD', n * 256, 256)))
        got[name] = real
        assert words_of('OUTFAULTS', n, 1, 'q') == (0,), (name, 'the driver reported a fault')
        if scene.get('format', BGRA8):
            differ('color', name, real[0], color)
            differ('color copied to a buffer', name, real[3], color)
        if scene.get('depth', 1):
            differ('depth', name, real[1], depth)
            differ('depth copied to a buffer', name, real[2], depth)
        print('PASS %s' % name, flush=True)
    for name, scene in wrong:
        color, depth = expect(scenes, scene, shade)
        real = got[name]
        same = (not scene.get('format', BGRA8) or real[0] == color) and (not scene.get('depth', 1) or real[1] == depth)
        assert not same, (name, 'a deliberately wrong expectation was accepted')
    print('PASS %d deliberately wrong expectations refused' % len(wrong), flush=True)
    answers = words_of('REPORT', 0, len(expected_answers), 'q')
    assert answers == tuple(expected_answers), ('device answers', [hex(x) for x in answers], [hex(x) for x in expected_answers])
    print('PASS the device answers exactly what it can do', flush=True)


def differ(what, name, real, wanted):
    bad = [(n % W, n // W, hex(r), hex(w)) for n, (r, w) in enumerate(zip(real, wanted)) if r != w]
    assert not bad, (name, what, '%d of %d differ, (x, y, drawn, expected):' % (len(bad), W * H), bad[:8])
