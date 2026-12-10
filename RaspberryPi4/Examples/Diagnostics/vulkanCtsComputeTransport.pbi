; Compute operations for the signed CTS endpoint. The wire encodes Vulkan
; handles and scalar values. All Vulkan pointers reference local storage.
Global Dim cqShaderWords.l[#ANVIL_SPV_MAX_WORDS]
Global Dim cqBatchOperands.i[2*#ANVIL_VK_MAX_COMMAND_BUFFERS+2*#ANVIL_VK_MAX_SEMAPHORE_OPS]
Global cqBatchOp.i
Global cqBatchCommands.i,cqBatchSynchronization.i
Global cqBatchQueue.i,cqBatchFence.i,cqBatchCount.i,cqBatchOffset.i
Global cqShaderBytes.i

Procedure.i cqComputeRequest(op.i, token.i, req.i, reply.i)
  Protected data.i=req+40, out.i=reply+16, n.i=PeekL(req+12) & $FFFFFFFF
  Protected bytes.i, rc.i, obj.i, i.i, part.i, total.i, c.i, done.i
  Protected shader.VkShaderModuleCreateInfo
  Protected Dim bindings.VkDescriptorSetLayoutBinding[5]
  Protected dsl.VkDescriptorSetLayoutCreateInfo, layout.VkPipelineLayoutCreateInfo
  Protected pipe.VkComputePipelineCreateInfo, pool.VkDescriptorPoolCreateInfo
  Protected Dim poolSizes.VkDescriptorPoolSize[13]
  Protected imageInfo.VkDescriptorImageInfo
  Protected copy.VkCopyDescriptorSet
  Protected ai.VkDescriptorSetAllocateInfo, write.VkWriteDescriptorSet, info.VkDescriptorBufferInfo
  Protected cmdPool.VkCommandPoolCreateInfo, cmdAlloc.VkCommandBufferAllocateInfo, begin.VkCommandBufferBeginInfo
  Protected Dim fences.i[26]
  Protected semInfo.VkSemaphoreCreateInfo
  Protected eventInfo.VkEventCreateInfo
  Protected barrier.VkBufferMemoryBarrier, fence.VkFenceCreateInfo, submit.VkSubmitInfo
  If cqDevice=0 : ProcedureReturn -1 : EndIf
  If (op>=48 And op<=53) Or op=58 Or op=126 Or op=131 Or op=134 Or op=135 Or (op>=137 And op<=139) Or (op>=122 And op<=124)
    c=avkCommandHandle(token)
    If c=0 Or avkPoolDev[avkHandlePool[c]]<>avkDevSlot(cqDevice) : ProcedureReturn -1 : EndIf
  ElseIf op=56 Or op=115 Or op=125 Or op=130
    If token=0 Or token<>cqQueue : ProcedureReturn -1 : EndIf
  ElseIf token<>cqDevice
    ProcedureReturn -1
  EndIf
  ; Every compute message after the shader chunks carries a fixed count of
  ; 64-bit scalar operands. Reject mismatches before dispatching a Vulkan call.
  Select op
    Case 32,34,36,38,40,45,49,54,55,114 To 121,126,128,129 : total=1
    Case 31,41,42,44,50,52,93,122,123,127,139 : total=2
    Case 47
      If n<2 Or n>28 : ProcedureReturn -1 : EndIf
      total=n
    Case 46
      If n<>2 And n<>3 : ProcedureReturn -1 : EndIf
      total=n
    Case 48
      If n<>1 And n<>7 : ProcedureReturn -1 : EndIf
      total=n
    Case 131
      If n<1 Or n>28 : ProcedureReturn -1 : EndIf
      total=n
    Case 35
      If n<>1 And n<>2 And n<>5 And n<>10 : ProcedureReturn -1 : EndIf
      total=n
    Case 56
      If n<>2 And n<>3 : ProcedureReturn -1 : EndIf
      total=n
    Case 124,125,130 : total=n
    Case 57
      If n<3 Or n>28 : ProcedureReturn -1 : EndIf
      total=n
    Case 132,136 : total=4
    Case 133 : total=1
    Case 137 : total=7
    Case 58,134,135,138 : total=3
    Case 39
      If n<2 Or n>28 Or (n & 1) : ProcedureReturn -1 : EndIf
      total=n
    Case 51
      If n<>4 And (n<6 Or n>8) : ProcedureReturn -1 : EndIf
      total=n
    Case 33
      If n<>5 And n<>6
        If n<2 Or n>27 : ProcedureReturn -1 : EndIf
        If PeekI(data+8)<>(n-2)/5 Or (n-2)%5 : ProcedureReturn -1 : EndIf
      EndIf
      total=n
    Case 43,94 : total=7
    Case 37 : total=8
    Case 53 : total=10
  EndSelect
  If op<>30 And n<>total : ProcedureReturn -1 : EndIf
  Select op
    Case 30 ; shader byte chunk
      part=PeekL(req+16) & $FFFFFFFF : total=PeekL(req+20) & $FFFFFFFF
      If n=0 : cqShaderBytes=0 : EndIf
      If n<>cqShaderBytes Or total>#ANVIL_SPV_MAX_WORDS*4 Or part<4 Or (part & 3)<>0 Or part>#CQ_REQUEST_BYTES-40 Or n+part>total : ProcedureReturn -1 : EndIf
      For i=0 To part-1 Step 4 : PokeL(@cqShaderWords[0]+n+i,PeekL(data+i)) : Next
      cqShaderBytes=n+part
    Case 31
      If n<>2 Or cqShaderBytes=0 Or PeekQ(data+8)<>cqShaderBytes : ProcedureReturn -1 : EndIf
      shader\sType=#VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO : shader\flags=PeekL(data)
      shader\pCode=@cqShaderWords[0] : shader\codeSize=cqShaderBytes : cqShaderBytes=0
      rc=vkCreateShaderModule(token,@shader,0,@obj) : bytes=8
      PokeL(#CQ_REPORT+88,PeekL(#CQ_REPORT+88)+1)
      If rc<>#VK_SUCCESS
        PokeL(#CQ_REPORT+108,avkComputeLastOpcode) : PokeL(#CQ_REPORT+112,avkComputeLastPos)
      EndIf
    Case 32 : vkDestroyShaderModule(token,PeekI(data),0)
    Case 33
      dsl\sType=#VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO : dsl\flags=PeekL(data)
      dsl\pBindings=@bindings[0]
      If n=5 Or n=6
        dsl\bindingCount=1
        bindings[0]\binding=PeekL(data+8) : bindings[0]\descriptorType=PeekL(data+16)
        bindings[0]\descriptorCount=PeekL(data+24) : bindings[0]\stageFlags=PeekL(data+32)
        If n=6
          If bindings[0]\descriptorType<>#VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER Or bindings[0]\descriptorCount<>1 : ProcedureReturn -1 : EndIf
          bindings[0]\pImmutableSamplers=data+40
        EndIf
      Else
        dsl\bindingCount=PeekL(data+8)
        For i=0 To dsl\bindingCount-1
          Define fields.i=data+16+i*40
          bindings[i]\binding=PeekL(fields) : bindings[i]\descriptorType=PeekL(fields+8)
          bindings[i]\descriptorCount=PeekL(fields+16) : bindings[i]\stageFlags=PeekL(fields+24)
          If PeekI(fields+32)
            If bindings[i]\descriptorCount<>1 : ProcedureReturn -1 : EndIf
            bindings[i]\pImmutableSamplers=fields+32
          EndIf
        Next
      EndIf
      rc=vkCreateDescriptorSetLayout(token,@dsl,0,@obj) : bytes=8
    Case 34 : vkDestroyDescriptorSetLayout(token,PeekI(data),0)
    Case 35
      layout\sType=#VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO : layout\flags=PeekL(data)
      If n=2 : layout\setLayoutCount=1 : layout\pSetLayouts=data+8 : EndIf
      If n=5
        If PeekI(data+8) : layout\setLayoutCount=1 : layout\pSetLayouts=data+8 : EndIf
        Protected range.VkPushConstantRange
        range\stageFlags=PeekL(data+16) : range\offset=PeekL(data+24) : range\size=PeekL(data+32)
        layout\pushConstantRangeCount=1 : layout\pPushConstantRanges=@range
      EndIf
      If n=10
        layout\setLayoutCount=PeekL(data+8)
        If layout\setLayoutCount<2 Or layout\setLayoutCount>#ANVIL_VK_MAX_BOUND_SETS : ProcedureReturn -1 : EndIf
        layout\pSetLayouts=data+16
        Protected pushRange.VkPushConstantRange
        layout\pushConstantRangeCount=PeekL(data+48)
        If layout\pushConstantRangeCount>1 : ProcedureReturn -1 : EndIf
        If layout\pushConstantRangeCount
          pushRange\stageFlags=PeekL(data+56) : pushRange\offset=PeekL(data+64) : pushRange\size=PeekL(data+72)
          layout\pPushConstantRanges=@pushRange
        EndIf
      EndIf
      rc=vkCreatePipelineLayout(token,@layout,0,@obj) : bytes=8
    Case 36 : vkDestroyPipelineLayout(token,PeekI(data),0)
    Case 37
      pipe\sType=#VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO : pipe\flags=PeekL(data+8)
      pipe\stage\sType=#VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO : pipe\stage\flags=PeekL(data+16)
      pipe\stage\stage=PeekL(data+24) : pipe\stage\module=PeekI(data+32) : pipe\stage\pName="main"
      pipe\layout=PeekI(data+40) : pipe\basePipelineHandle=PeekI(data+48) : pipe\basePipelineIndex=PeekL(data+56)
      rc=vkCreateComputePipelines(token,PeekI(data),1,@pipe,0,@obj) : bytes=8
      PokeL(#CQ_REPORT+92,PeekL(#CQ_REPORT+92)+1)
    Case 38 : vkDestroyPipeline(token,PeekI(data),0)
    Case 39
      pool\sType=#VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO : pool\flags=PeekL(data) : pool\maxSets=PeekL(data+8)
      pool\poolSizeCount=(n-2)/2 : pool\pPoolSizes=@poolSizes[0]
      For i=0 To pool\poolSizeCount-1
        poolSizes[i]\type=PeekL(data+16+i*16) : poolSizes[i]\descriptorCount=PeekL(data+24+i*16)
      Next
      rc=vkCreateDescriptorPool(token,@pool,0,@obj) : bytes=8
    Case 40 : vkDestroyDescriptorPool(token,PeekI(data),0)
    Case 41
      ai\sType=#VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO : ai\descriptorPool=PeekI(data)
      ai\descriptorSetCount=1 : ai\pSetLayouts=data+8
      rc=vkAllocateDescriptorSets(token,@ai,@obj) : bytes=8
    Case 42 : rc=vkFreeDescriptorSets(token,PeekI(data),1,data+8)
    Case 43
      write\sType=#VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET : write\dstSet=PeekI(data)
      write\dstBinding=PeekL(data+8) : write\dstArrayElement=PeekL(data+16) : write\descriptorCount=1
      write\descriptorType=PeekL(data+24)
      If avkIsTexelDescriptor(write\descriptorType)
        write\pTexelBufferView=data+32
      ElseIf write\descriptorType=#VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER
        imageInfo\sampler=PeekI(data+32) : imageInfo\imageView=PeekI(data+40) : imageInfo\imageLayout=PeekL(data+48)
        write\pImageInfo=@imageInfo
      ElseIf write\descriptorType=#VK_DESCRIPTOR_TYPE_STORAGE_BUFFER Or write\descriptorType=#VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER
        write\pBufferInfo=@info
        info\buffer=PeekI(data+32) : info\offset=PeekQ(data+40) : info\range=PeekQ(data+48)
      Else
        ProcedureReturn -1
      EndIf
      vkUpdateDescriptorSets(token,1,@write,0,0)
    Case 93
      rc=vkResetDescriptorPool(token,PeekI(data),PeekL(data+8))
    Case 94
      copy\sType=#VK_STRUCTURE_TYPE_COPY_DESCRIPTOR_SET
      copy\srcSet=PeekI(data) : copy\srcBinding=PeekL(data+8) : copy\srcArrayElement=PeekL(data+16)
      copy\dstSet=PeekI(data+24) : copy\dstBinding=PeekL(data+32) : copy\dstArrayElement=PeekL(data+40)
      copy\descriptorCount=PeekL(data+48)
      vkUpdateDescriptorSets(token,0,0,1,@copy)
    Case 44
      cmdPool\sType=#VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO : cmdPool\flags=PeekL(data) : cmdPool\queueFamilyIndex=PeekL(data+8)
      rc=vkCreateCommandPool(token,@cmdPool,0,@obj) : bytes=8
    Case 45 : vkDestroyCommandPool(token,PeekI(data),0)
    Case 46
      cmdAlloc\sType=#VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO : cmdAlloc\commandPool=PeekI(data)
      cmdAlloc\level=PeekL(data+8) : cmdAlloc\commandBufferCount=1
      If n=3
        Define requested.i=PeekI(data+16)
        If requested<1 Or requested>(#CQ_REPLY_MAX-16)/8 : ProcedureReturn -1 : EndIf
        cmdAlloc\commandBufferCount=requested
      EndIf
      bytes=cmdAlloc\commandBufferCount*8
      rc=vkAllocateCommandBuffers(token,@cmdAlloc,out)
      If bytes=8 : obj=PeekI(out) : EndIf
    Case 47 : vkFreeCommandBuffers(token,PeekI(data),n-1,data+8)
    Case 48
      begin\sType=#VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO : begin\flags=PeekL(data)
      If n=7
        Define inherit.VkCommandBufferInheritanceInfo
        inherit\sType=#VK_STRUCTURE_TYPE_COMMAND_BUFFER_INHERITANCE_INFO
        inherit\renderPass=PeekI(data+8) : inherit\subpass=PeekL(data+16) : inherit\framebuffer=PeekI(data+24)
        inherit\occlusionQueryEnable=PeekL(data+32) : inherit\queryFlags=PeekL(data+40) : inherit\pipelineStatistics=PeekL(data+48)
        begin\pInheritanceInfo=@inherit
      EndIf
      rc=vkBeginCommandBuffer(token,@begin)
    Case 132
      Define queryInfo.VkQueryPoolCreateInfo
      queryInfo\sType=#VK_STRUCTURE_TYPE_QUERY_POOL_CREATE_INFO : queryInfo\flags=PeekL(data)
      queryInfo\queryType=PeekL(data+8) : queryInfo\queryCount=PeekL(data+16) : queryInfo\pipelineStatistics=PeekL(data+24)
      rc=vkCreateQueryPool(token,@queryInfo,0,@obj) : bytes=8
    Case 133 : vkDestroyQueryPool(token,PeekI(data),0)
    Case 134 : vkCmdResetQueryPool(token,PeekI(data),PeekL(data+8),PeekL(data+16))
    Case 135 : vkCmdWriteTimestamp(token,PeekL(data),PeekI(data+8),PeekL(data+16))
    Case 136
      Define queryCount.i=PeekI(data+16),queryFlags.i=PeekI(data+24) | #VK_QUERY_RESULT_WITH_AVAILABILITY_BIT
      Define rowBytes.i=2*avkQueryWidth(queryFlags)
      If queryCount<0 Or queryCount>(#CQ_REPLY_MAX-16)/rowBytes : ProcedureReturn -1 : EndIf
      bytes=rowBytes*queryCount
      For i=0 To bytes-1 Step 8 : PokeI(out+i,0) : Next
      rc=vkGetQueryPoolResults(token,PeekI(data),PeekL(data+8),queryCount,bytes,out,rowBytes,queryFlags)
      If bytes=8 : obj=PeekI(out) : EndIf
    Case 138 : vkCmdBeginQuery(token,PeekI(data),PeekL(data+8),PeekL(data+16))
    Case 139 : vkCmdEndQuery(token,PeekI(data),PeekL(data+8))
    Case 137 : vkCmdCopyQueryPoolResults(token,PeekI(data),PeekL(data+8),PeekL(data+16),PeekI(data+24),PeekI(data+32),PeekI(data+40),PeekL(data+48))
    Case 131 : vkCmdExecuteCommands(token,n,data)
    Case 49 : rc=vkEndCommandBuffer(token)
    Case 50 : vkCmdBindPipeline(token,PeekL(data),PeekI(data+8))
    Case 51
      If n=4
        vkCmdBindDescriptorSets(token,PeekL(data),PeekI(data+8),PeekL(data+16),1,data+24,0,0)
      Else
        If PeekI(data+24)<>n-4 : ProcedureReturn -1 : EndIf
        vkCmdBindDescriptorSets(token,PeekL(data),PeekI(data+8),PeekL(data+16),n-4,data+32,0,0)
      EndIf
    Case 52
      vkCmdDispatchIndirect(token,PeekI(data),PeekQ(data+8))
      PokeL(#CQ_REPORT+96,PeekL(#CQ_REPORT+96)+1)
    Case 53
      barrier\sType=#VK_STRUCTURE_TYPE_BUFFER_MEMORY_BARRIER : barrier\srcAccessMask=PeekL(data+24)
      barrier\dstAccessMask=PeekL(data+32) : barrier\srcQueueFamilyIndex=PeekL(data+40) : barrier\dstQueueFamilyIndex=PeekL(data+48)
      barrier\buffer=PeekI(data+56) : barrier\offset=PeekQ(data+64) : barrier\size=PeekQ(data+72)
      vkCmdPipelineBarrier(token,PeekL(data),PeekL(data+8),PeekL(data+16),0,0,1,@barrier,0,0)
    Case 54
      fence\sType=#VK_STRUCTURE_TYPE_FENCE_CREATE_INFO : fence\flags=PeekL(data)
      rc=vkCreateFence(token,@fence,0,@obj) : bytes=8
    Case 55 : vkDestroyFence(token,PeekI(data),0)
    Case 56
      submit\sType=#VK_STRUCTURE_TYPE_SUBMIT_INFO : submit\commandBufferCount=1 : submit\pCommandBuffers=data
      done=V3dCsdDoneAfter()
      If n=3
        If PeekI(data)<>0 Or (PeekI(data+16)<>0 And PeekI(data+16)<>1) : ProcedureReturn -1 : EndIf
        submit\commandBufferCount=0 : submit\pCommandBuffers=0
        rc=vkQueueSubmit(token,PeekI(data+16),@submit,PeekI(data+8))
      Else
        rc=vkQueueSubmit(token,1,@submit,PeekI(data+8))
      EndIf
      PokeL(#CQ_REPORT+100,PeekL(#CQ_REPORT+100)+1)
      PokeL(#CQ_REPORT+104,PeekL(#CQ_REPORT+104)+((V3dCsdDoneAfter()-done) & $FF))
    Case 57
      fences[0]=PeekI(data)
      For i=1 To n-3 : fences[i]=PeekI(data+(i+2)*8) : Next
      rc=vkWaitForFences(token,n-2,@fences[0],PeekL(data+8),PeekQ(data+16))
    Case 126 : rc=vkResetCommandBuffer(token,PeekL(data))
    Case 127 : rc=vkResetCommandPool(token,PeekI(data),PeekL(data+8))
    Case 128
      semInfo\sType=#VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO : semInfo\flags=PeekL(data)
      rc=vkCreateSemaphore(token,@semInfo,0,@obj) : bytes=8
    Case 129 : vkDestroySemaphore(token,PeekI(data),0)
    Case 125,130
      Define fieldB.i=PeekL(req+16) & $FFFFFFFF, fieldD.i=PeekL(req+24) & $FFFFFFFF
      Define commands.i, waits.i, signals.i, groups.i, g.i, pos.i, packed.i, allCommands.i, allSemaphores.i, stagePos.i
      Define Dim stages.l[#ANVIL_VK_MAX_SEMAPHORE_OPS]
      Define Dim infos.VkSubmitInfo[#ANVIL_VK_MAX_COMMAND_BUFFERS]
      part=PeekL(req+20) & $FFFFFFFF
      If op=130
        groups=fieldD : total=fieldB
        If groups<2 Or groups>#ANVIL_VK_MAX_COMMAND_BUFFERS Or total<groups Or total>groups+#ANVIL_VK_MAX_COMMAND_BUFFERS+2*#ANVIL_VK_MAX_SEMAPHORE_OPS : ProcedureReturn -1 : EndIf
      Else
        groups=1 : commands=fieldB : waits=fieldD & 255 : signals=fieldD>>8
        If commands>#ANVIL_VK_MAX_COMMAND_BUFFERS Or waits+signals>#ANVIL_VK_MAX_SEMAPHORE_OPS : ProcedureReturn -1 : EndIf
        total=commands+2*waits+signals
      EndIf
      If part<1 Or part>27 Or n+part>total : ProcedureReturn -1 : EndIf
      If n=0
        cqBatchOffset=0 : cqBatchCount=total : cqBatchQueue=token : cqBatchFence=PeekI(data)
        cqBatchOp=op : cqBatchCommands=fieldB : cqBatchSynchronization=fieldD
      EndIf
      If n<>cqBatchOffset Or op<>cqBatchOp Or total<>cqBatchCount Or fieldB<>cqBatchCommands Or fieldD<>cqBatchSynchronization Or token<>cqBatchQueue Or PeekI(data)<>cqBatchFence : ProcedureReturn -1 : EndIf
      For i=0 To part-1 : cqBatchOperands[n+i]=PeekI(data+8+i*8) : Next
      cqBatchOffset=n+part
      If cqBatchOffset=total
        cqBatchCount=0 : cqBatchOffset=0
        For g=0 To groups-1
          If op=130
            If pos>=total : ProcedureReturn -1 : EndIf
            packed=cqBatchOperands[pos] : pos=pos+1
            If packed & (~$FFFFFF) : ProcedureReturn -1 : EndIf
            commands=packed & 255 : waits=(packed>>8) & 255 : signals=packed>>16
          EndIf
          allCommands=allCommands+commands : allSemaphores=allSemaphores+waits+signals
          If allCommands>#ANVIL_VK_MAX_COMMAND_BUFFERS Or allSemaphores>#ANVIL_VK_MAX_SEMAPHORE_OPS Or pos+commands+2*waits+signals>total : ProcedureReturn -1 : EndIf
          infos[g]\sType=#VK_STRUCTURE_TYPE_SUBMIT_INFO : infos[g]\commandBufferCount=commands
          If commands : infos[g]\pCommandBuffers=@cqBatchOperands[pos] : pos=pos+commands : EndIf
          If waits
            infos[g]\waitSemaphoreCount=waits : infos[g]\pWaitSemaphores=@cqBatchOperands[pos] : pos=pos+waits
            infos[g]\pWaitDstStageMask=@stages[stagePos]
            For i=0 To waits-1
              If cqBatchOperands[pos] & (~$FFFFFFFF) : ProcedureReturn -1 : EndIf
              stages[stagePos]=cqBatchOperands[pos] : stagePos=stagePos+1 : pos=pos+1
            Next
          EndIf
          If signals
            infos[g]\signalSemaphoreCount=signals : infos[g]\pSignalSemaphores=@cqBatchOperands[pos] : pos=pos+signals
          EndIf
        Next
        If pos<>total : ProcedureReturn -1 : EndIf
        done=V3dCsdDoneAfter()
        rc=vkQueueSubmit(token,groups,@infos[0],cqBatchFence)
        PokeL(#CQ_REPORT+100,PeekL(#CQ_REPORT+100)+1)
        PokeL(#CQ_REPORT+104,PeekL(#CQ_REPORT+104)+((V3dCsdDoneAfter()-done) & $FF))
      EndIf
    Case 114 : rc=vkGetFenceStatus(token,PeekI(data))
    Case 115 : rc=vkQueueWaitIdle(token)
    Case 116 : rc=vkDeviceWaitIdle(token)
    Case 117
      eventInfo\sType=#VK_STRUCTURE_TYPE_EVENT_CREATE_INFO : eventInfo\flags=PeekL(data)
      rc=vkCreateEvent(token,@eventInfo,0,@obj) : bytes=8
    Case 118 : vkDestroyEvent(token,PeekI(data),0)
    Case 119 : rc=vkGetEventStatus(token,PeekI(data))
    Case 120 : rc=vkSetEvent(token,PeekI(data))
    Case 121 : rc=vkResetEvent(token,PeekI(data))
    Case 122 : vkCmdSetEvent(token,PeekI(data),PeekL(data+8))
    Case 123 : vkCmdResetEvent(token,PeekI(data),PeekL(data+8))
    Case 124
      Define counts.i=PeekL(req+24) & $FFFFFFFF
      Define nm.i=counts & 255, nb.i=(counts>>8) & 255, ni.i=(counts>>16) & 255
      Define memories.i=data+n*8,buffers.i=memories+nm*SizeOf(VkMemoryBarrier),images.i=buffers+nb*SizeOf(VkBufferMemoryBarrier)
      If n<1 Or n>28 Or (counts>>24) Or images+ni*SizeOf(VkImageMemoryBarrier)>req+#CQ_REQUEST_BYTES : ProcedureReturn -1 : EndIf
      vkCmdWaitEvents(token,n,data,PeekL(req+16),PeekL(req+20),nm,memories,nb,buffers,ni,images)
    Case 58 : vkCmdDispatch(token,PeekL(data),PeekL(data+8),PeekL(data+16))
    Default : ProcedureReturn -1
  EndSelect
  If bytes=8 : PokeI(out,obj) : EndIf
  PokeL(reply+8,rc) : PokeL(reply+12,0)
  ProcedureReturn 16+bytes
EndProcedure
