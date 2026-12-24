; Descriptor set layouts, pools and sets.
; SPDX-License-Identifier: MIT
;
; Target neutral. A layout's contents are kept once: two layouts with the same
; bindings share one schema, so "are these compatible" is one comparison of
; schema tokens everywhere. Sets, pipeline layouts and pipelines hold the
; schema, not the layout, which may be destroyed as Vulkan allows.
;
; The descriptors of a set stand in one run, by binding number and array
; element. Addresses are resolved when work is submitted, never when a set is
; written. Read from the Khronos specification, chapter descriptorsets.

XIncludeFile "Anvil/Graphics/Vulkan/vk_command.pbi"

#ANVIL_VK_STORAGE_ALIGN = 16            ; the memory unit reads four words from one 16-byte piece
#ANVIL_VK_STORAGE_MAX_RANGE = 268435456 ; 256 MiB

Declare.i avkResolveTexelView(view.i, deviceSlot.i, descriptorType.i)
Declare.i avkDescBufferLive(buffer.i)     ; 1 when live and bound on this device
Declare.i avkDescBufferUniform(buffer.i)  ; 1 when it named the uniform usage
Declare.i avkDescBufferStorage(buffer.i)  ; 1 when it named the storage usage
Declare.i avkDescBufferSize(buffer.i)
Declare.i avkDescBufferAddress(buffer.i)
Declare.i avkDescBufferDevice(buffer.i)
Declare.i avkDescImageViewDevice(view.i)
Declare.i avkDescImageViewImage(view.i)
Declare.i avkDescImageViewRange(view.i,*baseMip,*layer)
Declare.i avkDescImageViewLayers(view.i)
Declare avkDescViewState(view.i, *out.AnvilVkBackendSampledImage)
Declare.i avkDescSamplerDevice(sampler.i)
Declare avkDescSamplerState(sampler.i, *out.AnvilVkBackendSampledImage)

; A descriptor type by the number it has here; one there is none for is too large.
Procedure.i avkDescType(t.i)
  If t = #VK_DESCRIPTOR_TYPE_INLINE_UNIFORM_BLOCK And avkStrictChains() = 0 : ProcedureReturn #ANVIL_VK_INLINE_TYPE : EndIf
  If t >= #ANVIL_VK_INLINE_TYPE : ProcedureReturn #ANVIL_VK_DESCRIPTOR_TYPES : EndIf
  ProcedureReturn t
EndProcedure
; --- schemas ------------------------------------------------------------------
; The bindings of a layout, ascending. Slot 0 is where a new one is put together.
Structure AvkSchemaBinding Align #PB_Structure_AlignC
  number.i
  type.i
  count.i
  stages.i
  first.i              ; its first descriptor within the set
  samplers.i           ; its first immutable sampler + 1, or 0
  bytes.i              ; of an inline uniform block, else 0
EndStructure
Global Dim avkSchemaUsers.i[#ANVIL_VK_MAX_SCHEMAS + 1]
Global Dim avkSchemaGen.i[#ANVIL_VK_MAX_SCHEMAS + 1]
Global Dim avkSchemaBindings.i[#ANVIL_VK_MAX_SCHEMAS + 1]
Global Dim avkSchemaDescriptors.i[#ANVIL_VK_MAX_SCHEMAS + 1]
Global Dim avkSchemaSamplers.i[#ANVIL_VK_MAX_SCHEMAS + 1]
; Every schema has a run of each table; the first run is slot 0's.
Global Dim avkSchemaAtBinding.i[#ANVIL_VK_MAX_SCHEMAS + 1]
Global Dim avkSchemaAtSampler.i[#ANVIL_VK_MAX_SCHEMAS + 1]
Global Dim avkSchemaBinding.AvkSchemaBinding[#ANVIL_VK_MAX_SET_BINDINGS + #ANVIL_VK_SCHEMA_BINDINGS]
Global Dim avkSchemaSampler.i[#ANVIL_VK_MAX_SCHEMA_SAMPLERS + #ANVIL_VK_SCHEMA_SAMPLERS]
Global Dim avkSchemaBindingTaken.a[#ANVIL_VK_MAX_SET_BINDINGS + #ANVIL_VK_SCHEMA_BINDINGS]
Global Dim avkSchemaSamplerTaken.a[#ANVIL_VK_MAX_SCHEMA_SAMPLERS + #ANVIL_VK_SCHEMA_SAMPLERS]

Procedure.i avkSchemaAt(schema.i, index.i)
  ProcedureReturn @avkSchemaBinding[avkSchemaAtBinding[schema] + index]
EndProcedure
; count free bytes in a row from first on, marked as taken; -1 when there are none.
Procedure.i avkSchemaRun(*taken, first.i, total.i, count.i)
  Define k.i, run.i
  If count = 0 : ProcedureReturn first : EndIf
  For k = first To first + total - 1
    If PeekA(*taken + k) : run = 0 : Else : run = run + 1 : EndIf
    If run = count
      For run = k - count + 1 To k : PokeA(*taken + run, 1) : Next
      ProcedureReturn k - count + 1
    EndIf
  Next
  ProcedureReturn -1
EndProcedure
; The slot behind a token, 0 when it is gone.
Procedure.i avkSchemaSlot(token.i)
  Define s.i = token & $FFFF
  If s < 1 Or s > #ANVIL_VK_MAX_SCHEMAS : ProcedureReturn 0 : EndIf
  If avkSchemaUsers[s] = 0 Or avkSchemaGen[s] <> (token >> 16) : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure
Procedure avkSchemaHold(token.i)
  Define s.i = avkSchemaSlot(token)
  If s : avkSchemaUsers[s] = avkSchemaUsers[s] + 1 : EndIf
EndProcedure
Procedure avkSchemaGiveBack(s.i)
  Define k.i
  For k = 0 To avkSchemaBindings[s] - 1 : avkSchemaBindingTaken[avkSchemaAtBinding[s] + k] = 0 : Next
  For k = 0 To avkSchemaSamplers[s] - 1 : avkSchemaSamplerTaken[avkSchemaAtSampler[s] + k] = 0 : Next
  avkSchemaBindings[s] = 0 : avkSchemaSamplers[s] = 0
EndProcedure
Procedure avkSchemaDrop(token.i)
  Define s.i = avkSchemaSlot(token)
  If s = 0 : ProcedureReturn : EndIf
  avkSchemaUsers[s] = avkSchemaUsers[s] - 1
  If avkSchemaUsers[s] = 0 : avkSchemaGiveBack(s) : EndIf
EndProcedure
Procedure.i avkSchemaSame(a.i, b.i)
  Define k.i, *x.AvkSchemaBinding, *y.AvkSchemaBinding
  If avkSchemaBindings[a] <> avkSchemaBindings[b] Or avkSchemaDescriptors[a] <> avkSchemaDescriptors[b] Or avkSchemaSamplers[a] <> avkSchemaSamplers[b] : ProcedureReturn 0 : EndIf
  For k = 0 To avkSchemaBindings[a] - 1
    *x = avkSchemaAt(a, k) : *y = avkSchemaAt(b, k)
    If *x\number <> *y\number Or *x\type <> *y\type Or *x\count <> *y\count Or *x\stages <> *y\stages Or *x\samplers <> *y\samplers Or *x\bytes <> *y\bytes : ProcedureReturn 0 : EndIf
  Next
  For k = 0 To avkSchemaSamplers[a] - 1
    If avkSchemaSampler[avkSchemaAtSampler[a] + k] <> avkSchemaSampler[avkSchemaAtSampler[b] + k] : ProcedureReturn 0 : EndIf
  Next
  ProcedureReturn 1
EndProcedure
; The token of what slot 0 holds, with one user more; 0 when the table is full.
Procedure.i avkSchemaKeep()
  Define s.i, free_.i, k.i, *x.AvkSchemaBinding, *y.AvkSchemaBinding
  For s = 1 To #ANVIL_VK_MAX_SCHEMAS
    If avkSchemaUsers[s] = 0
      If free_ = 0 : free_ = s : EndIf
    ElseIf avkSchemaSame(s, 0)
      avkSchemaUsers[s] = avkSchemaUsers[s] + 1
      ProcedureReturn s | (avkSchemaGen[s] << 16)
    EndIf
  Next
  If free_ = 0 : ProcedureReturn 0 : EndIf
  s = free_
  avkSchemaBindings[s] = 0 : avkSchemaSamplers[s] = 0
  k = avkSchemaRun(@avkSchemaBindingTaken[0], #ANVIL_VK_MAX_SET_BINDINGS, #ANVIL_VK_SCHEMA_BINDINGS, avkSchemaBindings[0]) : If k < 0 : ProcedureReturn 0 : EndIf
  avkSchemaAtBinding[s] = k : avkSchemaBindings[s] = avkSchemaBindings[0]
  k = avkSchemaRun(@avkSchemaSamplerTaken[0], #ANVIL_VK_MAX_SCHEMA_SAMPLERS, #ANVIL_VK_SCHEMA_SAMPLERS, avkSchemaSamplers[0]) : If k < 0 : avkSchemaGiveBack(s) : ProcedureReturn 0 : EndIf
  avkSchemaAtSampler[s] = k : avkSchemaSamplers[s] = avkSchemaSamplers[0] : avkSchemaDescriptors[s] = avkSchemaDescriptors[0]
  For k = 0 To avkSchemaBindings[0] - 1
    *x = avkSchemaAt(s, k) : *y = avkSchemaAt(0, k)
    *x\number = *y\number : *x\type = *y\type : *x\count = *y\count : *x\stages = *y\stages : *x\first = *y\first : *x\samplers = *y\samplers : *x\bytes = *y\bytes
  Next
  For k = 0 To avkSchemaSamplers[0] - 1
    avkSchemaSampler[avkSchemaAtSampler[s] + k] = avkSchemaSampler[k]
  Next
  avkSchemaGen[s] = avkSchemaGen[s] + 1 : avkSchemaUsers[s] = 1
  ProcedureReturn s | (avkSchemaGen[s] << 16)
EndProcedure
; The binding with that number, 0 when the schema has none.
Procedure.i avkSchemaFind(schema.i, number.i)
  Define k.i, *b.AvkSchemaBinding
  For k = 0 To avkSchemaBindings[schema] - 1
    *b = avkSchemaAt(schema, k)
    If *b\number = number : ProcedureReturn *b : EndIf
  Next
  ProcedureReturn 0
EndProcedure
; The binding a descriptor of the set belongs to.
Procedure.i avkSchemaOf(schema.i, descriptor.i)
  Define k.i, *b.AvkSchemaBinding
  For k = 0 To avkSchemaBindings[schema] - 1
    *b = avkSchemaAt(schema, k)
    If descriptor >= *b\first And descriptor < *b\first + *b\count : ProcedureReturn *b : EndIf
  Next
  ProcedureReturn 0
EndProcedure
Procedure.i avkSchemaHas(token.i, number.i, type.i, stage.i)
  Define s.i = avkSchemaSlot(token), *b.AvkSchemaBinding
  If s = 0 : ProcedureReturn 0 : EndIf
  *b = avkSchemaFind(s, number) : If *b = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn Bool(*b\type = type And *b\count > 0 And (*b\stages & stage) <> 0)
EndProcedure
Procedure.i avkIsDynamicDescriptor(t.i)
  ProcedureReturn Bool(t = #VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER_DYNAMIC Or t = #VK_DESCRIPTOR_TYPE_STORAGE_BUFFER_DYNAMIC)
EndProcedure
; How many dynamic offsets come before descriptor `before` of a set.
Procedure.i avkSchemaDynamic(schema.i, before.i)
  Define k.i, n.i, *b.AvkSchemaBinding
  For k = 0 To avkSchemaBindings[schema] - 1
    *b = avkSchemaAt(schema, k)
    If avkIsDynamicDescriptor(*b\type) And *b\first < before
      If *b\first + *b\count <= before : n = n + *b\count : Else : n = n + before - *b\first : EndIf
    EndIf
  Next
  ProcedureReturn n
EndProcedure

; --- the tables -----------------------------------------------------------------
Global Dim avkDslLive.a[#ANVIL_VK_MAX_SET_LAYOUTS + 1]
Global Dim avkDslGen.i[#ANVIL_VK_MAX_SET_LAYOUTS + 1]
Global Dim avkDslDev.i[#ANVIL_VK_MAX_SET_LAYOUTS + 1]
Global Dim avkDslSchema.i[#ANVIL_VK_MAX_SET_LAYOUTS + 1]

Global Dim avkDpLive.a[#ANVIL_VK_MAX_DESCRIPTOR_POOLS + 1]
Global Dim avkDpGen.i[#ANVIL_VK_MAX_DESCRIPTOR_POOLS + 1]
Global Dim avkDpDev.i[#ANVIL_VK_MAX_DESCRIPTOR_POOLS + 1]
Global Dim avkDpFlags.i[#ANVIL_VK_MAX_DESCRIPTOR_POOLS + 1]
Global Dim avkDpMaxSets.i[#ANVIL_VK_MAX_DESCRIPTOR_POOLS + 1]
Global Dim avkDpSetsOut.i[#ANVIL_VK_MAX_DESCRIPTOR_POOLS + 1]
Global Dim avkDpCapacity.i[(#ANVIL_VK_MAX_DESCRIPTOR_POOLS + 1) * #ANVIL_VK_DESCRIPTOR_TYPES]
Global Dim avkDpOut.i[(#ANVIL_VK_MAX_DESCRIPTOR_POOLS + 1) * #ANVIL_VK_DESCRIPTOR_TYPES]

Global Dim avkDsLive.a[#ANVIL_VK_MAX_DESCRIPTOR_SETS + 1]
Global Dim avkDsGen.i[#ANVIL_VK_MAX_DESCRIPTOR_SETS + 1]
Global Dim avkDsDev.i[#ANVIL_VK_MAX_DESCRIPTOR_SETS + 1]
Global Dim avkDsPool.i[#ANVIL_VK_MAX_DESCRIPTOR_SETS + 1]
Global Dim avkDsSchema.i[#ANVIL_VK_MAX_DESCRIPTOR_SETS + 1]
Global Dim avkDsFirst.i[#ANVIL_VK_MAX_DESCRIPTOR_SETS + 1]      ; its run of descriptors
Global Dim avkDsCount.i[#ANVIL_VK_MAX_DESCRIPTOR_SETS + 1]
Global Dim avkDsInFlight.i[#ANVIL_VK_MAX_DESCRIPTOR_SETS + 1]
Global Dim avkDsInline.i[#ANVIL_VK_MAX_DESCRIPTOR_SETS + 1]     ; the device memory of its inline uniform blocks

; One descriptor. avkDescOwner is the set it belongs to, 0 when it is free.
Global avkDescLow.i = 1                                          ; none before this one is free
Global Dim avkDescOwner.w[#ANVIL_VK_MAX_DESCRIPTORS + 1]
Global Dim avkDescBuf.i[#ANVIL_VK_MAX_DESCRIPTORS + 1]
Global Dim avkDescOffset.i[#ANVIL_VK_MAX_DESCRIPTORS + 1]
Global Dim avkDescRange.i[#ANVIL_VK_MAX_DESCRIPTORS + 1]
Global Dim avkDescSampler.i[#ANVIL_VK_MAX_DESCRIPTORS + 1]
Global Dim avkDescView.i[#ANVIL_VK_MAX_DESCRIPTORS + 1]
Global Dim avkDescLayout.i[#ANVIL_VK_MAX_DESCRIPTORS + 1]

Procedure.i avkDslSlot(h.i)
  Define s.i = avkTokenShape(h, #ANVIL_VK_TYPE_DESCRIPTOR_SET_LAYOUT, #ANVIL_VK_MAX_SET_LAYOUTS)
  If s = 0 Or avkDslLive[s] = 0 Or avkDslGen[s] <> avkTokenGen(h) : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure
Procedure.i avkDpSlot(h.i)
  Define s.i = avkTokenShape(h, #ANVIL_VK_TYPE_DESCRIPTOR_POOL, #ANVIL_VK_MAX_DESCRIPTOR_POOLS)
  If s = 0 Or avkDpLive[s] = 0 Or avkDpGen[s] <> avkTokenGen(h) : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure
Procedure.i avkDsSlot(h.i)
  Define s.i = avkTokenShape(h, #ANVIL_VK_TYPE_DESCRIPTOR_SET, #ANVIL_VK_MAX_DESCRIPTOR_SETS)
  If s = 0 Or avkDsLive[s] = 0 Or avkDsGen[s] <> avkTokenGen(h) : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure

Procedure.i avkIsTexelDescriptor(t.i)
  ProcedureReturn Bool(t = #VK_DESCRIPTOR_TYPE_UNIFORM_TEXEL_BUFFER Or t = #VK_DESCRIPTOR_TYPE_STORAGE_TEXEL_BUFFER)
EndProcedure
Procedure.i avkIsBufferDescriptor(t.i)
  ProcedureReturn Bool(t >= #VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER And t <= #VK_DESCRIPTOR_TYPE_STORAGE_BUFFER_DYNAMIC)
EndProcedure

; ======================================================================
;  Set layouts
; ======================================================================
Procedure.i AnvilVkDescriptorSetLayoutCreate(device.i, *ci.VkDescriptorSetLayoutCreateInfo, *out)
  Define d.i, s.i, n.i, k.i, j.i, t.i, count.i, number.i, next_.i, total.i, samplers.i, last.i, token.i
  Define *bind.VkDescriptorSetLayoutBinding, *best.VkDescriptorSetLayoutBinding, *b.AvkSchemaBinding
  If *out = 0 Or *ci = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*out, #VK_NULL_HANDLE)
  d = avkDevSlot(device)
  If d = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If (*ci\sType & $FFFFFFFF) <> #VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateDescriptorSetLayout was given a VkDescriptorSetLayoutCreateInfo whose sType is wrong (Anvil code -20001, wrong sType); it must be VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO.")
  EndIf
  If *ci\pNext <> 0 And avkStrictChains()
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateDescriptorSetLayout was given a pNext chain (Anvil code -20005, no pNext extension is implemented); no set layout was created.")
  EndIf
  If (*ci\flags & $FFFFFFFF) <> 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateDescriptorSetLayout was given creation flags (Anvil code -20005, unsupported flags); no set layout was created.")
  EndIf
  n = *ci\bindingCount & $FFFFFFFF
  If n And *ci\pBindings = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If n > #ANVIL_VK_MAX_SET_BINDINGS
    ProcedureReturn avkFault(#VK_ERROR_OUT_OF_HOST_MEMORY, "vkCreateDescriptorSetLayout was given more bindings than one set layout holds here (VkResult -1, VK_ERROR_OUT_OF_HOST_MEMORY).")
  EndIf
  For k = 0 To n - 1
    *bind = *ci\pBindings + k * SizeOf(VkDescriptorSetLayoutBinding)
    t = avkDescType(*bind\descriptorType & $FFFFFFFF) : count = *bind\descriptorCount & $FFFFFFFF
    If t = #ANVIL_VK_INLINE_TYPE : If count > #ANVIL_VK_INLINE_BYTES Or (count & 3) : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "An inline uniform block has more bytes than maxInlineUniformBlockSize, or no whole number of words.") : EndIf : count = Bool(count) : EndIf
    If t >= #ANVIL_VK_DESCRIPTOR_TYPES
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateDescriptorSetLayout was given a descriptor type that is not one of the eleven VkDescriptorType values (Anvil code -20001, invalid descriptor type).")
    EndIf
    If *bind\stageFlags <> #VK_SHADER_STAGE_ALL And (*bind\stageFlags & (~(#VK_SHADER_STAGE_ALL_GRAPHICS | #VK_SHADER_STAGE_COMPUTE_BIT))) <> 0
      ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED
    EndIf
    For j = 0 To k - 1
      *best = *ci\pBindings + j * SizeOf(VkDescriptorSetLayoutBinding)
      If *best\binding = *bind\binding
        ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateDescriptorSetLayout was given two bindings with the same binding number (Anvil code -20001, duplicate binding); each binding of a set is described exactly once.")
      EndIf
    Next
    If count > #ANVIL_VK_MAX_DESCRIPTORS : count = #ANVIL_VK_MAX_DESCRIPTORS + 1 : EndIf
    total = total + count
    If (t = #VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER Or t = #VK_DESCRIPTOR_TYPE_SAMPLER) And *bind\pImmutableSamplers <> 0
      samplers = samplers + count
      If samplers > #ANVIL_VK_MAX_SCHEMA_SAMPLERS
        ProcedureReturn avkFault(#VK_ERROR_OUT_OF_HOST_MEMORY, "vkCreateDescriptorSetLayout was given more immutable samplers than one set layout holds here (VkResult -1, VK_ERROR_OUT_OF_HOST_MEMORY).")
      EndIf
      For j = 0 To count - 1
        If avkDescSamplerDevice(PeekI(*bind\pImmutableSamplers + j * 8)) <> d
          ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "An immutable sampler must be live and owned by the descriptor set layout's device.")
        EndIf
      Next
    EndIf
  Next
  If total > #ANVIL_VK_MAX_DESCRIPTORS
    ProcedureReturn avkFault(#VK_ERROR_OUT_OF_HOST_MEMORY, "vkCreateDescriptorSetLayout was given more descriptors than the descriptor table holds (VkResult -1, VK_ERROR_OUT_OF_HOST_MEMORY).")
  EndIf
  s = 1
  While s <= #ANVIL_VK_MAX_SET_LAYOUTS And avkDslLive[s] <> 0 : s = s + 1 : Wend
  If s > #ANVIL_VK_MAX_SET_LAYOUTS : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  ; By ascending binding number, whatever order they came in.
  last = -1 : total = 0 : samplers = 0
  For k = 0 To n - 1
    *best = 0
    For j = 0 To n - 1
      *bind = *ci\pBindings + j * SizeOf(VkDescriptorSetLayoutBinding) : number = *bind\binding & $FFFFFFFF
      If number > last And (*best = 0 Or number < next_) : *best = *bind : next_ = number : EndIf
    Next
    last = next_
    *b = avkSchemaAt(0, k)
    *b\number = next_ : *b\type = avkDescType(*best\descriptorType & $FFFFFFFF) : *b\count = *best\descriptorCount & $FFFFFFFF : *b\bytes = 0
    If *b\type = #ANVIL_VK_INLINE_TYPE : *b\bytes = *b\count : *b\count = Bool(*b\bytes) : EndIf
    *b\stages = *best\stageFlags & $FFFFFFFF : *b\first = total : *b\samplers = 0
    If (*b\type = #VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER Or *b\type = #VK_DESCRIPTOR_TYPE_SAMPLER) And *best\pImmutableSamplers <> 0 And *b\count > 0
      *b\samplers = samplers + 1
      For j = 0 To *b\count - 1 : avkSchemaSampler[samplers + j] = PeekI(*best\pImmutableSamplers + j * 8) : Next
      samplers = samplers + *b\count
    EndIf
    total = total + *b\count
  Next
  avkSchemaBindings[0] = n : avkSchemaDescriptors[0] = total : avkSchemaSamplers[0] = samplers
  token = avkSchemaKeep()
  If token = 0
    ProcedureReturn avkFault(#VK_ERROR_OUT_OF_HOST_MEMORY, "vkCreateDescriptorSetLayout found the table of different set layouts full (VkResult -1, VK_ERROR_OUT_OF_HOST_MEMORY).")
  EndIf
  avkDslGen[s] = avkNextGen(avkDslGen[s])
  avkDslDev[s] = d : avkDslSchema[s] = token : avkDslLive[s] = 1
  PokeI(*out, avkToken(#ANVIL_VK_TYPE_DESCRIPTOR_SET_LAYOUT, s, avkDslGen[s]))
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure AnvilVkDescriptorSetLayoutDestroy(device.i, layout.i)
  Define d.i = avkDevSlot(device), s.i = avkDslSlot(layout)
  If s = 0
    If layout <> #VK_NULL_HANDLE
      avkFault(#ANVIL_VK_ERR_HANDLE, "vkDestroyDescriptorSetLayout was given a VkDescriptorSetLayout handle that is not live on this device (Anvil code -20002, stale or foreign handle); nothing was destroyed.")
    EndIf
    ProcedureReturn
  EndIf
  If d = 0 Or avkDslDev[s] <> d
    avkFault(#ANVIL_VK_ERR_OWNER, "vkDestroyDescriptorSetLayout was called with a device that does not own this set layout (Anvil code -20003, wrong parent); nothing was destroyed.")
    ProcedureReturn
  EndIf
  avkSchemaDrop(avkDslSchema[s]) : avkDslSchema[s] = 0 : avkDslLive[s] = 0
EndProcedure

Procedure.i AnvilVkDescriptorSetLayoutBindingCount(layout.i)
  Define s.i = avkDslSlot(layout)
  If s = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkSchemaBindings[avkSchemaSlot(avkDslSchema[s])]
EndProcedure
Procedure.i AnvilVkSetLayoutDeviceSlotOf(layout.i)
  Define s.i = avkDslSlot(layout)
  If s = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkDslDev[s]
EndProcedure
; The schema token of a live layout, or 0.
Procedure.i avkSetLayoutSchema(layout.i)
  Define s.i = avkDslSlot(layout)
  If s = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkDslSchema[s]
EndProcedure

; ======================================================================
;  Pools
; ======================================================================
Procedure.i AnvilVkDescriptorPoolCreate(device.i, *ci.VkDescriptorPoolCreateInfo, *out)
  Define d.i, s.i, n.i, k.i, t.i, count.i, *size.VkDescriptorPoolSize
  Define Dim capacity.i[#ANVIL_VK_DESCRIPTOR_TYPES]
  If *out = 0 Or *ci = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*out, #VK_NULL_HANDLE)
  d = avkDevSlot(device)
  If d = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If (*ci\sType & $FFFFFFFF) <> #VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateDescriptorPool was given a VkDescriptorPoolCreateInfo whose sType is wrong (Anvil code -20001, wrong sType); it must be VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO.")
  EndIf
  If *ci\pNext <> 0 And avkStrictChains()
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateDescriptorPool was given a pNext chain (Anvil code -20005, no pNext extension is implemented); no pool was created.")
  EndIf
  If ((*ci\flags & $FFFFFFFF) & (~#VK_DESCRIPTOR_POOL_CREATE_FREE_DESCRIPTOR_SET_BIT)) <> 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateDescriptorPool was given a creation flag this implementation does not have (Anvil code -20005, unsupported flags); no pool was created.")
  EndIf
  If (*ci\maxSets & $FFFFFFFF) < 1
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateDescriptorPool was given a maxSets of zero (Anvil code -20001, empty pool).")
  EndIf
  n = *ci\poolSizeCount & $FFFFFFFF
  If n And *ci\pPoolSizes = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  For t = 0 To #ANVIL_VK_DESCRIPTOR_TYPES - 1 : capacity[t] = 0 : Next
  ; Rows of one type add up.
  For k = 0 To n - 1
    *size = *ci\pPoolSizes + k * SizeOf(VkDescriptorPoolSize)
    t = avkDescType(*size\type & $FFFFFFFF) : count = *size\descriptorCount & $FFFFFFFF
    If t >= #ANVIL_VK_DESCRIPTOR_TYPES
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateDescriptorPool was given a descriptor type that is not one of the eleven VkDescriptorType values (Anvil code -20001, invalid descriptor type).")
    EndIf
    If count < 1
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateDescriptorPool was given a pool-size row with zero descriptors (Anvil code -20001, empty pool-size row); every row must contribute a nonzero capacity.")
    EndIf
    capacity[t] = capacity[t] + count
  Next
  s = 1
  While s <= #ANVIL_VK_MAX_DESCRIPTOR_POOLS And avkDpLive[s] <> 0 : s = s + 1 : Wend
  If s > #ANVIL_VK_MAX_DESCRIPTOR_POOLS : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  avkDpGen[s] = avkNextGen(avkDpGen[s])
  avkDpDev[s] = d : avkDpFlags[s] = *ci\flags & $FFFFFFFF
  avkDpMaxSets[s] = *ci\maxSets & $FFFFFFFF : avkDpSetsOut[s] = 0
  For t = 0 To #ANVIL_VK_DESCRIPTOR_TYPES - 1
    avkDpCapacity[s * #ANVIL_VK_DESCRIPTOR_TYPES + t] = capacity[t] : avkDpOut[s * #ANVIL_VK_DESCRIPTOR_TYPES + t] = 0
  Next
  avkDpLive[s] = 1
  PokeI(*out, avkToken(#ANVIL_VK_TYPE_DESCRIPTOR_POOL, s, avkDpGen[s]))
  ProcedureReturn #VK_SUCCESS
EndProcedure

; What a binding takes of its pool: descriptors, or the bytes of an inline block.
Procedure.i avkDescShare(*b.AvkSchemaBinding)
  If *b\bytes : ProcedureReturn *b\bytes : EndIf
  ProcedureReturn *b\count
EndProcedure
; Give back a set's descriptors and its share of the pool.
Procedure avkDescClearSet(s.i)
  Define k.i, p.i = avkDsPool[s], schema.i = avkSchemaSlot(avkDsSchema[s]), *b.AvkSchemaBinding
  For k = 0 To avkSchemaBindings[schema] - 1
    *b = avkSchemaAt(schema, k)
    avkDpOut[p * #ANVIL_VK_DESCRIPTOR_TYPES + *b\type] = avkDpOut[p * #ANVIL_VK_DESCRIPTOR_TYPES + *b\type] - avkDescShare(*b)
  Next
  avkDpSetsOut[p] = avkDpSetsOut[p] - 1
  For k = avkDsFirst[s] To avkDsFirst[s] + avkDsCount[s] - 1 : avkDescOwner[k] = 0 : Next
  If avkDsCount[s] And avkDsFirst[s] < avkDescLow : avkDescLow = avkDsFirst[s] : EndIf
  avkSchemaDrop(avkDsSchema[s]) : If avkDsInline[s] : avkInternalFree(avkDsInline[s]) : avkDsInline[s] = 0 : EndIf
  avkDsLive[s] = 0 : avkDsDev[s] = 0 : avkDsPool[s] = 0 : avkDsSchema[s] = 0 : avkDsCount[s] = 0 : avkDsFirst[s] = 0
EndProcedure

; 1 when a set of the pool is used by work that has not finished.
Procedure.i avkDescPoolBusy(p.i)
  Define k.i
  For k = 1 To #ANVIL_VK_MAX_DESCRIPTOR_SETS
    If avkDsLive[k] <> 0 And avkDsPool[k] = p And avkDsInFlight[k] <> 0 : ProcedureReturn 1 : EndIf
  Next
  ProcedureReturn 0
EndProcedure
Procedure avkDescFreePoolSets(p.i)
  Define k.i
  For k = 1 To #ANVIL_VK_MAX_DESCRIPTOR_SETS
    If avkDsLive[k] <> 0 And avkDsPool[k] = p : avkDescClearSet(k) : EndIf
  Next
EndProcedure

Procedure.i AnvilVkDescriptorPoolReset(device.i, pool.i)
  Define d.i = avkDevSlot(device), p.i = avkDpSlot(pool)
  If d = 0 Or p = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkDpDev[p] <> d
    ProcedureReturn avkFault(#ANVIL_VK_ERR_OWNER, "vkResetDescriptorPool was called with a device that does not own this pool (Anvil code -20003, wrong parent); nothing was reset.")
  EndIf
  If avkDescPoolBusy(p)
    ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkResetDescriptorPool was called while a submission still uses a set of this pool (Anvil code -20004, resource in use); nothing was reset. Wait on the submission's fence, or call vkDeviceWaitIdle, first.")
  EndIf
  avkDescFreePoolSets(p)
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure AnvilVkDescriptorPoolDestroy(device.i, pool.i)
  Define d.i = avkDevSlot(device), p.i = avkDpSlot(pool)
  If p = 0
    If pool <> #VK_NULL_HANDLE
      avkFault(#ANVIL_VK_ERR_HANDLE, "vkDestroyDescriptorPool was given a VkDescriptorPool handle that is not live on this device (Anvil code -20002, stale or foreign handle); nothing was destroyed.")
    EndIf
    ProcedureReturn
  EndIf
  If d = 0 Or avkDpDev[p] <> d
    avkFault(#ANVIL_VK_ERR_OWNER, "vkDestroyDescriptorPool was called with a device that does not own this pool (Anvil code -20003, wrong parent); nothing was destroyed.")
    ProcedureReturn
  EndIf
  If avkDescPoolBusy(p)
    avkFault(#ANVIL_VK_ERR_STATE, "vkDestroyDescriptorPool was called while a submission still uses a set of this pool (Anvil code -20004, resource in use); nothing was destroyed. Wait on the submission's fence, or call vkDeviceWaitIdle, first.")
    ProcedureReturn
  EndIf
  avkDescFreePoolSets(p)
  avkDpLive[p] = 0 : avkDpFlags[p] = 0
EndProcedure

; ======================================================================
;  Sets
; ======================================================================
; All or nothing: the whole array is checked before one set is freed.
Procedure.i AnvilVkDescriptorSetsFree(device.i, pool.i, count.i, *sets)
  Define d.i = avkDevSlot(device), p.i = avkDpSlot(pool), i.i, j.i, s.i, handle.i
  If d = 0 Or p = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkDpDev[p] <> d
    ProcedureReturn avkFault(#ANVIL_VK_ERR_OWNER, "vkFreeDescriptorSets was given a pool owned by another device (Anvil code -20003, wrong parent); no set was freed.")
  EndIf
  If (avkDpFlags[p] & #VK_DESCRIPTOR_POOL_CREATE_FREE_DESCRIPTOR_SET_BIT) = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkFreeDescriptorSets requires VK_DESCRIPTOR_POOL_CREATE_FREE_DESCRIPTOR_SET_BIT on its pool (Anvil code -20005, pool does not support individual free); no set was freed.")
  EndIf
  If count < 1 Or *sets = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkFreeDescriptorSets requires a positive descriptorSetCount and an array (Anvil code -20001, invalid array); no set was freed.")
  EndIf
  For i = 0 To count - 1
    handle = PeekI(*sets + i * 8) : If handle = #VK_NULL_HANDLE : Continue : EndIf
    s = avkDsSlot(handle)
    If s = 0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "vkFreeDescriptorSets was given a stale or invalid set handle (Anvil code -20002, invalid handle); no set was freed.")
    EndIf
    If avkDsDev[s] <> d Or avkDsPool[s] <> p
      ProcedureReturn avkFault(#ANVIL_VK_ERR_OWNER, "vkFreeDescriptorSets was given a set of another pool or device (Anvil code -20003, wrong parent); no set was freed.")
    EndIf
    If avkDsInFlight[s]
      ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkFreeDescriptorSets was given a set a submission still uses (Anvil code -20004, resource in use); no set was freed.")
    EndIf
    For j = 0 To i - 1
      If PeekI(*sets + j * 8) = handle
        ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkFreeDescriptorSets was given one set twice (Anvil code -20001, duplicate handle); no set was freed.")
      EndIf
    Next
  Next
  For i = 0 To count - 1
    s = avkDsSlot(PeekI(*sets + i * 8)) : If s : avkDescClearSet(s) : EndIf
  Next
  ProcedureReturn #VK_SUCCESS
EndProcedure

; A free run of n descriptors, or 0.
Procedure.i avkDescFindRun(n.i)
  Define k.i, run.i
  If n = 0 : ProcedureReturn 1 : EndIf
  While avkDescLow < #ANVIL_VK_MAX_DESCRIPTORS And avkDescOwner[avkDescLow] : avkDescLow = avkDescLow + 1 : Wend
  For k = avkDescLow To #ANVIL_VK_MAX_DESCRIPTORS
    If avkDescOwner[k] = 0 : run = run + 1 : Else : run = 0 : EndIf
    If run = n : ProcedureReturn k - n + 1 : EndIf
  Next
  ProcedureReturn 0
EndProcedure

Procedure.i avkDescAllocateOne(d.i, p.i, token.i, *out)
  Define s.i = 1, schema.i = avkSchemaSlot(token), first.i, k.i, j.i, inline.i, *b.AvkSchemaBinding
  While s <= #ANVIL_VK_MAX_DESCRIPTOR_SETS And avkDsLive[s] <> 0 : s = s + 1 : Wend
  If s > #ANVIL_VK_MAX_DESCRIPTOR_SETS : ProcedureReturn #VK_ERROR_OUT_OF_POOL_MEMORY : EndIf
  first = avkDescFindRun(avkSchemaDescriptors[schema]) : If first = 0 : ProcedureReturn #VK_ERROR_OUT_OF_POOL_MEMORY : EndIf
  For k = 0 To avkSchemaBindings[schema] - 1 : *b = avkSchemaAt(schema, k) : inline = inline + ((*b\bytes + 15) & ~15) : Next
  avkDsInline[s] = 0
  If inline
    If avkHeapBind() <> #VK_SUCCESS : ProcedureReturn #VK_ERROR_OUT_OF_DEVICE_MEMORY : EndIf
    avkDsInline[s] = avkInternalAlloc(inline) : If avkDsInline[s] = 0 : ProcedureReturn #VK_ERROR_OUT_OF_DEVICE_MEMORY : EndIf : inline = 0
  EndIf
  avkDsGen[s] = avkNextGen(avkDsGen[s])
  avkDsDev[s] = d : avkDsPool[s] = p : avkDsSchema[s] = token : avkDsFirst[s] = first : avkDsCount[s] = avkSchemaDescriptors[schema]
  avkDsInFlight[s] = 0 : avkSchemaHold(token)
  For k = first To first + avkDsCount[s] - 1
    avkDescOwner[k] = s : avkDescBuf[k] = 0 : avkDescOffset[k] = 0 : avkDescRange[k] = 0 : avkDescSampler[k] = 0 : avkDescView[k] = 0 : avkDescLayout[k] = 0
  Next
  For k = 0 To avkSchemaBindings[schema] - 1
    *b = avkSchemaAt(schema, k)
    avkDpOut[p * #ANVIL_VK_DESCRIPTOR_TYPES + *b\type] = avkDpOut[p * #ANVIL_VK_DESCRIPTOR_TYPES + *b\type] + avkDescShare(*b)
    If *b\bytes : avkDescOffset[first + *b\first] = inline : avkDescRange[first + *b\first] = *b\bytes : inline = inline + ((*b\bytes + 15) & ~15) : EndIf
    If *b\samplers
      For j = 0 To *b\count - 1 : avkDescSampler[first + *b\first + j] = avkSchemaSampler[avkSchemaAtSampler[schema] + *b\samplers - 1 + j] : Next
    EndIf
  Next
  avkDpSetsOut[p] = avkDpSetsOut[p] + 1
  avkDsLive[s] = 1
  PokeI(*out, avkToken(#ANVIL_VK_TYPE_DESCRIPTOR_SET, s, avkDsGen[s]))
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i AnvilVkDescriptorSetsAllocate(device.i, *ai.VkDescriptorSetAllocateInfo, *out)
  Define d.i, p.i, i.i, k.i, t.i, rc.i, count.i, lay.i, schema.i, *b.AvkSchemaBinding
  Define Dim need.i[#ANVIL_VK_DESCRIPTOR_TYPES]
  If *out = 0 Or *ai = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  count = *ai\descriptorSetCount & $FFFFFFFF
  If count = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkAllocateDescriptorSets was asked for no set (Anvil code -20001, invalid count).") : EndIf
  If count > #ANVIL_VK_MAX_DESCRIPTOR_SETS
    ProcedureReturn avkFault(#VK_ERROR_OUT_OF_POOL_MEMORY, "vkAllocateDescriptorSets was asked for more sets than exist here (VkResult -1000069000, VK_ERROR_OUT_OF_POOL_MEMORY).")
  EndIf
  For i = 0 To count - 1 : PokeI(*out + i * 8, #VK_NULL_HANDLE) : Next
  d = avkDevSlot(device)
  If d = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If (*ai\sType & $FFFFFFFF) <> #VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkAllocateDescriptorSets was given a VkDescriptorSetAllocateInfo whose sType is wrong (Anvil code -20001, wrong sType); it must be VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO.")
  EndIf
  If *ai\pNext <> 0 And avkStrictChains()
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkAllocateDescriptorSets was given a pNext chain (Anvil code -20005, no pNext extension is implemented); no set was allocated.")
  EndIf
  If *ai\pSetLayouts = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkAllocateDescriptorSets needs a layout for every requested set (Anvil code -20001, null pSetLayouts).")
  EndIf
  p = avkDpSlot(*ai\descriptorPool)
  If p = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkDpDev[p] <> d
    ProcedureReturn avkFault(#ANVIL_VK_ERR_OWNER, "vkAllocateDescriptorSets was given a descriptor pool from a different VkDevice (Anvil code -20003, wrong parent).")
  EndIf
  For t = 0 To #ANVIL_VK_DESCRIPTOR_TYPES - 1 : need[t] = 0 : Next
  For i = 0 To count - 1
    lay = avkDslSlot(PeekI(*ai\pSetLayouts + i * 8))
    If lay = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
    If avkDslDev[lay] <> d
      ProcedureReturn avkFault(#ANVIL_VK_ERR_OWNER, "vkAllocateDescriptorSets was given a set layout from a different VkDevice (Anvil code -20003, wrong parent).")
    EndIf
    schema = avkSchemaSlot(avkDslSchema[lay])
    For k = 0 To avkSchemaBindings[schema] - 1 : *b = avkSchemaAt(schema, k) : need[*b\type] = need[*b\type] + avkDescShare(*b) : Next
  Next
  If count > avkDpMaxSets[p] - avkDpSetsOut[p]
    ProcedureReturn avkFault(#VK_ERROR_OUT_OF_POOL_MEMORY, "vkAllocateDescriptorSets needs more sets than this pool has left (VkResult -1000069000, VK_ERROR_OUT_OF_POOL_MEMORY); no set was allocated.")
  EndIf
  For t = 0 To #ANVIL_VK_DESCRIPTOR_TYPES - 1
    If need[t] > avkDpCapacity[p * #ANVIL_VK_DESCRIPTOR_TYPES + t] - avkDpOut[p * #ANVIL_VK_DESCRIPTOR_TYPES + t]
      ProcedureReturn avkFault(#VK_ERROR_OUT_OF_POOL_MEMORY, "vkAllocateDescriptorSets needs more descriptors of a type than this pool has left (VkResult -1000069000, VK_ERROR_OUT_OF_POOL_MEMORY); no set was allocated.")
    EndIf
  Next
  For i = 0 To count - 1
    rc = avkDescAllocateOne(d, p, avkDslSchema[avkDslSlot(PeekI(*ai\pSetLayouts + i * 8))], *out + i * 8)
    If rc <> #VK_SUCCESS
      For k = 0 To i - 1 : avkDescClearSet(avkDsSlot(PeekI(*out + k * 8))) : PokeI(*out + k * 8, #VK_NULL_HANDLE) : Next
      ProcedureReturn avkFault(rc, "vkAllocateDescriptorSets found the table of sets or descriptors full (VkResult -1000069000, VK_ERROR_OUT_OF_POOL_MEMORY); no set was allocated.")
    EndIf
  Next
  ProcedureReturn #VK_SUCCESS
EndProcedure

; ======================================================================
;  Updates
; ======================================================================
; One descriptor of a write. What it names must be usable; `idx` is stored to
; only when `commit` is set, after every write of the call was found good.
Procedure.i avkDescWriteBuffer(d.i, t.i, idx.i, *info.VkDescriptorBufferInfo, commit.i)
  Define buf.i = *info\buffer, size.i, off.i = *info\offset, range.i = *info\range
  Define uniform.i = Bool(t = #VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER Or t = #VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER_DYNAMIC)
  If avkDescBufferLive(buf) = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "vkUpdateDescriptorSets was given a VkBuffer handle that is not live, or has no memory bound to it (Anvil code -20002, stale or unbound buffer); nothing was updated.")
  EndIf
  If avkDescBufferDevice(buf) <> d
    ProcedureReturn avkFault(#ANVIL_VK_ERR_OWNER, "vkUpdateDescriptorSets was given a buffer from a different VkDevice from the descriptor set (Anvil code -20003, wrong parent); nothing was updated.")
  EndIf
  If uniform And avkDescBufferUniform(buf) = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkUpdateDescriptorSets was given a buffer that was not created with VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT (Anvil code -20001, missing usage); nothing was updated.")
  EndIf
  If uniform = 0 And avkDescBufferStorage(buf) = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkUpdateDescriptorSets was given a buffer that was not created with VK_BUFFER_USAGE_STORAGE_BUFFER_BIT (Anvil code -20001, missing usage); nothing was updated.")
  EndIf
  size = avkDescBufferSize(buf)
  If off < 0 Or off >= size Or (uniform And (off % #ANVIL_VK_UNIFORM_ALIGN) <> 0) Or (off % #ANVIL_VK_STORAGE_ALIGN) <> 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkUpdateDescriptorSets was given a buffer offset that is negative, past the end of the buffer, or not a multiple of the device's offset alignment (Anvil code -20001, invalid offset); nothing was updated.")
  EndIf
  If range = #VK_WHOLE_SIZE : range = size - off : EndIf
  If range < 1 Or range > size - off Or range > #ANVIL_VK_STORAGE_MAX_RANGE
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkUpdateDescriptorSets was given a buffer range that is empty, exceeds its buffer or the device's limit (Anvil code -20001, invalid range); nothing was updated.")
  EndIf
  If commit : avkDescBuf[idx] = buf : avkDescOffset[idx] = off : avkDescRange[idx] = range : EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkDescWriteImage(d.i, t.i, idx.i, fixed.i, *info.VkDescriptorImageInfo, commit.i)
  Define sampler.i = *info\sampler, view.i = *info\imageView, layout.i = *info\imageLayout & $FFFFFFFF, image.i, img.i, usage.i
  If t = #VK_DESCRIPTOR_TYPE_SAMPLER Or t = #VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER
    If fixed : sampler = fixed : EndIf
    If avkDescSamplerDevice(sampler) = 0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "vkUpdateDescriptorSets was given a VkSampler handle that is not live (Anvil code -20002, stale sampler); nothing was updated.")
    EndIf
    If avkDescSamplerDevice(sampler) <> d
      ProcedureReturn avkFault(#ANVIL_VK_ERR_OWNER, "vkUpdateDescriptorSets was given a sampler from a different VkDevice from the descriptor set (Anvil code -20003, wrong parent); nothing was updated.")
    EndIf
  Else
    sampler = 0
  EndIf
  If t <> #VK_DESCRIPTOR_TYPE_SAMPLER
    If avkDescImageViewDevice(view) = 0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "vkUpdateDescriptorSets was given a VkImageView handle that is not live (Anvil code -20002, stale image view); nothing was updated.")
    EndIf
    If avkDescImageViewDevice(view) <> d
      ProcedureReturn avkFault(#ANVIL_VK_ERR_OWNER, "vkUpdateDescriptorSets was given an image view from a different VkDevice from the descriptor set (Anvil code -20003, wrong parent); nothing was updated.")
    EndIf
    image = avkDescImageViewImage(view) : img = avkImgSlot(image)
    If img = 0 Or avkImgBound[img] = 0 Or AnvilVkImageAddress(image) = 0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "vkUpdateDescriptorSets was given an image view whose image is stale or has no memory bound (Anvil code -20002, stale or unbound image); nothing was updated.")
    EndIf
    usage = #VK_IMAGE_USAGE_SAMPLED_BIT
    If t = #VK_DESCRIPTOR_TYPE_STORAGE_IMAGE : usage = #VK_IMAGE_USAGE_STORAGE_BIT : ElseIf t = #VK_DESCRIPTOR_TYPE_INPUT_ATTACHMENT : usage = #VK_IMAGE_USAGE_INPUT_ATTACHMENT_BIT : EndIf
    If (avkImgUsage[img] & usage) = 0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkUpdateDescriptorSets was given an image that was not created with the usage its descriptor type needs (Anvil code -20001, missing usage); nothing was updated.")
    EndIf
    If t = #VK_DESCRIPTOR_TYPE_STORAGE_IMAGE
      If layout <> #VK_IMAGE_LAYOUT_GENERAL : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "A storage image descriptor needs VK_IMAGE_LAYOUT_GENERAL (Anvil code -20001, invalid layout); nothing was updated.") : EndIf
    ElseIf avkSampledImageLayout(avkImgFormat[img], layout) = 0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "The image descriptor uses a layout unavailable for this format (Anvil code -20001, invalid layout); nothing was updated.")
    EndIf
  Else
    view = 0 : layout = 0
  EndIf
  If commit : avkDescSampler[idx] = sampler : avkDescView[idx] = view : avkDescLayout[idx] = layout : EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkDescWrite(device.i, *w.VkWriteDescriptorSet, commit.i)
  Define d.i = avkDevSlot(device), s.i, schema.i, n.i, k.i, t.i, at.i, rc.i, fixed.i
  Define *b.AvkSchemaBinding, *c.AvkSchemaBinding
  If (*w\sType & $FFFFFFFF) <> #VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkUpdateDescriptorSets was given a VkWriteDescriptorSet whose sType is wrong (Anvil code -20001, wrong sType); it must be VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET.")
  EndIf
  If *w\pNext <> 0 And avkStrictChains()
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkUpdateDescriptorSets was given a pNext chain on its write (Anvil code -20005, no pNext extension is implemented); nothing was updated.")
  EndIf
  s = avkDsSlot(*w\dstSet)
  If s = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "vkUpdateDescriptorSets was given a VkDescriptorSet handle that is not live (Anvil code -20002, stale set); nothing was updated.") : EndIf
  If avkDsDev[s] <> d
    ProcedureReturn avkFault(#ANVIL_VK_ERR_OWNER, "vkUpdateDescriptorSets was given a descriptor set from a different VkDevice (Anvil code -20003, wrong parent); nothing was updated.")
  EndIf
  If avkDsInFlight[s]
    ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkUpdateDescriptorSets was called for a set a submission still uses (Anvil code -20004, resource in use); nothing was updated. Wait on the submission's fence, or call vkDeviceWaitIdle, first.")
  EndIf
  schema = avkSchemaSlot(avkDsSchema[s]) : *b = avkSchemaFind(schema, *w\dstBinding & $FFFFFFFF)
  If *b = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkUpdateDescriptorSets was given a dstBinding this set's layout does not declare (Anvil code -20001, no such binding); nothing was updated.")
  EndIf
  t = avkDescType(*w\descriptorType & $FFFFFFFF) : n = *w\descriptorCount & $FFFFFFFF : at = *w\dstArrayElement & $FFFFFFFF
  If t <> *b\type
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkUpdateDescriptorSets was given a descriptorType different from the type declared for dstBinding (Anvil code -20001, descriptor type mismatch); nothing was updated.")
  EndIf
  If t = #ANVIL_VK_INLINE_TYPE
    ; Bytes, of a block in the set's own memory.
    Define *inline.VkWriteDescriptorSetInlineUniformBlock = avkNext(*w, #VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET_INLINE_UNIFORM_BLOCK)
    If *inline = 0 Or at > *b\bytes Or n > *b\bytes - at Or ((n | at) & 3) : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkUpdateDescriptorSets was given an inline uniform block without data, or past its end; nothing was updated.") : EndIf
    If *inline\dataSize < n : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    If commit : avkCopyRecordedData(avkInternalBase(avkDsInline[s]) + avkDescOffset[avkDsFirst[s] + *b\first] + at, *inline\pData, n) : EndIf
    ProcedureReturn #VK_SUCCESS
  EndIf
  If n < 1 Or at >= *b\count Or n > avkDsCount[s] - *b\first - at
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkUpdateDescriptorSets was given an array element or descriptorCount past the end of the set (Anvil code -20001, invalid range); nothing was updated.")
  EndIf
  at = *b\first + at
  If (avkIsTexelDescriptor(t) And *w\pTexelBufferView = 0) Or (avkIsBufferDescriptor(t) And *w\pBufferInfo = 0) Or (avkIsTexelDescriptor(t) = 0 And avkIsBufferDescriptor(t) = 0 And *w\pImageInfo = 0)
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkUpdateDescriptorSets was given a write without the array its descriptor type needs (Anvil code -20001, missing descriptor information); nothing was updated.")
  EndIf
  For k = 0 To n - 1
    ; What does not fit the binding goes on in the next one, which must be of the same kind.
    *c = avkSchemaOf(schema, at + k)
    If *c <> *b And (*c\type <> *b\type Or *c\stages <> *b\stages Or Bool(*c\samplers <> 0) <> Bool(*b\samplers <> 0))
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkUpdateDescriptorSets runs on into a binding of another type, other stages or other immutable samplers (Anvil code -20001, invalid range); nothing was updated.")
    EndIf
    If avkIsTexelDescriptor(t)
      rc = avkResolveTexelView(PeekI(*w\pTexelBufferView + k * 8), d, t) : If rc < 0 : ProcedureReturn rc : EndIf
      If commit : avkDescView[avkDsFirst[s] + at + k] = PeekI(*w\pTexelBufferView + k * 8) : EndIf
      rc = #VK_SUCCESS
    ElseIf avkIsBufferDescriptor(t)
      rc = avkDescWriteBuffer(d, t, avkDsFirst[s] + at + k, *w\pBufferInfo + k * SizeOf(VkDescriptorBufferInfo), commit)
    Else
      fixed = 0 : If *c\samplers : fixed = avkSchemaSampler[avkSchemaAtSampler[schema] + *c\samplers - 1 + at + k - *c\first] : EndIf
      rc = avkDescWriteImage(d, t, avkDsFirst[s] + at + k, fixed, *w\pImageInfo + k * SizeOf(VkDescriptorImageInfo), commit)
    EndIf
    If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  Next
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkDescCopy(device.i, *copy.VkCopyDescriptorSet, commit.i)
  Define d.i = avkDevSlot(device), src.i, dst.i, n.i, k.i, from.i, into.i, a.i, b.i
  Define *s.AvkSchemaBinding, *t.AvkSchemaBinding, *x.AvkSchemaBinding, *y.AvkSchemaBinding
  If (*copy\sType & $FFFFFFFF) <> #VK_STRUCTURE_TYPE_COPY_DESCRIPTOR_SET
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkUpdateDescriptorSets received a VkCopyDescriptorSet with the wrong sType (Anvil code -20001); nothing was updated.")
  EndIf
  If *copy\pNext <> 0 And avkStrictChains()
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkUpdateDescriptorSets received an unsupported descriptor-copy pNext chain (Anvil code -20005); nothing was updated.")
  EndIf
  src = avkDsSlot(*copy\srcSet) : dst = avkDsSlot(*copy\dstSet)
  If src = 0 Or dst = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkDsDev[src] <> d Or avkDsDev[dst] <> d
    ProcedureReturn avkFault(#ANVIL_VK_ERR_OWNER, "vkUpdateDescriptorSets copy source and destination must belong to the same VkDevice (Anvil code -20003); nothing was updated.")
  EndIf
  If avkDsInFlight[dst]
    ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkUpdateDescriptorSets cannot copy into a descriptor set a submission still uses (Anvil code -20004); nothing was updated.")
  EndIf
  *s = avkSchemaFind(avkSchemaSlot(avkDsSchema[src]), *copy\srcBinding & $FFFFFFFF)
  *t = avkSchemaFind(avkSchemaSlot(avkDsSchema[dst]), *copy\dstBinding & $FFFFFFFF)
  n = *copy\descriptorCount & $FFFFFFFF : a = *copy\srcArrayElement & $FFFFFFFF : b = *copy\dstArrayElement & $FFFFFFFF
  If *s = 0 Or *t = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkUpdateDescriptorSets copy names a binding its set does not have (Anvil code -20001); nothing was updated.") : EndIf
  If *s\type = #ANVIL_VK_INLINE_TYPE And *t\type = #ANVIL_VK_INLINE_TYPE
    If a > *s\bytes Or n > *s\bytes - a Or b > *t\bytes Or n > *t\bytes - b : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkUpdateDescriptorSets copies past the end of an inline uniform block; nothing was updated.") : EndIf
    If commit : avkCopyRecordedData(avkInternalBase(avkDsInline[dst]) + avkDescOffset[avkDsFirst[dst] + *t\first] + b, avkInternalBase(avkDsInline[src]) + avkDescOffset[avkDsFirst[src] + *s\first] + a, n) : EndIf
    ProcedureReturn #VK_SUCCESS
  EndIf
  If n < 1 Or a >= *s\count Or b >= *t\count Or n > avkDsCount[src] - *s\first - a Or n > avkDsCount[dst] - *t\first - b
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkUpdateDescriptorSets copy range exceeds a source or destination set (Anvil code -20001); nothing was updated.")
  EndIf
  a = *s\first + a : b = *t\first + b
  If src = dst And a < b + n And b < a + n
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkUpdateDescriptorSets cannot copy overlapping descriptor ranges within one set (Anvil code -20001); nothing was updated.")
  EndIf
  For k = 0 To n - 1
    *x = avkSchemaOf(avkSchemaSlot(avkDsSchema[src]), a + k) : *y = avkSchemaOf(avkSchemaSlot(avkDsSchema[dst]), b + k)
    If *x\type <> *y\type Or *x\type <> *s\type Or *x\stages <> *s\stages Or *y\stages <> *t\stages Or Bool(*x\samplers <> 0) <> Bool(*s\samplers <> 0) Or Bool(*y\samplers <> 0) <> Bool(*t\samplers <> 0)
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkUpdateDescriptorSets copies between or across bindings of different types, stages or immutable samplers (Anvil code -20001); nothing was updated.")
    EndIf
  Next
  If commit
    For k = 0 To n - 1
      from = avkDsFirst[src] + a + k : into = avkDsFirst[dst] + b + k
      avkDescBuf[into] = avkDescBuf[from] : avkDescOffset[into] = avkDescOffset[from] : avkDescRange[into] = avkDescRange[from]
      If *t\samplers = 0 : avkDescSampler[into] = avkDescSampler[from] : EndIf
      avkDescView[into] = avkDescView[from] : avkDescLayout[into] = avkDescLayout[from]
    Next
  EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

; Where element is that runs past the end of its binding: the next one, from its start.
Procedure avkDescRunOn(set.i, *binding, *element)
  Define s.i = avkDsSlot(set), schema.i, *b.AvkSchemaBinding
  If s = 0 : ProcedureReturn : EndIf
  schema = avkSchemaSlot(avkDsSchema[s]) : *b = avkSchemaFind(schema, PeekI(*binding))
  If *b = 0 Or PeekI(*element) < *b\count Or *b\first + PeekI(*element) >= avkDsCount[s] : ProcedureReturn : EndIf
  schema = avkSchemaOf(schema, *b\first + PeekI(*element)) : PokeI(*element, *b\first + PeekI(*element)) : *b = schema
  PokeI(*binding, *b\number) : PokeI(*element, PeekI(*element) - *b\first)
EndProcedure

; Every write and copy is checked first; then all writes happen, then all copies.
Procedure.i AnvilVkDescriptorSetsUpdate(device.i, writeCount.i, *pWrites, copyCount.i, *pCopies)
  Define pass.i, i.i, rc.i, copies.i = *pCopies
  If avkDevSlot(device) = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If writeCount < 0 Or copyCount < 0 Or (writeCount <> 0 And *pWrites = 0) Or (copyCount <> 0 And copies = 0)
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkUpdateDescriptorSets needs an array for its writes and for its copies (Anvil code -20001, missing array); nothing was updated.")
  EndIf
  For pass = 0 To 1
    For i = 0 To writeCount - 1
      rc = avkDescWrite(device, *pWrites + i * SizeOf(VkWriteDescriptorSet), pass) : If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
    Next
    For i = 0 To copyCount - 1
      rc = avkDescCopy(device, copies + i * SizeOf(VkCopyDescriptorSet), pass) : If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
    Next
  Next
  ProcedureReturn #VK_SUCCESS
EndProcedure

; ======================================================================
;  What a set resolves to, read when work is submitted
; ======================================================================
; The descriptor at element of a binding, or 0.
Procedure.i avkDescAt(set.i, number.i, element.i)
  Define s.i = avkDsSlot(set), *b.AvkSchemaBinding
  If s = 0 : ProcedureReturn 0 : EndIf
  *b = avkSchemaFind(avkSchemaSlot(avkDsSchema[s]), number)
  If *b = 0 Or element < 0 Or element >= *b\count : ProcedureReturn 0 : EndIf
  ProcedureReturn avkDsFirst[s] + *b\first + element
EndProcedure
; The same, when the binding is of that type.
Procedure.i avkDescOfType(set.i, number.i, type.i)
  Define idx.i = avkDescAt(set, number, 0), s.i, *b.AvkSchemaBinding
  If idx = 0 : ProcedureReturn 0 : EndIf
  s = avkDsSlot(set) : *b = avkSchemaFind(avkSchemaSlot(avkDsSchema[s]), number)
  If *b\type <> type : ProcedureReturn 0 : EndIf
  ProcedureReturn idx
EndProcedure
; Address and length of a buffer descriptor of any kind, with its dynamic offset
; from *dynamic (32-bit numbers in the set's order). 0 when it has no live buffer.
Procedure.i avkDescBufferSpan(set.i, number.i, element.i, *dynamic, *base, *length)
  Define idx.i = avkDescAt(set, number, element), s.i = avkDsSlot(set), schema.i, off.i, bytes.i, *b.AvkSchemaBinding
  If idx = 0 : ProcedureReturn 0 : EndIf
  schema = avkSchemaSlot(avkDsSchema[s]) : *b = avkSchemaFind(schema, number)
  If *b\bytes : PokeI(*base, avkInternalBase(avkDsInline[s]) + avkDescOffset[idx]) : PokeI(*length, *b\bytes) : ProcedureReturn 1 : EndIf
  If avkDescBuf[idx] = 0 Or avkDescBufferLive(avkDescBuf[idx]) = 0 : ProcedureReturn 0 : EndIf
  off = avkDescOffset[idx] : bytes = avkDescRange[idx]
  If avkIsDynamicDescriptor(*b\type) And *dynamic <> 0
    off = off + (PeekL(*dynamic + avkSchemaDynamic(schema, *b\first + element) * 4) & $FFFFFFFF)
    If off + bytes > avkDescBufferSize(avkDescBuf[idx]) : bytes = avkDescBufferSize(avkDescBuf[idx]) - off : EndIf
    If bytes < 1 : ProcedureReturn 0 : EndIf
  EndIf
  PokeI(*base, avkDescBufferAddress(avkDescBuf[idx]) + off) : PokeI(*length, bytes)
  ProcedureReturn 1
EndProcedure

Procedure.i AnvilVkDescriptorSetAddress(set.i, binding.i)
  Define base.i, bytes.i
  If avkDescOfType(set, binding, #VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER) = 0 Or avkDescBufferSpan(set, binding, 0, 0, @base, @bytes) = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn base
EndProcedure
Procedure.i AnvilVkDescriptorSetRange(set.i, binding.i)
  Define idx.i = avkDescOfType(set, binding, #VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER)
  If idx = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkDescRange[idx]
EndProcedure
Procedure.i AnvilVkDescriptorSetBuffer(set.i, binding.i)
  Define idx.i = avkDescOfType(set, binding, #VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER)
  If idx = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkDescBuf[idx]
EndProcedure

; Portable lifetime references captured by the same validation pass as the
; backend sample properties. These remain handles, never backend-visible slots.
Structure AnvilVkSampledImageReferences Align #PB_Structure_AlignC
  image.i
  sampler.i
  view.i
  buffer.i             ; instead of the three above for a texel buffer
EndStructure
Declare.i avkTexelBufferSnapshot(view.i, deviceSlot.i, *out.AnvilVkBackendSampledImage, *refs.AnvilVkSampledImageReferences)

; A recorded draw cannot know the execution layout yet. Use a command
; slot to resolve the layout at its render pass, or zero for live queue state.
#ANVIL_VK_SAMPLE_LAYOUT_DEFERRED = -1

; The image and sampler behind descriptor idx, as the backend describes them. A
; descriptor without a sampler leaves the sampler's fields at zero.
Procedure.i avkDescImageSnapshot(idx.i, d.i, *out.AnvilVkBackendSampledImage, *refs.AnvilVkSampledImageReferences, layoutCommand.i, renderOp.i)
  Define sampler.i = avkDescSampler[idx], view.i = avkDescView[idx], image.i, img.i, level.i, baseMip.i, layer.i, mips.i, k.i
  For k = 0 To SizeOf(AnvilVkBackendSampledImage) - 8 Step 8 : PokeI(*out + k, 0) : Next
  If avkDescImageViewDevice(view) <> d Or (sampler <> 0 And avkDescSamplerDevice(sampler) <> d) : ProcedureReturn 0 : EndIf
  image = avkDescImageViewImage(view) : img = avkImgSlot(image)
  If img = 0 Or avkImgDev[img] <> d Or avkImgBound[img] = 0 : ProcedureReturn 0 : EndIf
  mips = avkDescImageViewRange(view, @baseMip, @layer)
  If mips < 1 : ProcedureReturn 0 : EndIf
  If layoutCommand <> #ANVIL_VK_SAMPLE_LAYOUT_DEFERRED And img <= #ANVIL_VK_TRACKED_IMAGES
    For level = baseMip To baseMip + mips - 1
      If avkRenderMipLayout(layoutCommand, img, layer, level, renderOp) <> avkDescLayout[idx] : ProcedureReturn 0 : EndIf
    Next
  EndIf
  *out\base = avkImageSubresourceAddress(image, layer, 0)
  If *out\base = 0 : ProcedureReturn 0 : EndIf
  *out\bytes = avkImgLayerBytes[img]
  *out\baseMip = baseMip : *out\maxMip = baseMip + mips - 1
  *out\layers = avkDescImageViewLayers(view) : *out\layerStride = avkImgLayerStride[img]
  *out\cacheBase = avkImageSubresourceAddress(image, layer, *out\maxMip)
  *out\cacheBytes = *out\base + *out\bytes - *out\cacheBase
  If *out\layers > 1 : *out\cacheBase = *out\base : *out\cacheBytes = (*out\layers - 1) * *out\layerStride + *out\bytes : EndIf
  *out\width = avkImgW[img] : *out\height = avkImgH[img] : *out\pitch = avkImgPitch[img]
  *out\format = avkImageStorageFormat(avkImgFormat[img])
  *out\layout = avkDescLayout[idx]
  *out\tiling = avkImgTiling[img] : *out\backendLayout = avkImgBackendLayout[img]
  *out\paddedWidth = avkImgPaddedW[img] : *out\paddedHeight = avkImgPaddedH[img]
  avkDescViewState(view, *out)
  If sampler : avkDescSamplerState(sampler, *out) : EndIf
  If *refs : *refs\image = image : *refs\sampler = sampler : *refs\view = view : EndIf
  ProcedureReturn 1
EndProcedure

Procedure.i avkSampledImageSnapshot(set.i, binding.i, *out.AnvilVkBackendSampledImage, *refs.AnvilVkSampledImageReferences, layoutCommand.i, renderOp.i)
  Define s.i, idx.i, img.i
  If *refs <> 0
    *refs\image = 0 : *refs\sampler = 0 : *refs\view = 0 : *refs\buffer = 0
  EndIf
  If *out = 0 : ProcedureReturn 0 : EndIf
  s = avkDsSlot(set)
  idx = avkDescOfType(set, binding, #VK_DESCRIPTOR_TYPE_UNIFORM_TEXEL_BUFFER)
  If idx : ProcedureReturn avkTexelBufferSnapshot(avkDescView[idx], avkDsDev[s], *out, *refs) : EndIf
  idx = avkDescOfType(set, binding, #VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER)
  If idx = 0 : ProcedureReturn 0 : EndIf
  If avkDescImageSnapshot(idx, avkDsDev[s], *out, *refs, layoutCommand, renderOp) = 0 : ProcedureReturn 0 : EndIf
  img = avkImgSlot(avkDescImageViewImage(avkDescView[idx]))
  If (avkImgUsage[img] & #VK_IMAGE_USAGE_SAMPLED_BIT) = 0 Or avkSampledImageLayout(avkImgFormat[img], avkDescLayout[idx]) = 0 : ProcedureReturn 0 : EndIf
  If avkUnfilteredFormat(*out\format) And (*out\magFilter = #VK_FILTER_LINEAR Or *out\minFilter = #VK_FILTER_LINEAR) : ProcedureReturn 0 : EndIf
  ProcedureReturn 1
EndProcedure

Procedure.i AnvilVkDescriptorSetSampledImageSnapshot(set.i, binding.i, *out.AnvilVkBackendSampledImage, *refs.AnvilVkSampledImageReferences)
  ProcedureReturn avkSampledImageSnapshot(set,binding,*out,*refs,0,0)
EndProcedure

; Preserve the properties-only API and its refusal behavior.
Procedure.i AnvilVkDescriptorSetSampledImage(set.i, binding.i, *out.AnvilVkBackendSampledImage)
  ProcedureReturn AnvilVkDescriptorSetSampledImageSnapshot(set, binding, *out, 0)
EndProcedure

; The live objects behind a sampled descriptor, for submission retention.
Procedure.i AnvilVkDescriptorSetSampledImageHandle(set.i, binding.i)
  Define idx.i = avkDescOfType(set, binding, #VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER), image.i
  If idx = 0 Or avkDescImageViewDevice(avkDescView[idx]) <> avkDsDev[avkDsSlot(set)] : ProcedureReturn 0 : EndIf
  image = avkDescImageViewImage(avkDescView[idx])
  If avkImgSlot(image) = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn image
EndProcedure
Procedure.i AnvilVkDescriptorSetSamplerHandle(set.i, binding.i)
  Define idx.i = avkDescOfType(set, binding, #VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER)
  If idx = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkDescSampler[idx]
EndProcedure
Procedure.i AnvilVkDescriptorSetImageViewHandle(set.i, binding.i)
  Define idx.i = avkDescOfType(set, binding, #VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER)
  If idx = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkDescView[idx]
EndProcedure
Procedure.i AnvilVkDescriptorSetDeviceSlot(set.i)
  Define s.i = avkDsSlot(set)
  If s = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkDsDev[s]
EndProcedure
; The schema token of a live set, or 0.
Procedure.i avkSetSchema(set.i)
  Define s.i = avkDsSlot(set)
  If s = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkDsSchema[s]
EndProcedure
; Is the binding an inline uniform block?
Procedure.i avkDescInline(set.i, number.i)
  Define s.i = avkDsSlot(set), *b.AvkSchemaBinding
  If s = 0 : ProcedureReturn 0 : EndIf
  *b = avkSchemaFind(avkSchemaSlot(avkDsSchema[s]), number) : If *b = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn Bool(*b\bytes)
EndProcedure
