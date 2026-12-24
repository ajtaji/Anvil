; Compute: whole shader modules are kept, a program is made when a pipeline is
; created, and a dispatch runs in order with whatever else the command buffer
; holds. The compiler is in Shader/; the backend launches what it produced.
; SPDX-License-Identifier: MIT

; ----------------------------------------------------------------------
;  HOST STORAGE for shader words and uniform recipes, in one piece of memory
;  the backend gives. Freeing closes the gap, so a block has a number and its
;  address holds only until the next free.
; ----------------------------------------------------------------------
#ANVIL_VK_MAX_HOST_BLOCKS = 256
Global Dim avkHostAt.i[#ANVIL_VK_MAX_HOST_BLOCKS + 1]
Global Dim avkHostBytes.i[#ANVIL_VK_MAX_HOST_BLOCKS + 1]
Global avkHostBase.i, avkHostSize.i, avkHostUsed.i

Procedure.i avkHostAlloc(bytes.i)
  Define b.i = 1
  If avkHostBase = 0 : avkHostBase = avkBackendHostStorage(@avkHostSize) : EndIf
  bytes = (bytes + 7) & ~7
  If bytes < 8 Or avkHostBase = 0 Or bytes > avkHostSize - avkHostUsed : ProcedureReturn 0 : EndIf
  While b <= #ANVIL_VK_MAX_HOST_BLOCKS And avkHostBytes[b] <> 0 : b = b + 1 : Wend
  If b > #ANVIL_VK_MAX_HOST_BLOCKS : ProcedureReturn 0 : EndIf
  avkHostAt[b] = avkHostUsed : avkHostBytes[b] = bytes : avkHostUsed = avkHostUsed + bytes
  ProcedureReturn b
EndProcedure
Procedure avkHostFree(b.i)
  Define at.i, bytes.i, k.i
  If b < 1 Or b > #ANVIL_VK_MAX_HOST_BLOCKS Or avkHostBytes[b] = 0 : ProcedureReturn : EndIf
  at = avkHostBase + avkHostAt[b] : bytes = avkHostBytes[b]
  avkHostUsed = avkHostUsed - bytes : avkHostBytes[b] = 0
  For k = at To avkHostBase + avkHostUsed - 8 Step 8 : PokeQ(k, PeekQ(k + bytes)) : Next
  For k = 1 To #ANVIL_VK_MAX_HOST_BLOCKS
    If avkHostBytes[k] And avkHostAt[k] > avkHostAt[b] : avkHostAt[k] = avkHostAt[k] - bytes : EndIf
  Next
EndProcedure
Procedure.i avkHostAddress(b.i)
  ProcedureReturn avkHostBase + avkHostAt[b]
EndProcedure

; A bit for every execution model the module has an entry point for, -1 when the
; words are not a SPIR-V module.
Procedure.i avkSpirvModels(*code, bytes.i)
  Define at.i, words.i, word.i, models.i
  If *code = 0 Or bytes < 20 Or (bytes & 3) <> 0 Or PeekL(*code) <> $07230203 : ProcedureReturn -1 : EndIf
  words = bytes / 4 : at = 5
  While at < words
    word = PeekL(*code + at * 4) & $FFFFFFFF
    If (word >> 16) = 0 Or at + (word >> 16) > words : ProcedureReturn -1 : EndIf
    If (word & $FFFF) = 54 : Break : EndIf                       ; the first function
    If (word & $FFFF) = 15 And (word >> 16) > 2
      If (PeekL(*code + at * 4 + 4) & $FFFFFFFF) < 32 : models = models | (1 << PeekL(*code + at * 4 + 4)) : EndIf
    EndIf
    at = at + (word >> 16)
  Wend
  ProcedureReturn models
EndProcedure

; ----------------------------------------------------------------------
;  A pipeline's program. The recipe says word by word what a launch hands the
;  program; the resources say which descriptors that takes.
; ----------------------------------------------------------------------
Structure AnvilVkComputeProgram Align #PB_Structure_AlignC
  store.i                              ; host block: the recipe, then the resources
  words.i
  resources.i
  codeBytes.i
  invocations.i
  groupsTogether.i                     ; workgroups the hardware packs together
  slots.i                              ; copies of workgroup memory it needs
  sharedBytes.i
  threadBytes.i                        ; memory for values without a register, all threads
  sets.i                               ; a bit per set it reads
EndStructure
Structure AnvilVkProgramResource Align #PB_Structure_AlignC
  set.l : binding.l : count.l : spare.l
EndStructure
Global Dim avkPipeProgram.AnvilVkComputeProgram[#ANVIL_VK_MAX_PIPELINES + 1]

Procedure avkProgramRelease(p.i)
  avkHostFree(avkPipeProgram[p]\store) : avkPipeProgram[p]\store = 0
EndProcedure

; Is the binding what the shader declares it to be?
Procedure.i avkProgramBinding(lay.i, *r.VscRes)
  Define token.i, count.i, *b.AvkSchemaBinding
  If *r\set < 0 Or *r\set >= avkLaySetCount[lay] : ProcedureReturn 0 : EndIf
  token = avkLaySchema[lay * #ANVIL_VK_MAX_BOUND_SETS + *r\set]
  If *r\kind = #VSC_RES_UNIFORM
    count = avkSchemaHas(token, *r\binding, #VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, #VK_SHADER_STAGE_COMPUTE_BIT) | avkSchemaHas(token, *r\binding, #VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER_DYNAMIC, #VK_SHADER_STAGE_COMPUTE_BIT)
  ElseIf *r\kind = #VSC_RES_STORAGE
    count = avkSchemaHas(token, *r\binding, #VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, #VK_SHADER_STAGE_COMPUTE_BIT) | avkSchemaHas(token, *r\binding, #VK_DESCRIPTOR_TYPE_STORAGE_BUFFER_DYNAMIC, #VK_SHADER_STAGE_COMPUTE_BIT)
  EndIf
  If count = 0 : ProcedureReturn 0 : EndIf
  *b = avkSchemaFind(avkSchemaSlot(token), *r\binding)
  ProcedureReturn Bool(*r\count <= *b\count)
EndProcedure

; Keep what the compiler made for pipeline p. The recipe is checked against the
; layout here, so a launch has nothing left to refuse but the descriptors.
Procedure.i avkProgramKeep(p.i, lay.i, *job.AnvilVkBackendProgram)
  Define k.i, at.i, words.i = *job\recipeWords, resources.i = *job\resourceCount, pushBytes.i
  Define *u.VscUniform, *r.VscRes, *to.AnvilVkProgramResource, *prog.AnvilVkComputeProgram = @avkPipeProgram[p]
  pushBytes = avkLayPushBytesOf(lay, #VK_SHADER_STAGE_COMPUTE_BIT)
  *prog\sets = 0
  For k = 0 To words - 1
    *u = *job\recipe + k * SizeOf(VscUniform)
    Select *u\kind
      Case #VSC_U_PUSH, #VSC_U_PUSHADDR
        If pushBytes = 0 Or (*u\kind = #VSC_U_PUSH And *u\p + 4 > pushBytes)
          ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "The compute shader reads push constants outside the ranges the pipeline layout has for its stage.")
        EndIf
      Case #VSC_U_BUFADDR, #VSC_U_BUFAT, #VSC_U_BUFEND, #VSC_U_BUFSIZE, #VSC_U_BUFOUT
        *r = *job\resources + (*u\p & $FFFF) * SizeOf(VscRes)
        If avkProgramBinding(lay, *r) = 0
          ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "The compute shader reads a buffer the pipeline layout does not have at that set and binding, or not for the compute stage.")
        EndIf
        *prog\sets = *prog\sets | (1 << *r\set)
      Case #VSC_U_CONST, #VSC_U_SHARED, #VSC_U_NUMGROUPS, #VSC_U_BASEGROUP, #VSC_U_SCRATCH
      Default
        ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "The compute shader reads an image or a sampler, which this driver's compute stage does not have yet.")
    EndSelect
  Next
  *prog\store = avkHostAlloc(words * SizeOf(VscUniform) + resources * SizeOf(AnvilVkProgramResource) + 8)
  If *prog\store = 0 : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
  at = avkHostAddress(*prog\store)
  avkCopyRecordedData(at, *job\recipe, words * SizeOf(VscUniform))
  For k = 0 To resources - 1
    *r = *job\resources + k * SizeOf(VscRes) : *to = at + words * SizeOf(VscUniform) + k * SizeOf(AnvilVkProgramResource)
    *to\set = *r\set : *to\binding = *r\binding : *to\count = *r\count
  Next
  *prog\words = words : *prog\resources = resources : *prog\codeBytes = *job\programBytes
  *prog\invocations = *job\invocations : *prog\groupsTogether = *job\groupsTogether : *prog\slots = *job\slots
  *prog\sharedBytes = *job\sharedBytes : *prog\threadBytes = *job\threadBytes
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i AnvilVkComputePipelineCreate(device.i, *ci.VkComputePipelineCreateInfo, *out)
  Define d.i, lay.i, sh.i, s.i, mem.i, rc.i, *st.VkPipelineShaderStageCreateInfo, *spec.VkSpecializationInfo, job.AnvilVkBackendProgram
  If *out = 0 Or *ci = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*out, #VK_NULL_HANDLE)
  d = avkDevSlot(device)
  If d = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If (*ci\sType & $FFFFFFFF) <> #VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateComputePipelines needs VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO.")
  EndIf
  ; Optimization and derivative flags are hints: any answer to them is correct.
  If *ci\pNext <> 0 Or (*ci\flags & $FFFFFFFF & ~7) <> 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateComputePipelines was given an extension structure or a flag core Vulkan 1.0 does not have.")
  EndIf
  *st = @*ci\stage
  If (*st\sType & $FFFFFFFF) <> #VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO Or (*st\stage & $FFFFFFFF) <> #VK_SHADER_STAGE_COMPUTE_BIT
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateComputePipelines requires one compute shader stage with the correct sType.")
  EndIf
  If *st\pNext <> 0 Or (*st\flags & $FFFFFFFF) <> 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateComputePipelines was given a shader stage with an extension structure or flags.")
  EndIf
  If *st\pName = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateComputePipelines requires the entry point's name.") : EndIf
  sh = avkShSlot(*st\module)
  If sh = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkShDev[sh] <> d : ProcedureReturn #ANVIL_VK_ERR_OWNER : EndIf
  If avkShStage[sh] <> #SpvExecutionModelGLCompute
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateComputePipelines was given a module without a compute shader.")
  EndIf
  lay = avkLaySlot(*ci\layout)
  If lay = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkLayDev[lay] <> d : ProcedureReturn #ANVIL_VK_ERR_OWNER : EndIf
  s = 1
  While s <= #ANVIL_VK_MAX_PIPELINES And avkPipeLive[s] <> 0 : s = s + 1 : Wend
  If s > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  job\stage = #SpvExecutionModelGLCompute
  job\code = avkHostAddress(avkShCode[sh]) : job\codeBytes = avkShWords[sh] * 4 : job\entry = *st\pName
  *spec = *st\pSpecializationInfo
  If *spec
    job\specMap = *spec\pMapEntries : job\specCount = avkU32(@*spec\mapEntryCount) : job\specData = *spec\pData : job\specBytes = *spec\dataSize
    If job\specCount And (job\specMap = 0 Or job\specData = 0) : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  EndIf
  rc = avkBackendProgramCompile(@job)
  If rc <> #VK_SUCCESS
    If job\error = 0 : job\error = "The compute shader could not be compiled." : EndIf
    ProcedureReturn avkFault(rc, job\error)
  EndIf
  rc = avkHeapBind()
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  mem = avkInternalAlloc(job\programBytes)
  If mem = 0 : ProcedureReturn #VK_ERROR_OUT_OF_DEVICE_MEMORY : EndIf
  rc = avkProgramKeep(s, lay, @job)
  If rc <> #VK_SUCCESS : avkInternalFree(mem) : ProcedureReturn rc : EndIf
  avkPipeCodeMem[s] = mem : avkPipeCodeBase[s] = avkInternalBase(mem) : avkPipeCodeBytes[s] = job\programBytes
  avkCopyRecordedData(avkPipeCodeBase[s], job\program, job\programBytes)
  avkBackendProgramReady(avkPipeCodeBase[s], job\programBytes)
  avkPipeDev[s] = d : avkPipeKind[s] = 1
  avkPipeTakeLayout(s, lay)
  avkPipeGen[s] = avkNextGen(avkPipeGen[s])
  avkPipeLive[s] = 1
  PokeI(*out, avkToken(#ANVIL_VK_TYPE_PIPELINE, s, avkPipeGen[s]))
  ProcedureReturn #VK_SUCCESS
EndProcedure

; ----------------------------------------------------------------------
;  RECORDING. A dispatch keeps the pipeline, the sets, their dynamic offsets
;  and the push constants as they were.
; ----------------------------------------------------------------------
Procedure avkRecordDispatch(commandBuffer.i, groupsX.i, groupsY.i, groupsZ.i, indirectBuffer.i, indirectOffset.i)
  Define c.i = avkCmdSlot(commandBuffer), p.i, d.i, op.i, n.i, k.i, bound.i, sets.i, *rec.AnvilVkRecordedCompute
  If c = 0 : avkFault(#ANVIL_VK_ERR_HANDLE, "vkCmdDispatch requires a live command buffer.") : ProcedureReturn : EndIf
  If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING Or avkCbRpActive[c] <> 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdDispatch requires a recording command buffer outside a render pass.") : ProcedureReturn
  EndIf
  p = avkPipeSlot(avkCbComputePipe[c]) : d = avkPoolDev[avkCmdPool[c]]
  If p = 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdDispatch needs a bound, live compute pipeline.") : ProcedureReturn
  EndIf
  sets = avkPipeProgram[p]\sets
  For n = 0 To #ANVIL_VK_MAX_BOUND_SETS - 1
    If (sets & (1 << n)) And avkSetForPipe(c, 1, p, n) = 0
      avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdDispatch found no descriptor set compatible with the pipeline at a set number its shader reads.") : ProcedureReturn
    EndIf
  Next
  If indirectBuffer
    If (indirectOffset & 3) <> 0 Or avkTransferBufferResolve(indirectBuffer, d, #VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT, indirectOffset, SizeOf(VkDispatchIndirectCommand), 0) = 0
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdDispatchIndirect requires an aligned, bound 12-byte range in an indirect buffer owned by the device.") : ProcedureReturn
    EndIf
  Else
    If groupsX = 0 Or groupsY = 0 Or groupsZ = 0 : ProcedureReturn : EndIf
    If groupsX < 0 Or groupsX > #ANVIL_VK_MAX_WORKGROUPS Or groupsY < 0 Or groupsY > #ANVIL_VK_MAX_WORKGROUPS Or groupsZ < 0 Or groupsZ > #ANVIL_VK_MAX_WORKGROUPS
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdDispatch was given more workgroups than maxComputeWorkGroupCount.") : ProcedureReturn
    EndIf
  EndIf
  op = avkOpAppend(c, #ANVIL_VK_OP_DISPATCH)
  If op = 0 : avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "The command operation pool is full.") : ProcedureReturn : EndIf
  *rec = @avkDispatch[op]
  *rec\pipeline = avkCbComputePipe[c] : *rec\indirect = indirectBuffer : *rec\indirectOffset = indirectOffset
  *rec\groups[0] = groupsX : *rec\groups[1] = groupsY : *rec\groups[2] = groupsZ
  For n = 0 To #ANVIL_VK_MAX_BOUND_SETS - 1
    *rec\sets[n] = 0
    If sets & (1 << n)
      bound = avkBoundSetSlot(c, 1, n) : *rec\sets[n] = avkCbDescSet[bound]
      For k = 0 To #ANVIL_VK_MAX_DYNAMIC - 1 : *rec\dynamic[n * #ANVIL_VK_MAX_DYNAMIC + k] = avkCbDescDynamic[bound * #ANVIL_VK_MAX_DYNAMIC + k] : Next
    EndIf
  Next
  For k = 0 To #ANVIL_VK_PUSH_WORDS - 1 : *rec\push[k] = avkCbPushWord[c * #ANVIL_VK_PUSH_WORDS + k] : Next
EndProcedure

; ----------------------------------------------------------------------
;  SUBMISSION AND LAUNCH
; ----------------------------------------------------------------------
; Memory of one launch: the uniform words, the push constants for computed
; indices, a page of zeros and one for lost writes, then workgroup and register
; memory.
#ANVIL_VK_DISPATCH_PAGE = 256

Procedure.i avkDispatchBytes(*prog.AnvilVkComputeProgram)
  ProcedureReturn ((*prog\words * 4 + 255) & ~255) + 3 * #ANVIL_VK_DISPATCH_PAGE + ((*prog\sharedBytes * *prog\slots + 255) & ~255) + *prog\threadBytes
EndProcedure

; Everything a recorded dispatch names must still be there. Answers how much
; memory its launch takes.
Procedure.i avkDispatchCheck(d.i, op.i, *bytes)
  Define *rec.AnvilVkRecordedCompute = @avkDispatch[op], *prog.AnvilVkComputeProgram, *r.AnvilVkProgramResource
  Define p.i = avkPipeSlot(*rec\pipeline), n.i, k.i, e.i, idx.i
  If p = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "A recorded dispatch names a compute pipeline that is no longer live.") : EndIf
  If avkPipeDev[p] <> d Or avkPipeKind[p] <> 1 : ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "A recorded dispatch names a pipeline this device cannot run.") : EndIf
  *prog = @avkPipeProgram[p]
  For n = 0 To #ANVIL_VK_MAX_BOUND_SETS - 1
    If (*prog\sets & (1 << n)) = 0 : Continue : EndIf
    If avkSetSchema(*rec\sets[n]) <> avkPipeSchema[p * #ANVIL_VK_MAX_BOUND_SETS + n] Or AnvilVkDescriptorSetDeviceSlot(*rec\sets[n]) <> d
      ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "A recorded dispatch names a descriptor set that is no longer live.")
    EndIf
  Next
  For k = 0 To *prog\resources - 1
    *r = avkHostAddress(*prog\store) + *prog\words * SizeOf(VscUniform) + k * SizeOf(AnvilVkProgramResource)
    If *r\set < 0 Or *r\set >= #ANVIL_VK_MAX_BOUND_SETS : Continue : EndIf
    If (*prog\sets & (1 << *r\set)) = 0 : Continue : EndIf
    For e = 0 To *r\count - 1
      idx = avkDescAt(*rec\sets[*r\set], *r\binding, e)
      If idx = 0 : Break : EndIf                         ; declared, but not used by this entry point
      If avkDescBufferLive(avkDescBuf[idx]) = 0
        ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "A dispatch reads a descriptor whose buffer was never written to it, or is gone.")
      EndIf
    Next
  Next
  If *rec\indirect And avkTransferBufferResolve(*rec\indirect, d, #VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT, *rec\indirectOffset, SizeOf(VkDispatchIndirectCommand), 0) = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "The recorded indirect dispatch buffer or range is no longer live.")
  EndIf
  PokeI(*bytes, avkDispatchBytes(*prog))
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure avkComputeFlightRefs(c.i, delta.i)
  Define op.i = avkCbOpHead[c], p.i, n.i, *rec.AnvilVkRecordedCompute
  While op
    If avkOpKind[op] = #ANVIL_VK_OP_DISPATCH
      *rec = @avkDispatch[op] : p = avkPipeSlot(*rec\pipeline)
      If p : avkPipeInFlight[p] = avkPipeInFlight[p] + delta : EndIf
      For n = 0 To #ANVIL_VK_MAX_BOUND_SETS - 1
        If *rec\sets[n] : avkBatchDescriptorRefs(*rec\sets[n], delta) : EndIf
      Next
      avkBatchBufferRefs(*rec\indirect, delta)
    EndIf
    op = avkOpNext[op]
  Wend
EndProcedure

; The buffer a recipe word is about. One buffer usually has several words in a
; row, so the last answer is kept.
Global avkRunWhich.i, avkRunBase.i, avkRunBytes.i, avkRunRanges.i
Global Dim avkRunRange.i[128]
Procedure avkRunBuffer(*rec.AnvilVkRecordedCompute, resources.i, which.i)
  Define *r.AnvilVkProgramResource = resources + (which & $FFFF) * SizeOf(AnvilVkProgramResource), k.i
  avkRunWhich = which : avkRunBase = 0 : avkRunBytes = 0
  If avkDescBufferSpan(*rec\sets[*r\set], *r\binding, which >> 16, @*rec\dynamic[*r\set * #ANVIL_VK_MAX_DYNAMIC], @avkRunBase, @avkRunBytes) = 0 : ProcedureReturn : EndIf
  For k = 0 To avkRunRanges - 1
    If avkRunRange[k * 2] = avkRunBase And avkRunRange[k * 2 + 1] = avkRunBytes : ProcedureReturn : EndIf
  Next
  If avkRunRanges < 64
    avkRunRange[avkRunRanges * 2] = avkRunBase : avkRunRange[avkRunRanges * 2 + 1] = avkRunBytes : avkRunRanges = avkRunRanges + 1
  Else
    avkRunRange[0] = avkHeapBase : avkRunRange[1] = avkHeapBytes        ; many buffers: all of the heap
  EndIf
EndProcedure

Procedure.i avkFlightDispatch(d.i, op.i)
  Define *rec.AnvilVkRecordedCompute = @avkDispatch[op], *prog.AnvilVkComputeProgram, *u.VscUniform, job.AnvilVkBackendDispatch
  Define p.i = avkPipeSlot(*rec\pipeline), at.i, push.i, zero.i, lost.i, groupMemory.i, threads.i, recipe.i, resources.i, k.i, v.i, n.i, args.i
  Define Dim groups.i[3]
  *prog = @avkPipeProgram[p]
  For k = 0 To 2 : groups[k] = *rec\groups[k] : Next
  If *rec\indirect
    ; What a command before this one wrote, so it is read only now.
    avkTransferBufferResolve(*rec\indirect, d, #VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT, *rec\indirectOffset, SizeOf(VkDispatchIndirectCommand), @args)
    For k = 0 To 2 : groups[k] = PeekL(args + k * 4) & $FFFFFFFF : Next
    If groups[0] = 0 Or groups[1] = 0 Or groups[2] = 0 : ProcedureReturn #ANVIL_VK_JOB_DONE : EndIf
    If groups[0] > #ANVIL_VK_MAX_WORKGROUPS Or groups[1] > #ANVIL_VK_MAX_WORKGROUPS Or groups[2] > #ANVIL_VK_MAX_WORKGROUPS
      avkFlightComplete(0)
      ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST, "An indirect dispatch asked for more workgroups than maxComputeWorkGroupCount.")
    EndIf
  EndIf
  at = avkInternalBase(avkFlightComputeScratch)
  push = at + ((*prog\words * 4 + 255) & ~255) : zero = push + #ANVIL_VK_DISPATCH_PAGE : lost = zero + #ANVIL_VK_DISPATCH_PAGE
  groupMemory = lost + #ANVIL_VK_DISPATCH_PAGE : threads = groupMemory + ((*prog\sharedBytes * *prog\slots + 255) & ~255)
  For k = 0 To #ANVIL_VK_PUSH_WORDS - 1 : PokeL(push + k * 4, *rec\push[k]) : Next
  For k = #ANVIL_VK_PUSH_WORDS * 4 To 3 * #ANVIL_VK_DISPATCH_PAGE - 8 Step 8 : PokeQ(push + k, 0) : Next
  recipe = avkHostAddress(*prog\store) : resources = recipe + *prog\words * SizeOf(VscUniform)
  avkRunWhich = -1 : avkRunRanges = 0
  For k = 0 To *prog\words - 1
    *u = recipe + k * SizeOf(VscUniform)
    If ((*u\kind >= #VSC_U_BUFADDR And *u\kind <= #VSC_U_BUFSIZE) Or *u\kind = #VSC_U_BUFOUT) And *u\p <> avkRunWhich : avkRunBuffer(*rec, resources, *u\p) : EndIf
    Select *u\kind
      Case #VSC_U_CONST : v = *u\p
      Case #VSC_U_PUSH : v = *rec\push[*u\p >> 2]
      Case #VSC_U_BUFADDR : v = avkRunBase
      Case #VSC_U_BUFAT
        v = avkRunBase + (*u\q & $FFFFFF)
        If (*u\q & $FFFFFF) >= (avkRunBytes & ~3) : v = zero : If *u\q & $80000000 : v = lost : EndIf : EndIf
      Case #VSC_U_BUFEND : v = avkRunBytes & ~3
      Case #VSC_U_BUFSIZE : v = avkRunBytes
      Case #VSC_U_BUFOUT : v = zero - avkRunBase : If *u\q : v = lost - avkRunBase : EndIf
      Case #VSC_U_SHARED : v = groupMemory
      Case #VSC_U_PUSHADDR : v = push
      Case #VSC_U_NUMGROUPS : v = groups[*u\p]
      Case #VSC_U_BASEGROUP : v = 0
      Case #VSC_U_SCRATCH : v = threads
    EndSelect
    PokeL(at + k * 4, v)
  Next
  job\codeBase = avkPipeCodeBase[p] : job\codeBytes = *prog\codeBytes
  job\uniformBase = at : job\uniformBytes = *prog\words * 4
  job\memoryBase = push : job\memoryBytes = threads + *prog\threadBytes - push
  job\groupsX = groups[0] : job\groupsY = groups[1] : job\groupsZ = groups[2]
  job\invocations = *prog\invocations : job\groupsTogether = *prog\groupsTogether : job\slots = *prog\slots
  job\ranges = @avkRunRange[0] : job\rangeCount = avkRunRanges : job\timeoutUs = 10000000
  If avkBackendSubmitDispatch(@job) <> #ANVIL_VK_JOB_DONE
    If job\mayHaveLaunched
      avkFlightBackendAttempted = 1 : avkBackendGpuLeaseQuarantine(#ANVIL_VK_GPU_LEASE_QUEUE) : avkFlightQuarantined = 1
      ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST, "A dispatch did not finish, or faulted. Its memory stays reserved because the graphics processor may still use it.")
    EndIf
    avkFlightComplete(0)
    ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST, "The backend refused a dispatch before its launch.")
  EndIf
  ProcedureReturn #ANVIL_VK_JOB_DONE
EndProcedure
