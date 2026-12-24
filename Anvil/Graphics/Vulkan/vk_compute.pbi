; Compute: whole shader modules are kept, a program is made when a pipeline is
; created, and a dispatch runs in order with whatever else the command buffer
; holds. The compiler is in Shader/; the backend launches what it produced.
; SPDX-License-Identifier: MIT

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
  records.i                            ; texture and sampler records it needs
  everyDraw.i                          ; it reads words that change with every draw
  four.i
EndStructure
Structure AnvilVkProgramResource Align #PB_Structure_AlignC
  set.l : binding.l : count.l : kind.l
EndStructure
Global Dim avkPipeProgram.AnvilVkComputeProgram[#ANVIL_VK_MAX_PIPELINES + 1]

Procedure avkProgramRelease(p.i)
  avkHostFree(avkPipeProgram[p]\store) : avkPipeProgram[p]\store = 0
EndProcedure

; May a descriptor of type stand behind a resource of kind?
Procedure.i avkKindTakes(kind.i, type.i)
  Select kind
    Case #VSC_RES_UNIFORM : ProcedureReturn Bool(type = #VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER Or type = #VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER_DYNAMIC Or type = #ANVIL_VK_INLINE_TYPE)
    Case #VSC_RES_STORAGE : ProcedureReturn Bool(type = #VK_DESCRIPTOR_TYPE_STORAGE_BUFFER Or type = #VK_DESCRIPTOR_TYPE_STORAGE_BUFFER_DYNAMIC)
    Case #VSC_RES_COMBINED : ProcedureReturn Bool(type = #VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER)
    Case #VSC_RES_IMAGE : ProcedureReturn Bool(type = #VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE Or type = #VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER)
    Case #VSC_RES_SAMPLER : ProcedureReturn Bool(type = #VK_DESCRIPTOR_TYPE_SAMPLER Or type = #VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER)
    Case #VSC_RES_STORAGEIMAGE : ProcedureReturn Bool(type = #VK_DESCRIPTOR_TYPE_STORAGE_IMAGE)
    Case #VSC_RES_UNIFORMTEXEL : ProcedureReturn Bool(type = #VK_DESCRIPTOR_TYPE_UNIFORM_TEXEL_BUFFER)
    Case #VSC_RES_STORAGETEXEL : ProcedureReturn Bool(type = #VK_DESCRIPTOR_TYPE_STORAGE_TEXEL_BUFFER)
    Case #VSC_RES_INPUTATTACHMENT : ProcedureReturn Bool(type = #VK_DESCRIPTOR_TYPE_INPUT_ATTACHMENT)
  EndSelect
  ProcedureReturn 0
EndProcedure
; Is the binding what the shader declares it to be?
Procedure.i avkProgramBinding(lay.i, *r.VscRes, stage.i)
  Define s.i, *b.AvkSchemaBinding
  If *r\set < 0 Or *r\set >= avkLaySetCount[lay] : ProcedureReturn 0 : EndIf
  s = avkSchemaSlot(avkLaySchema[lay * #ANVIL_VK_MAX_BOUND_SETS + *r\set])
  If s = 0 : ProcedureReturn 0 : EndIf
  *b = avkSchemaFind(s, *r\binding) : If *b = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn Bool((*b\stages & stage) <> 0 And *r\count <= *b\count And avkKindTakes(*r\kind, *b\type))
EndProcedure

Global avkPipeFromDevice.i                   ; the pipeline being made counts devices instead of views
; Keep what the compiler made in *prog. The recipe is checked against the
; layout here (none, -1, for the driver's own shaders), so a launch has nothing left to refuse but the descriptors.
Procedure.i avkProgramKeep(*prog.AnvilVkComputeProgram, lay.i, *job.AnvilVkBackendProgram, stage.i)
  Define k.i, j.i, at.i, words.i = *job\recipeWords, resources.i = *job\resourceCount, pushBytes.i
  Define *u.VscUniform, *v.VscUniform, *r.VscRes, *to.AnvilVkProgramResource
  pushBytes = #ANVIL_VK_PUSH_WORDS * 4 : If lay >= 0 : pushBytes = avkLayPushBytesOf(lay, stage) : EndIf
  *prog\sets = 0 : *prog\records = 0 : *prog\everyDraw = 0
  For k = 0 To words - 1
    *u = *job\recipe + k * SizeOf(VscUniform)
    Select *u\kind
      Case #VSC_U_PUSH, #VSC_U_PUSHADDR
        If pushBytes = 0 Or (*u\kind = #VSC_U_PUSH And *u\p + 4 > pushBytes)
          ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "A shader reads push constants outside the ranges the pipeline layout has for its stage.")
        EndIf
      Case #VSC_U_BUFADDR, #VSC_U_BUFAT, #VSC_U_BUFEND, #VSC_U_BUFSIZE, #VSC_U_BUFOUT, #VSC_U_TEX0, #VSC_U_TEX1, #VSC_U_TEXSIZE
        *r = *job\resources + (*u\p & $FFFF) * SizeOf(VscRes)
        If lay >= 0 And avkProgramBinding(lay, *r, stage) = 0
          ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "A shader reads a resource the pipeline layout does not have at that set and binding, or not of that type or for that stage.")
        EndIf
        *prog\sets = *prog\sets | (1 << *r\set)
        If *u\kind = #VSC_U_TEX0 Or *u\kind = #VSC_U_TEX1
          ; Lookups of one texture share its record: the number stands above q's flags.
          For j = 0 To k - 1
            *v = *job\recipe + j * SizeOf(VscUniform)
            If *v\kind = *u\kind And *v\p = *u\p And (*v\q & 16) = (*u\q & 16) : Break : EndIf
          Next
          If j < k : *u\q = (*u\q & 255) | (*v\q & ~255) : Else : *u\q = (*u\q & 255) | (*prog\records << 8) : *prog\records = *prog\records + 1 : EndIf
        EndIf
      Case #VSC_U_VIEW
        If *u\p > 5 : *prog\everyDraw = 1 : EndIf
        If avkPipeFromDevice And *u\p = 5 : *u\kind = #VSC_U_CONST : *u\p = 0 : EndIf      ; the one device's number
      Case #VSC_U_CONST, #VSC_U_SHARED, #VSC_U_NUMGROUPS, #VSC_U_BASEGROUP, #VSC_U_SCRATCH
      Default
        ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "A shader needs something at its start that this device does not hand out.")
    EndSelect
  Next
  *prog\store = avkHostAlloc(words * SizeOf(VscUniform) + resources * SizeOf(AnvilVkProgramResource) + 8)
  If *prog\store = 0 : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
  at = avkHostAddress(*prog\store)
  avkCopyRecordedData(at, *job\recipe, words * SizeOf(VscUniform))
  For k = 0 To resources - 1
    *r = *job\resources + k * SizeOf(VscRes) : *to = at + words * SizeOf(VscUniform) + k * SizeOf(AnvilVkProgramResource)
    *to\set = *r\set : *to\binding = *r\binding : *to\count = *r\count : *to\kind = *r\kind
  Next
  *prog\words = words : *prog\resources = resources : *prog\codeBytes = *job\programBytes
  *prog\invocations = *job\invocations : *prog\groupsTogether = *job\groupsTogether : *prog\slots = *job\slots
  *prog\sharedBytes = *job\sharedBytes : *prog\threadBytes = *job\threadBytes : *prog\four = *job\four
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
  ; Optimization and derivative flags are hints: any answer to them is correct. Any
  ; pipeline can start at another workgroup than the first.
  If (*ci\pNext <> 0 And avkGeneralGraphics() = 0) Or (*ci\flags & $FFFFFFFF & ~(15 | #VK_PIPELINE_CREATE_DISPATCH_BASE | #VK_PIPELINE_CREATE_FAIL_ON_PIPELINE_COMPILE_REQUIRED_BIT | #VK_PIPELINE_CREATE_EARLY_RETURN_ON_FAILURE_BIT)) <> 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateComputePipelines was given a flag core Vulkan does not have.")
  EndIf
  *st = @*ci\stage
  If (*st\sType & $FFFFFFFF) <> #VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO Or (*st\stage & $FFFFFFFF) <> #VK_SHADER_STAGE_COMPUTE_BIT
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateComputePipelines requires one compute shader stage with the correct sType.")
  EndIf
  If (*st\pNext <> 0 Or (*st\flags & $FFFFFFFF) <> 0) And avkGeneralGraphics() = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateComputePipelines was given a shader stage with an extension structure or flags.")
  EndIf
  If *st\pName = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateComputePipelines requires the entry point's name.") : EndIf
  sh = avkShSlot(*st\module)
  If sh = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkShDev[sh] <> d : ProcedureReturn #ANVIL_VK_ERR_OWNER : EndIf
  If avkShStage[sh] <> #SpvExecutionModelGLCompute And avkGeneralGraphics() = 0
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
  rc = avkProgramKeep(@avkPipeProgram[s], lay, @job, #VK_SHADER_STAGE_COMPUTE_BIT)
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
  *rec\groups[0] = groupsX : *rec\groups[1] = groupsY : *rec\groups[2] = groupsZ : *rec\base[0] = 0 : *rec\base[1] = 0 : *rec\base[2] = 0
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
; memory, then the records of its textures and samplers.
#ANVIL_VK_DISPATCH_PAGE = 256

Procedure.i avkDispatchBytes(*prog.AnvilVkComputeProgram)
  ProcedureReturn ((*prog\words * 4 + 255) & ~255) + 3 * #ANVIL_VK_DISPATCH_PAGE + ((*prog\sharedBytes * *prog\slots + 255) & ~255) + *prog\threadBytes + *prog\records * 32
EndProcedure

; Everything a program reads must be there: sets of the layout's kinds, and behind
; their descriptors live buffers, images and samplers.
Procedure.i avkProgramCheck(d.i, *prog.AnvilVkComputeProgram, *bind.AnvilVkRecordedCompute, *schemas)
  Define *r.AnvilVkProgramResource, n.i, k.i, e.i, idx.i, live.i, image.AnvilVkBackendSampledImage
  For n = 0 To #ANVIL_VK_MAX_BOUND_SETS - 1
    If (*prog\sets & (1 << n)) = 0 : Continue : EndIf
    If avkSetSchema(*bind\sets[n]) <> PeekI(*schemas + n * 8) Or AnvilVkDescriptorSetDeviceSlot(*bind\sets[n]) <> d
      ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "A recorded command names a descriptor set that is no longer live.")
    EndIf
  Next
  For k = 0 To *prog\resources - 1
    *r = avkHostAddress(*prog\store) + *prog\words * SizeOf(VscUniform) + k * SizeOf(AnvilVkProgramResource)
    If *r\set < 0 Or *r\set >= #ANVIL_VK_MAX_BOUND_SETS : Continue : EndIf
    If (*prog\sets & (1 << *r\set)) = 0 : Continue : EndIf
    For e = 0 To *r\count - 1
      idx = avkDescAt(*bind\sets[*r\set], *r\binding, e)
      If idx = 0 : Break : EndIf                         ; declared, but not used by this entry point
      Select *r\kind
        Case #VSC_RES_UNIFORM, #VSC_RES_STORAGE : live = avkDescBufferLive(avkDescBuf[idx]) : If live = 0 : live = avkDescInline(*bind\sets[*r\set], *r\binding) : EndIf
        Case #VSC_RES_SAMPLER : live = Bool(avkDescSamplerDevice(avkDescSampler[idx]) = d)
        Case #VSC_RES_UNIFORMTEXEL : live = Bool(avkResolveTexelView(avkDescView[idx], d, #VK_DESCRIPTOR_TYPE_UNIFORM_TEXEL_BUFFER) > 0)
        Case #VSC_RES_STORAGETEXEL : live = Bool(avkResolveTexelView(avkDescView[idx], d, #VK_DESCRIPTOR_TYPE_STORAGE_TEXEL_BUFFER) > 0)
        Default : live = avkDescImageSnapshot(idx, d, @image, 0, #ANVIL_VK_SAMPLE_LAYOUT_DEFERRED, 0)
      EndSelect
      If live = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "A shader reads a descriptor that was never written, or whose buffer, image or sampler is gone.") : EndIf
    Next
  Next
  ProcedureReturn #VK_SUCCESS
EndProcedure

; Everything a recorded dispatch names must still be there. Answers how much
; memory its launch takes.
Procedure.i avkDispatchCheck(d.i, op.i, *bytes)
  Define *rec.AnvilVkRecordedCompute = @avkDispatch[op], *prog.AnvilVkComputeProgram
  Define p.i = avkPipeSlot(*rec\pipeline), n.i
  If p = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "A recorded dispatch names a compute pipeline that is no longer live.") : EndIf
  If avkPipeDev[p] <> d Or avkPipeKind[p] <> 1 : ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "A recorded dispatch names a pipeline this device cannot run.") : EndIf
  *prog = @avkPipeProgram[p]
  n = avkProgramCheck(d, *prog, *rec, @avkPipeSchema[p * #ANVIL_VK_MAX_BOUND_SETS]) : If n <> #VK_SUCCESS : ProcedureReturn n : EndIf
  If *rec\indirect And avkTransferBufferResolve(*rec\indirect, d, #VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT, *rec\indirectOffset, SizeOf(VkDispatchIndirectCommand), 0) = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "The recorded indirect dispatch buffer or range is no longer live.")
  EndIf
  PokeI(*bytes, avkDispatchBytes(*prog))
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure avkComputeFlightRefs(c.i, delta.i)
  Define op.i = avkCbOpHead[c], p.i, n.i, *rec.AnvilVkRecordedCompute
  While op
    If avkOpKind[op] = #ANVIL_VK_OP_IMAGE_WORK : avkWorkRefs(op, delta) : EndIf
    If avkOpKind[op] = #ANVIL_VK_OP_PASS Or avkOpKind[op] = #ANVIL_VK_OP_DRAW : avkGraphicsRefs(op, delta) : EndIf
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

; Memory the program may read or write, so that it is seen in and out of caches.
Global avkRunRanges.i
#ANVIL_VK_RUN_RANGES = 512
Global Dim avkRunRange.i[#ANVIL_VK_RUN_RANGES * 2]
Procedure avkRunSpan(base.i, bytes.i)
  Define k.i
  If bytes < 1 : ProcedureReturn : EndIf                                 ; memory the processor never looks at
  For k = 0 To avkRunRanges - 1
    If avkRunRange[k * 2] = base And avkRunRange[k * 2 + 1] = bytes : ProcedureReturn : EndIf
  Next
  If avkRunRanges < #ANVIL_VK_RUN_RANGES
    avkRunRange[avkRunRanges * 2] = base : avkRunRange[avkRunRanges * 2 + 1] = bytes : avkRunRanges = avkRunRanges + 1
  Else
    avkRunRange[0] = avkHeapBase : avkRunRange[1] = avkHeapBytes        ; many: all of the heap
  EndIf
EndProcedure
; What a recipe word is about. One resource usually has several words in a row,
; so the last answer is kept: a buffer's place, or an image with its sampler.
Global avkRunWhich.i, avkRunBase.i, avkRunBytes.i
Global avkRunImage.AnvilVkBackendSampledImage
; Or, for the driver's own shaders, what they are given instead of descriptors.
Structure AnvilVkOwnBinding Align #PB_Structure_AlignC
  base.i : bytes.i
  image.AnvilVkBackendSampledImage
EndStructure
Global avkRunOwn.i
Procedure avkRunBuffer(*rec.AnvilVkRecordedCompute, resources.i, which.i)
  Define *r.AnvilVkProgramResource = resources + (which & $FFFF) * SizeOf(AnvilVkProgramResource)
  Define *own.AnvilVkOwnBinding = avkRunOwn + *r\binding * SizeOf(AnvilVkOwnBinding)
  avkRunWhich = which : avkRunBase = 0 : avkRunBytes = 0
  If avkRunOwn : avkRunBase = *own\base : avkRunBytes = *own\bytes : avkRunSpan(avkRunBase, avkRunBytes) : ProcedureReturn : EndIf
  If avkDescBufferSpan(*rec\sets[*r\set], *r\binding, which >> 16, @*rec\dynamic[*r\set * #ANVIL_VK_MAX_DYNAMIC], @avkRunBase, @avkRunBytes) : avkRunSpan(avkRunBase, avkRunBytes) : EndIf
EndProcedure
Procedure avkRunTexture(*rec.AnvilVkRecordedCompute, resources.i, which.i, d.i)
  Define *r.AnvilVkProgramResource = resources + (which & $FFFF) * SizeOf(AnvilVkProgramResource), idx.i, *own.AnvilVkOwnBinding = avkRunOwn + *r\binding * SizeOf(AnvilVkOwnBinding)
  avkRunWhich = which
  If avkRunOwn : avkCopyRecordedData(@avkRunImage, @*own\image, SizeOf(AnvilVkBackendSampledImage)) : avkRunSpan(avkRunImage\cacheBase, avkRunImage\cacheBytes) : ProcedureReturn : EndIf
  idx = avkDescAt(*rec\sets[*r\set], *r\binding, which >> 16)
  Select *r\kind
    Case #VSC_RES_UNIFORMTEXEL, #VSC_RES_STORAGETEXEL : avkTexelBufferSnapshot(avkDescView[idx], d, @avkRunImage, 0)
    Case #VSC_RES_SAMPLER : avkDescSamplerState(avkDescSampler[idx], @avkRunImage) : ProcedureReturn
    Default : avkDescImageSnapshot(idx, d, @avkRunImage, 0, #ANVIL_VK_SAMPLE_LAYOUT_DEFERRED, 0)
  EndSelect
  avkRunSpan(avkRunImage\cacheBase, avkRunImage\cacheBytes)
EndProcedure
; A part of the image in hand: width, height, depth, layers, levels or samples.
Procedure.i avkRunExtent(part.i)
  Define n.i = 1
  Select part
    Case 0
      If avkRunImage\texels : ProcedureReturn avkRunImage\texels : EndIf
      n = avkRunImage\width >> avkRunImage\baseMip : If avkRunImage\samples = 4 : n = n >> 1 : EndIf
    Case 1 : n = avkRunImage\height >> avkRunImage\baseMip : If avkRunImage\samples = 4 : n = n >> 1 : EndIf
    Case 2 : n = avkRunImage\depth >> avkRunImage\baseMip
    Case 3 : n = avkRunImage\layers : If avkRunImage\cube : n = n / 6 : EndIf
    Case 5 : n = avkRunImage\samples
    Case 4 : n = avkRunImage\maxMip - avkRunImage\baseMip + 1
  EndSelect
  If n < 1 : n = 1 : EndIf
  ProcedureReturn n
EndProcedure

; The uniform words of a program at at: from the descriptors and dynamic offsets
; of *rec, or the bindings at *own. *pushed are 32 words, which also stand at push;
; zero is a page of zeros with one for lost writes behind it; records take the
; textures and samplers. *groups are three numbers, *view the viewport's words.
Procedure.i avkFillWords(d.i, *prog.AnvilVkComputeProgram, *rec.AnvilVkRecordedCompute, *own, *pushed, *groups, *view, at.i, push.i, zero.i, groupMemory.i, threads.i, records.i)
  Define *u.VscUniform, made.i, recipe.i, resources.i, k.i, v.i, lost.i = zero + #ANVIL_VK_DISPATCH_PAGE
  recipe = avkHostAddress(*prog\store) : resources = recipe + *prog\words * SizeOf(VscUniform)
  avkRunWhich = -1 : avkRunOwn = *own
  For k = 0 To *prog\words - 1
    *u = recipe + k * SizeOf(VscUniform)
    If *u\p <> avkRunWhich
      If (*u\kind >= #VSC_U_BUFADDR And *u\kind <= #VSC_U_BUFSIZE) Or *u\kind = #VSC_U_BUFOUT : avkRunBuffer(*rec, resources, *u\p)
      ElseIf *u\kind >= #VSC_U_TEX0 And *u\kind <= #VSC_U_TEXSIZE : avkRunTexture(*rec, resources, *u\p, d) : EndIf
    EndIf
    Select *u\kind
      Case #VSC_U_CONST : v = *u\p
      Case #VSC_U_PUSH : v = PeekL(*pushed + *u\p)
      Case #VSC_U_BUFADDR : v = avkRunBase
      Case #VSC_U_BUFAT
        v = avkRunBase + (*u\q & $FFFFFF)
        If (*u\q & $FFFFFF) >= (avkRunBytes & ~3) : v = zero : If *u\q & $80000000 : v = lost : EndIf : EndIf
      Case #VSC_U_BUFEND : v = avkRunBytes & ~3
      Case #VSC_U_BUFSIZE : v = avkRunBytes
      Case #VSC_U_BUFOUT : v = zero - avkRunBase : If *u\q : v = lost - avkRunBase : EndIf
      Case #VSC_U_SHARED : v = groupMemory
      Case #VSC_U_PUSHADDR : v = push
      Case #VSC_U_NUMGROUPS : v = PeekI(*groups + *u\p * 8)
      Case #VSC_U_BASEGROUP : v = 0
      Case #VSC_U_SCRATCH : v = threads
      Case #VSC_U_VIEW : v = PeekL(*view + *u\p * 4)
      Case #VSC_U_TEX0
        v = records + (*u\q >> 8) * 32
        If *u\q >> 8 = made
          made = made + 1 : avkRunImage\asStorage = Bool(*u\q & 16)
          If avkBackendTextureRecord(v, @avkRunImage) = 0
            ProcedureReturn avkFault(#VK_ERROR_DEVICE_LOST, "A shader reads an image of a format the texture unit cannot read.")
          EndIf
        EndIf
        v = v | (*u\q & 15)
      Case #VSC_U_TEX1
        v = records + (*u\q >> 8) * 32
        If *u\q >> 8 = made : made = made + 1 : avkBackendSamplerRecord(v, @avkRunImage) : EndIf
        v = v | (*u\q & 7) : If avkRunImage\unnormalized : v = v | 2 : EndIf
      Case #VSC_U_TEXSIZE : v = avkRunExtent(*u\q)
    EndSelect
    PokeL(at + k * 4, v)
  Next
  ProcedureReturn #VK_SUCCESS
EndProcedure

Global Dim avkLaunchBase.i[3]              ; of a dispatch that does not begin at workgroup 0

; Run a compute program with them.
Procedure.i avkLaunch(d.i, *prog.AnvilVkComputeProgram, codeBase.i, *rec.AnvilVkRecordedCompute, *own, *pushed, *groups)
  Define job.AnvilVkBackendDispatch, at.i, push.i, zero.i, groupMemory.i, threads.i, records.i, k.i
  at = avkInternalBase(avkFlightComputeScratch)
  push = at + ((*prog\words * 4 + 255) & ~255) : zero = push + #ANVIL_VK_DISPATCH_PAGE
  groupMemory = zero + 2 * #ANVIL_VK_DISPATCH_PAGE : threads = groupMemory + ((*prog\sharedBytes * *prog\slots + 255) & ~255)
  records = threads + *prog\threadBytes
  For k = 0 To #ANVIL_VK_PUSH_WORDS - 1 : PokeL(push + k * 4, PeekL(*pushed + k * 4)) : Next
  For k = #ANVIL_VK_PUSH_WORDS * 4 To 3 * #ANVIL_VK_DISPATCH_PAGE - 8 Step 8 : PokeQ(push + k, 0) : Next
  avkRunRanges = 0
  k = avkFillWords(d, *prog, *rec, *own, *pushed, *groups, 0, at, push, zero, groupMemory, threads, records)
  If k <> #VK_SUCCESS : avkFlightComplete(0) : ProcedureReturn k : EndIf
  job\codeBase = codeBase : job\codeBytes = *prog\codeBytes
  job\uniformBase = at : job\uniformBytes = *prog\words * 4
  job\memoryBase = push : job\memoryBytes = records + *prog\records * 32 - push
  job\groupsX = PeekI(*groups) : job\groupsY = PeekI(*groups + 8) : job\groupsZ = PeekI(*groups + 16)
  job\baseX = avkLaunchBase[0] : job\baseY = avkLaunchBase[1] : job\baseZ = avkLaunchBase[2]
  job\four = *prog\four : job\invocations = *prog\invocations : job\groupsTogether = *prog\groupsTogether : job\slots = *prog\slots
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

Procedure.i avkFlightDispatch(d.i, op.i)
  Define *rec.AnvilVkRecordedCompute = @avkDispatch[op], p.i = avkPipeSlot(*rec\pipeline), k.i, args.i
  Define Dim groups.i[3]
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
  For k = 0 To 2 : avkLaunchBase[k] = *rec\base[k] : Next
  k = avkLaunch(d, @avkPipeProgram[p], avkPipeCodeBase[p], *rec, 0, @*rec\push[0], @groups[0])
  avkLaunchBase[0] = 0 : avkLaunchBase[1] = 0 : avkLaunchBase[2] = 0
  ProcedureReturn k
EndProcedure
