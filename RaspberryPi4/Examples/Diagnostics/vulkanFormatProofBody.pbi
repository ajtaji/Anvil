; Shared body of the texture format proofs: one device, an upload and a
; readback buffer, images in GENERAL layout and one full-target draw that
; samples an image or fetches from a texel buffer. The program stores raw results for the checker on the host, which
; decodes and encodes every format by itself.
EnableFloatingPoint
XIncludeFile "RaspberryPi4/Lib/uart.pi4"
XIncludeFile "RaspberryPi4/Lib/timer.pi4"
XIncludeFile "RaspberryPi4/Lib/safety.pi4"
XIncludeFile "RaspberryPi4/Lib/mailbox.pi4"
XIncludeFile "RaspberryPi4/Lib/dma.pi4"
#DSP_DMA_LINKED = 1
XIncludeFile "RaspberryPi4/Lib/display.pi4"
XIncludeFile "RaspberryPi4/Lib/v3dqpu.pi4"
XIncludeFile "RaspberryPi4/Lib/v3d.pi4"
XIncludeFile "RaspberryPi4/Lib/neon.pi4"
XIncludeFile "RaspberryPi4/Lib/mmu.pi4"
XIncludeFile "Anvil/Graphics/Vulkan/vk_api.pbi"
XIncludeFile "RaspberryPi4/Board/vulkan_dma.pi4"
XIncludeFile "RaspberryPi4/Lib/Vulkan/vk_v3d_backend.pi4"

; The report starts with sixteen words, then one eight-word entry for each
; stored result. The results follow from #VFP_DATA.
#VFP_REPORT = $06800000
#VFP_MAGIC = $31504656
#VFP_ENTRIES = 510
#VFP_DATA = $06804000
#VFP_DATA_END = $06A00000
#VFP_HEAP = $06A00000
#VFP_HEAP_BYTES = $01000000
#VFP_STAGE_BYTES = 262144
#VFP_GUARD = 64          ; bytes before and after a readback's texels
#VFP_ROW_EXTRA = 3       ; unused texels at the end of each buffer row
#VFP_SENTINEL = $2A59D7ED

Global Dim vfpDmaScratch.a[767]
Global vfpInst.i,vfpPhys.i,vfpDev.i,vfpQueue.i,vfpPool.i,vfpCmd.i,vfpFence.i,vfpReady.i
Global vfpUpload.i,vfpUploadBase.i,vfpRead.i,vfpReadBase.i
Global vfpEntry.i,vfpData.i=#VFP_DATA,vfpSeed.i=20261223

DataSection
vfpVertexCode:
  Data.l $07230203,$00010000,$00000000,$0000001C,$00000000,$00020011,$00000001,$0003000E
  Data.l $00000000,$00000001,$0009000F,$00000000,$00000013,$6E69616D,$00000000,$0000000F
  Data.l $00000010,$00000011,$00000012,$00050048,$00000009,$00000000,$0000000B,$00000000
  Data.l $00030047,$00000009,$00000002,$00040047,$0000000F,$0000001E,$00000000,$00040047
  Data.l $00000010,$0000001E,$00000001,$00040047,$00000011,$0000001E,$00000000,$00020013
  Data.l $00000001,$00030021,$00000002,$00000001,$00030016,$00000003,$00000020,$00040017
  Data.l $00000004,$00000003,$00000002,$00040017,$00000005,$00000003,$00000004,$00040020
  Data.l $00000006,$00000001,$00000004,$00040020,$00000007,$00000001,$00000004,$00040020
  Data.l $00000008,$00000003,$00000004,$0003001E,$00000009,$00000005,$00040020,$0000000A
  Data.l $00000003,$00000009,$00040020,$0000001B,$00000003,$00000005,$00040015,$0000000B
  Data.l $00000020,$00000001,$0004002B,$0000000B,$0000000C,$00000000,$0004002B,$00000003
  Data.l $0000000D,$00000000,$0004002B,$00000003,$0000000E,$3F800000,$0004003B,$00000006
  Data.l $0000000F,$00000001,$0004003B,$00000007,$00000010,$00000001,$0004003B,$00000008
  Data.l $00000011,$00000003,$0004003B,$0000000A,$00000012,$00000003,$00050036,$00000001
  Data.l $00000013,$00000000,$00000002,$000200F8,$00000014,$0004003D,$00000004,$00000015
  Data.l $0000000F,$00050051,$00000003,$00000016,$00000015,$00000000,$00050051,$00000003
  Data.l $00000017,$00000015,$00000001,$00070050,$00000005,$00000018,$00000016,$00000017
  Data.l $0000000D,$0000000E,$00050041,$0000001B,$00000019,$00000012,$0000000C,$0003003E
  Data.l $00000019,$00000018,$0004003D,$00000004,$0000001A,$00000010,$0003003E,$00000011
  Data.l $0000001A,$000100FD,$00010038
vfpFragmentCode:
  Data.l $07230203,$00010000,$00000000,$00000013,$00000000,$00020011,$00000001,$0003000E
  Data.l $00000000,$00000001,$0007000F,$00000004,$0000000E,$6E69616D,$00000000,$0000000C
  Data.l $0000000D,$00030010,$0000000E,$00000007,$00040047,$0000000B,$00000022,$00000000
  Data.l $00040047,$0000000B,$00000021,$00000000,$00040047,$0000000C,$0000001E,$00000000
  Data.l $00040047,$0000000D,$0000001E,$00000000,$00020013,$00000001,$00030021,$00000002
  Data.l $00000001,$00030016,$00000003,$00000020,$00040017,$00000004,$00000003,$00000002
  Data.l $00040017,$00000005,$00000003,$00000004,$00090019,$00000006,$00000003,$00000001
  Data.l $00000000,$00000000,$00000000,$00000001,$00000000,$0003001B,$00000007,$00000006
  Data.l $00040020,$00000008,$00000000,$00000007,$00040020,$00000009,$00000001,$00000004
  Data.l $00040020,$0000000A,$00000003,$00000005,$0004003B,$00000008,$0000000B,$00000000
  Data.l $0004003B,$00000009,$0000000C,$00000001,$0004003B,$0000000A,$0000000D,$00000003
  Data.l $00050036,$00000001,$0000000E,$00000000,$00000002,$000200F8,$0000000F,$0004003D
  Data.l $00000007,$00000010,$0000000B,$0004003D,$00000004,$00000011,$0000000C,$00050057
  Data.l $00000005,$00000012,$00000010,$00000011,$0003003E,$0000000D,$00000012,$000100FD
  Data.l $00010038
vfpPositionCode:
  Data.l $07230203,$00010000,$00000000,$00000017,$00000000,$00020011,$00000001,$0003000E
  Data.l $00000000,$00000001,$0007000F,$00000000,$00000001,$6E69616D,$00000000,$00000002
  Data.l $00000003,$00050048,$00000009,$00000000,$0000000B,$00000000,$00030047,$00000009
  Data.l $00000002,$00040047,$00000002,$0000001E,$00000000,$00020013,$00000004,$00030021
  Data.l $00000005,$00000004,$00030016,$00000006,$00000020,$00040017,$00000007,$00000006
  Data.l $00000002,$00040017,$00000008,$00000006,$00000004,$0003001E,$00000009,$00000008
  Data.l $00040020,$0000000A,$00000003,$00000009,$00040020,$0000000B,$00000001,$00000007
  Data.l $00040020,$0000000C,$00000003,$00000008,$00040015,$0000000D,$00000020,$00000001
  Data.l $0004002B,$0000000D,$0000000E,$00000000,$0004002B,$00000006,$0000000F,$00000000
  Data.l $0004002B,$00000006,$00000010,$3F800000,$0004003B,$0000000B,$00000002,$00000001
  Data.l $0004003B,$0000000A,$00000003,$00000003,$00050036,$00000004,$00000001,$00000000
  Data.l $00000005,$000200F8,$00000011,$0004003D,$00000007,$00000012,$00000002,$00050051
  Data.l $00000006,$00000013,$00000012,$00000000,$00050051,$00000006,$00000014,$00000012
  Data.l $00000001,$00070050,$00000008,$00000015,$00000013,$00000014,$0000000F,$00000010
  Data.l $00050041,$0000000C,$00000016,$00000003,$0000000E,$0003003E,$00000016,$00000015
  Data.l $000100FD,$00010038
; int(FragCoord.x) + 64 * int(FragCoord.y) names the texel: from a
; samplerBuffer and from a textureBuffer.
vfpSamplerBufferCode:
  Data.l $07230203,$00010000,$00000000,$0000001F,$00000000,$00020011,$00000001,$00020011
  Data.l $0000002E,$0003000E,$00000000,$00000001,$0007000F,$00000004,$00000001,$6E69616D
  Data.l $00000000,$00000002,$00000003,$00030010,$00000001,$00000007,$00040047,$00000002
  Data.l $0000000B,$0000000F,$00040047,$00000003,$0000001E,$00000000,$00040047,$00000004
  Data.l $00000022,$00000000,$00040047,$00000004,$00000021,$00000000,$00020013,$00000005
  Data.l $00030021,$00000006,$00000005,$00030016,$00000007,$00000020,$00040017,$00000008
  Data.l $00000007,$00000002,$00040017,$00000009,$00000007,$00000004,$00040015,$0000000A
  Data.l $00000020,$00000001,$00090019,$0000000B,$00000007,$00000005,$00000000,$00000000
  Data.l $00000000,$00000001,$00000000,$0003001B,$00000013,$0000000B,$00040020,$0000000C
  Data.l $00000000,$00000013,$00040020,$0000000D,$00000001,$00000009,$00040020,$0000000E
  Data.l $00000003,$00000009,$0004002B,$00000007,$0000000F,$3F800000,$0004002B,$00000007
  Data.l $00000010,$42800000,$0004002B,$00000007,$00000011,$42000000,$0005002C,$00000008
  Data.l $00000012,$0000000F,$00000010,$0004003B,$0000000C,$00000004,$00000000,$0004003B
  Data.l $0000000D,$00000002,$00000001,$0004003B,$0000000E,$00000003,$00000003,$00050036
  Data.l $00000005,$00000001,$00000000,$00000006,$000200F8,$00000014,$0004003D,$00000009
  Data.l $00000015,$00000002,$00050051,$00000007,$00000016,$00000015,$00000000,$00050051
  Data.l $00000007,$00000017,$00000015,$00000001,$00050050,$00000008,$00000018,$00000016
  Data.l $00000017,$00050094,$00000007,$00000019,$00000018,$00000012,$00050083,$00000007
  Data.l $0000001A,$00000019,$00000011,$0004006E,$0000000A,$0000001B,$0000001A,$0004003D
  Data.l $00000013,$0000001C,$00000004,$00040064,$0000000B,$0000001E,$0000001C,$0005005F
  Data.l $00000009,$0000001D,$0000001E,$0000001B,$0003003E,$00000003,$0000001D,$000100FD
  Data.l $00010038
vfpTextureBufferCode:
  Data.l $07230203,$00010000,$00000000,$0000001D,$00000000,$00020011,$00000001,$00020011
  Data.l $0000002E,$0003000E,$00000000,$00000001,$0007000F,$00000004,$00000001,$6E69616D
  Data.l $00000000,$00000002,$00000003,$00030010,$00000001,$00000007,$00040047,$00000002
  Data.l $0000000B,$0000000F,$00040047,$00000003,$0000001E,$00000000,$00040047,$00000004
  Data.l $00000022,$00000000,$00040047,$00000004,$00000021,$00000000,$00020013,$00000005
  Data.l $00030021,$00000006,$00000005,$00030016,$00000007,$00000020,$00040017,$00000008
  Data.l $00000007,$00000002,$00040017,$00000009,$00000007,$00000004,$00040015,$0000000A
  Data.l $00000020,$00000001,$00090019,$0000000B,$00000007,$00000005,$00000000,$00000000
  Data.l $00000000,$00000001,$00000000,$00040020,$0000000C,$00000000,$0000000B,$00040020
  Data.l $0000000D,$00000001,$00000009,$00040020,$0000000E,$00000003,$00000009,$0004002B
  Data.l $00000007,$0000000F,$3F800000,$0004002B,$00000007,$00000010,$42800000,$0004002B
  Data.l $00000007,$00000011,$42000000,$0005002C,$00000008,$00000012,$0000000F,$00000010
  Data.l $0004003B,$0000000C,$00000004,$00000000,$0004003B,$0000000D,$00000002,$00000001
  Data.l $0004003B,$0000000E,$00000003,$00000003,$00050036,$00000005,$00000001,$00000000
  Data.l $00000006,$000200F8,$00000013,$0004003D,$00000009,$00000014,$00000002,$00050051
  Data.l $00000007,$00000015,$00000014,$00000000,$00050051,$00000007,$00000016,$00000014
  Data.l $00000001,$00050050,$00000008,$00000017,$00000015,$00000016,$00050094,$00000007
  Data.l $00000018,$00000017,$00000012,$00050083,$00000007,$00000019,$00000018,$00000011
  Data.l $0004006E,$0000000A,$0000001A,$00000019,$0004003D,$0000000B,$0000001B,$00000004
  Data.l $0005005F,$00000009,$0000001C,$0000001B,$0000001A,$0003003E,$00000003,$0000001C
  Data.l $000100FD,$00010038
EndDataSection
#VFP_POSITION_BYTES = 488
#VFP_SAMPLER_BUFFER_BYTES = 676
#VFP_TEXTURE_BUFFER_BYTES = 648
#VFP_VERTEX_BYTES = 620
#VFP_FRAGMENT_BYTES = 452

; What the device says an image of a format can do, and the bytes of one texel.
Procedure.i vfpFeatures(format.i)
  Define p.VkFormatProperties
  vkGetPhysicalDeviceFormatProperties(vfpPhys,format,@p) : ProcedureReturn p\optimalTilingFeatures
EndProcedure
Procedure.i vfpTexelBytes(format.i)
  Define info.AnvilVkFormatInfo
  If avkBackendFormatInfo(format,@info)=0 : ProcedureReturn 0 : EndIf
  ProcedureReturn info\bytes
EndProcedure

Procedure vfpPut(word.i,value.i)
  PokeL(#VFP_REPORT+4*word,value)
EndProcedure

; Name the failing step and keep the library's own fault code beside it.
; The driver's sentence about the failure, as the data of an entry with tag 255.
Procedure vfpTellFault()
  Define text.i=AnvilVkFaultText(),i.i,entry.i=#VFP_REPORT+64+32*vfpEntry
  If text=0 Or vfpEntry>=#VFP_ENTRIES Or vfpData+512>#VFP_DATA_END : ProcedureReturn : EndIf
  While i<511 And PeekA(text+i)<>0 : PokeA(vfpData+i,PeekA(text+i)) : i=i+1 : Wend
  PokeA(vfpData+i,0) : PokeL(entry,255) : PokeL(entry+20,vfpData-#VFP_REPORT) : PokeL(entry+24,i)
  vfpData=vfpData+512 : vfpEntry=vfpEntry+1 : vfpPut(6,vfpEntry) : vfpPut(7,vfpData-#VFP_REPORT)
EndProcedure
Procedure.i vfpFail(place.i,rc.i)
  If PeekL(#VFP_REPORT+4)=0
    vfpPut(1,place) : vfpPut(3,rc) : vfpPut(4,AnvilVkFaultCode()) : vfpPut(5,V3dQpuError())
    vfpTellFault()
  EndIf
  ProcedureReturn place
EndProcedure

Procedure.i vfpRandom()
  vfpSeed=(vfpSeed*1103515245+12345) & $7FFFFFFF
  ProcedureReturn (vfpSeed>>8) & $FFFF
EndProcedure

; Store one result: tag, format, width, height, row bytes, data offset,
; data bytes and one value of the caller's.
Procedure vfpStore(tag.i,format.i,w.i,h.i,pitch.i,base.i,bytes.i,value.i)
  Define i.i,entry.i=#VFP_REPORT+64+32*vfpEntry
  If vfpEntry>=#VFP_ENTRIES Or vfpData+bytes>#VFP_DATA_END : vfpFail(900,vfpEntry) : ProcedureReturn : EndIf
  PokeL(entry,tag) : PokeL(entry+4,format) : PokeL(entry+8,w) : PokeL(entry+12,h)
  PokeL(entry+16,pitch) : PokeL(entry+20,vfpData-#VFP_REPORT) : PokeL(entry+24,bytes) : PokeL(entry+28,value)
  For i=0 To bytes-4 Step 4 : PokeL(vfpData+i,PeekL(base+i)) : Next
  vfpData=vfpData+((bytes+63) & ~63) : vfpEntry=vfpEntry+1
  vfpPut(6,vfpEntry) : vfpPut(7,vfpData-#VFP_REPORT)
EndProcedure

Procedure.i vfpBuffer(bytes.i,usage.i,*buffer,*base)
  Define ci.VkBufferCreateInfo,req.VkMemoryRequirements,ai.VkMemoryAllocateInfo,memory.i
  ci\sType=#VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO : ci\size=bytes : ci\usage=usage
  If vkCreateBuffer(vfpDev,@ci,0,*buffer)<>0 : ProcedureReturn 1 : EndIf
  vkGetBufferMemoryRequirements(vfpDev,PeekI(*buffer),@req)
  ai\sType=#VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO : ai\allocationSize=req\size
  If vkAllocateMemory(vfpDev,@ai,0,@memory)<>0 : ProcedureReturn 1 : EndIf
  If vkBindBufferMemory(vfpDev,PeekI(*buffer),memory,0)<>0 : ProcedureReturn 1 : EndIf
  ProcedureReturn vkMapMemory(vfpDev,memory,0,#VK_WHOLE_SIZE,0,*base)
EndProcedure

Procedure.i vfpOpen()
  Define ici.VkInstanceCreateInfo,qci.VkDeviceQueueCreateInfo,dci.VkDeviceCreateInfo
  Define pci.VkCommandPoolCreateInfo,cai.VkCommandBufferAllocateInfo,fci.VkFenceCreateInfo
  Define count.l=1,priority.l=$3F800000,features.VkPhysicalDeviceFeatures
  If NeonArena($0A000000,$01000000)<>#NEON_OK Or NeonSurface($06000000,800,1280,3200)<>#NEON_OK : ProcedureReturn vfpFail(1,0) : EndIf
  If NeonGpuExtraMap(#VFP_HEAP,#VFP_HEAP_BYTES)<>#NEON_OK Or NeonInit()<>#NEON_OK : ProcedureReturn vfpFail(2,0) : EndIf
  vfpReady=1
  If DmaSetScratch((@vfpDmaScratch[0]+255) & ~255,#DMA_SCRATCH_BYTES)=0 Or DmaSetBounds($06000000,4096000)=0 Or DmaInit()=0 : ProcedureReturn vfpFail(11,0) : EndIf
  If AnvilVkV3dWindow(#VFP_HEAP,#VFP_HEAP_BYTES)<>#VK_SUCCESS : ProcedureReturn vfpFail(3,0) : EndIf
  ici\sType=#VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO
  If vkCreateInstance(@ici,0,@vfpInst)<>0 Or vkEnumeratePhysicalDevices(vfpInst,@count,@vfpPhys)<>0 : ProcedureReturn vfpFail(4,0) : EndIf
  qci\sType=#VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO : qci\queueCount=1 : qci\pQueuePriorities=@priority
  dci\sType=#VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO : dci\queueCreateInfoCount=1 : dci\pQueueCreateInfos=@qci
  vkGetPhysicalDeviceFeatures(vfpPhys,@features) : dci\pEnabledFeatures=@features                    ; all it has
  If vkCreateDevice(vfpPhys,@dci,0,@vfpDev)<>0 : ProcedureReturn vfpFail(5,0) : EndIf
  vkGetDeviceQueue(vfpDev,0,0,@vfpQueue)
  pci\sType=#VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO : pci\flags=#VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT
  If vkCreateCommandPool(vfpDev,@pci,0,@vfpPool)<>0 : ProcedureReturn vfpFail(6,0) : EndIf
  cai\sType=#VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO : cai\commandPool=vfpPool : cai\commandBufferCount=1
  If vkAllocateCommandBuffers(vfpDev,@cai,@vfpCmd)<>0 : ProcedureReturn vfpFail(7,0) : EndIf
  fci\sType=#VK_STRUCTURE_TYPE_FENCE_CREATE_INFO
  If vkCreateFence(vfpDev,@fci,0,@vfpFence)<>0 : ProcedureReturn vfpFail(8,0) : EndIf
  If vfpBuffer(#VFP_STAGE_BYTES,#VK_BUFFER_USAGE_TRANSFER_SRC_BIT | #VK_BUFFER_USAGE_VERTEX_BUFFER_BIT,@vfpUpload,@vfpUploadBase)<>0 : ProcedureReturn vfpFail(9,0) : EndIf
  If vfpBuffer(#VFP_STAGE_BYTES,#VK_BUFFER_USAGE_TRANSFER_DST_BIT,@vfpRead,@vfpReadBase)<>0 : ProcedureReturn vfpFail(10,0) : EndIf
  ProcedureReturn 0
EndProcedure

Procedure vfpClose()
  If vfpDev : vkDestroyDevice(vfpDev,0) : EndIf
  If vfpInst : vkDestroyInstance(vfpInst,0) : EndIf
  If vfpReady : NeonShutdown() : EndIf
EndProcedure

Procedure.i vfpBegin()
  Define bi.VkCommandBufferBeginInfo
  bi\sType=#VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO
  ProcedureReturn vkBeginCommandBuffer(vfpCmd,@bi)
EndProcedure

Procedure.i vfpFinish(place.i)
  Define si.VkSubmitInfo,rc.i
  si\sType=#VK_STRUCTURE_TYPE_SUBMIT_INFO : si\commandBufferCount=1 : si\pCommandBuffers=@vfpCmd
  rc=vkEndCommandBuffer(vfpCmd) : If rc : ProcedureReturn vfpFail(place,rc) : EndIf
  rc=vkQueueSubmit(vfpQueue,1,@si,vfpFence) : If rc : ProcedureReturn vfpFail(place+1,rc) : EndIf
  rc=vkWaitForFences(vfpDev,1,@vfpFence,1,-1) : If rc : ProcedureReturn vfpFail(place+2,rc) : EndIf
  If vkResetFences(vfpDev,1,@vfpFence)<>0 Or vkResetCommandBuffer(vfpCmd,0)<>0 : ProcedureReturn vfpFail(place+3,0) : EndIf
  ProcedureReturn 0
EndProcedure

Procedure vfpBarrier(image.i,before.i,after.i)
  Define bar.VkImageMemoryBarrier
  bar\sType=#VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER : bar\image=image : bar\oldLayout=before : bar\newLayout=after
  bar\srcQueueFamilyIndex=#VK_QUEUE_FAMILY_IGNORED : bar\dstQueueFamilyIndex=#VK_QUEUE_FAMILY_IGNORED
  bar\dstAccessMask=#VK_ACCESS_TRANSFER_READ_BIT | #VK_ACCESS_TRANSFER_WRITE_BIT
  If before<>#VK_IMAGE_LAYOUT_UNDEFINED : bar\srcAccessMask=#VK_ACCESS_TRANSFER_WRITE_BIT : EndIf
  bar\subresourceRange\aspectMask=#VK_IMAGE_ASPECT_COLOR_BIT
  bar\subresourceRange\levelCount=#VK_REMAINING_MIP_LEVELS : bar\subresourceRange\layerCount=#VK_REMAINING_ARRAY_LAYERS
  vkCmdPipelineBarrier(vfpCmd,#VK_PIPELINE_STAGE_TRANSFER_BIT,#VK_PIPELINE_STAGE_TRANSFER_BIT,0,0,0,0,0,1,@bar)
EndProcedure

; A new optimal image, already moved into GENERAL.
Procedure.i vfpImage(format.i,w.i,h.i,mips.i,usage.i,*image,*memory)
  Define ci.VkImageCreateInfo,req.VkMemoryRequirements,ai.VkMemoryAllocateInfo,rc.i
  ci\sType=#VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO : ci\imageType=#VK_IMAGE_TYPE_2D : ci\format=format
  ci\extent\width=w : ci\extent\height=h : ci\extent\depth=1 : ci\mipLevels=mips : ci\arrayLayers=1
  ci\samples=#VK_SAMPLE_COUNT_1_BIT : ci\tiling=#VK_IMAGE_TILING_OPTIMAL : ci\usage=usage
  rc=vkCreateImage(vfpDev,@ci,0,*image) : If rc : ProcedureReturn vfpFail(20,rc) : EndIf
  vkGetImageMemoryRequirements(vfpDev,PeekI(*image),@req)
  ai\sType=#VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO : ai\allocationSize=req\size
  rc=vkAllocateMemory(vfpDev,@ai,0,*memory) : If rc : ProcedureReturn vfpFail(21,rc) : EndIf
  rc=vkBindImageMemory(vfpDev,PeekI(*image),PeekI(*memory),0) : If rc : ProcedureReturn vfpFail(22,rc) : EndIf
  If vfpBegin()<>0 : ProcedureReturn vfpFail(23,0) : EndIf
  vfpBarrier(PeekI(*image),#VK_IMAGE_LAYOUT_UNDEFINED,#VK_IMAGE_LAYOUT_GENERAL)
  ProcedureReturn vfpFinish(24)
EndProcedure

Procedure vfpDrop(image.i,memory.i)
  vkDestroyImage(vfpDev,image,0) : vkFreeMemory(vfpDev,memory,0)
EndProcedure

Procedure vfpRegion(*copy.VkBufferImageCopy,level.i,w.i,h.i)
  *copy\bufferOffset=#VFP_GUARD : *copy\bufferRowLength=w+#VFP_ROW_EXTRA
  *copy\imageSubresource\aspectMask=#VK_IMAGE_ASPECT_COLOR_BIT : *copy\imageSubresource\mipLevel=level : *copy\imageSubresource\layerCount=1
  *copy\imageExtent\width=w : *copy\imageExtent\height=h : *copy\imageExtent\depth=1
EndProcedure

Procedure.i vfpRowBytes(format.i,w.i)
  ProcedureReturn (w+#VFP_ROW_EXTRA)*vfpTexelBytes(format)
EndProcedure

; Send the texels the caller wrote after the upload buffer's guard and keep
; them in the report under the tag.
Procedure.i vfpSend(tag.i,image.i,format.i,level.i,w.i,h.i)
  Define copy.VkBufferImageCopy,pitch.i=vfpRowBytes(format,w)
  vfpRegion(@copy,level,w,h)
  vfpStore(tag,format,w,h,pitch,vfpUploadBase+#VFP_GUARD,pitch*h,level)
  If vfpBegin()<>0 : ProcedureReturn vfpFail(30,0) : EndIf
  vfpBarrier(image,#VK_IMAGE_LAYOUT_GENERAL,#VK_IMAGE_LAYOUT_GENERAL)
  vkCmdCopyBufferToImage(vfpCmd,vfpUpload,image,#VK_IMAGE_LAYOUT_GENERAL,1,@copy)
  ProcedureReturn vfpFinish(31)
EndProcedure

; Read one mip level back between guards and store guards and texels.
Procedure.i vfpFetch(tag.i,image.i,layout.i,format.i,level.i,w.i,h.i,value.i)
  Define copy.VkBufferImageCopy,pitch.i=vfpRowBytes(format,w),i.i,rc.i,bytes.i=pitch*h+2*#VFP_GUARD
  bytes=(bytes+3) & ~3
  For i=0 To bytes-4 Step 4 : PokeL(vfpReadBase+i,#VFP_SENTINEL) : Next
  vfpRegion(@copy,level,w,h)
  If vfpBegin()<>0 : ProcedureReturn vfpFail(40,0) : EndIf
  vfpBarrier(image,layout,layout)
  vkCmdCopyImageToBuffer(vfpCmd,image,layout,vfpRead,1,@copy)
  rc=vfpFinish(41) : If rc : ProcedureReturn rc : EndIf
  vfpStore(tag,format,w,h,pitch,vfpReadBase,bytes,value)
  ProcedureReturn 0
EndProcedure

; Floats keep a bounded exponent, so a filtered value can be checked against
; its neighbours. The first row holds the edges of the range.
Procedure.i halfBits(x.i,y.i)
  If y=0
    Select x & 7
      Case 0 : ProcedureReturn 0
      Case 1 : ProcedureReturn $0001     ; the smallest subnormal
      Case 2 : ProcedureReturn $83FF     ; the largest negative subnormal
      Case 3 : ProcedureReturn $7BFF     ; 65504
      Case 4 : ProcedureReturn $FC00     ; minus infinity
      Case 5 : ProcedureReturn $3C00
    EndSelect
  EndIf
  ProcedureReturn ((vfpRandom() & 1)<<15) | ((9+(vfpRandom() & 15))<<10) | (vfpRandom() & 1023)
EndProcedure

Procedure.i floatBits()
  ProcedureReturn ((vfpRandom() & 1)<<31) | ((118+(vfpRandom() & 15))<<23) | ((vfpRandom() & 127)<<16) | vfpRandom()
EndProcedure

Procedure fillTexels(format.i,w.i,h.i)
  Define x.i,y.i,k.i,bytes.i=vfpTexelBytes(format),pitch.i=vfpRowBytes(format,w),base.i=vfpUploadBase+#VFP_GUARD,texel.i
  For k=0 To pitch*h-4 Step 4 : PokeL(base+k,$EEEEEEEE) : Next
  For y=0 To h-1
    For x=0 To w-1
      texel=base+y*pitch+x*bytes
      Select format
        Case #VK_FORMAT_R16_SFLOAT,#VK_FORMAT_R16G16_SFLOAT,#VK_FORMAT_R16G16B16A16_SFLOAT
          For k=0 To bytes-2 Step 2 : PokeU(texel+k,halfBits(x+k,y)) : Next
        Case #VK_FORMAT_R32G32_SFLOAT,#VK_FORMAT_R32G32B32A32_SFLOAT
          For k=0 To bytes-4 Step 4 : PokeL(texel+k,floatBits()) : Next
        Default
          For k=0 To bytes-1 : PokeA(texel+k,vfpRandom() & 255) : Next
      EndSelect
    Next
  Next
  ; Every code of the most negative value, zero and one appears once.
  If format=#VK_FORMAT_R8G8B8A8_SNORM Or format=#VK_FORMAT_A8B8G8R8_SNORM_PACK32 : PokeL(base,$7F008180) : EndIf
EndProcedure

Global vfpSetLayout.i,vfpSet.i,vfpLayout.i,vfpVs.i,vfpFs.i,vfpNearest.i,vfpLinear.i

Procedure.i vfpShader(code.i,bytes.i,*module)
  Define sm.VkShaderModuleCreateInfo
  sm\sType=#VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO : sm\pCode=code : sm\codeSize=bytes
  ProcedureReturn vkCreateShaderModule(vfpDev,@sm,0,*module)
EndProcedure

; What every draw shares: one descriptor of the given type, its layout, the
; shaders, two samplers for images and a triangle over the whole target whose
; texture coordinates run from 0 to 1.
Procedure.i vfpDrawOpen(descriptorType.i)
  Define b.VkDescriptorSetLayoutBinding,lci.VkDescriptorSetLayoutCreateInfo,ps.VkDescriptorPoolSize,pci.VkDescriptorPoolCreateInfo
  Define ai.VkDescriptorSetAllocateInfo,pl.VkPipelineLayoutCreateInfo,sc.VkSamplerCreateInfo,pool.i
  b\descriptorType=descriptorType : b\descriptorCount=1 : b\stageFlags=#VK_SHADER_STAGE_FRAGMENT_BIT
  lci\sType=#VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO : lci\bindingCount=1 : lci\pBindings=@b
  If vkCreateDescriptorSetLayout(vfpDev,@lci,0,@vfpSetLayout)<>0 : ProcedureReturn vfpFail(50,0) : EndIf
  ps\type=b\descriptorType : ps\descriptorCount=1
  pci\sType=#VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO : pci\maxSets=1 : pci\poolSizeCount=1 : pci\pPoolSizes=@ps
  If vkCreateDescriptorPool(vfpDev,@pci,0,@pool)<>0 : ProcedureReturn vfpFail(51,0) : EndIf
  ai\sType=#VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO : ai\descriptorPool=pool : ai\descriptorSetCount=1 : ai\pSetLayouts=@vfpSetLayout
  If vkAllocateDescriptorSets(vfpDev,@ai,@vfpSet)<>0 : ProcedureReturn vfpFail(52,0) : EndIf
  pl\sType=#VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO : pl\setLayoutCount=1 : pl\pSetLayouts=@vfpSetLayout
  If vkCreatePipelineLayout(vfpDev,@pl,0,@vfpLayout)<>0 : ProcedureReturn vfpFail(53,0) : EndIf
  If descriptorType<>#VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER
    If vfpShader(?vfpPositionCode,#VFP_POSITION_BYTES,@vfpVs)<>0 : ProcedureReturn vfpFail(58,0) : EndIf
    ProcedureReturn 0
  EndIf
  If vfpShader(?vfpVertexCode,#VFP_VERTEX_BYTES,@vfpVs)<>0 : ProcedureReturn vfpFail(54,0) : EndIf
  If vfpShader(?vfpFragmentCode,#VFP_FRAGMENT_BYTES,@vfpFs)<>0 : ProcedureReturn vfpFail(55,0) : EndIf
  sc\sType=#VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO : sc\mipmapMode=#VK_SAMPLER_MIPMAP_MODE_NEAREST
  sc\addressModeU=#VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE : sc\addressModeV=#VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE : sc\addressModeW=#VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE
  If vkCreateSampler(vfpDev,@sc,0,@vfpNearest)<>0 : ProcedureReturn vfpFail(56,0) : EndIf
  sc\magFilter=#VK_FILTER_LINEAR : sc\minFilter=#VK_FILTER_LINEAR
  If vkCreateSampler(vfpDev,@sc,0,@vfpLinear)<>0 : ProcedureReturn vfpFail(57,0) : EndIf
  ProcedureReturn 0
EndProcedure

; Draw the image, or without a sampler the buffer view, over a cleared target of its own size and format and store
; the target. A nonzero source factor turns blending on with the constants
; 0.25, 0.5, 0.75 and 1. A second color clears an inner rectangle after it.
Procedure.i vfpDraw(tag.i,texture.i,texFormat.i,sampler.i,targetFormat.i,w.i,h.i,srcFactor.i,dstFactor.i,mask.i,*clear,*second,value.i)
  Define target.i,memory.i,view.i,texView.i,pass.i,fb.i,pipe.i,rc.i,k.i,offset.q
  Define iv.VkImageViewCreateInfo,di.VkDescriptorImageInfo,wr.VkWriteDescriptorSet
  Define at.VkAttachmentDescription,ref.VkAttachmentReference,sp.VkSubpassDescription,rp.VkRenderPassCreateInfo,fc.VkFramebufferCreateInfo
  Define Dim stages.VkPipelineShaderStageCreateInfo[2]
  Define Dim attrs.VkVertexInputAttributeDescription[2]
  Define bind.VkVertexInputBindingDescription,vi.VkPipelineVertexInputStateCreateInfo,ia.VkPipelineInputAssemblyStateCreateInfo
  Define vs.VkPipelineViewportStateCreateInfo,vp.VkViewport,sc.VkRect2D,rs.VkPipelineRasterizationStateCreateInfo
  Define ms.VkPipelineMultisampleStateCreateInfo,ba.VkPipelineColorBlendAttachmentState,cb.VkPipelineColorBlendStateCreateInfo
  Define gp.VkGraphicsPipelineCreateInfo,bi.VkRenderPassBeginInfo,ca.VkClearAttachment,cr.VkClearRect
  rc=vfpImage(targetFormat,w,h,1,#VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | #VK_IMAGE_USAGE_TRANSFER_SRC_BIT,@target,@memory) : If rc : ProcedureReturn rc : EndIf
  iv\sType=#VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO : iv\viewType=#VK_IMAGE_VIEW_TYPE_2D
  iv\subresourceRange\aspectMask=#VK_IMAGE_ASPECT_COLOR_BIT : iv\subresourceRange\levelCount=1 : iv\subresourceRange\layerCount=1
  iv\image=target : iv\format=targetFormat
  rc=vkCreateImageView(vfpDev,@iv,0,@view) : If rc : ProcedureReturn vfpFail(60,rc) : EndIf
  wr\sType=#VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET : wr\dstSet=vfpSet : wr\descriptorCount=1
  If sampler
    iv\image=texture : iv\format=texFormat : iv\subresourceRange\levelCount=#VK_REMAINING_MIP_LEVELS
    rc=vkCreateImageView(vfpDev,@iv,0,@texView) : If rc : ProcedureReturn vfpFail(61,rc) : EndIf
    di\sampler=sampler : di\imageView=texView : di\imageLayout=#VK_IMAGE_LAYOUT_GENERAL
    wr\descriptorType=#VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER : wr\pImageInfo=@di
  Else
    wr\descriptorType=#VK_DESCRIPTOR_TYPE_UNIFORM_TEXEL_BUFFER : wr\pTexelBufferView=@texture
  EndIf
  vkUpdateDescriptorSets(vfpDev,1,@wr,0,0)
  at\format=targetFormat : at\samples=#VK_SAMPLE_COUNT_1_BIT : at\loadOp=#VK_ATTACHMENT_LOAD_OP_CLEAR : at\storeOp=#VK_ATTACHMENT_STORE_OP_STORE
  at\stencilLoadOp=#VK_ATTACHMENT_LOAD_OP_DONT_CARE : at\stencilStoreOp=#VK_ATTACHMENT_STORE_OP_DONT_CARE
  at\initialLayout=#VK_IMAGE_LAYOUT_UNDEFINED : at\finalLayout=#VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
  ref\layout=#VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL
  sp\pipelineBindPoint=#VK_PIPELINE_BIND_POINT_GRAPHICS : sp\colorAttachmentCount=1 : sp\pColorAttachments=@ref
  rp\sType=#VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO : rp\attachmentCount=1 : rp\pAttachments=@at : rp\subpassCount=1 : rp\pSubpasses=@sp
  rc=vkCreateRenderPass(vfpDev,@rp,0,@pass) : If rc : ProcedureReturn vfpFail(62,rc) : EndIf
  fc\sType=#VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO : fc\renderPass=pass : fc\attachmentCount=1 : fc\pAttachments=@view
  fc\width=w : fc\height=h : fc\layers=1
  rc=vkCreateFramebuffer(vfpDev,@fc,0,@fb) : If rc : ProcedureReturn vfpFail(63,rc) : EndIf
  stages[0]\sType=#VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO : stages[0]\pName="main" : stages[0]\stage=#VK_SHADER_STAGE_VERTEX_BIT : stages[0]\module=vfpVs
  stages[1]\sType=#VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO : stages[1]\pName="main" : stages[1]\stage=#VK_SHADER_STAGE_FRAGMENT_BIT : stages[1]\module=vfpFs
  bind\stride=16
  attrs[0]\format=#VK_FORMAT_R32G32_SFLOAT : attrs[1]\location=1 : attrs[1]\format=#VK_FORMAT_R32G32_SFLOAT : attrs[1]\offset=8
  vi\sType=#VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO : vi\vertexBindingDescriptionCount=1 : vi\pVertexBindingDescriptions=@bind
  vi\vertexAttributeDescriptionCount=2 : If sampler=0 : vi\vertexAttributeDescriptionCount=1 : EndIf
  vi\pVertexAttributeDescriptions=@attrs[0]
  ia\sType=#VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO : ia\topology=#VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST
  PokeL(@vp\width,GraphicsF32RatioBits(w,1)) : PokeL(@vp\height,GraphicsF32RatioBits(h,1)) : PokeL(@vp\maxDepth,$3F800000)
  sc\extent\width=w : sc\extent\height=h
  vs\sType=#VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO : vs\viewportCount=1 : vs\pViewports=@vp : vs\scissorCount=1 : vs\pScissors=@sc
  rs\sType=#VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO : PokeL(@rs\lineWidth,$3F800000)
  ms\sType=#VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO : ms\rasterizationSamples=#VK_SAMPLE_COUNT_1_BIT
  ba\colorWriteMask=mask
  If srcFactor
    ba\blendEnable=1 : ba\srcColorBlendFactor=srcFactor : ba\dstColorBlendFactor=dstFactor
    ba\srcAlphaBlendFactor=#VK_BLEND_FACTOR_ONE : ba\dstAlphaBlendFactor=#VK_BLEND_FACTOR_ZERO
  EndIf
  cb\sType=#VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO : cb\attachmentCount=1 : cb\pAttachments=@ba
  PokeL(@cb\blendConstants,$3E800000) : PokeL(@cb\blendConstants+4,$3F000000) : PokeL(@cb\blendConstants+8,$3F400000) : PokeL(@cb\blendConstants+12,$3F800000)
  gp\sType=#VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO : gp\stageCount=2 : gp\pStages=@stages[0]
  gp\pVertexInputState=@vi : gp\pInputAssemblyState=@ia : gp\pViewportState=@vs : gp\pRasterizationState=@rs
  gp\pMultisampleState=@ms : gp\pColorBlendState=@cb : gp\layout=vfpLayout : gp\renderPass=pass : gp\basePipelineIndex=-1
  rc=vkCreateGraphicsPipelines(vfpDev,0,1,@gp,0,@pipe) : If rc : ProcedureReturn vfpFail(64,rc) : EndIf
  ; x, y, u, v of the three corners.
  PokeL(vfpUploadBase,$BF800000) : PokeL(vfpUploadBase+4,$BF800000) : PokeL(vfpUploadBase+8,0) : PokeL(vfpUploadBase+12,0)
  PokeL(vfpUploadBase+16,$40400000) : PokeL(vfpUploadBase+20,$BF800000) : PokeL(vfpUploadBase+24,$40000000) : PokeL(vfpUploadBase+28,0)
  PokeL(vfpUploadBase+32,$BF800000) : PokeL(vfpUploadBase+36,$40400000) : PokeL(vfpUploadBase+40,0) : PokeL(vfpUploadBase+44,$40000000)
  If vfpBegin()<>0 : ProcedureReturn vfpFail(65,0) : EndIf
  bi\sType=#VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO : bi\renderPass=pass : bi\framebuffer=fb
  bi\renderArea\extent\width=w : bi\renderArea\extent\height=h : bi\clearValueCount=1 : bi\pClearValues=*clear
  vkCmdBeginRenderPass(vfpCmd,@bi,#VK_SUBPASS_CONTENTS_INLINE)
  vkCmdBindPipeline(vfpCmd,#VK_PIPELINE_BIND_POINT_GRAPHICS,pipe)
  vkCmdBindVertexBuffers(vfpCmd,0,1,@vfpUpload,@offset)
  vkCmdBindDescriptorSets(vfpCmd,#VK_PIPELINE_BIND_POINT_GRAPHICS,vfpLayout,0,1,@vfpSet,0,0)
  vkCmdDraw(vfpCmd,3,1,0,0)
  If *second
    ca\aspectMask=#VK_IMAGE_ASPECT_COLOR_BIT
    For k=0 To 12 Step 4 : PokeL(@ca\clearValue[0]+k,PeekL(*second+k)) : Next
    cr\rect\offset\x=5 : cr\rect\offset\y=3 : cr\rect\extent\width=11 : cr\rect\extent\height=7 : cr\layerCount=1
    vkCmdClearAttachments(vfpCmd,1,@ca,1,@cr)
  EndIf
  vkCmdEndRenderPass(vfpCmd)
  rc=vfpFinish(66) : If rc : ProcedureReturn rc : EndIf
  rc=vfpFetch(tag,target,#VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,targetFormat,0,w,h,value) : If rc : ProcedureReturn rc : EndIf
  vkDestroyPipeline(vfpDev,pipe,0) : vkDestroyFramebuffer(vfpDev,fb,0) : vkDestroyRenderPass(vfpDev,pass,0)
  If texView : vkDestroyImageView(vfpDev,texView,0) : EndIf
  vkDestroyImageView(vfpDev,view,0)
  vfpDrop(target,memory)
  ProcedureReturn 0
EndProcedure

; Blit one box between two images in GENERAL. The caller may expect the
; recording to be refused, so its result comes back unreported.
Procedure.i vfpBlit(source.i,srcLevel.i,sx0.i,sy0.i,sx1.i,sy1.i,dest.i,dx0.i,dy0.i,dx1.i,dy1.i,filter.i)
  Define box.VkImageBlit,rc.i
  box\srcSubresource\aspectMask=#VK_IMAGE_ASPECT_COLOR_BIT : box\srcSubresource\mipLevel=srcLevel : box\srcSubresource\layerCount=1
  box\dstSubresource\aspectMask=#VK_IMAGE_ASPECT_COLOR_BIT : box\dstSubresource\layerCount=1
  box\srcOffsets[0]\x=sx0 : box\srcOffsets[0]\y=sy0 : box\srcOffsets[1]\x=sx1 : box\srcOffsets[1]\y=sy1 : box\srcOffsets[1]\z=1
  box\dstOffsets[0]\x=dx0 : box\dstOffsets[0]\y=dy0 : box\dstOffsets[1]\x=dx1 : box\dstOffsets[1]\y=dy1 : box\dstOffsets[1]\z=1
  rc=vfpBegin() : If rc : ProcedureReturn vfpFail(70,rc) : EndIf
  vfpBarrier(source,#VK_IMAGE_LAYOUT_GENERAL,#VK_IMAGE_LAYOUT_GENERAL)
  vfpBarrier(dest,#VK_IMAGE_LAYOUT_GENERAL,#VK_IMAGE_LAYOUT_GENERAL)
  vkCmdBlitImage(vfpCmd,source,#VK_IMAGE_LAYOUT_GENERAL,dest,#VK_IMAGE_LAYOUT_GENERAL,1,@box,filter)
  If filter=#VK_FILTER_LINEAR And (vfpFeatures(avkImgFormat[avkImgSlot(source)]) & #VK_FORMAT_FEATURE_SAMPLED_IMAGE_FILTER_LINEAR_BIT)=0
    rc=vkEndCommandBuffer(vfpCmd)
    If vkResetCommandBuffer(vfpCmd,0)<>0 : ProcedureReturn vfpFail(71,0) : EndIf
    ProcedureReturn rc
  EndIf
  ProcedureReturn vfpFinish(72)
EndProcedure

Procedure.i vfpClear(image.i,*color)
  Define range.VkImageSubresourceRange
  range\aspectMask=#VK_IMAGE_ASPECT_COLOR_BIT : range\levelCount=#VK_REMAINING_MIP_LEVELS : range\layerCount=#VK_REMAINING_ARRAY_LAYERS
  If vfpBegin()<>0 : ProcedureReturn vfpFail(80,0) : EndIf
  vfpBarrier(image,#VK_IMAGE_LAYOUT_GENERAL,#VK_IMAGE_LAYOUT_GENERAL)
  vkCmdClearColorImage(vfpCmd,image,#VK_IMAGE_LAYOUT_GENERAL,*color,1,@range)
  ProcedureReturn vfpFinish(81)
EndProcedure

Procedure vfpStart(kind.i)
  Define i.i
  For i=0 To 16380 Step 4 : PokeL(#VFP_REPORT+i,0) : Next
  vfpPut(0,#VFP_MAGIC) : vfpPut(2,kind)
EndProcedure

; The processor's caches as the monitor has them: on, but not for the memory the graphics unit works in, nor
; for the report, which has to be there when a run ends without a word.
Global Dim vfpTables.a[16384 + 4096]
Procedure.i vfpCachesOn()
  MmuClearNc() : MmuAddNc($06000000,$06000000+4096000) : MmuAddNc(#VFP_REPORT,#VFP_HEAP+#VFP_HEAP_BYTES) : MmuAddNc($0A000000,$0B000000)
  If MmuBuildTables(((@vfpTables[0]+4095)/4096)*4096) : ProcedureReturn 0 : EndIf
  V3dSetCacheOff(0) : MmuEnableCached()
  V3dDeclareUncached($06000000,$06000000+4096000) : V3dDeclareUncached(#VFP_REPORT,#VFP_HEAP+#VFP_HEAP_BYTES) : V3dDeclareUncached($0A000000,$0B000000)
  ProcedureReturn 1
EndProcedure
Procedure vfpCachesOff()
  V3dClearUncached() : MmuDisableCachedFlushed() : V3dSetCacheOff(1)
EndProcedure
