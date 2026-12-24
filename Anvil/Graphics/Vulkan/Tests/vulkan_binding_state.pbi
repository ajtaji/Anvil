; What shaders are bound to, checked without a graphics processor: set layouts of
; equal contents, pools, updates and copies, which bound sets a layout change
; keeps, dynamic offsets, push constants of every stage, and the words a dispatch
; hands to its program. Run by tools/vulkan_binding_check.py.
EnableFloatingPoint
#ANVIL_VK_GENERAL = 0            ; this backend draws the older way (vk_sizes.pbi)
XIncludeFile "Anvil/Graphics/Vulkan/vk_api.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/vk_backend_test.pbi"

Global Dim heap.q[524288]
Global dev.i,queue.i,cmd.i,pool.i,buffer.i,memory.i,base.i,checks.i,failed.i
Procedure ok(number.i,good.i)
  checks=checks+1
  If good=0 And failed=0 : failed=number : EndIf
EndProcedure

Procedure.i setLayout(count.i,*b)
  Protected ci.VkDescriptorSetLayoutCreateInfo,h.i
  ci\sType=#VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO : ci\bindingCount=count : ci\pBindings=*b
  If vkCreateDescriptorSetLayout(dev,@ci,0,@h)<>0 : ProcedureReturn 0 : EndIf
  ProcedureReturn h
EndProcedure
Procedure one(*b.VkDescriptorSetLayoutBinding,number.i,type.i,count.i,stages.i)
  *b\binding=number : *b\descriptorType=type : *b\descriptorCount=count : *b\stageFlags=stages : *b\pImmutableSamplers=0
EndProcedure
Procedure.i layoutOf(count.i,*sets,rangeCount.i,*ranges)
  Protected ci.VkPipelineLayoutCreateInfo,h.i
  ci\sType=#VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO : ci\setLayoutCount=count : ci\pSetLayouts=*sets : ci\pushConstantRangeCount=rangeCount : ci\pPushConstantRanges=*ranges
  If vkCreatePipelineLayout(dev,@ci,0,@h)<>0 : ProcedureReturn 0 : EndIf
  ProcedureReturn h
EndProcedure
Procedure.i allocate(*layouts,count.i,*sets)
  Protected ai.VkDescriptorSetAllocateInfo
  ai\sType=#VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO : ai\descriptorPool=pool : ai\descriptorSetCount=count : ai\pSetLayouts=*layouts
  ProcedureReturn vkAllocateDescriptorSets(dev,@ai,*sets)
EndProcedure
Procedure.i write(set.i,binding.i,element.i,count.i,type.i,*info)
  Protected w.VkWriteDescriptorSet
  w\sType=#VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET : w\dstSet=set : w\dstBinding=binding : w\dstArrayElement=element
  w\descriptorCount=count : w\descriptorType=type : w\pBufferInfo=*info
  ProcedureReturn AnvilVkDescriptorSetsUpdate(dev,1,@w,0,0)
EndProcedure
Procedure begin()
  Protected bi.VkCommandBufferBeginInfo
  vkResetCommandBuffer(cmd,0) : bi\sType=#VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO : vkBeginCommandBuffer(cmd,@bi)
EndProcedure
Procedure.i bound(point.i,number.i)
  ProcedureReturn avkCbDescSet[avkBoundSetSlot(avkCmdSlot(cmd),point,number)]
EndProcedure
Procedure.i word(k.i)
  ProcedureReturn PeekL(avkTbDispatch\uniformBase+k*4) & $FFFFFFFF
EndProcedure

Procedure.i start()
  Protected ici.VkInstanceCreateInfo,qci.VkDeviceQueueCreateInfo,dci.VkDeviceCreateInfo,pci.VkCommandPoolCreateInfo,cai.VkCommandBufferAllocateInfo
  Protected bci.VkBufferCreateInfo,mai.VkMemoryAllocateInfo,inst.i,phys.i,cp.i,count.l=1,priority.l=$3F800000
  AnvilVkTestBackendHeap((@heap[0]+4095) & ~4095,4*1048576-8192) : AnvilVkTestBackendCapabilities(avkTbCaps | #ANVIL_VK_CAP_COMPUTE)
  avkTbComputeMode=1 : avkTbLeaseRequired=1
  ici\sType=#VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO
  If vkCreateInstance(@ici,0,@inst)<>0 Or vkEnumeratePhysicalDevices(inst,@count,@phys)<>0 : ProcedureReturn 1 : EndIf
  qci\sType=#VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO : qci\queueCount=1 : qci\pQueuePriorities=@priority
  dci\sType=#VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO : dci\queueCreateInfoCount=1 : dci\pQueueCreateInfos=@qci
  If vkCreateDevice(phys,@dci,0,@dev)<>0 : ProcedureReturn 2 : EndIf
  vkGetDeviceQueue(dev,0,0,@queue)
  pci\sType=#VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO : pci\flags=#VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT
  If vkCreateCommandPool(dev,@pci,0,@cp)<>0 : ProcedureReturn 3 : EndIf
  cai\sType=#VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO : cai\commandPool=cp : cai\commandBufferCount=1
  If vkAllocateCommandBuffers(dev,@cai,@cmd)<>0 : ProcedureReturn 4 : EndIf
  bci\sType=#VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO : bci\size=65536
  bci\usage=#VK_BUFFER_USAGE_STORAGE_BUFFER_BIT | #VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT | #VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT
  mai\sType=#VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO : mai\allocationSize=65536 : mai\memoryTypeIndex=1
  If vkCreateBuffer(dev,@bci,0,@buffer)<>0 Or vkAllocateMemory(dev,@mai,0,@memory)<>0 Or vkBindBufferMemory(dev,buffer,memory,0)<>0 : ProcedureReturn 5 : EndIf
  If vkMapMemory(dev,memory,0,#VK_WHOLE_SIZE,0,@base)<>0 : ProcedureReturn 6 : EndIf
  ProcedureReturn 0
EndProcedure

Procedure sets()
  Protected Dim b.VkDescriptorSetLayoutBinding[4], Dim lay.i[8], Dim set.i[8], Dim info.VkDescriptorBufferInfo[8], Dim size.VkDescriptorPoolSize[4]
  Protected ci.VkDescriptorPoolCreateInfo,k.i,copy.VkCopyDescriptorSet,small.i,at.i,n.i,all.i=#VK_SHADER_STAGE_ALL
  one(@b[0],7,#VK_DESCRIPTOR_TYPE_STORAGE_BUFFER,2,all) : one(@b[1],2,#VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER,1,all) : one(@b[2],8,#VK_DESCRIPTOR_TYPE_STORAGE_BUFFER,2,all)
  lay[0]=setLayout(3,@b[0])
  one(@b[0],2,#VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER,1,all) : one(@b[1],8,#VK_DESCRIPTOR_TYPE_STORAGE_BUFFER,2,all) : one(@b[2],7,#VK_DESCRIPTOR_TYPE_STORAGE_BUFFER,2,all)
  lay[1]=setLayout(3,@b[0])
  one(@b[2],7,#VK_DESCRIPTOR_TYPE_STORAGE_BUFFER,3,all) : lay[2]=setLayout(3,@b[0])
  one(@b[2],7,#VK_DESCRIPTOR_TYPE_STORAGE_BUFFER,2,#VK_SHADER_STAGE_COMPUTE_BIT) : lay[3]=setLayout(3,@b[0])
  ok(10,Bool(lay[0]<>0 And lay[1]<>0 And avkSetLayoutSchema(lay[0])=avkSetLayoutSchema(lay[1])))      ; the order they were given in is no difference
  ok(11,Bool(lay[2]<>0 And avkSetLayoutSchema(lay[0])<>avkSetLayoutSchema(lay[2])))
  ok(12,Bool(lay[3]<>0 And avkSetLayoutSchema(lay[0])<>avkSetLayoutSchema(lay[3])))
  one(@b[1],2,#VK_DESCRIPTOR_TYPE_STORAGE_BUFFER,1,all) : ok(13,Bool(setLayout(2,@b[0])=0))              ; a number twice
  ok(14,Bool(setLayout(0,0)<>0))                                                                       ; an empty one is allowed
  size[0]\type=#VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER : size[0]\descriptorCount=2 : size[1]\type=#VK_DESCRIPTOR_TYPE_STORAGE_BUFFER : size[1]\descriptorCount=9
  ci\sType=#VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO : ci\flags=#VK_DESCRIPTOR_POOL_CREATE_FREE_DESCRIPTOR_SET_BIT : ci\maxSets=3 : ci\poolSizeCount=2 : ci\pPoolSizes=@size[0]
  ok(15,Bool(vkCreateDescriptorPool(dev,@ci,0,@pool)=0))
  ok(16,Bool(allocate(@lay[0],2,@set[0])=0 And set[0]<>0 And set[1]<>0 And set[0]<>set[1]))
  ok(17,Bool(allocate(@lay[0],1,@set[2])<>0 And set[2]=0))                                             ; the pool has no uniform buffer left
  ok(18,Bool(vkFreeDescriptorSets(dev,pool,1,@set[1])=0 And allocate(@lay[1],1,@set[1])=0 And set[1]<>0))
  For k=0 To 3 : info[k]\buffer=buffer : info[k]\offset=k*256 : info[k]\range=64+k*16 : Next
  ; Four descriptors from binding 7 go on into binding 8.
  ok(20,Bool(write(set[0],7,0,4,#VK_DESCRIPTOR_TYPE_STORAGE_BUFFER,@info[0])=0))
  ok(21,Bool(avkDescBufferSpan(set[0],8,1,0,@at,@n)=1 And at=base+768 And n=112))
  ok(22,Bool(write(set[0],7,1,4,#VK_DESCRIPTOR_TYPE_STORAGE_BUFFER,@info[0])<>0))                       ; past the last one
  ok(23,Bool(avkDescBufferSpan(set[0],7,1,0,@at,@n)=1 And at=base+256))                                ; and nothing of it was stored
  ok(24,Bool(write(set[0],2,0,1,#VK_DESCRIPTOR_TYPE_STORAGE_BUFFER,@info[0])<>0))                       ; another type
  info[4]\buffer=buffer : info[4]\offset=8 : info[4]\range=16 : ok(25,Bool(write(set[0],7,0,1,#VK_DESCRIPTOR_TYPE_STORAGE_BUFFER,@info[4])<>0))
  info[4]\offset=65536-16 : info[4]\range=32 : ok(26,Bool(write(set[0],7,0,1,#VK_DESCRIPTOR_TYPE_STORAGE_BUFFER,@info[4])<>0))
  info[4]\range=#VK_WHOLE_SIZE : ok(27,Bool(write(set[0],2,0,1,#VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER,@info[4])=0))
  ok(28,Bool(avkDescBufferSpan(set[0],2,0,0,@at,@n)=1 And at=base+65520 And n=16))
  copy\sType=#VK_STRUCTURE_TYPE_COPY_DESCRIPTOR_SET : copy\srcSet=set[0] : copy\srcBinding=7 : copy\srcArrayElement=1 : copy\dstSet=set[1] : copy\dstBinding=8 : copy\descriptorCount=2
  ok(29,Bool(AnvilVkDescriptorSetsUpdate(dev,0,0,1,@copy)=0 And avkDescBufferSpan(set[1],8,1,0,@at,@n)=1 And at=base+512 And n=96))
  small=lay[0] : vkDestroyDescriptorSetLayout(dev,small,0)
  ok(30,Bool(avkSetSchema(set[0])=avkSetLayoutSchema(lay[1])))                                         ; a set outlives its layout
  ok(31,Bool(vkResetDescriptorPool(dev,pool,0)=0 And avkSetSchema(set[0])=0 And allocate(@lay[1],1,@set[3])=0 And set[3]<>set[0]))
  vkDestroyDescriptorPool(dev,pool,0) : ok(32,Bool(avkSetSchema(set[3])=0))
  For k=1 To 3 : vkDestroyDescriptorSetLayout(dev,lay[k],0) : Next
EndProcedure

Procedure binding()
  Protected Dim b.VkDescriptorSetLayoutBinding[2], Dim lay.i[4], Dim set.i[8], Dim use.i[4], Dim size.VkDescriptorPoolSize[3], Dim offsets.l[4], Dim ranges.VkPushConstantRange[3], Dim values.l[32]
  Protected ci.VkDescriptorPoolCreateInfo,info.VkDescriptorBufferInfo,a.i,bb.i,c.i,d.i,k.i,all.i=#VK_SHADER_STAGE_ALL,cb.i
  one(@b[0],0,#VK_DESCRIPTOR_TYPE_STORAGE_BUFFER,1,all) : lay[0]=setLayout(1,@b[0])
  one(@b[0],0,#VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER,1,all) : lay[1]=setLayout(1,@b[0])
  one(@b[0],3,#VK_DESCRIPTOR_TYPE_STORAGE_BUFFER_DYNAMIC,2,all) : one(@b[1],1,#VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER_DYNAMIC,1,all) : lay[2]=setLayout(2,@b[0])
  size[0]\type=#VK_DESCRIPTOR_TYPE_STORAGE_BUFFER : size[0]\descriptorCount=8 : size[1]\type=#VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER : size[1]\descriptorCount=8
  size[2]\type=#VK_DESCRIPTOR_TYPE_STORAGE_BUFFER_DYNAMIC : size[2]\descriptorCount=8
  ci\sType=#VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO : ci\maxSets=8 : ci\poolSizeCount=3 : ci\pPoolSizes=@size[0]
  ok(40,Bool(vkCreateDescriptorPool(dev,@ci,0,@pool)=0))
  ok(41,Bool(allocate(@lay[0],2,@set[0])=0 And allocate(@lay[0],1,@set[2])=0))                         ; set 0 storage, set 1 uniform, set 2 storage
  ok(42,Bool(allocate(@lay[2],1,@set[3])<>0))                                                          ; no dynamic uniform buffers in the pool
  ; layouts: a = storage, uniform, storage; bb = storage, uniform; c = storage, storage; d = a with push constants
  use[0]=lay[0] : use[1]=lay[1] : use[2]=lay[0] : a=layoutOf(3,@use[0],0,0) : bb=layoutOf(2,@use[0],0,0)
  ranges[0]\stageFlags=#VK_SHADER_STAGE_COMPUTE_BIT : ranges[0]\size=128 : d=layoutOf(3,@use[0],1,@ranges[0])
  use[1]=lay[0] : c=layoutOf(2,@use[0],0,0)
  ok(43,Bool(a<>0 And bb<>0 And c<>0 And d<>0))
  begin() : vkCmdBindDescriptorSets(cmd,#VK_PIPELINE_BIND_POINT_COMPUTE,a,0,3,@set[0],0,0)
  ok(44,Bool(bound(1,0)=set[0] And bound(1,1)=set[1] And bound(1,2)=set[2] And bound(0,0)=0))            ; the other bind point has its own
  vkCmdBindDescriptorSets(cmd,#VK_PIPELINE_BIND_POINT_COMPUTE,bb,0,1,@set[2],0,0)
  ok(45,Bool(bound(1,0)=set[2] And bound(1,1)=set[1] And bound(1,2)=set[2]))                             ; the layouts agree on what was bound: all stays
  vkCmdBindDescriptorSets(cmd,#VK_PIPELINE_BIND_POINT_COMPUTE,c,1,1,@set[0],0,0)
  ok(46,Bool(bound(1,0)=set[2] And bound(1,1)=set[0] And bound(1,2)=0))                                  ; set 1 differs: 0 stays, 2 goes
  vkCmdBindDescriptorSets(cmd,#VK_PIPELINE_BIND_POINT_COMPUTE,d,1,1,@set[1],0,0)
  ok(47,Bool(bound(1,0)=0 And bound(1,1)=set[1]))                                                        ; other push constants: nothing stays
  vkCmdBindDescriptorSets(cmd,#VK_PIPELINE_BIND_POINT_COMPUTE,a,1,1,@set[0],0,0)
  ok(48,Bool(vkEndCommandBuffer(cmd)<>0))                                                               ; a storage set where the layout has a uniform one
  ; push constants
  ranges[0]\stageFlags=#VK_SHADER_STAGE_VERTEX_BIT : ranges[0]\size=16 : ranges[1]\stageFlags=#VK_SHADER_STAGE_FRAGMENT_BIT | #VK_SHADER_STAGE_COMPUTE_BIT : ranges[1]\offset=8 : ranges[1]\size=120
  c=layoutOf(0,0,2,@ranges[0]) : ok(50,Bool(c<>0))
  ranges[1]\stageFlags=#VK_SHADER_STAGE_ALL_GRAPHICS : ok(51,Bool(layoutOf(0,0,2,@ranges[0])=0))            ; the vertex stage twice
  ranges[0]\size=132 : ok(52,Bool(layoutOf(0,0,1,@ranges[0])=0)) : ranges[0]\size=0 : ok(53,Bool(layoutOf(0,0,1,@ranges[0])=0)) : ranges[0]\size=6 : ok(54,Bool(layoutOf(0,0,1,@ranges[0])=0))
  For k=0 To 31 : values[k]=1000+k : Next
  begin() : cb=avkCmdSlot(cmd) : vkCmdPushConstants(cmd,c,#VK_SHADER_STAGE_VERTEX_BIT,0,8,@values[0]) : vkCmdPushConstants(cmd,c,#VK_SHADER_STAGE_FRAGMENT_BIT | #VK_SHADER_STAGE_COMPUTE_BIT,8,120,@values[2])
  ok(55,Bool(vkEndCommandBuffer(cmd)=0 And avkCbPushWord[cb*#ANVIL_VK_PUSH_WORDS]=1000 And avkCbPushWord[cb*#ANVIL_VK_PUSH_WORDS+31]=1031))
  begin() : vkCmdPushConstants(cmd,c,#VK_SHADER_STAGE_VERTEX_BIT,8,16,@values[0]) : ok(56,Bool(vkEndCommandBuffer(cmd)<>0))
  vkDestroyDescriptorPool(dev,pool,0)
EndProcedure

Procedure.i pipeline(layout.i,*words,count.i,*res,resources.i)
  Protected sm.VkShaderModuleCreateInfo,cp.VkComputePipelineCreateInfo,shader.i,h.i
  avkTbProgram\program=@heap[0] : avkTbProgram\programBytes=64 : avkTbProgram\recipe=*words : avkTbProgram\recipeWords=count : avkTbProgram\resources=*res : avkTbProgram\resourceCount=resources
  avkTbProgram\invocations=16 : avkTbProgram\groupsTogether=1 : avkTbProgram\slots=32 : avkTbProgram\sharedBytes=48 : avkTbProgram\threadBytes=2048
  sm\sType=#VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO : sm\pCode=?computeModule : sm\codeSize=?computeEnd-?computeModule
  If vkCreateShaderModule(dev,@sm,0,@shader)<>0 : ProcedureReturn 0 : EndIf
  cp\sType=#VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO : cp\layout=layout : cp\stage\sType=#VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO
  cp\stage\stage=#VK_SHADER_STAGE_COMPUTE_BIT : cp\stage\module=shader : cp\stage\pName="main"
  If vkCreateComputePipelines(dev,0,1,@cp,0,@h)<>0 : h=0 : EndIf
  vkDestroyShaderModule(dev,shader,0)
  ProcedureReturn h
EndProcedure

Procedure dispatch()
  Protected Dim b.VkDescriptorSetLayoutBinding[2], Dim use.i[4], Dim set.i[4], Dim size.VkDescriptorPoolSize[4], Dim offsets.l[4], Dim info.VkDescriptorBufferInfo[4], Dim values.l[32]
  Protected ci.VkDescriptorPoolCreateInfo,range.VkPushConstantRange,si.VkSubmitInfo,p.i,layout.i,narrow.i,k.i,all.i=#VK_SHADER_STAGE_ALL,zero.i,lost.i,other.i
  one(@b[0],3,#VK_DESCRIPTOR_TYPE_STORAGE_BUFFER_DYNAMIC,2,all) : one(@b[1],1,#VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER_DYNAMIC,1,all) : use[1]=setLayout(2,@b[0]) : use[0]=setLayout(0,0)
  For k=0 To 3 : size[k]\type=#VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER+k : size[k]\descriptorCount=4 : Next
  ci\sType=#VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO : ci\maxSets=4 : ci\poolSizeCount=4 : ci\pPoolSizes=@size[0]
  ok(60,Bool(vkCreateDescriptorPool(dev,@ci,0,@pool)=0 And allocate(@use[0],2,@set[0])=0))
  range\stageFlags=#VK_SHADER_STAGE_COMPUTE_BIT : range\size=128 : layout=layoutOf(2,@use[0],1,@range) : range\size=4 : narrow=layoutOf(2,@use[0],1,@range)
  info[0]\buffer=buffer : info[0]\offset=1024 : info[0]\range=70 : info[1]\buffer=buffer : info[1]\offset=2048 : info[1]\range=#VK_WHOLE_SIZE : info[2]\buffer=buffer : info[2]\offset=4096 : info[2]\range=2
  ok(61,Bool(write(set[1],1,0,1,#VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER_DYNAMIC,@info[0])=0 And write(set[1],3,0,2,#VK_DESCRIPTOR_TYPE_STORAGE_BUFFER_DYNAMIC,@info[1])=0))
  ok(62,Bool(pipeline(narrow,?recipe,17,?resources,2)=0))                                                ; the shader reads more push constants than the layout has
  p=pipeline(layout,?recipe,17,?resources,2) : ok(63,Bool(p<>0))
  For k=0 To 31 : values[k]=$1000+k : Next
  offsets[0]=256 : offsets[1]=512 : offsets[2]=1024                                                    ; binding 1, then the two of binding 3
  begin() : vkCmdBindPipeline(cmd,#VK_PIPELINE_BIND_POINT_COMPUTE,p) : vkCmdPushConstants(cmd,layout,#VK_SHADER_STAGE_COMPUTE_BIT,0,128,@values[0])
  vkCmdBindDescriptorSets(cmd,#VK_PIPELINE_BIND_POINT_COMPUTE,layout,0,2,@set[0],3,@offsets[0]) : vkCmdDispatch(cmd,3,4,5) : ok(64,Bool(vkEndCommandBuffer(cmd)=0))
  si\sType=#VK_STRUCTURE_TYPE_SUBMIT_INFO : si\commandBufferCount=1 : si\pCommandBuffers=@cmd
  ok(65,Bool(vkQueueSubmit(queue,1,@si,0)=0 And avkTbComputeSubmitCalls=1))
  ok(66,Bool(avkTbDispatch\groupsX=3 And avkTbDispatch\groupsY=4 And avkTbDispatch\groupsZ=5 And avkTbDispatch\invocations=16 And avkTbDispatch\slots=32))
  zero=avkTbDispatch\memoryBase+256 : lost=zero+256
  ok(70,Bool(word(0)=$1234)) : ok(71,Bool(word(1)=$1003)) : ok(72,Bool(word(2)=avkTbDispatch\memoryBase And PeekL(word(2)+124)=$101F))
  ok(73,Bool(word(3)=base+1024+256)) : ok(74,Bool(word(4)=68)) : ok(75,Bool(word(5)=70))                    ; 70 bytes hold 17 whole words
  ok(76,Bool(word(6)=base+1024+256+64)) : ok(77,Bool(word(7)=zero)) : ok(78,Bool(word(8)=lost))
  ok(79,Bool(((word(3)+word(9)) & $FFFFFFFF)=zero)) : ok(80,Bool(((word(3)+word(10)) & $FFFFFFFF)=lost))
  ok(81,Bool(word(11)=base+2048+512 And word(12)=65536-2048-512)) : ok(82,Bool(word(13)=0))                ; the whole rest behind its offset; two bytes hold no word
  ok(83,Bool(word(14)=4)) : ok(84,Bool(word(15)>=lost+256)) : ok(85,Bool(word(16)>=word(15)+48*32 And word(16)+2048<=avkTbDispatch\memoryBase+avkTbDispatch\memoryBytes))
  ok(86,Bool(PeekQ(zero)=0 And PeekQ(zero+248)=0))
  ; what a dispatch refuses
  begin() : vkCmdBindPipeline(cmd,#VK_PIPELINE_BIND_POINT_COMPUTE,p) : vkCmdDispatch(cmd,1,1,1) : ok(90,Bool(vkEndCommandBuffer(cmd)<>0))
  begin() : vkCmdBindDescriptorSets(cmd,#VK_PIPELINE_BIND_POINT_COMPUTE,layout,0,2,@set[0],2,@offsets[0]) : ok(91,Bool(vkEndCommandBuffer(cmd)<>0))
  offsets[1]=8 : begin() : vkCmdBindDescriptorSets(cmd,#VK_PIPELINE_BIND_POINT_COMPUTE,layout,0,2,@set[0],3,@offsets[0]) : ok(92,Bool(vkEndCommandBuffer(cmd)<>0)) : offsets[1]=512
  begin() : vkCmdBindPipeline(cmd,#VK_PIPELINE_BIND_POINT_COMPUTE,p) : vkCmdBindDescriptorSets(cmd,#VK_PIPELINE_BIND_POINT_COMPUTE,layout,0,2,@set[0],3,@offsets[0]) : vkCmdDispatch(cmd,65536,1,1) : ok(93,Bool(vkEndCommandBuffer(cmd)<>0))
  ; no groups, straight or from memory: nothing runs
  begin() : vkCmdBindPipeline(cmd,#VK_PIPELINE_BIND_POINT_COMPUTE,p) : vkCmdBindDescriptorSets(cmd,#VK_PIPELINE_BIND_POINT_COMPUTE,layout,0,2,@set[0],3,@offsets[0]) : vkCmdDispatch(cmd,0,1,1)
  PokeL(base+60000,2) : PokeL(base+60004,0) : PokeL(base+60008,7) : vkCmdDispatchIndirect(cmd,buffer,60000)
  ok(94,Bool(vkEndCommandBuffer(cmd)=0 And vkQueueSubmit(queue,1,@si,0)=0 And avkTbComputeSubmitCalls=1))
  PokeL(base+60004,6) : ok(95,Bool(vkQueueSubmit(queue,1,@si,0)=0 And avkTbComputeSubmitCalls=2 And avkTbDispatch\groupsX=2 And avkTbDispatch\groupsY=6 And avkTbDispatch\groupsZ=7))
  ; a pipeline or pool that is gone must be noticed, and nothing stays in use
  ok(96,Bool(avkPipeInFlight[avkPipeSlot(p)]=0 And avkDsInFlight[avkDsSlot(set[1])]=0 And avkBufInFlight[avkBufSlot(buffer)]=0))
  other=avkHostUsed : vkDestroyPipeline(dev,p,0) : ok(97,Bool(avkHostUsed=0 And other>0 And vkQueueSubmit(queue,1,@si,0)<>0))
  p=pipeline(layout,?recipe,17,?resources,2) : begin() : vkCmdBindPipeline(cmd,#VK_PIPELINE_BIND_POINT_COMPUTE,p) : vkCmdBindDescriptorSets(cmd,#VK_PIPELINE_BIND_POINT_COMPUTE,layout,0,2,@set[0],3,@offsets[0])
  vkCmdDispatch(cmd,1,1,1) : vkEndCommandBuffer(cmd) : vkDestroyDescriptorPool(dev,pool,0) : ok(98,Bool(vkQueueSubmit(queue,1,@si,0)<>0 And avkTbComputeSubmitCalls=2))
EndProcedure

Procedure.q Main()
  Protected rc.i=start()
  If rc : ProcedureReturn 1000+rc : EndIf
  sets() : binding() : dispatch()
  If failed : ProcedureReturn failed : EndIf
  If checks<>71 : ProcedureReturn 2000+checks : EndIf
  ProcedureReturn 0
EndProcedure

DataSection
computeModule:                         ; a header and an entry point, which is all the driver itself reads
  Data.l $07230203,$00010000,0,4,0, $0005000F,5,1,$6E69616D,0
computeEnd:
resources:                             ; id,kind,set,binding,count,type,access,bytes
  Data.l 10,1,1,1,1,0,0,0, 11,2,1,3,2,0,0,0
recipe:                                ; kind,p,q
  Data.l 1,$1234,0, 2,12,0, 8,0,0
  Data.l 3,0,0, 5,0,0, 6,0,0, 4,0,$04000040, 4,0,$04000044, 4,0,$84000050, 17,0,0, 17,0,1
  Data.l 3,1,0, 5,1,0, 5,$10001,0
  Data.l 9,1,0, 7,0,0, 14,64,0
EndDataSection
