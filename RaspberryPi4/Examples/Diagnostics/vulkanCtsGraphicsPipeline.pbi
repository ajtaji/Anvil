; The Linux LP64 transport sends this value-only record in ordered chunks.
; All pointers passed to vkCreateGraphicsPipelines are rebuilt on the Pi.
#CQ_GRAPHICS_INLINE_BINDINGS = 4

Structure CqGraphicsWire Align #PB_Structure_AlignC
  cache.q
  layout.q
  render_pass.q
  base_pipeline.q
  modules.q[2]
  flags.l
  subpass.l
  base_index.l
  stage_flags.l[2]
  stages.l[2]
  vertex_flags.l
  binding_count.l
  attribute_count.l
  bindings.VkVertexInputBindingDescription[#CQ_GRAPHICS_INLINE_BINDINGS]
  attributes.VkVertexInputAttributeDescription[#ANVIL_SPV_MAX_ATTRS]
  assembly.l[3]
  raster.l[11]
  present.l
  viewport_flags.l
  viewport.VkViewport
  scissor.VkRect2D
  ms_flags.l
  samples.l
  sample_shading.l
  min_sample_bits.l
  sample_mask.l[2]
  alpha_coverage.l
  alpha_one.l
  blend_flags.l
  logic_enable.l
  logic_op.l
  attachment_count.l
  attachment.VkPipelineColorBlendAttachmentState
  blend_constants.l[4]
  dynamic_flags.l
  dynamic_count.l
  dynamic_states.l[2]
  depth.l[22]
  tess.l[2]
  extra_dynamic_states.l[7]
  extra_attachments.VkPipelineColorBlendAttachmentState[#ANVIL_VK_MAX_COLOR_TARGETS-1]
  extra_bindings.VkVertexInputBindingDescription[#ANVIL_VK_VERTEX_BINDING_SLOTS-#CQ_GRAPHICS_INLINE_BINDINGS]
EndStructure

#CQ_GRAPHICS_VIEWPORT = 1
#CQ_GRAPHICS_SCISSOR = 2
#CQ_GRAPHICS_MASK = 4
#CQ_GRAPHICS_DYNAMIC = 8
#CQ_GRAPHICS_DEPTH = 16
#CQ_GRAPHICS_TESS = 32
Global cqGraphics.CqGraphicsWire, cqGraphicsNext.i, cqGraphicsTotal.i

Procedure.i cqCreateGraphics(device.i, *w.CqGraphicsWire, *out)
  Protected Dim dynamicStates.l[9]
  Protected Dim attachments.VkPipelineColorBlendAttachmentState[#ANVIL_VK_MAX_COLOR_TARGETS]
  Protected ci.VkGraphicsPipelineCreateInfo
  Protected Dim stages.VkPipelineShaderStageCreateInfo[2]
  Protected Dim bindings.VkVertexInputBindingDescription[#ANVIL_VK_VERTEX_BINDING_SLOTS]
  Protected *binding.VkVertexInputBindingDescription
  Protected vi.VkPipelineVertexInputStateCreateInfo, ia.VkPipelineInputAssemblyStateCreateInfo
  Protected vp.VkPipelineViewportStateCreateInfo, rs.VkPipelineRasterizationStateCreateInfo
  Protected ms.VkPipelineMultisampleStateCreateInfo, cb.VkPipelineColorBlendStateCreateInfo
  Protected dyn.VkPipelineDynamicStateCreateInfo, depth.VkPipelineDepthStencilStateCreateInfo
  Protected tess.VkPipelineTessellationStateCreateInfo
  Protected i.i
  PokeI(*out, #VK_NULL_HANDLE)
  If (*w\binding_count & $FFFFFFFF) > #ANVIL_VK_VERTEX_BINDING_SLOTS Or (*w\attribute_count & $FFFFFFFF) > #ANVIL_SPV_MAX_ATTRS Or (*w\dynamic_count & $FFFFFFFF) > 9 Or (*w\attachment_count & $FFFFFFFF) > #ANVIL_VK_MAX_COLOR_TARGETS Or (*w\present & ~$3F)
    ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT
  EndIf
  ci\sType = #VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO
  ci\flags = *w\flags : ci\layout = *w\layout : ci\renderPass = *w\render_pass : ci\subpass = *w\subpass
  ci\basePipelineHandle = *w\base_pipeline : ci\basePipelineIndex = *w\base_index
  ci\stageCount = 2 : ci\pStages = @stages[0]
  If *w\raster[2] And *w\modules[1]=0 : ci\stageCount=1 : EndIf
  For i = 0 To ci\stageCount-1
    stages[i]\sType = #VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO
    stages[i]\flags = *w\stage_flags[i] : stages[i]\stage = *w\stages[i]
    stages[i]\module = *w\modules[i] : stages[i]\pName = "main"
  Next
  vi\sType = #VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO
  vi\flags = *w\vertex_flags
  vi\vertexBindingDescriptionCount = *w\binding_count : vi\vertexAttributeDescriptionCount = *w\attribute_count
  If *w\binding_count > #CQ_GRAPHICS_INLINE_BINDINGS
    For i = 0 To *w\binding_count-1
      If i < #CQ_GRAPHICS_INLINE_BINDINGS
        *binding = @*w\bindings[i]
      Else
        *binding = @*w\extra_bindings[i-#CQ_GRAPHICS_INLINE_BINDINGS]
      EndIf
      bindings[i]\binding = *binding\binding
      bindings[i]\stride = *binding\stride
      bindings[i]\inputRate = *binding\inputRate
    Next
    vi\pVertexBindingDescriptions = @bindings[0]
  ElseIf *w\binding_count
    vi\pVertexBindingDescriptions = @*w\bindings[0]
  EndIf
  If *w\attribute_count : vi\pVertexAttributeDescriptions = @*w\attributes[0] : EndIf
  ci\pVertexInputState = @vi
  ia\sType = #VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO
  ia\flags = *w\assembly[0] : ia\topology = *w\assembly[1] : ia\primitiveRestartEnable = *w\assembly[2]
  ci\pInputAssemblyState = @ia
  rs\sType = #VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO
  For i = 0 To 10 : PokeL(@rs\flags + i*4, *w\raster[i]) : Next
  ci\pRasterizationState = @rs
  If rs\rasterizerDiscardEnable : ProcedureReturn vkCreateGraphicsPipelines(device,*w\cache,1,@ci,0,*out) : EndIf
  vp\sType = #VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO
  vp\flags = *w\viewport_flags : vp\viewportCount = 1 : vp\scissorCount = 1
  If *w\present & #CQ_GRAPHICS_VIEWPORT : vp\pViewports = @*w\viewport : EndIf
  If *w\present & #CQ_GRAPHICS_SCISSOR : vp\pScissors = @*w\scissor : EndIf
  ci\pViewportState = @vp
  ms\sType = #VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO
  ms\flags = *w\ms_flags : ms\rasterizationSamples = *w\samples : ms\sampleShadingEnable = *w\sample_shading
  PokeL(@ms\minSampleShading, *w\min_sample_bits)
  ms\alphaToCoverageEnable = *w\alpha_coverage : ms\alphaToOneEnable = *w\alpha_one
  If *w\present & #CQ_GRAPHICS_MASK : ms\pSampleMask = @*w\sample_mask[0] : EndIf
  ci\pMultisampleState = @ms
  cb\sType = #VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO
  cb\flags = *w\blend_flags : cb\logicOpEnable = *w\logic_enable : cb\logicOp = *w\logic_op
  cb\attachmentCount = *w\attachment_count
  If *w\attachment_count=1
    cb\pAttachments=@*w\attachment
  ElseIf *w\attachment_count>1
    ; The appended wire fields have four-byte alignment.
    For i=0 To SizeOf(VkPipelineColorBlendAttachmentState)-4 Step 4
      PokeL(@attachments[0]+i,PeekL(@*w\attachment+i))
    Next
    For i=0 To (*w\attachment_count-1)*SizeOf(VkPipelineColorBlendAttachmentState)-4 Step 4
      PokeL(@attachments[1]+i,PeekL(@*w\extra_attachments[0]+i))
    Next
    cb\pAttachments=@attachments[0]
  EndIf
  For i = 0 To 3 : PokeL(@cb\blendConstants + i*4, *w\blend_constants[i]) : Next
  ci\pColorBlendState = @cb
  If *w\present & #CQ_GRAPHICS_DYNAMIC
    dyn\sType = #VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO
    dyn\flags = *w\dynamic_flags : dyn\dynamicStateCount = *w\dynamic_count
    If *w\dynamic_count
      dynamicStates[0]=*w\dynamic_states[0] : dynamicStates[1]=*w\dynamic_states[1]
      For i=2 To *w\dynamic_count-1 : dynamicStates[i]=*w\extra_dynamic_states[i-2] : Next
      dyn\pDynamicStates=@dynamicStates[0]
    EndIf
    ci\pDynamicState = @dyn
  EndIf
  If *w\present & #CQ_GRAPHICS_DEPTH
    depth\sType = #VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO
    For i = 0 To 21 : PokeL(@depth\flags + i*4, *w\depth[i]) : Next
    ci\pDepthStencilState = @depth
  EndIf
  If *w\present & #CQ_GRAPHICS_TESS
    tess\sType = #VK_STRUCTURE_TYPE_PIPELINE_TESSELLATION_STATE_CREATE_INFO
    tess\flags = *w\tess[0] : tess\patchControlPoints = *w\tess[1]
    ci\pTessellationState = @tess
  EndIf
  ProcedureReturn vkCreateGraphicsPipelines(device,*w\cache,1,@ci,0,*out)
EndProcedure

Procedure.i cqGraphicsRequest(device.i, req.i, reply.i)
  Protected total.i = PeekL(req+12) & $FFFFFFFF, pos.i = PeekL(req+16) & $FFFFFFFF
  Protected bytes.i = PeekL(req+20) & $FFFFFFFF, i.i, rc.i
  Protected originalBytes.i=OffsetOf(CqGraphicsWire\extra_dynamic_states), extraBytes.i=OffsetOf(CqGraphicsWire\extra_attachments)
  Protected expectedBytes.i,attachments.i,bindings.i
  Protected bindingBytes.i=OffsetOf(CqGraphicsWire\extra_bindings)
  Protected maxBytes.i=bindingBytes+(#ANVIL_VK_VERTEX_BINDING_SLOTS-#CQ_GRAPHICS_INLINE_BINDINGS)*SizeOf(VkVertexInputBindingDescription)
  If (total<originalBytes Or total>maxBytes Or (total & 3)) Or (pos<>0 And total<>cqGraphicsTotal) : ProcedureReturn -1 : EndIf
  If cqDevice = 0 Or device <> cqDevice Or pos <> cqGraphicsNext Or pos >= total
    ProcedureReturn -1
  EndIf
  If bytes = 0 Or (bytes & 3) Or bytes > #CQ_REQUEST_BYTES-40 Or bytes > total-pos : ProcedureReturn -1 : EndIf
  For i = 0 To bytes-4 Step 4 : PokeL(@cqGraphics + pos+i, PeekL(req+40+i)) : Next
  cqGraphicsTotal=total : cqGraphicsNext = pos + bytes
  PokeL(reply+8,#VK_SUCCESS) : PokeL(reply+12,0)
  If cqGraphicsNext < total : ProcedureReturn 16 : EndIf
  cqGraphicsNext = 0 : cqGraphicsTotal=0
  If (cqGraphics\dynamic_count & $FFFFFFFF)>9 : ProcedureReturn -1 : EndIf
  expectedBytes=originalBytes
  attachments=avkU32(@cqGraphics\attachment_count)
  If attachments>#ANVIL_VK_MAX_COLOR_TARGETS : ProcedureReturn -1 : EndIf
  bindings=avkU32(@cqGraphics\binding_count)
  If bindings>#ANVIL_VK_VERTEX_BINDING_SLOTS : ProcedureReturn -1 : EndIf
  If bindings>#CQ_GRAPHICS_INLINE_BINDINGS
    expectedBytes=bindingBytes+(bindings-#CQ_GRAPHICS_INLINE_BINDINGS)*SizeOf(VkVertexInputBindingDescription)
  ElseIf attachments>1
    expectedBytes=extraBytes+(attachments-1)*SizeOf(VkPipelineColorBlendAttachmentState)
  ElseIf cqGraphics\dynamic_count>2
    expectedBytes=originalBytes+(cqGraphics\dynamic_count-2)*4
  EndIf
  If total<>expectedBytes : ProcedureReturn -1 : EndIf
  rc = cqCreateGraphics(device,@cqGraphics,reply+16)
  PokeL(reply+8,rc)
  ProcedureReturn 24
EndProcedure
