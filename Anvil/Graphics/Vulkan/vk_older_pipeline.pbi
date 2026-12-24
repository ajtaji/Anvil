; Render passes, framebuffers, graphics pipelines and draws of the older path
; (vk_sizes.pbi).
; SPDX-License-Identifier: MIT

CompilerIf #ANVIL_VK_GENERAL = 0

; The pass being closed for the second time (vk_late_inputs.pbi), or zero.
Global avkLateOp.i

; A fragment whose stored value is a typed arithmetic graph is no longer one
; of the five legacy single-source shapes. This is an observation for gates
; and diagnostics only; resource validation uses the independent flags below.
#ANVIL_SPV_COLOUR_IR = 5

Global Dim avkShIrLive.a[193]
Global Dim avkShInCount.i[#ANVIL_VK_MAX_SHADER_MODULES + 1]
Global Dim avkShOutCount.i[#ANVIL_VK_MAX_SHADER_MODULES + 1]
Global Dim avkShPosAttr.i[#ANVIL_VK_MAX_SHADER_MODULES + 1]
Global Dim avkShIntegerFormat.i[(#ANVIL_VK_MAX_SHADER_MODULES + 1) * #ANVIL_VK_MAX_COLOR_TARGETS]    ; per output Location: its integer class or 0
Global Dim avkShWritesMask.a[#ANVIL_VK_MAX_SHADER_MODULES + 1]     ; the fragment shader writes gl_SampleMask
Global Dim avkShPushNeed.a[#ANVIL_VK_MAX_SHADER_MODULES + 1]       ; a bit per push word it reads
Global Dim avkShOutMask.a[#ANVIL_VK_MAX_SHADER_MODULES + 1]        ; the Locations a fragment shader writes
Global Dim avkShColourSrc.i[#ANVIL_VK_MAX_SHADER_MODULES + 1]
Global Dim avkShColourIdx.i[#ANVIL_VK_MAX_SHADER_MODULES + 1]
Global Dim avkShPush.i[#ANVIL_VK_MAX_SHADER_MODULES + 1]
Global Dim avkShUniform.i[#ANVIL_VK_MAX_SHADER_MODULES + 1]
Global Dim avkShUniformBytes.i[#ANVIL_VK_MAX_SHADER_MODULES+1]
Global Dim avkShUniformSet.i[#ANVIL_VK_MAX_SHADER_MODULES + 1]
Global Dim avkShUniformBinding.i[#ANVIL_VK_MAX_SHADER_MODULES + 1]
Global Dim avkShSample.i[#ANVIL_VK_MAX_SHADER_MODULES + 1]
Global Dim avkShEmpty.a[#ANVIL_VK_MAX_SHADER_MODULES + 1]          ; a fragment entry point that only returns
Global Dim avkShSampleSet.i[#ANVIL_VK_MAX_SHADER_MODULES + 1]
Global Dim avkShSampleBinding.i[#ANVIL_VK_MAX_SHADER_MODULES + 1]
Global Dim avkShSampleType.i[#ANVIL_VK_MAX_SHADER_MODULES + 1]     ; the VkDescriptorType behind it
Global Dim avkShSampleCoord.i[#ANVIL_VK_MAX_SHADER_MODULES + 1]
Global Dim avkShUsesVarying.a[#ANVIL_VK_MAX_SHADER_MODULES + 1]
Global Dim avkShInComp.i[(#ANVIL_VK_MAX_SHADER_MODULES + 1) * #ANVIL_SPV_MAX_ATTRS]
Global Dim avkShOutComp.i[(#ANVIL_VK_MAX_SHADER_MODULES + 1) * #ANVIL_SPV_MAX_VARYINGS]
Global Dim avkShOutSrc.i[(#ANVIL_VK_MAX_SHADER_MODULES + 1) * #ANVIL_SPV_MAX_VARYINGS]
Global Dim avkShConst.i[(#ANVIL_VK_MAX_SHADER_MODULES + 1) * 4]
Global Dim avkRpLive.a[#ANVIL_VK_MAX_RENDER_PASSES + 1]
Global Dim avkRpGen.i[#ANVIL_VK_MAX_RENDER_PASSES + 1]
Global Dim avkRpFormat.i[#ANVIL_VK_MAX_RENDER_PASSES + 1]
Global Dim avkPipeSignature.AvkRenderPassSignature[#ANVIL_VK_MAX_PIPELINES + 1]

Global Dim avkRpDepthLoad.i[#ANVIL_VK_MAX_RENDER_PASSES + 1]
Global Dim avkRpDepthStore.i[#ANVIL_VK_MAX_RENDER_PASSES + 1]
Global Dim avkRpStencilLoad.i[#ANVIL_VK_MAX_RENDER_PASSES + 1]
Global Dim avkRpStencilStore.i[#ANVIL_VK_MAX_RENDER_PASSES + 1]
Global Dim avkRpDepthInitial.i[#ANVIL_VK_MAX_RENDER_PASSES + 1]
Global Dim avkRpDepthFinal.i[#ANVIL_VK_MAX_RENDER_PASSES + 1]
Global Dim avkRpInFlight.i[#ANVIL_VK_MAX_RENDER_PASSES + 1]

Structure AvkFramebufferColorViews Align #PB_Structure_AlignC
  count.i
  view.i[#ANVIL_VK_MAX_COLOR_TARGETS*2+1]
EndStructure

Global Dim avkFbColorViews.AvkFramebufferColorViews[#ANVIL_VK_MAX_FRAMEBUFFERS + 1]
Global Dim avkFbLive.a[#ANVIL_VK_MAX_FRAMEBUFFERS + 1]
Global Dim avkFbGen.i[#ANVIL_VK_MAX_FRAMEBUFFERS + 1]
Global Dim avkFbRp.i[#ANVIL_VK_MAX_FRAMEBUFFERS + 1]
Global Dim avkFbRpHandle.i[#ANVIL_VK_MAX_FRAMEBUFFERS + 1]
Global Dim avkFbResolveView.i[#ANVIL_VK_MAX_FRAMEBUFFERS+1]
Global Dim avkFbResolveIndex.i[#ANVIL_VK_MAX_FRAMEBUFFERS+1]
Global Dim avkCbDepthTarget.AnvilVkBackendDepthTarget[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]
Global Dim avkFbLayers.i[#ANVIL_VK_MAX_FRAMEBUFFERS + 1]
Global Dim avkPipeSubpass.i[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipeRp.i[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipeBindCount.i[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipeBindStride.i[(#ANVIL_VK_MAX_PIPELINES + 1) * #ANVIL_VK_MAX_BINDINGS]

; Difference from the compact backend binding index to its public slot.
Global Dim avkPipeBindSlotDelta.i[(#ANVIL_VK_MAX_PIPELINES + 1) * #ANVIL_VK_MAX_BINDINGS]
Global Dim avkPipeBindBytes.i[(#ANVIL_VK_MAX_PIPELINES + 1) * #ANVIL_VK_MAX_BINDINGS]
Global Dim avkPipeBindAlignment.a[(#ANVIL_VK_MAX_PIPELINES + 1) * #ANVIL_VK_MAX_BINDINGS]
Global Dim avkPipeBindRate.i[(#ANVIL_VK_MAX_PIPELINES + 1) * #ANVIL_VK_MAX_BINDINGS]
Global Dim avkPipeAttrBinding.i[(#ANVIL_VK_MAX_PIPELINES + 1) * #ANVIL_SPV_MAX_ATTRS]
Global Dim avkPipeAttrCount.i[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipePosAttr.i[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipeVaryCount.i[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipeVaryDrop.i[#ANVIL_VK_MAX_PIPELINES + 1]      ; a bit per vertex output Location nobody reads
Global Dim avkPipeColourSrc.i[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipeColourIdx.i[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipeUsesPush.a[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipePushNeed.a[#ANVIL_VK_MAX_PIPELINES + 1]      ; a bit per push word its shader reads
Global Dim avkPipeUsesUniform.a[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipeUsesSample.a[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipeUsesVarying.a[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipeUniformBinding.i[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipeUniformSet.i[#ANVIL_VK_MAX_PIPELINES+1]
Global Dim avkPipeSampleType.i[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipeSampleCoord.i[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipeViewX.i[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipeViewY.i[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipeViewW.i[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipeViewH.i[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipeViewDepth.q[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipeStencil.AnvilVkStencilState[#ANVIL_VK_MAX_PIPELINES+1]
Global Dim avkPipeDynamicStencil.i[#ANVIL_VK_MAX_PIPELINES+1]
Global Dim avkPipeSampleMask.i[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipeRasterSamples.i[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipeDepthBias.a[#ANVIL_VK_MAX_PIPELINES+1]
Global Dim avkPipeBiasConstant.l[#ANVIL_VK_MAX_PIPELINES+1]
Global Dim avkPipeBiasSlope.l[#ANVIL_VK_MAX_PIPELINES+1]
Global Dim avkPipeOutMask.a[#ANVIL_VK_MAX_PIPELINES + 1]       ; the color Locations its fragment shader writes
Global Dim avkPipeBlendEquation.AnvilVkBlendEquation[#ANVIL_VK_MAX_PIPELINES+1]
Global Dim avkPipeBlendMode.i[#ANVIL_VK_MAX_PIPELINES + 1]
Global Dim avkPipeAttrComp.i[(#ANVIL_VK_MAX_PIPELINES + 1) * #ANVIL_SPV_MAX_ATTRS]
Global Dim avkPipeAttrEncoding.a[(#ANVIL_VK_MAX_PIPELINES + 1) * #ANVIL_SPV_MAX_ATTRS]
Global Dim avkPipeShaderInputComp.i[(#ANVIL_VK_MAX_PIPELINES + 1) * #ANVIL_SPV_MAX_ATTRS]
Global Dim avkPipeAttrOffset.i[(#ANVIL_VK_MAX_PIPELINES + 1) * #ANVIL_SPV_MAX_ATTRS]
Global Dim avkPipeVaryComp.i[(#ANVIL_VK_MAX_PIPELINES + 1) * #ANVIL_SPV_MAX_VARYINGS]
Global Dim avkPipeVarySrc.i[(#ANVIL_VK_MAX_PIPELINES + 1) * #ANVIL_SPV_MAX_VARYINGS]
Global Dim avkPipeConst.i[(#ANVIL_VK_MAX_PIPELINES + 1) * 4]

; The per-command-buffer recording state lives in vk_command.pbi, beside
; the rest of it, so that one reset procedure clears all of it. This file
; fills it and reads it back at submit time.
;
; The push-constant block handed to the backend is staged here, because
; the backend needs an address and a recorded command must not point at
; a caller's stack frame that is long gone by the time it is submitted.
; One closed record plus pointer-owned payload per recorded draw. No pointer in
; the list aliases current command-buffer bind state, and later draws cannot
; overwrite earlier push, binding or sampled-image records.
Global Dim avkFlightDrawSlot.i[#ANVIL_VK_OLDER_DRAWS + 1]
Global Dim avkFlightDraw.AnvilVkBackendDraw[#ANVIL_VK_OLDER_DRAWS + 1]
Global Dim avkFlightBinding.AnvilVkBackendBinding[(#ANVIL_VK_OLDER_DRAWS + 1) * #ANVIL_VK_MAX_BINDINGS]
Global Dim avkFlightPush.l[(#ANVIL_VK_OLDER_DRAWS + 1) * 4]
Global Dim avkFlightSample.AnvilVkBackendSampledImage[#ANVIL_VK_OLDER_DRAWS + 1]
Global avkFlightDrawList.AnvilVkBackendDrawList
Global avkFlightDrawCount.i = 0
Global avkFlightLedgerCommitted.i = 0
Global avkFlightDrawPreparedCb.i = 0
Global avkFlightDrawOwnerCb.i = 0

Structure AvkRecordedColorClears Align #PB_Structure_AlignC
  value.i[#ANVIL_VK_MAX_COLOR_TARGETS]
  high.i[#ANVIL_VK_MAX_COLOR_TARGETS]
EndStructure

Global Dim avkCbColorClears.AvkRecordedColorClears[#ANVIL_VK_MAX_COMMAND_BUFFERS+1]

Structure AvkPreparedRenderPass Align #PB_Structure_AlignC
  framebuffer.i
  renderPass.i
  colorView.i
  colorImage.i
  depth.AnvilVkBackendDepthTarget
  colorPass.AnvilVkBackendColorPass
  views.i[#ANVIL_VK_MAX_COLOR_TARGETS*2+1]
  viewCount.i
  drawFirst.i
  late.i                ; closed again from memory when its turn comes
  list.AnvilVkBackendDrawList
EndStructure

Global Dim avkPreparedPass.AvkPreparedRenderPass[#ANVIL_VK_HEAVY_OPS+1]

; Generation-tagged handles are resolved once during whole-list preflight.
; Retain and release use only these captured slots, including the memory slot
; behind each buffer/image. Rewriting or recycling a descriptor can therefore
; never redirect completion to a different generation. Repeated slots remain
; repeated in the ledger so aliases increment and decrement additively.
Global Dim avkFlightPipe.i[#ANVIL_VK_OLDER_DRAWS + 1]
Global Dim avkFlightSet.i[#ANVIL_VK_OLDER_DRAWS + 1]
Global Dim avkFlightSampleSet.i[#ANVIL_VK_OLDER_DRAWS + 1]
Global Dim avkFlightTargetImage.i[#ANVIL_VK_OLDER_DRAWS + 1]
Global Dim avkFlightTargetMem.i[#ANVIL_VK_OLDER_DRAWS + 1]
Global Dim avkFlightVertexBuf.i[(#ANVIL_VK_OLDER_DRAWS + 1) * #ANVIL_VK_MAX_BINDINGS]
Global Dim avkFlightVertexMem.i[(#ANVIL_VK_OLDER_DRAWS + 1) * #ANVIL_VK_MAX_BINDINGS]
Global Dim avkFlightIndexBuf.i[#ANVIL_VK_OLDER_DRAWS + 1]
Global Dim avkFlightIndexMem.i[#ANVIL_VK_OLDER_DRAWS + 1]
Global Dim avkFlightUniformBuf.i[#ANVIL_VK_OLDER_DRAWS + 1]
Global Dim avkFlightUniformMem.i[#ANVIL_VK_OLDER_DRAWS + 1]
Global Dim avkFlightSampleImage.i[#ANVIL_VK_OLDER_DRAWS + 1]
Global Dim avkFlightSampleBuf.i[#ANVIL_VK_OLDER_DRAWS + 1]
Global Dim avkFlightSampleMem.i[#ANVIL_VK_OLDER_DRAWS + 1]
Global Dim avkFlightSampler.i[#ANVIL_VK_OLDER_DRAWS + 1]
Global Dim avkFlightSampleView.i[#ANVIL_VK_OLDER_DRAWS + 1]

Structure AvkViewportRect
  x.i
  y.i
  width.i
  height.i
  depth.q
EndStructure

Global avkLayerDraw.AnvilVkBackendDraw
Global avkLayerList.AnvilVkBackendDrawList

Procedure.i AnvilVkPipelineBindingCount(pipe.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn 0 : EndIf
  ProcedureReturn avkPipeBindCount[pipe]
EndProcedure

Procedure.i avkPipePublicBinding(pipe.i, binding.i)
  ProcedureReturn binding + avkPipeBindSlotDelta[pipe * #ANVIL_VK_MAX_BINDINGS + binding]
EndProcedure

; Prepare every render operation before the queue can commit the flight.
Procedure.i avkRenderOpsPreflight(c.i,validateDraws.i)
  Define op.i=avkCbOpHead[c], rc.i, *pass.AvkPreparedRenderPass
  While op
    If avkOpKind[op]=#ANVIL_VK_OP_DRAW_PASS Or avkOpKind[op]=#ANVIL_VK_OP_RENDER_CLEAR
      rc=avkPassAttachmentsPreflight(op)
      If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
      *pass=@avkPreparedPass[op]
      If avkOpKind[op]=#ANVIL_VK_OP_DRAW_PASS
        rc=avkDrawListPreflight(c,op)
      Else
        rc=avkClearPassValidate(*pass)
      EndIf
      If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
      If validateDraws And *pass\list\drawCount And *pass\late=0
        rc=avkRenderDrawsValidate(*pass)
        If rc<>#VK_SUCCESS
          ProcedureReturn avkFault(rc,"The backend refused a prepared draw before the ordered submission began.")
        EndIf
      EndIf
    EndIf
    op=avkOpNext[op]
  Wend
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkResolveViewRef(view.i,deviceSlot.i,delta.i)
  Protected rv.i=avkIvSlot(view)
  If rv=0 Or avkIvDev[rv]<>deviceSlot : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  avkIvInFlight[rv]=avkIvInFlight[rv]+delta
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure avkDrawListRetain(c.i)
  If avkFlightDrawCount < 1 Or avkFlightLedgerCommitted <> 0 Or avkFlightDrawPreparedCb <> c Or avkFlightActive = 0 Or avkFlightCb <> c
    ProcedureReturn
  EndIf
  avkDrawLedger(0,avkFlightDrawCount,1)
  avkFlightDrawOwnerCb = c
  avkFlightDrawPreparedCb = 0
  avkFlightLedgerCommitted = 1
EndProcedure

; Release only captured slots. There is deliberately no descriptor lookup in
; this procedure: completion cannot follow a rewritten set to a replacement
; buffer, image, view or sampler generation.
Procedure avkDrawListRelease(c.i)
  If avkFlightLedgerCommitted = 0 Or avkFlightDrawOwnerCb <> c Or avkFlightActive = 0 Or avkFlightCb <> c
    ProcedureReturn
  EndIf
  avkDrawLedger(0,avkFlightDrawCount,-1)
  avkFlightLedgerCommitted = 0
  avkFlightDrawOwnerCb = 0
  avkFlightDrawPreparedCb = 0
  avkFlightDrawCount = 0
  avkFlightDrawList\drawCount = 0
  avkFlightDrawList\draws = 0
  avkFlightDrawList\colorPass = 0
EndProcedure

; Drop only an uncommitted closure. Once retain has committed the ledger, the
; owning flight must release it through avkDrawListRelease with the same CB.
Procedure avkDrawListDiscard()
  If avkFlightLedgerCommitted <> 0
    ProcedureReturn
  EndIf
  avkFlightDrawPreparedCb = 0
  avkFlightDrawOwnerCb = 0
  avkFlightDrawCount = 0
  avkFlightDrawList\drawCount = 0
  avkFlightDrawList\draws = 0
  avkFlightDrawList\colorPass = 0
EndProcedure

; Vertex-only pipelines rasterize on layer zero. Attachment operations apply
; to every selected layer. Keep the description stable through asynchronous
; completion, and resume the next operation from the queue's flight cursor.
Procedure.i avkSubmitRenderSlice(op.i,*more)
  Protected *pass.AvkPreparedRenderPass=@avkPreparedPass[op], *record.AvkRecordedRenderPass=@avkRecordedPass[op]
  Protected fb.i=*pass\framebuffer,iv.i=*pass\colorView,img.i=*pass\colorImage
  Protected n.i=*pass\list\drawCount,slot.i,draw.i,base.i,job.i
  Protected layout.AnvilVkBackendTargetLayout
  If avkFbLayers[fb]<=1
    If n : ProcedureReturn avkDrawListSubmit(*pass) : EndIf
    ProcedureReturn avkRenderClearSubmit(op)
  EndIf
  If avkFlightRenderOp<>op
    avkFlightRenderOp=op
    avkFlightLayer=0 : avkFlightLayerDrawIndex=0 : avkFlightLayerStarted=0
    job=avkValidateLayerPass(*pass)
    If job<>#ANVIL_VK_JOB_DONE : ProcedureReturn job : EndIf
  EndIf
  While avkFlightLayer<avkFbLayers[fb]
    base=avkViewAddress(iv)+avkFlightLayer*avkImgLayerStride[img]
    While avkFlightLayerDrawIndex<n
      draw=*pass\drawFirst+avkFlightLayerDrawIndex
      avkFlightLayerDrawIndex+1 : slot=avkFlightDrawSlot[draw]
      If avkFlightDraw[draw]\kind=#ANVIL_VK_RENDER_OP_CLEAR_RECT
        If avkFlightLayer<avkRecordedDraw[slot]\clearBaseLayer Or avkFlightLayer>=avkRecordedDraw[slot]\clearBaseLayer+avkRecordedDraw[slot]\clearLayerCount : Continue : EndIf
      ElseIf avkFlightLayer<>0
        Continue
      EndIf
      avkCopyRecordedData(@avkLayerDraw,@avkFlightDraw[draw],SizeOf(AnvilVkBackendDraw))
      avkLayerDraw\targetBase=base
      If avkFlightLayerStarted : avkLayerDraw\loadColor=1 : EndIf
      If avkLayerDraw\kind=#ANVIL_VK_RENDER_OP_CLEAR_RECT And avkFullLayerRect(fb,avkLayerDraw\clearRectW,avkLayerDraw\clearRectH)
        avkLayerDraw\targetLayout\clearHigh=avkLayerDraw\clearRectHigh
        job=avkBackendSubmitTargetClear(base,avkImgLayerBytes[img],avkImgW[img],avkImgH[img],avkTargetPitch(img),avkLayerDraw\clearRectBgra,0,@avkLayerDraw\targetLayout)
      Else
        avkLayerList\drawCount=1 : avkLayerList\draws=@avkLayerDraw
        job=avkBackendSubmitDraw(@avkLayerList)
      EndIf
      If job=#ANVIL_VK_JOB_DONE Or job=#ANVIL_VK_JOB_PENDING
        avkFlightLayerStarted=1 : avkFlightBackendAttempted=1 : PokeI(*more,1)
      EndIf
      ProcedureReturn job
    Wend
    job=#ANVIL_VK_JOB_DONE
    If avkFlightLayerStarted=0 And *record\loadColor=0
      avkTargetLayout(img,@layout) : layout\clearHigh=*record\clearHigh
      job=avkBackendSubmitTargetClear(base,avkImgLayerBytes[img],avkImgW[img],avkImgH[img],avkTargetPitch(img),*record\clearWord,0,@layout)
      If job=#ANVIL_VK_JOB_DONE Or job=#ANVIL_VK_JOB_PENDING : avkFlightBackendAttempted=1 : EndIf
    EndIf
    avkFlightLayer=avkFlightLayer+1 : avkFlightLayerDrawIndex=0 : avkFlightLayerStarted=0
    If job<>#ANVIL_VK_JOB_DONE
      PokeI(*more,Bool(avkFlightLayer<avkFbLayers[fb])) : ProcedureReturn job
    EndIf
  Wend
  ProcedureReturn #ANVIL_VK_JOB_DONE
EndProcedure

; Close a late pass from memory. The commands ahead of it have completed. An
; indirect draw may turn out empty, so the pass can end with fewer draws than
; it reserved; those own nothing.
Procedure.i avkCloseLatePass(c.i,op.i)
  Define *pass.AvkPreparedRenderPass=@avkPreparedPass[op]
  Define first.i=*pass\drawFirst,count.i=*pass\list\drawCount,total.i=avkFlightDrawCount,rc.i
  If *pass\late=0 : ProcedureReturn #VK_SUCCESS : EndIf
  avkDrawLedger(first,count,-1) : avkDrawLedgerForget(first,count)
  *pass\list\drawCount=0 : *pass\list\draws=0
  avkLateOp=op : rc=avkDrawListPreflight(c,op) : avkLateOp=0
  avkFlightDrawCount=total : avkFlightDrawPreparedCb=0
  If rc=#VK_SUCCESS
    avkDrawLedger(first,*pass\list\drawCount,1)
    ProcedureReturn #VK_SUCCESS
  EndIf
  avkDrawLedgerForget(first,count)
  ; Nothing is outstanding, so the flight can be released.
  avkFlightBackendAttempted=0 : avkFlightComplete(0)
  ProcedureReturn #VK_ERROR_DEVICE_LOST
EndProcedure

Procedure avkRenderPassRefs(c.i,delta.i)
  Define op.i=avkCbOpHead[c], i.i, fb.i, rp.i, view.i
  Define *pass.AvkPreparedRenderPass
  While op
    If avkOpKind[op]=#ANVIL_VK_OP_DRAW_PASS Or avkOpKind[op]=#ANVIL_VK_OP_RENDER_CLEAR
      *pass=@avkPreparedPass[op]
      fb=*pass\framebuffer : rp=*pass\renderPass
      avkFbInFlight[fb]=avkFbInFlight[fb]+delta
      avkRpInFlight[rp]=avkRpInFlight[rp]+delta
      For i=0 To *pass\viewCount-1
        view=*pass\views[i]
        avkIvInFlight[view]=avkIvInFlight[view]+delta
      Next
    EndIf
    op=avkOpNext[op]
  Wend
EndProcedure

; Resolve a transfer source both while recording and immediately before
; submission. The handle, generation, binding, usage, owner and exact range
; are checked every time; recording never turns a resource into a borrowed
; raw address that can survive destruction or slot reuse.
Procedure.i avkCopyBufferResolve(buffer.i, deviceSlot.i, offset.i, bytes.i, *baseOut, alignment.i)
  Define b.i
  Define base.i
  If *baseOut <> 0 : PokeI(*baseOut, 0) : EndIf
  b = avkBufSlot(buffer)
  If b = 0 Or avkBufDev[b] <> deviceSlot Or avkBufBound[b] = 0 : ProcedureReturn 0 : EndIf
  If (avkBufUsage[b] & #VK_BUFFER_USAGE_TRANSFER_SRC_BIT) = 0 : ProcedureReturn 0 : EndIf
  If offset < 0 Or bytes < 1 Or offset > avkBufSize[b] Or bytes > (avkBufSize[b] - offset) : ProcedureReturn 0 : EndIf
  base = AnvilVkBufferAddress(buffer)
  If alignment < 1 Or (alignment & (alignment - 1)) <> 0 : ProcedureReturn 0 : EndIf
  If base = 0 Or ((base + offset) % alignment) <> 0 : ProcedureReturn 0 : EndIf
  If *baseOut <> 0 : PokeI(*baseOut, base + offset) : EndIf
  ProcedureReturn 1
EndProcedure

; Resource and range contract for transfer-scoped buffer memory barriers.
; Unlike a copy, a barrier does not require a particular usage bit.
Procedure.i avkBufferBarrierResolve(buffer.i, deviceSlot.i, offset.i, bytes.i, *actualBytes)
  Define b.i
  Define count.i
  If *actualBytes <> 0 : PokeI(*actualBytes, 0) : EndIf
  b = avkBufSlot(buffer)
  If b = 0 Or avkBufDev[b] <> deviceSlot Or avkBufBound[b] = 0 : ProcedureReturn 0 : EndIf
  If offset < 0 Or offset >= avkBufSize[b] : ProcedureReturn 0 : EndIf
  count = bytes
  If count = #VK_WHOLE_SIZE : count = avkBufSize[b] - offset : EndIf
  If count < 1 Or count > avkBufSize[b] - offset : ProcedureReturn 0 : EndIf
  If AnvilVkBufferAddress(buffer) = 0 : ProcedureReturn 0 : EndIf
  If *actualBytes <> 0 : PokeI(*actualBytes, count) : EndIf
  ProcedureReturn 1
EndProcedure

Procedure.i avkRpSlot(h.i)
  Define s.i
  s = avkTokenShape(h, #ANVIL_VK_TYPE_RENDER_PASS, #ANVIL_VK_MAX_RENDER_PASSES)
  If s = 0 Or avkRpLive[s] = 0 Or avkRpGen[s] <> avkTokenGen(h) : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure

Procedure.i avkFbSlot(h.i)
  Define s.i
  s = avkTokenShape(h, #ANVIL_VK_TYPE_FRAMEBUFFER, #ANVIL_VK_MAX_FRAMEBUFFERS)
  If s = 0 Or avkFbLive[s] = 0 Or avkFbGen[s] <> avkTokenGen(h) : ProcedureReturn 0 : EndIf
  ProcedureReturn s
EndProcedure

; ======================================================================
;  SHADER MODULES
; ======================================================================
Procedure.i avkShIrDecoration(*m.AvkIrModule, id.i, kind.i)
  Define i.i
  Define *d.AvkIrDecoration
  i = 0
  While i < *m\decorationCount
    *d = avkIrDecorationAt(*m, i)
    If *d\sourceId = id And *d\member = -1 And *d\kind = kind
      ProcedureReturn *d\value
    EndIf
    i = i + 1
  Wend
  ProcedureReturn -1
EndProcedure

Procedure.i avkShIrComponents(*m.AvkIrModule, variableId.i)
  Define *v.AvkIrVariable = avkIrFindVariable(*m, variableId)
  Define *p.AvkIrType
  If *v = 0 : ProcedureReturn 0 : EndIf
  *p = avkIrFindType(*m, *v\pointerType)
  If *p = 0 Or *p\kind <> #ANVIL_IR_TYPE_POINTER : ProcedureReturn 0 : EndIf
  ProcedureReturn avkIrFloatLanes(*m, *p\pointeeType)
EndProcedure

Procedure.i avkShIrPointerSelection(*m.AvkIrModule, pointerId.i, *variableOut, *memberOut)
  Define *v.AvkIrVariable = avkIrFindVariable(*m, pointerId)
  Define *n.AvkIrNode
  Define *c.AvkIrConstant
  If *v <> 0
    PokeI(*variableOut, *v\sourceId)
    PokeI(*memberOut, -1)
    ProcedureReturn *v\pointerType
  EndIf
  *n = avkIrFindNode(*m, pointerId)
  If *n = 0 Or *n\kind <> #ANVIL_IR_OP_ACCESS_CHAIN : ProcedureReturn 0 : EndIf
  *v = avkIrFindVariable(*m, *n\operand0)
  *c = avkIrFindConstant(*m, *n\operand1)
  If *v = 0 Or *c = 0 : ProcedureReturn 0 : EndIf
  PokeI(*variableOut, *v\sourceId)
  PokeI(*memberOut, *c\word0)
  ProcedureReturn *n\resultType
EndProcedure

Procedure.i avkShIrInputIndex(*m.AvkIrModule, variableId.i)
  ProcedureReturn avkShIrDecoration(*m, variableId, #ANVIL_IR_DEC_LOCATION)
EndProcedure

Procedure avkShIrBuildLive(*m.AvkIrModule, rootId.i)
  Define i.i
  Define k.i
  Define changed.i
  Define id.i
  Define *n.AvkIrNode
  i = 0
  While i < 193 : avkShIrLive[i] = 0 : i = i + 1 : Wend
  If rootId > 0 And rootId < 193 : avkShIrLive[rootId] = 1 : EndIf
  ; Every stored value counts, one per output.
  For i = 0 To *m\nodeCount - 1
    *n = avkIrNodeAt(*m, i)
    If *n\kind = #ANVIL_IR_OP_STORE And *n\operand1 > 0 And *n\operand1 < 193 : avkShIrLive[*n\operand1] = 1 : EndIf
  Next
  changed = 1
  While changed <> 0
    changed = 0
    i = 0
    While i < *m\nodeCount
      *n = avkIrNodeAt(*m, i)
      If *n\sourceId > 0 And *n\sourceId < 193 And avkShIrLive[*n\sourceId] <> 0
        k = 0
        While k < *n\operandCount
          id = avkIrOperand(*n, k)
          If id > 0 And id < 193 And avkShIrLive[id] = 0
            avkShIrLive[id] = 1
            changed = 1
          EndIf
          k = k + 1
        Wend
      EndIf
      i = i + 1
    Wend
  Wend
EndProcedure

; Derive the fragment interface and every runtime resource independently from
; immutable typed IR. Arithmetic can combine a varying with one resource, so
; an exclusive "colour source" is insufficient for correctness.
Procedure.i avkShIrSummarizeFragment(slot.i)
  Define *m.AvkIrModule = @avkShIr[slot]\module
  Define *v.AvkIrVariable
  Define *n.AvkIrNode
  Define *load.AvkIrNode
  Define *c.AvkIrConstant
  Define *lane.AvkIrConstant
  Define i.i
  Define k.i
  Define location.i
  Define comps.i
  Define variableId.i
  Define member.i
  Define valueId.i
  Define outputVariableId.i
  Define base.i
  Define storeCount.i
  Dim stored.i[#ANVIL_VK_MAX_COLOR_TARGETS]

  avkShOutMask[slot] = 0 : avkShWritesMask[slot] = 0 : avkShPushNeed[slot] = 0
  For k = 0 To #ANVIL_VK_MAX_COLOR_TARGETS - 1 : avkShIntegerFormat[slot * #ANVIL_VK_MAX_COLOR_TARGETS + k] = 0 : Next
  avkShInCount[slot] = 0
  avkShOutCount[slot] = 0
  avkShPosAttr[slot] = -1
  avkShColourSrc[slot] = #ANVIL_SPV_COLOUR_IR
  avkShColourIdx[slot] = -1
  avkShPush[slot] = 0
  avkShUniform[slot] = 0
  avkShUniformBytes[slot]=0
  avkShUniformSet[slot] = -1
  avkShUniformBinding[slot] = -1
  avkShSample[slot] = 0
  avkShSampleSet[slot] = -1
  avkShSampleBinding[slot] = -1
  avkShSampleType[slot] = #VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER
  avkShSampleCoord[slot] = -1
  avkShUsesVarying[slot] = 0
  base = slot * #ANVIL_SPV_MAX_ATTRS
  k = 0
  While k < #ANVIL_SPV_MAX_ATTRS
    avkShInComp[base + k] = 0
    k = k + 1
  Wend
  base = slot * #ANVIL_SPV_MAX_VARYINGS
  k = 0
  While k < #ANVIL_SPV_MAX_VARYINGS
    avkShOutComp[base + k] = 0
    avkShOutSrc[base + k] = -1
    k = k + 1
  Wend
  base = slot * 4
  k = 0
  While k < 4
    avkShConst[base + k] = 0
    k = k + 1
  Wend

  ; The executable interface is rooted at the stored output values. SPIR-V
  ; may legally retain declared inputs and dead loads which do not contribute
  ; to them; advertising those dead inputs to the backend would make its
  ; strict target validation reject an otherwise unchanged legacy shader.
  i = 0 : valueId = 0 : outputVariableId = 0
  While i < *m\nodeCount
    *n = avkIrNodeAt(*m, i)
    If *n\kind = #ANVIL_IR_OP_STORE
      valueId = *n\operand1
      member = -1
      avkShIrPointerSelection(*m, *n\operand0, @outputVariableId, @member)
      If avkShIrDecoration(*m, outputVariableId, #ANVIL_IR_DEC_BUILTIN) = #ANVIL_IR_BUILTIN_SAMPLE_MASK
        avkShWritesMask[slot] = 1
      Else
        If storeCount >= #ANVIL_VK_MAX_COLOR_TARGETS : ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED : EndIf
        stored[storeCount] = outputVariableId : storeCount = storeCount + 1
      EndIf
    EndIf
    i = i + 1
  Wend
  avkShIrBuildLive(*m, valueId)

  i = 0
  While i < *m\variableCount
    *v = avkIrVariableAt(*m, i)
    location = avkShIrDecoration(*m, *v\sourceId, #ANVIL_IR_DEC_LOCATION)
    If location >= 0
      comps = avkShIrComponents(*m, *v\sourceId)
      Define isStored.i = 0
      For k = 0 To storeCount - 1 : If stored[k] = *v\sourceId : isStored = 1 : EndIf : Next
      If *v\storageClass = #ANVIL_IR_STORAGE_OUTPUT And isStored
        If location >= #ANVIL_VK_MAX_COLOR_TARGETS : ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED : EndIf
        Define *pointer.AvkIrType = avkIrFindType(*m, *v\pointerType)
        If *pointer = 0 : ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED : EndIf
        Define *scalar.AvkIrType = avkIrFindType(*m, *pointer\pointeeType)
        Define integerLanes.i = avkIrNumericLanes(*m, *pointer\pointeeType, #ANVIL_IR_TYPE_INT)
        If integerLanes
          comps = integerLanes
          If *scalar\kind = #ANVIL_IR_TYPE_VECTOR : *scalar = avkIrFindType(*m, *scalar\componentType) : EndIf
          avkShIntegerFormat[slot * #ANVIL_VK_MAX_COLOR_TARGETS + location] = #VK_FORMAT_R32_UINT
          If *scalar\signedness : avkShIntegerFormat[slot * #ANVIL_VK_MAX_COLOR_TARGETS + location] = #VK_FORMAT_R32_SINT : EndIf
        EndIf
      EndIf
      If comps < 1 Or location >= #ANVIL_SPV_MAX_ATTRS
        ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED
      EndIf
      If *v\storageClass = #ANVIL_IR_STORAGE_INPUT And avkShIrLive[*v\sourceId] <> 0
        avkShInComp[(slot * #ANVIL_SPV_MAX_ATTRS) + location] = comps
        If avkShInCount[slot] < location + 1 : avkShInCount[slot] = location + 1 : EndIf
      ElseIf *v\storageClass = #ANVIL_IR_STORAGE_OUTPUT And isStored
        avkShOutMask[slot] = avkShOutMask[slot] | (1 << location)
        avkShOutComp[(slot * #ANVIL_SPV_MAX_VARYINGS) + location] = comps
        If avkShOutCount[slot] < location + 1 : avkShOutCount[slot] = location + 1 : EndIf
      EndIf
    EndIf
    i = i + 1
  Wend

  ; Live loads name push/uniform use. A sampled image is counted only by the sample
  ; operation, not merely because its semantic handle was loaded.
  i = 0
  While i < *m\nodeCount
    *n = avkIrNodeAt(*m, i)
    If *n\sourceId > 0 And avkShIrLive[*n\sourceId] <> 0 And *n\kind = #ANVIL_IR_OP_LOAD
      variableId = 0 : member = -1
      If avkShIrPointerSelection(*m, *n\operand0, @variableId, @member) <> 0
        *v = avkIrFindVariable(*m, variableId)
        If *v <> 0 And *v\storageClass = #ANVIL_IR_STORAGE_PUSH_CONSTANT
          Define pushOffset.i = avkIrBlockScalarOffset(*m,variableId,member)
          If pushOffset >= 0 And pushOffset < #ANVIL_VK_PUSH_BYTES
            avkShPushNeed[slot] = avkShPushNeed[slot] | (1 << (pushOffset / 4))
          Else
            If member<>0 Or avkIrBlockVec4Offset(*m,variableId,member)<>0 : ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED : EndIf
            avkShPushNeed[slot] = #ANVIL_VK_ALL_PUSH_WORDS
          EndIf
          avkShPush[slot] = 1
        ElseIf *v <> 0 And *v\storageClass = #ANVIL_IR_STORAGE_UNIFORM
          Define offset.i=avkIrBlockVec4Offset(*m,variableId,member)
          If offset<0 Or offset>#ANVIL_VK_FRAGMENT_UBO_BYTES-16 : ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED : EndIf
          If avkShUniformBytes[slot]<offset+16 : avkShUniformBytes[slot]=offset+16 : EndIf
          avkShUniform[slot] = 1
          avkShUniformSet[slot] = avkShIrDecoration(*m, variableId, #ANVIL_IR_DEC_DESCRIPTOR_SET)
          avkShUniformBinding[slot] = avkShIrDecoration(*m, variableId, #ANVIL_IR_DEC_BINDING)
        ElseIf *v <> 0 And *v\storageClass = #ANVIL_IR_STORAGE_INPUT
          If avkShIrDecoration(*m, variableId, #ANVIL_IR_DEC_LOCATION) >= 0
            avkShUsesVarying[slot] = 1
          EndIf
        EndIf
      EndIf
    ElseIf *n\sourceId > 0 And avkShIrLive[*n\sourceId] <> 0 And (*n\kind = #ANVIL_IR_OP_IMAGE_SAMPLE_IMPLICIT_LOD Or *n\kind = #ANVIL_IR_OP_IMAGE_FETCH)
      avkShSample[slot] = 1
      If *n\kind = #ANVIL_IR_OP_IMAGE_FETCH : avkShSampleType[slot] = #VK_DESCRIPTOR_TYPE_UNIFORM_TEXEL_BUFFER : EndIf
      *load = avkIrFindNode(*m, *n\operand0)
      If *load <> 0 And *load\kind = #ANVIL_IR_OP_IMAGE : *load = avkIrFindNode(*m, *load\operand0) : EndIf
      If *load = 0 Or *load\kind <> #ANVIL_IR_OP_LOAD
        ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED
      EndIf
      variableId = 0 : member = -1
      If avkShIrPointerSelection(*m, *load\operand0, @variableId, @member) = 0
        ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED
      EndIf
      avkShSampleSet[slot] = avkShIrDecoration(*m, variableId, #ANVIL_IR_DEC_DESCRIPTOR_SET)
      avkShSampleBinding[slot] = avkShIrDecoration(*m, variableId, #ANVIL_IR_DEC_BINDING)
      ; A computed coordinate has no single legacy input index. Its typed
      ; dependencies remain live and the backend consumes their actual value.
      avkShSampleCoord[slot] = -1
      *load = avkIrFindNode(*m, *n\operand1)
      If *load <> 0 And *load\kind = #ANVIL_IR_OP_LOAD
        variableId = 0 : member = -1
        If avkShIrPointerSelection(*m, *load\operand0, @variableId, @member) <> 0
          avkShSampleCoord[slot] = avkShIrInputIndex(*m, variableId)
        EndIf
      EndIf
    EndIf
    i = i + 1
  Wend

  ; Preserve the five observable legacy source names only when the final store
  ; is exactly that shape. A computed graph is #ANVIL_SPV_COLOUR_IR even when
  ; it happens to read one of the same resources.
  If storeCount <> 1 Or avkShWritesMask[slot] : ProcedureReturn #VK_SUCCESS : EndIf
  *n = avkIrFindNode(*m, valueId)
  If *n <> 0 And *n\kind = #ANVIL_IR_OP_LOAD
    variableId = 0 : member = -1
    If avkShIrPointerSelection(*m, *n\operand0, @variableId, @member) <> 0
      *v = avkIrFindVariable(*m, variableId)
      If *v <> 0 And *v\storageClass = #ANVIL_IR_STORAGE_INPUT And avkShIrDecoration(*m, variableId, #ANVIL_IR_DEC_LOCATION) >= 0
        avkShColourSrc[slot] = #ANVIL_SPV_COLOUR_VARYING
        avkShColourIdx[slot] = avkShIrInputIndex(*m, variableId)
      ElseIf *v <> 0 And *v\storageClass = #ANVIL_IR_STORAGE_PUSH_CONSTANT
        avkShColourSrc[slot] = #ANVIL_SPV_COLOUR_PUSH
        avkShColourIdx[slot] = 0
      ElseIf *v <> 0 And *v\storageClass = #ANVIL_IR_STORAGE_UNIFORM
        avkShColourSrc[slot] = #ANVIL_SPV_COLOUR_UNIFORM
        avkShColourIdx[slot] = 0
      EndIf
    EndIf
  ElseIf *n <> 0 And *n\kind = #ANVIL_IR_OP_IMAGE_SAMPLE_IMPLICIT_LOD And avkShSampleCoord[slot] >= 0
    avkShColourSrc[slot] = #ANVIL_SPV_COLOUR_SAMPLED
    avkShColourIdx[slot] = avkShSampleCoord[slot]
  Else
    *c = avkIrFindConstant(*m, valueId)
    If *c <> 0 And *c\componentCount = 4
      avkShColourSrc[slot] = #ANVIL_SPV_COLOUR_CONST
      k = 0
      While k < 4
        *lane = avkIrFindConstant(*m, avkIrConstantComponent(*c, k))
        If *lane = 0 Or *lane\wordCount <> 1 : ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED : EndIf
        avkShConst[(slot * 4) + k] = *lane\word0
        k = k + 1
      Wend
    EndIf
  EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

; A graphics module of the older path: read, checked and kept as typed IR at once.
Procedure.i avkOlderShaderModule(d.i, *code, bytes.i, *out)
  Define s.i, rc.i, k.i, base.i
  rc = AnvilVkSpirvWalkIr(*code, bytes)
  If rc <> #ANVIL_VK_OK : ProcedureReturn rc : EndIf
  s = 1
  While s <= #ANVIL_VK_MAX_SHADER_IRS And avkShLive[s] <> 0 : s = s + 1 : Wend
  If s > #ANVIL_VK_MAX_SHADER_IRS : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  rc = AnvilVkSpirvIrAdapt(@avkShIr[s])
  If rc <> #ANVIL_IR_OK
    ProcedureReturn avkFault(#VK_ERROR_INITIALIZATION_FAILED, "vkCreateShaderModule could not retain the accepted SPIR-V as verified typed IR (VkResult -3, VK_ERROR_INITIALIZATION_FAILED); no shader module was published and the adapter's last-error fields identify the semantic record that failed.")
  EndIf
  avkShGen[s] = avkNextGen(avkShGen[s])
  avkShDev[s] = d
  If avkShIr[s]\module\stage = #ANVIL_IR_STAGE_VERTEX
    avkShStage[s] = 0
  Else
    avkShStage[s] = 4
  EndIf
  avkShOutMask[s] = 0 : avkShWritesMask[s] = 0 : avkShPushNeed[s] = 0
  avkShEmpty[s] = Bool(avkShStage[s] = 4 And AnvilVkSpirvFragmentIsEmpty())
  avkShWords[s] = bytes / 4
  avkShInstr[s] = AnvilVkSpirvInstructions()
  avkShInCount[s] = AnvilVkSpirvInputCount()
  avkShOutCount[s] = 0
  avkShPosAttr[s] = AnvilVkSpirvPositionAttr()
  avkShColourSrc[s] = AnvilVkSpirvColourSource()
  avkShColourIdx[s] = AnvilVkSpirvColourIndex()
  avkShPush[s] = AnvilVkSpirvUsesPushConstants()
  avkShUniform[s] = AnvilVkSpirvUsesUniformBlock()
  avkShUniformSet[s] = AnvilVkSpirvUniformSet()
  avkShUniformBinding[s] = AnvilVkSpirvUniformBinding()
  avkShSample[s] = AnvilVkSpirvUsesSampledImage()
  avkShSampleSet[s] = AnvilVkSpirvSampleSet()
  avkShSampleBinding[s] = AnvilVkSpirvSampleBinding()
  avkShSampleType[s] = #VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER
  avkShSampleCoord[s] = AnvilVkSpirvSampleCoordInput()
  base = s * #ANVIL_SPV_MAX_ATTRS
  k = 0
  While k < #ANVIL_SPV_MAX_ATTRS
    avkShInComp[base + k] = AnvilVkSpirvInputComponents(k)
    k = k + 1
  Wend
  base = s * #ANVIL_SPV_MAX_VARYINGS
  k = 0
  While k < #ANVIL_SPV_MAX_VARYINGS
    avkShOutComp[base + k] = 0
    avkShOutSrc[base + k] = -1
    k = k + 1
  Wend
  ; Stored under its Location, whatever the order of the Stores.
  For k = 0 To AnvilVkSpirvOutputCount() - 1
    Define outputLocation.i = AnvilVkSpirvOutputLocation(k)
    If outputLocation >= 0 And outputLocation < #ANVIL_SPV_MAX_VARYINGS
      avkShOutComp[base + outputLocation] = AnvilVkSpirvOutputComponents(k)
      avkShOutSrc[base + outputLocation] = AnvilVkSpirvOutputSourceAttr(k)
      If avkShOutCount[s] < outputLocation + 1 : avkShOutCount[s] = outputLocation + 1 : EndIf
    EndIf
  Next
  base = s * 4
  k = 0
  While k < 4
    avkShConst[base + k] = AnvilVkSpirvColourConstant(k)
    k = k + 1
  Wend
  If avkShIr[s]\module\stage = #ANVIL_IR_STAGE_FRAGMENT And avkShEmpty[s] = 0
    rc = avkShIrSummarizeFragment(s)
    If rc <> #VK_SUCCESS
      avkShIr[s]\valid = 0
      ProcedureReturn avkFault(#VK_ERROR_INITIALIZATION_FAILED, "vkCreateShaderModule could not derive a complete fragment interface and resource summary from verified typed IR (VkResult -3, VK_ERROR_INITIALIZATION_FAILED); no shader module was published.")
    EndIf
  EndIf
  avkShIrGen[s] = avkShGen[s]
  avkShLive[s] = 1
  PokeI(*out, avkToken(#ANVIL_VK_TYPE_SHADER_MODULE, s, avkShGen[s]))
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i AnvilVkShaderModuleIr(module.i)
  Define s.i = avkShSlot(module)
  If s > #ANVIL_VK_MAX_SHADER_IRS : ProcedureReturn 0 : EndIf
  If s = 0 : ProcedureReturn 0 : EndIf
  If avkShIrGen[s] <> avkShGen[s] Or avkShIr[s]\valid = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn @avkShIr[s]\module
EndProcedure

Procedure.i AnvilVkShaderModuleIrGeneration(module.i)
  Define s.i = avkShSlot(module)
  If s > #ANVIL_VK_MAX_SHADER_IRS : ProcedureReturn 0 : EndIf
  If s = 0 Or avkShIr[s]\valid = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkShIrGen[s]
EndProcedure

Procedure.i avkLayHasBinding(lay.i,setNumber.i,binding.i,descriptorType.i)
  If lay < 1 Or lay > #ANVIL_VK_MAX_LAYOUTS Or avkLayLive[lay] = 0 : ProcedureReturn 0 : EndIf
  If setNumber<0 Or setNumber>=avkLaySetCount[lay] : ProcedureReturn 0 : EndIf
  ProcedureReturn avkSchemaHas(avkLaySchema[lay*#ANVIL_VK_MAX_BOUND_SETS+setNumber],binding,descriptorType,#VK_SHADER_STAGE_FRAGMENT_BIT)
EndProcedure

Procedure.i avkCbMatchesPipeSet(c.i,p.i,setNumber.i)
  ProcedureReturn Bool(avkSetForPipe(c,0,p,setNumber)<>0)
EndProcedure

Procedure.i avkCbMatchesPipe(c.i,p.i)
  If avkPipeUsesUniform[p] And avkCbMatchesPipeSet(c,p,avkPipeUniformSet[p])=0 : ProcedureReturn 0 : EndIf
  If avkPipeUsesSample[p] And avkCbMatchesPipeSet(c,p,avkPipeSampleSet[p])=0 : ProcedureReturn 0 : EndIf
  ProcedureReturn 1
EndProcedure

; ======================================================================
;  RENDER PASS
; ======================================================================
Procedure avkRenderPassSignatureCopy(*dst.AvkRenderPassSignature, *src.AvkRenderPassSignature)
  Define i.i
  For i=0 To *src\colorTargetCount-2
    *dst\extraColorFormat[i]=*src\extraColorFormat[i]
  Next
  *dst\colorTargetCount = *src\colorTargetCount
  *dst\samples = *src\samples
  *dst\depthFormat = *src\depthFormat
  *dst\depthFlags = *src\depthFlags
  *dst\format = *src\format
  *dst\attachmentFlags = *src\attachmentFlags
  *dst\subpassFlags = *src\subpassFlags
  *dst\subpassCount = *src\subpassCount
  *dst\dependencyCount = *src\dependencyCount
  avkCopyRecordedData(@*dst\dependencies[0],@*src\dependencies[0],*src\dependencyCount*SizeOf(VkSubpassDependency))
EndProcedure

Procedure.i avkRenderPassSignatureEqual(*a.AvkRenderPassSignature, *b.AvkRenderPassSignature)
  Define i.i
  If *a\colorTargetCount<>*b\colorTargetCount Or *a\subpassCount<>*b\subpassCount Or *a\dependencyCount<>*b\dependencyCount : ProcedureReturn 0 : EndIf
  For i=0 To *a\colorTargetCount-2
    If *a\extraColorFormat[i]<>*b\extraColorFormat[i] : ProcedureReturn 0 : EndIf
  Next
  For i=0 To *a\dependencyCount*7-1
    If *a\dependencies[i]<>*b\dependencies[i] : ProcedureReturn 0 : EndIf
  Next
  ProcedureReturn Bool(*a\samples = *b\samples And *a\depthFormat = *b\depthFormat And *a\depthFlags = *b\depthFlags And *a\format = *b\format And *a\attachmentFlags = *b\attachmentFlags And *a\subpassFlags = *b\subpassFlags)
EndProcedure

Procedure.i avkDepthAttachmentLayout(layout.i)
  Select layout
    Case #VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL, #VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL, #VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, #VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, #VK_IMAGE_LAYOUT_GENERAL, #VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL
      ProcedureReturn 1
  EndSelect
  ProcedureReturn 0
EndProcedure

Procedure.i avkColorAttachmentLayout(layout.i)
  Select layout
    Case #VK_IMAGE_LAYOUT_GENERAL, #VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, #VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, #VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, #VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL
      ProcedureReturn 1
  EndSelect
  ProcedureReturn 0
EndProcedure

Procedure.i avkValidateRenderColor(*att.VkAttachmentDescription,*resolve.VkAttachmentDescription)
  If *resolve
    If *att\samples<>#VK_SAMPLE_COUNT_4_BIT Or *att\format<>*resolve\format : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  EndIf
  If avkColorAttachmentFormat(*att\format & $FFFFFFFF) = 0
    ProcedureReturn avkFault(#VK_ERROR_FORMAT_NOT_SUPPORTED,"The selected backend cannot render into this attachment format.")
  EndIf
  If *att\samples<>#VK_SAMPLE_COUNT_1_BIT
    If *att\samples<>#VK_SAMPLE_COUNT_4_BIT Or (avkImageSampleCounts(*att\format,#VK_IMAGE_TILING_OPTIMAL,#VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT) & #VK_SAMPLE_COUNT_4_BIT)=0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED,"The attachment sample count is unavailable for this render pass.")
    EndIf
  EndIf
  Select avkU32(@*att\loadOp)
    Case #VK_ATTACHMENT_LOAD_OP_CLEAR, #VK_ATTACHMENT_LOAD_OP_DONT_CARE
      ; An unspecified initial color can use the tile clear path.
    Case #VK_ATTACHMENT_LOAD_OP_LOAD
      If (avkBackendCaps() & #ANVIL_VK_CAP_ATTACHMENT_LOAD) = 0
        ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "This backend cannot load a color attachment.")
      EndIf
    Default
      ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "Unknown color attachment load operation.")
  EndSelect
  ; The backend may store the attachment when its final contents are unspecified.
  If (*att\storeOp & $FFFFFFFF) <> #VK_ATTACHMENT_STORE_OP_STORE And (*att\storeOp & $FFFFFFFF) <> #VK_ATTACHMENT_STORE_OP_DONT_CARE
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED,"The colour attachment requires a Vulkan 1.0 store operation.")
  EndIf
  Define initial.i=avkU32(@*att\initialLayout)
  If initial=#VK_IMAGE_LAYOUT_UNDEFINED
    If avkU32(@*att\loadOp)=#VK_ATTACHMENT_LOAD_OP_LOAD
      ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED,"A color attachment LOAD requires a defined initial image layout.")
    EndIf
  ElseIf avkColorAttachmentLayout(initial)=0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED,"The color attachment initial layout is unavailable.")
  EndIf
  If avkColorAttachmentLayout(avkU32(@*att\finalLayout))=0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED,"The color attachment final layout is unavailable.")
  EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure avkSnapshotRenderColor(*target.AvkRenderPassColorAttachment,index.i,*att.VkAttachmentDescription,resolveIndex.i,*resolve.VkAttachmentDescription)
  *target\attachment=index : *target\resolveAttachment=resolveIndex
  *target\format=avkU32(@*att\format)
  *target\loadOp=avkU32(@*att\loadOp) : *target\storeOp=avkU32(@*att\storeOp)
  *target\initialLayout=avkU32(@*att\initialLayout) : *target\finalLayout=avkU32(@*att\finalLayout)
  *target\resolveClear=0
  If *resolve
    *target\resolveInitialLayout=avkU32(@*resolve\initialLayout) : *target\resolveFinalLayout=avkU32(@*resolve\finalLayout)
    *target\resolveClear=Bool(*resolve\loadOp=#VK_ATTACHMENT_LOAD_OP_CLEAR)
  EndIf
EndProcedure

Procedure.i avkClaimRenderPass(deviceSlot.i)
  Define s.i=1
  While s<=#ANVIL_VK_MAX_RENDER_PASSES And avkRpLive[s] : s=s+1 : Wend
  If s>#ANVIL_VK_MAX_RENDER_PASSES : ProcedureReturn 0 : EndIf
  avkRpGen[s]=avkNextGen(avkRpGen[s]) : avkRpDev[s]=deviceSlot
  avkRpSignature[s]\subpassCount=1 : avkRpSignature[s]\dependencyCount=0
  avkRpLive[s]=1
  ProcedureReturn s
EndProcedure

Procedure.i avkValidateRenderResolve(*resolve.VkAttachmentDescription)
  If *resolve\samples<>#VK_SAMPLE_COUNT_1_BIT Or avkU32(@*resolve\loadOp)>#VK_ATTACHMENT_LOAD_OP_DONT_CARE Or avkU32(@*resolve\storeOp)>#VK_ATTACHMENT_STORE_OP_DONT_CARE
    ProcedureReturn #ANVIL_VK_ERR_ARGS
  EndIf
  If *resolve\loadOp=#VK_ATTACHMENT_LOAD_OP_LOAD And *resolve\initialLayout=#VK_IMAGE_LAYOUT_UNDEFINED
    ProcedureReturn #ANVIL_VK_ERR_ARGS
  EndIf
  If *resolve\initialLayout<>#VK_IMAGE_LAYOUT_UNDEFINED And avkColorAttachmentLayout(*resolve\initialLayout)=0
    ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED
  EndIf
  If avkColorAttachmentLayout(*resolve\finalLayout)=0 : ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED : EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkValidateRenderDepth(*depth.VkAttachmentDescription,*depthRef.VkAttachmentReference)
  If *depthRef\layout<>#VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL And *depthRef\layout<>#VK_IMAGE_LAYOUT_GENERAL And *depthRef\layout<>#VK_IMAGE_LAYOUT_DEPTH_STENCIL_READ_ONLY_OPTIMAL : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If AnvilVkImageFormatSupport(*depth\format,#VK_IMAGE_TYPE_2D,#VK_IMAGE_TILING_OPTIMAL,#VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT,0)<>#VK_SUCCESS : ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED : EndIf
  If *depth\samples<>#VK_SAMPLE_COUNT_1_BIT And *depth\samples<>#VK_SAMPLE_COUNT_4_BIT : ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED : EndIf
  If (avkImageSampleCounts(*depth\format,#VK_IMAGE_TILING_OPTIMAL,#VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT) & *depth\samples)=0 : ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED : EndIf
  If avkU32(@*depth\loadOp)>#VK_ATTACHMENT_LOAD_OP_DONT_CARE Or avkU32(@*depth\storeOp)>#VK_ATTACHMENT_STORE_OP_DONT_CARE : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If *depth\format=#VK_FORMAT_D24_UNORM_S8_UINT
    If avkU32(@*depth\stencilLoadOp)>#VK_ATTACHMENT_LOAD_OP_DONT_CARE Or avkU32(@*depth\stencilStoreOp)>#VK_ATTACHMENT_STORE_OP_DONT_CARE : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    If *depth\stencilLoadOp=#VK_ATTACHMENT_LOAD_OP_LOAD And *depth\initialLayout=#VK_IMAGE_LAYOUT_UNDEFINED : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  EndIf
  If *depth\initialLayout=#VK_IMAGE_LAYOUT_UNDEFINED
    If *depth\loadOp=#VK_ATTACHMENT_LOAD_OP_LOAD : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  ElseIf avkDepthAttachmentLayout(*depth\initialLayout)=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS
  EndIf
  If avkDepthAttachmentLayout(*depth\finalLayout)=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure avkSnapshotRenderDepth(s.i,index.i,*depth.VkAttachmentDescription)
  avkRpDepthIndex[s]=index
  avkRpSignature[s]\depthFormat=0 : avkRpSignature[s]\depthFlags=0
  If *depth
    avkRpSignature[s]\depthFormat=*depth\format : avkRpSignature[s]\depthFlags=*depth\flags
    avkRpDepthInitial[s]=*depth\initialLayout : avkRpDepthFinal[s]=*depth\finalLayout
    avkRpDepthLoad[s]=*depth\loadOp : avkRpDepthStore[s]=*depth\storeOp
    avkRpStencilLoad[s]=#VK_ATTACHMENT_LOAD_OP_DONT_CARE : avkRpStencilStore[s]=#VK_ATTACHMENT_STORE_OP_DONT_CARE
    If *depth\format=#VK_FORMAT_D24_UNORM_S8_UINT
      avkRpStencilLoad[s]=*depth\stencilLoadOp : avkRpStencilStore[s]=*depth\stencilStoreOp
    EndIf
  EndIf
EndProcedure

Procedure.i avkRenderPassCreateAttachments(device.i, count.i, *att.VkAttachmentDescription, *sub.VkSubpassDescription, *out)
  Define colorIndex.i, depthIndex.i=-1, *depth.VkAttachmentDescription, *depthRef.VkAttachmentReference
  Define resolveIndex.i=-1, *resolve.VkAttachmentDescription, *resolveRef.VkAttachmentReference
  Define d.i
  Define s.i
  Define ref.i
  If *out = 0 Or *att = 0 Or *sub = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*out, #VK_NULL_HANDLE)
  d = avkDevSlot(device)
  If d = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If count<1 Or count>3 Or *sub\colorAttachmentCount<>1 Or *sub\pColorAttachments=0 : ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED : EndIf
  colorIndex=avkU32(*sub\pColorAttachments)
  If colorIndex>=count : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  *depthRef=*sub\pDepthStencilAttachment
  If *depthRef
    If avkU32(*depthRef)=$FFFFFFFF : *depthRef=0 : EndIf
  EndIf
  *resolveRef=*sub\pResolveAttachments
  If *resolveRef
    resolveIndex=avkU32(*resolveRef)
    If resolveIndex=$FFFFFFFF : resolveIndex=-1 : EndIf
  EndIf
  If resolveIndex>=0
    If (avkBackendCaps() & #ANVIL_VK_CAP_COLOR_RESOLVE_4X)=0
      ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT,"This render pass needs a four-sample color attachment and one resolve attachment.")
    EndIf
    If resolveIndex>=count Or resolveIndex=colorIndex : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    If *resolveRef\layout<>#VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL And *resolveRef\layout<>#VK_IMAGE_LAYOUT_GENERAL
      ProcedureReturn #ANVIL_VK_ERR_ARGS
    EndIf
    *resolve=*att+resolveIndex*SizeOf(VkAttachmentDescription)
    Define resolveRc.i=avkValidateRenderResolve(*resolve)
    If resolveRc<>#VK_SUCCESS : ProcedureReturn resolveRc : EndIf
  EndIf
  If *depthRef
    depthIndex=avkU32(*depthRef)
    If depthIndex>=count Or depthIndex=colorIndex Or depthIndex=resolveIndex : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    *depth=*att+depthIndex*SizeOf(VkAttachmentDescription)
    Define depthRc.i=avkValidateRenderDepth(*depth,*depthRef)
    If depthRc<>#VK_SUCCESS : ProcedureReturn depthRc : EndIf
  EndIf
  If count<>1+Bool(*depth)+Bool(*resolve) : ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED : EndIf
  *att=*att+colorIndex*SizeOf(VkAttachmentDescription)
  If *depth
    If *depth\samples<>*att\samples : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  EndIf
  Define rc.i=avkValidateRenderColor(*att,*resolve)
  If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
  If (*sub\pipelineBindPoint & $FFFFFFFF) <> #VK_PIPELINE_BIND_POINT_GRAPHICS
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateRenderPass was given a subpass whose bind point is not VK_PIPELINE_BIND_POINT_GRAPHICS (Anvil code -20005, unsupported bind point); there is no compute pipeline in this implementation.")
  EndIf
  If (*sub\colorAttachmentCount & $FFFFFFFF) <> 1 Or *sub\pColorAttachments = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateRenderPass was given a subpass that does not have exactly one colour attachment (Anvil code -20005, unsupported subpass); this slice renders to one target, so a subpass must name one and only one.")
  EndIf
  If (*sub\inputAttachmentCount & $FFFFFFFF) <> 0 Or (*sub\preserveAttachmentCount & $FFFFFFFF) <> 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateRenderPass was given input or preserve attachments. The implemented subpass writes one color attachment.")
  EndIf
  ref = PeekL(*sub\pColorAttachments + 4) & $FFFFFFFF
  If ref <> #VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL And ref <> #VK_IMAGE_LAYOUT_GENERAL
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateRenderPass was given a colour attachment reference in a layout a colour attachment may not be used in (Anvil code -20001, wrong layout); the specification permits VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL and VK_IMAGE_LAYOUT_GENERAL here.")
  EndIf
  s=avkClaimRenderPass(d)
  If s=0 : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  avkRpSignature[s]\colorTargetCount=1
  avkSnapshotRenderColor(@avkRpColors[s]\targets[0],colorIndex,*att,resolveIndex,*resolve)
  avkSnapshotRenderDepth(s,depthIndex,*depth)
  avkRpFormat[s] = *att\format & $FFFFFFFF
  avkRpSignature[s]\samples = *att\samples
  avkRpSignature[s]\format = avkRpFormat[s]
  avkRpSignature[s]\attachmentFlags = *att\flags & $FFFFFFFF
  avkRpSignature[s]\subpassFlags = *sub\flags & $FFFFFFFF
  PokeI(*out, avkToken(#ANVIL_VK_TYPE_RENDER_PASS, s, avkRpGen[s]))
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkRenderPassCreateColorTargets(device.i,count.i,*attachments.VkAttachmentDescription,*sub.VkSubpassDescription,*out)
  Define d.i=avkDevSlot(device)
  Define targetCount.i=avkU32(@*sub\colorAttachmentCount)
  Define staged.AvkRenderPassColors
  Define used.i,i.i,index.i,resolveIndex.i,depthIndex.i=-1,samples.i,rc.i,s.i
  Define *colorRef.VkAttachmentReference,*resolveRef.VkAttachmentReference,*depthRef.VkAttachmentReference=*sub\pDepthStencilAttachment
  Define *color.VkAttachmentDescription,*resolve.VkAttachmentDescription,*depth.VkAttachmentDescription
  If d=0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If (avkBackendCaps() & #ANVIL_VK_CAP_COLOR_TARGET_PASS)=0 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
  If *out=0 Or *attachments=0 Or *sub\pColorAttachments=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If *sub\pipelineBindPoint<>#VK_PIPELINE_BIND_POINT_GRAPHICS : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If *sub\inputAttachmentCount Or *sub\preserveAttachmentCount : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
  If targetCount<2 Or targetCount>#ANVIL_VK_MAX_COLOR_TARGETS Or count<targetCount Or count>2*targetCount+1
    ProcedureReturn #ANVIL_VK_ERR_ARGS
  EndIf
  If *depthRef
    If avkU32(*depthRef)<>$FFFFFFFF
      depthIndex=avkU32(*depthRef)
      If depthIndex>=count : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
      *depth=*attachments+depthIndex*SizeOf(VkAttachmentDescription)
      rc=avkValidateRenderDepth(*depth,*depthRef)
      If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
      used=1<<depthIndex
    EndIf
  EndIf
  For i=0 To targetCount-1
    *colorRef=*sub\pColorAttachments+i*SizeOf(VkAttachmentReference)
    index=avkU32(*colorRef)
    If index=$FFFFFFFF : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
    If index>=count Or (used & (1<<index)) : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    If *colorRef\layout<>#VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL And *colorRef\layout<>#VK_IMAGE_LAYOUT_GENERAL
      ProcedureReturn #ANVIL_VK_ERR_ARGS
    EndIf
    used=used | (1<<index)
    *color=*attachments+index*SizeOf(VkAttachmentDescription)
    If i=0
      samples=*color\samples
      If *depth
        If *depth\samples<>samples : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
      EndIf
    EndIf
    If *color\samples<>samples : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf

    *resolve=0 : resolveIndex=-1
    If *sub\pResolveAttachments
      *resolveRef=*sub\pResolveAttachments+i*SizeOf(VkAttachmentReference)
      If avkU32(*resolveRef)<>$FFFFFFFF
        If *resolveRef\layout<>#VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL And *resolveRef\layout<>#VK_IMAGE_LAYOUT_GENERAL
          ProcedureReturn #ANVIL_VK_ERR_ARGS
        EndIf
        resolveIndex=avkU32(*resolveRef)
        If resolveIndex>=count Or (used & (1<<resolveIndex)) : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
        used=used | (1<<resolveIndex)
        *resolve=*attachments+resolveIndex*SizeOf(VkAttachmentDescription)
        rc=avkValidateRenderResolve(*resolve)
        If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
      EndIf
    EndIf
    rc=avkValidateRenderColor(*color,*resolve)
    If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
    avkSnapshotRenderColor(@staged\targets[i],index,*color,resolveIndex,*resolve)
  Next
  If used<>((1<<count)-1) : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
  s=avkClaimRenderPass(d)
  If s=0 : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  avkRpSignature[s]\colorTargetCount=targetCount
  For i=1 To targetCount-1
    avkRpSignature[s]\extraColorFormat[i-1]=staged\targets[i]\format
  Next
  avkCopyRecordedData(@avkRpColors[s],@staged,SizeOf(AvkRenderPassColors))
  avkRpFormat[s]=staged\targets[0]\format
  avkRpSignature[s]\format=avkRpFormat[s] : avkRpSignature[s]\samples=samples
  avkRpSignature[s]\subpassFlags=avkU32(@*sub\flags)
  avkSnapshotRenderDepth(s,depthIndex,*depth)
  avkRpSignature[s]\attachmentFlags=0
  PokeI(*out,avkToken(#ANVIL_VK_TYPE_RENDER_PASS,s,avkRpGen[s]))
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i AnvilVkRenderPassCreate(device.i, *att.VkAttachmentDescription, *sub.VkSubpassDescription, *out)
  ProcedureReturn avkRenderPassCreateAttachments(device,1,*att,*sub,*out)
EndProcedure

Procedure.i avkDepthOnlyRenderPassCreate(device.i,*depth.VkAttachmentDescription,*sub.VkSubpassDescription,*out)
  Define Dim deps.VkAttachmentDescription[2]
  Define color.VkAttachmentReference,section.VkSubpassDescription,rc.i,rp.i,i.i
  If *out=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*out,0)
  If *depth=0 Or *sub=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If *sub\pDepthStencilAttachment=0 Or *sub\inputAttachmentCount Or *sub\preserveAttachmentCount : ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED : EndIf
  If avkU32(*sub\pDepthStencilAttachment)<>0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  ; This backend bins with RT0 enabled. A private framebuffer image absorbs RT0 stores.
  For i=0 To SizeOf(VkAttachmentDescription)-4 Step 4 : PokeL(@deps[0]+i,PeekL(*depth+i)) : Next
  deps[1]\format=#VK_FORMAT_B8G8R8A8_UNORM : deps[1]\samples=*depth\samples
  deps[1]\loadOp=#VK_ATTACHMENT_LOAD_OP_CLEAR : deps[1]\storeOp=#VK_ATTACHMENT_STORE_OP_STORE
  deps[1]\finalLayout=#VK_IMAGE_LAYOUT_GENERAL
  color\attachment=1 : color\layout=#VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL
  section\flags=*sub\flags : section\pipelineBindPoint=*sub\pipelineBindPoint
  section\colorAttachmentCount=1 : section\pColorAttachments=@color : section\pDepthStencilAttachment=*sub\pDepthStencilAttachment
  rc=avkRenderPassCreateAttachments(device,2,@deps[0],@section,*out)
  If rc=#VK_SUCCESS
    rp=avkRpSlot(PeekI(*out)) : avkRpSignature[rp]\format=0 : avkRpSignature[rp]\colorTargetCount=0 : avkRpColors[rp]\targets[0]\attachment=-1
  EndIf
  ProcedureReturn rc
EndProcedure

; A subpass with no attachments takes its sample count from the draw pipeline.
; The internal RT0 keeps the existing V3D target setup independent of this API shape.
Procedure.i avkAttachmentlessRenderPassCreate(device.i,*sub.VkSubpassDescription,*out)
  Define *depth.VkAttachmentReference=*sub\pDepthStencilAttachment
  If *sub\colorAttachmentCount Or *sub\inputAttachmentCount Or *sub\preserveAttachmentCount
    ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT
  EndIf
  If *depth And *depth\attachment<>$FFFFFFFF : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  Define rt.VkAttachmentDescription, color.VkAttachmentReference, section.VkSubpassDescription
  rt\format=#VK_FORMAT_B8G8R8A8_UNORM : rt\samples=#VK_SAMPLE_COUNT_1_BIT
  rt\loadOp=#VK_ATTACHMENT_LOAD_OP_DONT_CARE : rt\storeOp=#VK_ATTACHMENT_STORE_OP_DONT_CARE
  rt\finalLayout=#VK_IMAGE_LAYOUT_GENERAL
  color\layout=#VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL
  section\flags=*sub\flags : section\pipelineBindPoint=*sub\pipelineBindPoint
  section\colorAttachmentCount=1 : section\pColorAttachments=@color
  Define rc.i=avkRenderPassCreateAttachments(device,1,@rt,@section,*out)
  If rc=#VK_SUCCESS
    Define rp.i=avkRpSlot(PeekI(*out))
    avkRpSignature[rp]\format=0 : avkRpSignature[rp]\colorTargetCount=0
    avkRpSignature[rp]\samples=0 : avkRpColors[rp]\targets[0]\attachment=-1
  EndIf
  ProcedureReturn rc
EndProcedure

; Create a compatible preserving section after the source pass has stored.
; Layout and compatibility metadata remain owned by the render-pass layer.
Procedure.i avkCreatePreservingAttachments(device.i, renderPass.i, *out)
  Define d.i,s.i,ref.VkAttachmentReference,depthRef.VkAttachmentReference,sub.VkSubpassDescription
  Define Dim desc.VkAttachmentDescription[2]
  Define *att.VkAttachmentDescription, *depth.VkAttachmentDescription, count.i=1
  If *out=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*out,0)
  d=avkDevSlot(device) : s=avkRpSlot(renderPass)
  If d=0 Or s=0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkRpDev[s]<>d : ProcedureReturn #ANVIL_VK_ERR_OWNER : EndIf
  If avkRpSignature[s]\colorTargetCount>1 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
  If avkRpSignature[s]\samples=0
    sub\flags=avkRpSignature[s]\subpassFlags
    ProcedureReturn avkAttachmentlessRenderPassCreate(device,@sub,*out)
  EndIf
  If avkRpColors[s]\targets[0]\attachment<0
    If avkRpDepthStore[s]<>#VK_ATTACHMENT_STORE_OP_STORE : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
    desc[0]\format=avkRpSignature[s]\depthFormat : desc[0]\flags=avkRpSignature[s]\depthFlags : desc[0]\samples=avkRpSignature[s]\samples
    desc[0]\loadOp=#VK_ATTACHMENT_LOAD_OP_LOAD : desc[0]\storeOp=#VK_ATTACHMENT_STORE_OP_STORE
    If avkRpSignature[s]\depthFormat=#VK_FORMAT_D24_UNORM_S8_UINT
      desc[0]\stencilStoreOp=avkRpStencilStore[s] : desc[0]\stencilLoadOp=#VK_ATTACHMENT_LOAD_OP_DONT_CARE
      If avkRpStencilStore[s]=#VK_ATTACHMENT_STORE_OP_STORE : desc[0]\stencilLoadOp=#VK_ATTACHMENT_LOAD_OP_LOAD : EndIf
    EndIf
    desc[0]\initialLayout=avkRpDepthFinal[s] : desc[0]\finalLayout=avkRpDepthFinal[s]
    depthRef\layout=#VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL : sub\pDepthStencilAttachment=@depthRef
    sub\flags=avkRpSignature[s]\subpassFlags
    ProcedureReturn avkDepthOnlyRenderPassCreate(device,@desc[0],@sub,*out)
  EndIf
  ref\attachment=avkRpColors[s]\targets[0]\attachment
  If avkRpColors[s]\targets[0]\resolveAttachment>=0 : ref\attachment=0 : EndIf
  *att=@desc[ref\attachment]
  If avkRpSignature[s]\depthFormat
    If avkRpDepthStore[s]<>#VK_ATTACHMENT_STORE_OP_STORE : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
    count=2 : depthRef\attachment=1-ref\attachment : depthRef\layout=#VK_IMAGE_LAYOUT_DEPTH_STENCIL_ATTACHMENT_OPTIMAL
    *depth=@desc[depthRef\attachment]
    *depth\flags=avkRpSignature[s]\depthFlags : *depth\format=avkRpSignature[s]\depthFormat : *depth\samples=avkRpSignature[s]\samples
    *depth\loadOp=#VK_ATTACHMENT_LOAD_OP_LOAD : *depth\storeOp=#VK_ATTACHMENT_STORE_OP_STORE
    *depth\stencilLoadOp=#VK_ATTACHMENT_LOAD_OP_DONT_CARE : *depth\stencilStoreOp=avkRpStencilStore[s]
    If avkRpStencilStore[s]=#VK_ATTACHMENT_STORE_OP_STORE : *depth\stencilLoadOp=#VK_ATTACHMENT_LOAD_OP_LOAD : EndIf
    *depth\initialLayout=avkRpDepthFinal[s] : *depth\finalLayout=avkRpDepthFinal[s]
    sub\pDepthStencilAttachment=@depthRef
  EndIf
  *att\flags=avkRpSignature[s]\attachmentFlags
  *att\format=avkRpFormat[s] : *att\samples=avkRpSignature[s]\samples
  *att\loadOp=#VK_ATTACHMENT_LOAD_OP_LOAD : *att\storeOp=#VK_ATTACHMENT_STORE_OP_STORE
  *att\stencilLoadOp=#VK_ATTACHMENT_LOAD_OP_DONT_CARE : *att\stencilStoreOp=#VK_ATTACHMENT_STORE_OP_DONT_CARE
  *att\initialLayout=avkRpColors[s]\targets[0]\finalLayout : *att\finalLayout=avkRpColors[s]\targets[0]\finalLayout
  ref\layout=#VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL
  sub\flags=avkRpSignature[s]\subpassFlags
  sub\pipelineBindPoint=#VK_PIPELINE_BIND_POINT_GRAPHICS : sub\colorAttachmentCount=1 : sub\pColorAttachments=@ref
  ProcedureReturn avkRenderPassCreateAttachments(device,count,@desc[0],@sub,*out)
EndProcedure

Procedure AnvilVkRenderPassDestroy(device.i, renderPass.i)
  Define d.i
  Define s.i
  d = avkDevSlot(device)
  s = avkRpSlot(renderPass)
  If s = 0
    If renderPass <> #VK_NULL_HANDLE
      avkFault(#ANVIL_VK_ERR_HANDLE, "vkDestroyRenderPass was given a VkRenderPass handle that is not live on this device (Anvil code -20002, stale or foreign handle); nothing was destroyed.")
    EndIf
    ProcedureReturn
  EndIf
  If d = 0 Or avkRpDev[s] <> d
    avkFault(#ANVIL_VK_ERR_OWNER, "vkDestroyRenderPass was called with a device that does not own this render pass (Anvil code -20003, wrong parent); nothing was destroyed.")
    ProcedureReturn
  EndIf
  If avkRpInFlight[s] <> 0
    avkFault(#ANVIL_VK_ERR_STATE, "vkDestroyRenderPass was called while one or more submitted draws still use this render pass (Anvil code -20004, resource in use); nothing was destroyed. Wait on the submission's fence, or call vkDeviceWaitIdle, first.")
    ProcedureReturn
  EndIf
  avkRpLive[s] = 0
EndProcedure

Procedure.i AnvilVkImageViewCreate(device.i,image.i,viewType.i,format.i,*out)
  ProcedureReturn avkCreateLayerView(device,image,viewType,format,*out,0,1,0,1)
EndProcedure

Procedure.i avkViewAddress(iv.i)
  Protected base.i=AnvilVkImageAddress(avkIvImage[iv])
  If base=0 : ProcedureReturn 0 : EndIf
  ProcedureReturn base+avkIvBaseLayer[iv]*avkImgLayerStride[avkIvImgSlot[iv]]
EndProcedure

Procedure.i avkClaimFramebuffer(deviceSlot.i,rp.i,renderPass.i,width.i,height.i,layers.i)
  Define s.i=1
  While s<=#ANVIL_VK_MAX_FRAMEBUFFERS And avkFbLive[s] : s=s+1 : Wend
  If s>#ANVIL_VK_MAX_FRAMEBUFFERS : ProcedureReturn 0 : EndIf
  avkFbGen[s]=avkNextGen(avkFbGen[s]) : avkFbDev[s]=deviceSlot
  avkFbRp[s]=rp : avkFbRpHandle[s]=renderPass
  avkRenderPassSignatureCopy(@avkFbSignature[s],@avkRpSignature[rp])
  avkFbW[s]=width : avkFbH[s]=height : avkFbLayers[s]=layers
  avkFbView[s]=0 : avkFbViewHandle[s]=0 : avkFbDepthView[s]=0
  avkFbResolveView[s]=0 : avkFbResolveIndex[s]=-1
  avkFbLive[s]=1
  ProcedureReturn s
EndProcedure

Procedure.i avkFramebufferColorViewCheck(view.i,d.i,format.i,samples.i,width.i,height.i,layers.i)
  Define iv.i=avkIvSlot(view),img.i
  If iv=0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkIvDev[iv]<>d : ProcedureReturn #ANVIL_VK_ERR_OWNER : EndIf
  img=avkImgSlot(avkIvImage[iv])
  If img=0 Or img<>avkIvImgSlot[iv] : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
  If avkImgFormat[img]<>format Or avkImgSamples[img]<>samples : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If avkImgW[img]<>width Or avkImgH[img]<>height Or avkIvLayerCount[iv]<layers : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If (avkImgUsage[img] & #VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT)=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkFramebufferDepthViewCheck(view.i,d.i,format.i,samples.i,width.i,height.i,layers.i)
  Define iv.i=avkIvSlot(view),img.i
  If iv=0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkIvDev[iv]<>d : ProcedureReturn #ANVIL_VK_ERR_OWNER : EndIf
  img=avkImgSlot(avkIvImage[iv])
  If img=0 Or img<>avkIvImgSlot[iv] : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
  If avkImgFormat[img]<>format Or avkImgSamples[img]<>samples Or (avkImgUsage[img] & #VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT)=0 Or avkImgW[img]<>width Or avkImgH[img]<>height Or avkIvLayerCount[iv]<layers
    ProcedureReturn #ANVIL_VK_ERR_ARGS
  EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkPassDepthView(rp.i,fb.i)
  Define index.i=avkRpDepthIndex[rp]
  If avkRpSignature[rp]\depthFormat=0 : ProcedureReturn 0 : EndIf
  If avkRpSignature[rp]\colorTargetCount=1 Or avkRpSignature[rp]\colorTargetCount=0
    ProcedureReturn avkFbDepthView[fb]
  EndIf
  If index<0 Or index>=avkFbColorViews[fb]\count : ProcedureReturn 0 : EndIf
  ProcedureReturn avkFbColorViews[fb]\view[index]
EndProcedure

Procedure.i avkFramebufferCreateColorViews(device.i,renderPass.i,count.i,*views,width.i,height.i,layers.i,*out)
  Define d.i=avkDevSlot(device),rp.i=avkRpSlot(renderPass),i.i,s.i,needed.i,rc.i
  Define view.i,resolveView.i,targetCount.i,samples.i,staged.AvkFramebufferColorViews
  Define *color.AvkRenderPassColorAttachment
  If *out=0 Or *views=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*out,#VK_NULL_HANDLE)
  If d=0 Or rp=0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkRpDev[rp]<>d : ProcedureReturn #ANVIL_VK_ERR_OWNER : EndIf
  If width<1 Or height<1 Or layers<1 Or layers>#ANVIL_VK_MAX_COLOR_LAYERS : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  targetCount=avkRpSignature[rp]\colorTargetCount : samples=avkRpSignature[rp]\samples
  If targetCount<2 Or count<targetCount Or count>2*targetCount+1 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  needed=targetCount
  For i=0 To targetCount-1
    *color=@avkRpColors[rp]\targets[i]
    If *color\attachment>=count : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    view=PeekI(*views+*color\attachment*SizeOf(.i))
    rc=avkFramebufferColorViewCheck(view,d,*color\format,samples,width,height,layers)
    If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
    If *color\resolveAttachment>=0
      If *color\resolveAttachment>=count : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
      needed=needed+1
      resolveView=PeekI(*views+*color\resolveAttachment*SizeOf(.i))
      rc=avkFramebufferColorViewCheck(resolveView,d,*color\format,#VK_SAMPLE_COUNT_1_BIT,width,height,layers)
      If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
    EndIf
  Next
  If avkRpSignature[rp]\depthFormat
    Define depthIndex.i=avkRpDepthIndex[rp]
    If depthIndex<0 Or depthIndex>=count : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    rc=avkFramebufferDepthViewCheck(PeekI(*views+depthIndex*SizeOf(.i)),d,avkRpSignature[rp]\depthFormat,avkRpSignature[rp]\samples,width,height,layers)
    If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
    needed=needed+1
  EndIf
  If needed<>count : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  s=avkClaimFramebuffer(d,rp,renderPass,width,height,layers)
  If s=0 : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  staged\count=count
  avkCopyRecordedData(@staged\view[0],*views,count*SizeOf(.i))
  avkCopyRecordedData(@avkFbColorViews[s],@staged,SizeOf(AvkFramebufferColorViews))
  PokeI(*out,avkToken(#ANVIL_VK_TYPE_FRAMEBUFFER,s,avkFbGen[s]))
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkFramebufferCreateViews(device.i, renderPass.i, view.i, depthView.i, resolveView.i, width.i, height.i, layers.i, *out)
  Define d.i
  Define s.i
  Define rp.i
  Define iv.i
  Define img.i
  If *out = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*out, #VK_NULL_HANDLE)
  d = avkDevSlot(device)
  rp = avkRpSlot(renderPass)
  iv = avkIvSlot(view)
  If d = 0 Or rp = 0 Or iv = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkRpSignature[rp]\colorTargetCount>1 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
  If avkRpSignature[rp]\depthFormat
    Define depthRc.i=avkFramebufferDepthViewCheck(depthView,d,avkRpSignature[rp]\depthFormat,avkRpSignature[rp]\samples,width,height,layers)
    If depthRc<>#VK_SUCCESS : ProcedureReturn depthRc : EndIf
  ElseIf depthView
    ProcedureReturn #ANVIL_VK_ERR_ARGS
  EndIf
  If avkRpColors[rp]\targets[0]\resolveAttachment>=0
    Define rv.i=avkIvSlot(resolveView), ri.i
    If rv=0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
    If avkIvDev[rv]<>d : ProcedureReturn #ANVIL_VK_ERR_OWNER : EndIf
    ri=avkImgSlot(avkIvImage[rv])
    If ri=0 Or ri<>avkIvImgSlot[rv] : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
    If avkImgSamples[ri]<>#VK_SAMPLE_COUNT_1_BIT Or avkImgFormat[ri]<>avkRpFormat[rp] Or (avkImgUsage[ri] & #VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT)=0
      ProcedureReturn #ANVIL_VK_ERR_ARGS
    EndIf
    If width<>avkImgW[ri] Or height<>avkImgH[ri] Or layers>avkIvLayerCount[rv] : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  ElseIf resolveView
    ProcedureReturn #ANVIL_VK_ERR_ARGS
  EndIf
  If avkRpDev[rp] <> d Or avkIvDev[iv] <> d
    ProcedureReturn avkFault(#ANVIL_VK_ERR_OWNER, "vkCreateFramebuffer was given a render pass or an attachment view from a different VkDevice (Anvil code -20003, wrong parent); every object in a framebuffer must share one device.")
  EndIf
  If layers>avkIvLayerCount[iv] : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If layers<1 Or layers>#ANVIL_VK_MAX_COLOR_LAYERS : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  img = avkImgSlot(avkIvImage[iv])
  If img = 0 Or img <> avkIvImgSlot[iv]
    ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkCreateFramebuffer was given an image view whose image has since been destroyed or replaced (Anvil code -20004, stale image-view dependency); create a new view from the current live image first.")
  EndIf
  If avkRpSignature[rp]\samples And avkImgSamples[img]<>avkRpSignature[rp]\samples
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS,"Framebuffer image sample count differs from the render pass.")
  EndIf
  If avkImgFormat[img] <> avkRpFormat[rp]
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS,"Framebuffer image format does not match the render pass attachment.")
  EndIf
  If width <> avkImgW[img] Or height <> avkImgH[img]
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateFramebuffer was given a width or height that is not the attachment image's own extent (Anvil code -20001, framebuffer does not match its attachment); a smaller framebuffer over a larger image would render into part of it, and this backend renders the whole render target at one geometry.")
  EndIf
  If (avkImgUsage[img] & #VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT) = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateFramebuffer was given an attachment image that was not created with VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT (Anvil code -20001, missing usage); rendering through a framebuffer writes a colour attachment, while transfer usages authorize only transfer commands.")
  EndIf
  s=avkClaimFramebuffer(d,rp,renderPass,width,height,layers)
  If s=0 : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf
  avkFbView[s] = iv
  avkFbDepthView[s] = depthView
  avkFbResolveView[s] = resolveView : avkFbResolveIndex[s] = avkRpColors[rp]\targets[0]\resolveAttachment
  avkFbViewHandle[s] = view
  PokeI(*out, avkToken(#ANVIL_VK_TYPE_FRAMEBUFFER, s, avkFbGen[s]))
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure avkReleaseFramebufferColor(device.i,view.i,image.i,memory.i)
  If view : AnvilVkImageViewDestroy(device,view) : EndIf
  If image : AnvilVkImageDestroy(device,image) : EndIf
  If memory : AnvilVkMemoryFree(device,memory) : EndIf
EndProcedure

Procedure.i avkPrivateColorFramebufferCreate(device.i,rp.i,depth.i,width.i,height.i,layers.i,*out)
  Define image.i,mem.i,view.i,rc.i
  PokeI(*out,0)
  Define samples.i=avkRpSignature[avkRpSlot(rp)]\samples,tiling.i=#VK_IMAGE_TILING_LINEAR
  If samples=0
    samples=#VK_SAMPLE_COUNT_1_BIT
    If avkBackendCaps() & #ANVIL_VK_CAP_COLOR_RESOLVE_4X : samples=#VK_SAMPLE_COUNT_4_BIT : EndIf
  EndIf
  If samples=#VK_SAMPLE_COUNT_4_BIT : tiling=#VK_IMAGE_TILING_OPTIMAL : EndIf
  rc=avkCreateImageSamples(device,width,height,#VK_FORMAT_B8G8R8A8_UNORM,tiling,#VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT,#VK_IMAGE_LAYOUT_UNDEFINED,@image,samples,1,#VK_IMAGE_TYPE_2D,1)
  If rc=#VK_SUCCESS : rc=AnvilVkMemoryAllocate(device,AnvilVkImageSize(image),0,@mem) : EndIf
  If rc=#VK_SUCCESS : rc=AnvilVkImageBindMemory(device,image,mem,0) : EndIf
  If rc=#VK_SUCCESS : rc=AnvilVkImageViewCreate(device,image,#VK_IMAGE_VIEW_TYPE_2D,#VK_FORMAT_B8G8R8A8_UNORM,@view) : EndIf
  If rc=#VK_SUCCESS : rc=avkFramebufferCreateViews(device,rp,view,depth,0,width,height,layers,*out) : EndIf
  If rc<>#VK_SUCCESS : avkReleaseFramebufferColor(device,view,image,mem) : EndIf
  ProcedureReturn rc
EndProcedure

Procedure.i AnvilVkFramebufferCreate(device.i, renderPass.i, view.i, width.i, height.i, layers.i, *out)
  ProcedureReturn avkFramebufferCreateViews(device,renderPass,view,0,0,width,height,layers,*out)
EndProcedure

Procedure AnvilVkFramebufferDestroy(device.i, framebuffer.i)
  Define d.i
  Define s.i
  d = avkDevSlot(device)
  s = avkFbSlot(framebuffer)
  If s = 0
    If framebuffer <> #VK_NULL_HANDLE
      avkFault(#ANVIL_VK_ERR_HANDLE, "vkDestroyFramebuffer was given a VkFramebuffer handle that is not live on this device (Anvil code -20002, stale or foreign handle); nothing was destroyed.")
    EndIf
    ProcedureReturn
  EndIf
  If d = 0 Or avkFbDev[s] <> d
    avkFault(#ANVIL_VK_ERR_OWNER, "vkDestroyFramebuffer was called with a device that does not own this framebuffer (Anvil code -20003, wrong parent); nothing was destroyed.")
    ProcedureReturn
  EndIf
  If avkFbInFlight[s] <> 0
    avkFault(#ANVIL_VK_ERR_STATE, "vkDestroyFramebuffer was called while a submitted command buffer still uses this framebuffer (Anvil code -20004, resource in use); nothing was destroyed. Wait on the submission's fence, or call vkDeviceWaitIdle, first.")
    ProcedureReturn
  EndIf
  If avkFbSignature[s]\format=0
    Define image.i=avkIvImage[avkFbView[s]], mem.i=avkImgMemory[avkIvImgSlot[avkFbView[s]]]
    avkReleaseFramebufferColor(device,avkFbViewHandle[s],image,mem)
  EndIf
  avkFbLive[s] = 0
EndProcedure

; How many components a vertex-attribute format carries, or 0 when this
; implementation does not fetch it.
Procedure.i avkVertexEncoding(fmt.i)
  Select fmt
    Case #VK_FORMAT_R8_UNORM, #VK_FORMAT_R8G8_UNORM, #VK_FORMAT_R8G8B8A8_UNORM, #VK_FORMAT_A8B8G8R8_UNORM_PACK32
      ProcedureReturn #ANVIL_VK_VERTEX_UNORM8
    Case #VK_FORMAT_B8G8R8A8_UNORM
      ProcedureReturn #ANVIL_VK_VERTEX_BGRA8_UNORM
    Case #VK_FORMAT_A2B10G10R10_UNORM_PACK32
      ProcedureReturn #ANVIL_VK_VERTEX_UNORM10
    Case #VK_FORMAT_R8_SNORM, #VK_FORMAT_R8G8_SNORM, #VK_FORMAT_R8G8B8A8_SNORM, #VK_FORMAT_A8B8G8R8_SNORM_PACK32
      ProcedureReturn #ANVIL_VK_VERTEX_SNORM8
    Case #VK_FORMAT_R16_UNORM, #VK_FORMAT_R16G16_UNORM, #VK_FORMAT_R16G16B16A16_UNORM
      ProcedureReturn #ANVIL_VK_VERTEX_UNORM16
    Case #VK_FORMAT_R16_SNORM, #VK_FORMAT_R16G16_SNORM, #VK_FORMAT_R16G16B16A16_SNORM
      ProcedureReturn #ANVIL_VK_VERTEX_SNORM16
    Case #VK_FORMAT_R16_SFLOAT, #VK_FORMAT_R16G16_SFLOAT, #VK_FORMAT_R16G16B16_SFLOAT, #VK_FORMAT_R16G16B16A16_SFLOAT
      ProcedureReturn #ANVIL_VK_VERTEX_FLOAT16
  EndSelect
  ProcedureReturn #ANVIL_VK_VERTEX_FLOAT32
EndProcedure

Procedure.i avkFormatComponents(fmt.i)
  If (avkBackendCaps() & #ANVIL_VK_CAP_VERTEX_NORM8) <> 0
    Select fmt
      Case #VK_FORMAT_R8_UNORM, #VK_FORMAT_R8_SNORM : ProcedureReturn 1
      Case #VK_FORMAT_R8G8_UNORM, #VK_FORMAT_R8G8_SNORM : ProcedureReturn 2
      Case #VK_FORMAT_R8G8B8A8_UNORM, #VK_FORMAT_R8G8B8A8_SNORM : ProcedureReturn 4
    EndSelect
  EndIf
  If (avkBackendCaps() & #ANVIL_VK_CAP_VERTEX_PACKED_NORM8) <> 0
    Select fmt
      Case #VK_FORMAT_B8G8R8A8_UNORM, #VK_FORMAT_A8B8G8R8_UNORM_PACK32, #VK_FORMAT_A8B8G8R8_SNORM_PACK32 : ProcedureReturn 4
      Case #VK_FORMAT_A2B10G10R10_UNORM_PACK32
        ; Only the V3D 4.2 vertex fetch here unpacks the fields.
        If avkNativeTiledSamplingAvailable() : ProcedureReturn 4 : EndIf
    EndSelect
  EndIf
  If (avkBackendCaps() & #ANVIL_VK_CAP_VERTEX_NORM16) <> 0
    Select fmt
      Case #VK_FORMAT_R16_UNORM, #VK_FORMAT_R16_SNORM : ProcedureReturn 1
      Case #VK_FORMAT_R16G16_UNORM, #VK_FORMAT_R16G16_SNORM : ProcedureReturn 2
      Case #VK_FORMAT_R16G16B16A16_UNORM, #VK_FORMAT_R16G16B16A16_SNORM : ProcedureReturn 4
    EndSelect
  EndIf
  If (avkBackendCaps() & #ANVIL_VK_CAP_VERTEX_FLOAT16) <> 0
    Select fmt
      Case #VK_FORMAT_R16_SFLOAT : ProcedureReturn 1
      Case #VK_FORMAT_R16G16_SFLOAT : ProcedureReturn 2
      Case #VK_FORMAT_R16G16B16_SFLOAT : ProcedureReturn 3
      Case #VK_FORMAT_R16G16B16A16_SFLOAT : ProcedureReturn 4
    EndSelect
  EndIf
  If fmt = #VK_FORMAT_R32_SFLOAT : ProcedureReturn 1 : EndIf
  If fmt = #VK_FORMAT_R32G32_SFLOAT : ProcedureReturn 2 : EndIf
  If fmt = #VK_FORMAT_R32G32B32_SFLOAT : ProcedureReturn 3 : EndIf
  If fmt = #VK_FORMAT_R32G32B32A32_SFLOAT : ProcedureReturn 4 : EndIf
  ProcedureReturn 0
EndProcedure

; The fixed-function state this slice accepts, checked one create-info at
; a time so a refusal names the structure the caller has to look at.
Procedure.i avkLineTopology(topology.i)
  ProcedureReturn Bool(topology=#VK_PRIMITIVE_TOPOLOGY_LINE_LIST Or topology=#VK_PRIMITIVE_TOPOLOGY_LINE_STRIP)
EndProcedure

Procedure.i avkPipeCheckInputAssembly(*ia.VkPipelineInputAssemblyStateCreateInfo)
  If *ia = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given no pInputAssemblyState (Anvil code -20001, missing state); a graphics pipeline that rasterises must declare its primitive topology.")
  EndIf
  If (*ia\sType & $FFFFFFFF) <> #VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given a VkPipelineInputAssemblyStateCreateInfo whose sType is wrong (Anvil code -20001, wrong sType).")
  EndIf
  Select avkU32(@*ia\topology)
    Case #VK_PRIMITIVE_TOPOLOGY_LINE_LIST, #VK_PRIMITIVE_TOPOLOGY_LINE_STRIP
      If (avkBackendCaps() & #ANVIL_VK_CAP_LINES)=0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "The backend does not rasterize lines.") : EndIf
    Case #VK_PRIMITIVE_TOPOLOGY_TRIANGLE_FAN
      If (avkBackendCaps() & #ANVIL_VK_CAP_TRIANGLE_FAN)=0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "The backend does not rasterize triangle fans.") : EndIf
    Case #VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST, #VK_PRIMITIVE_TOPOLOGY_TRIANGLE_STRIP
      ; All graphics backends implement these triangle topologies.
    Default
      ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "The backend does not support this primitive topology.")
  EndSelect
  If (*ia\primitiveRestartEnable & $FFFFFFFF) <> #VK_FALSE
    If *ia\topology=#VK_PRIMITIVE_TOPOLOGY_LINE_LIST Or *ia\topology=#VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST Or (avkBackendCaps() & #ANVIL_VK_CAP_PRIMITIVE_RESTART)=0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "The topology or backend does not support primitive restart.")
    EndIf
  EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkPipeCheckRasterization(*rs.VkPipelineRasterizationStateCreateInfo)
  If *rs = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given no pRasterizationState (Anvil code -20001, missing state); a graphics pipeline must declare it.")
  EndIf
  If (*rs\sType & $FFFFFFFF) <> #VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given a VkPipelineRasterizationStateCreateInfo whose sType is wrong (Anvil code -20001, wrong sType).")
  EndIf
  If *rs\rasterizerDiscardEnable
    If (avkBackendCaps() & #ANVIL_VK_CAP_RASTERIZER_DISCARD)=0 : ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT,"The backend cannot discard rasterization.") : EndIf
    ProcedureReturn #VK_SUCCESS
  EndIf
  If *rs\depthClampEnable : ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT,"Depth clamping is unsupported.") : EndIf
  If (*rs\polygonMode & $FFFFFFFF) <> #VK_POLYGON_MODE_FILL
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateGraphicsPipelines was asked for a polygon mode other than VK_POLYGON_MODE_FILL (Anvil code -20005, unsupported state); wireframe and point rendering need a different primitive list format than the one this slice writes.")
  EndIf
  If avkU32(@*rs\cullMode)>#VK_CULL_MODE_FRONT_AND_BACK Or avkU32(@*rs\frontFace)>#VK_FRONT_FACE_CLOCKWISE
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS,"Invalid rasterization cull mode or front face.")
  EndIf
  If *rs\cullMode<>#VK_CULL_MODE_NONE And (avkBackendCaps() & #ANVIL_VK_CAP_FACE_CULL)=0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED,"The backend cannot cull the requested triangle faces.")
  EndIf
  If *rs\depthBiasEnable
    If *rs\depthBiasEnable<>#VK_TRUE : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS,"Invalid depth bias enable.") : EndIf
    If (avkBackendCaps() & #ANVIL_VK_CAP_DEPTH_BIAS)=0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED,"The backend cannot apply polygon depth bias.") : EndIf
  EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkPipeDepthState(*state.VkPipelineDepthStencilStateCreateInfo, format.i, *comparison, *writeEnable, *stencil.AnvilVkStencilState)
  PokeI(*comparison,0) : PokeI(*writeEnable,0)
  ; Vulkan ignores the state when the subpass has no depth/stencil attachment.
  If format=0 : ProcedureReturn #VK_SUCCESS : EndIf
  If *state=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If *state\sType<>#VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO Or *state\pNext Or *state\flags : ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED : EndIf
  If *state\depthBoundsTestEnable : ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED : EndIf
  If format=#VK_FORMAT_D24_UNORM_S8_UINT And *state\stencilTestEnable
    Define i.i, *face.VkStencilOpState
    If *state\stencilTestEnable<>#VK_TRUE : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    *stencil\enabled=1
    For i=0 To 1
      *face=@*state\front+i*SizeOf(VkStencilOpState)
      If avkU32(@*face\failOp)>7 Or avkU32(@*face\depthFailOp)>7 Or avkU32(@*face\passOp)>7 Or avkU32(@*face\compareOp)>7 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
      avkCopyStateWords(*face,@*stencil\face[i],SizeOf(VkStencilOpState))
    Next
  EndIf
  ; Stencil still tests and updates when depth testing is disabled.
  If *state\depthTestEnable=#VK_FALSE : ProcedureReturn #VK_SUCCESS : EndIf
  If *state\depthTestEnable<>#VK_TRUE Or avkU32(@*state\depthCompareOp)>7 Or avkU32(@*state\depthWriteEnable)>1 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*comparison,*state\depthCompareOp+1) : PokeI(*writeEnable,*state\depthWriteEnable)
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkPipeCheckMultisample(*ms.VkPipelineMultisampleStateCreateInfo, samples.i, *outMask)
  If *ms = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given no pMultisampleState (Anvil code -20001, missing state); a graphics pipeline must declare it.")
  EndIf
  If (*ms\sType & $FFFFFFFF) <> #VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given a VkPipelineMultisampleStateCreateInfo whose sType is wrong (Anvil code -20001, wrong sType).")
  EndIf
  If samples=0
    samples=avkU32(@*ms\rasterizationSamples)
    If samples<>#VK_SAMPLE_COUNT_1_BIT
      If samples<>#VK_SAMPLE_COUNT_4_BIT Or (avkBackendCaps() & #ANVIL_VK_CAP_COLOR_RESOLVE_4X)=0
        ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT
      EndIf
    EndIf
  ElseIf *ms\rasterizationSamples<>samples
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS,"Pipeline rasterizationSamples must match its subpass attachments.")
  EndIf
  If (*ms\sampleShadingEnable & $FFFFFFFF) <> #VK_FALSE Or (*ms\alphaToCoverageEnable & $FFFFFFFF) <> #VK_FALSE Or (*ms\alphaToOneEnable & $FFFFFFFF) <> #VK_FALSE
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateGraphicsPipelines was asked for sample shading, alpha to coverage or alpha to one (Anvil code -20005, unsupported state); none of the three is emitted, so enabling one would change nothing at all.")
  EndIf
  Define active.i=(1<<samples)-1
  PokeI(*outMask, active)
  If *ms\pSampleMask <> 0
    PokeI(*outMask, PeekL(*ms\pSampleMask) & active)
  EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkBlendConstantFactor(factor.i)
  ProcedureReturn Bool(factor>=#VK_BLEND_FACTOR_CONSTANT_COLOR And factor<=#VK_BLEND_FACTOR_ONE_MINUS_CONSTANT_ALPHA)
EndProcedure

Procedure avkPipeStoreBlendEquation(slot.i,*cb.VkPipelineColorBlendStateCreateInfo,dynamicBlend.i)
  Define *a.VkPipelineColorBlendAttachmentState=*cb\pAttachments, i.i
  Define *eq.AnvilVkBlendEquation=@avkPipeBlendEquation[slot]
  For i=0 To SizeOf(VkPipelineColorBlendAttachmentState)-4 Step 4
    PokeL(@*eq\attachment+i,PeekL(*a+i))
  Next
  If dynamicBlend=0
    For i=0 To 3 : *eq\constants[i]=PeekL(@*cb\blendConstants+i*4) : Next
  EndIf
  *eq\usesConstants=Bool(avkBlendConstantFactor(*a\srcColorBlendFactor) Or avkBlendConstantFactor(*a\dstColorBlendFactor) Or avkBlendConstantFactor(*a\srcAlphaBlendFactor) Or avkBlendConstantFactor(*a\dstAlphaBlendFactor))
EndProcedure

; Khronos Vulkan framebuffer blending specifies independent RGB/alpha factors:
; https://docs.vulkan.org/spec/latest/chapters/framebuffer.html#framebuffer-blending
; Equations implemented independently; no third-party implementation code used.
; The equations of #ANVIL_VK_MORE_NAMED_BLENDS, or zero. A color factor in
; the alpha equation means its alpha component.
Procedure.i avkNamedBlend(*a.VkPipelineColorBlendAttachmentState)
  Define source.i=avkU32(@*a\srcColorBlendFactor),dest.i=avkU32(@*a\dstColorBlendFactor)
  Define sourceAlpha.i=avkU32(@*a\srcAlphaBlendFactor),destAlpha.i=avkU32(@*a\dstAlphaBlendFactor)
  If *a\colorBlendOp<>#VK_BLEND_OP_ADD Or *a\alphaBlendOp<>#VK_BLEND_OP_ADD : ProcedureReturn 0 : EndIf
  If source=#VK_BLEND_FACTOR_ONE And sourceAlpha=#VK_BLEND_FACTOR_ONE
    If dest=#VK_BLEND_FACTOR_ONE And destAlpha=#VK_BLEND_FACTOR_ONE : ProcedureReturn #ANVIL_VK_BLEND_ADDITIVE : EndIf
    If dest=#VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA And (destAlpha=#VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA Or destAlpha=#VK_BLEND_FACTOR_ONE_MINUS_SRC_COLOR)
      ProcedureReturn #ANVIL_VK_BLEND_PREMULTIPLIED
    EndIf
    ProcedureReturn 0
  EndIf
  Define color.i=Bool((source=#VK_BLEND_FACTOR_DST_COLOR And dest=#VK_BLEND_FACTOR_ZERO) Or (source=#VK_BLEND_FACTOR_ZERO And dest=#VK_BLEND_FACTOR_SRC_COLOR))
  Define alpha.i=Bool((sourceAlpha=#VK_BLEND_FACTOR_DST_ALPHA Or sourceAlpha=#VK_BLEND_FACTOR_DST_COLOR) And destAlpha=#VK_BLEND_FACTOR_ZERO)
  If sourceAlpha=#VK_BLEND_FACTOR_ZERO And (destAlpha=#VK_BLEND_FACTOR_SRC_ALPHA Or destAlpha=#VK_BLEND_FACTOR_SRC_COLOR) : alpha=1 : EndIf
  If color And alpha : ProcedureReturn #ANVIL_VK_BLEND_MULTIPLY : EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i avkPipeCheckColorBlend(*cb.VkPipelineColorBlendStateCreateInfo, *outMode, *disabled, targetCount.i)
  Define *a.VkPipelineColorBlendAttachmentState
  Define mode.i,cap.i,writeMask.i
  If *outMode=0 Or *disabled=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*outMode, #ANVIL_VK_BLEND_DISABLED)
  If *cb = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given no pColorBlendState (Anvil code -20001, missing state); a pipeline with a colour attachment must declare it.")
  EndIf
  If (*cb\sType & $FFFFFFFF) <> #VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given a VkPipelineColorBlendStateCreateInfo whose sType is wrong (Anvil code -20001, wrong sType).")
  EndIf
  If (*cb\logicOpEnable & $FFFFFFFF) <> #VK_FALSE
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateGraphicsPipelines was asked for a logic operation (Anvil code -20005, unsupported state); no logic op is emitted into the tile configuration.")
  EndIf
  If (*cb\attachmentCount & $FFFFFFFF)<>targetCount Or *cb\pAttachments=0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS,"The color blend attachment count must match the selected subpass.")
  EndIf
  *a=*cb\pAttachments
  Define other.i,offset.i
  For other=1 To targetCount-1
    For offset=0 To SizeOf(VkPipelineColorBlendAttachmentState)-4 Step 4
      If PeekL(*a+offset)<>PeekL(*a+other*SizeOf(VkPipelineColorBlendAttachmentState)+offset)
        ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT,"The device requires identical blend attachment state when independentBlend is unavailable.")
      EndIf
    Next
  Next
  writeMask=avkU32(@*a\colorWriteMask)
  If writeMask>15 : ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS,"The color write mask contains undefined component bits.") : EndIf
  PokeI(*disabled,15 ! writeMask)
  If writeMask<>15 And (avkBackendCaps() & #ANVIL_VK_CAP_COLOR_WRITE_MASK)=0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED,"The backend requires all four color writes to be enabled.")
  EndIf
  If (*a\blendEnable & $FFFFFFFF) = #VK_FALSE
    ProcedureReturn #VK_SUCCESS
  EndIf
  If (*a\blendEnable & $FFFFFFFF) <> #VK_TRUE
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given blendEnable other than VK_FALSE or VK_TRUE (Anvil code -20001, invalid boolean); no pipeline was created.")
  EndIf
  mode=#ANVIL_VK_BLEND_EQUATION
  If *a\srcColorBlendFactor=#VK_BLEND_FACTOR_SRC_ALPHA And *a\dstColorBlendFactor=#VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA And *a\dstAlphaBlendFactor=#VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA And *a\colorBlendOp=#VK_BLEND_OP_ADD And *a\alphaBlendOp=#VK_BLEND_OP_ADD
    Select *a\srcAlphaBlendFactor
      Case #VK_BLEND_FACTOR_SRC_ALPHA : mode=#ANVIL_VK_BLEND_SRC_OVER : cap=#ANVIL_VK_CAP_BLEND_SRC_OVER
      Case #VK_BLEND_FACTOR_ONE : mode=#ANVIL_VK_BLEND_ALPHA_ONE : cap=#ANVIL_VK_CAP_BLEND_ALPHA_ONE
    EndSelect
  EndIf
  If mode=#ANVIL_VK_BLEND_EQUATION
    If avkBackendMoreCaps() & #ANVIL_VK_MORE_NAMED_BLENDS
      mode=avkNamedBlend(*a)
      If mode : PokeI(*outMode,mode) : ProcedureReturn #VK_SUCCESS : EndIf
    EndIf
    If (avkBackendCaps() & #ANVIL_VK_CAP_BLEND_EQUATION)=0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED,"The backend cannot execute this blend equation.") : EndIf
    If avkU32(@*a\srcColorBlendFactor)>#VK_BLEND_FACTOR_SRC_ALPHA_SATURATE Or avkU32(@*a\dstColorBlendFactor)>#VK_BLEND_FACTOR_SRC_ALPHA_SATURATE Or avkU32(@*a\srcAlphaBlendFactor)>#VK_BLEND_FACTOR_SRC_ALPHA_SATURATE Or avkU32(@*a\dstAlphaBlendFactor)>#VK_BLEND_FACTOR_SRC_ALPHA_SATURATE
      ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT,"The device supports single-source Vulkan blend factors.")
    EndIf
    If avkU32(@*a\colorBlendOp)>#VK_BLEND_OP_MAX Or avkU32(@*a\alphaBlendOp)>#VK_BLEND_OP_MAX
      ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT,"The backend supports the five core Vulkan blend operations.")
    EndIf
  ElseIf AnvilVkBackendCanBlendSourceOver()=0 Or (avkBackendCaps() & cap)=0
    ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT,"The backend cannot execute the requested source-over equation.")
  EndIf
  PokeI(*outMode, mode)
  ProcedureReturn #VK_SUCCESS
EndProcedure

; The vertex input state, joined against the vertex shader's own inputs.
; A pipeline whose attributes do not match its shader is refused here,
; which is the one place where both are in view at the same time.
;
; ONE OR MORE BINDINGS, each with its OWN stride. Position in one buffer
; and colour in another is the layout an application that streams one
; attribute and keeps the other static writes, and it is the reason the
; bindings and the attributes are two lists in the specification rather
; than one. Nothing in V3D ever wanted a single base address: every
; attribute record it reads carries an address and a stride of its own.
;
; EVERY REFUSAL BELOW NAMES THE THING IT REFUSED - the binding number,
; the location, the format, the offset - because a caller who has just
; split one buffer into two is looking at eight numbers and needs to be
; told which one is wrong, not that "the vertex input" is.
Procedure.i AnvilVkVertexComponentBytes(encoding.i)
  Select encoding
    Case #ANVIL_VK_VERTEX_FLOAT32 : ProcedureReturn 4
    Case #ANVIL_VK_VERTEX_UNORM16, #ANVIL_VK_VERTEX_SNORM16, #ANVIL_VK_VERTEX_FLOAT16
      ProcedureReturn 2
  EndSelect
  ProcedureReturn 1
EndProcedure

Procedure.i avkPipeVertexInput(pipe.i, vs.i, *vi.VkPipelineVertexInputStateCreateInfo)
  Define n.i
  Define nb.i
  Define k.i
  Define j.i
  Define loc.i
  Define bidx.i
  Define fmt.i
  Define comps.i, encoding.i, componentBytes.i, attrEnd.i
  Define stride.i
  Define *bind.VkVertexInputBindingDescription
  Define *attr.VkVertexInputAttributeDescription
  Define base.i
  Define bbase.i
  Define seen.i
  Define seenBind.i
  Define usedBind.i, liveBindings.i=0
  Define Dim compactBinding.i[#ANVIL_VK_VERTEX_BINDING_SLOTS]
  Define Dim bindingStride.i[#ANVIL_VK_VERTEX_BINDING_SLOTS]
  Define Dim bindingRate.i[#ANVIL_VK_VERTEX_BINDING_SLOTS]
  Define Dim bindingBytes.i[#ANVIL_VK_VERTEX_BINDING_SLOTS]
  Define Dim bindingAlignment.i[#ANVIL_VK_VERTEX_BINDING_SLOTS]

  If *vi = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given no pVertexInputState (Anvil code -20001, missing state); a pipeline whose vertex shader reads attributes must declare where they come from.")
  EndIf
  If (*vi\sType & $FFFFFFFF) <> #VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given a VkPipelineVertexInputStateCreateInfo whose sType is wrong (Anvil code -20001, wrong sType).")
  EndIf
  nb = *vi\vertexBindingDescriptionCount & $FFFFFFFF
  If nb < 1 Or nb > #ANVIL_VK_VERTEX_BINDING_SLOTS Or *vi\pVertexBindingDescriptions = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED,"The vertex input binding array is empty, missing or too large.")
  EndIf
  bbase = pipe * #ANVIL_VK_MAX_BINDINGS
  seenBind = 0
  k = 0
  While k < nb
    *bind = *vi\pVertexBindingDescriptions + (k * SizeOf(VkVertexInputBindingDescription))
    bidx = *bind\binding & $FFFFFFFF
    If bidx >= #ANVIL_VK_VERTEX_BINDING_SLOTS
      ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED,"The vertex binding number exceeds the device limit.")
    EndIf
    If (seenBind & (1 << bidx)) <> 0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given two vertex input bindings with the same binding number (Anvil code -20001, duplicate binding); each binding is described exactly once, and a second description of one would silently replace the stride the first declared.")
    EndIf
    seenBind = seenBind | (1 << bidx)
    If (*bind\inputRate & $FFFFFFFF) <> #VK_VERTEX_INPUT_RATE_VERTEX And (*bind\inputRate & $FFFFFFFF) <> #VK_VERTEX_INPUT_RATE_INSTANCE
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given a vertex input binding rate outside VK_VERTEX_INPUT_RATE_VERTEX or VK_VERTEX_INPUT_RATE_INSTANCE (Anvil code -20001, invalid binding rate).")
    EndIf
    stride = *bind\stride & $FFFFFFFF
    If stride = 0 And (avkBackendCaps() & #ANVIL_VK_CAP_VERTEX_ZERO_STRIDE) = 0
      ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "This graphics backend does not support zero-stride vertex input bindings.")
    EndIf
    bindingStride[bidx] = stride
    bindingBytes[bidx] = 0
    bindingAlignment[bidx] = 1
    bindingRate[bidx] = *bind\inputRate & $FFFFFFFF
    k = k + 1
  Wend

  n = *vi\vertexAttributeDescriptionCount & $FFFFFFFF
  If n < 1 Or n > #ANVIL_SPV_MAX_ATTRS Or *vi\pVertexAttributeDescriptions = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateGraphicsPipelines was given no vertex attributes or more than four (Anvil code -20005, unsupported vertex input); this slice fetches between one and four attributes.")
  EndIf
  If n <> avkShInCount[vs]
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given a different number of vertex attributes from the number of Location inputs its vertex shader declares (Anvil code -20001, interface mismatch); every attribute the shader reads must be supplied, and an attribute nothing reads would be fetched and thrown away.")
  EndIf
  base = pipe * #ANVIL_SPV_MAX_ATTRS
  seen = 0
  usedBind = 0
  k = 0
  While k < n
    *attr = *vi\pVertexAttributeDescriptions + (k * SizeOf(VkVertexInputAttributeDescription))
    bidx = *attr\binding & $FFFFFFFF
    If bidx >= #ANVIL_VK_VERTEX_BINDING_SLOTS Or (seenBind & (1 << bidx)) = 0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given a vertex attribute that reads a binding this pipeline does not describe (Anvil code -20001, interface mismatch); VkVertexInputAttributeDescription.binding must name one of the bindings in pVertexBindingDescriptions, and an attribute pointed at a binding nothing declares has no buffer and no stride to be fetched with.")
    EndIf
    usedBind = usedBind | (1 << bidx)
    loc = *attr\location & $FFFFFFFF
    If loc < 0 Or loc >= n
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given a vertex attribute at a location its vertex shader does not declare (Anvil code -20001, interface mismatch); the locations must be 0 to one less than the attribute count, with no gaps.")
    EndIf
    If (seen & (1 << loc)) <> 0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given two vertex attributes at the same location (Anvil code -20001, duplicate location); each location is described exactly once.")
    EndIf
    seen = seen | (1 << loc)
    fmt = *attr\format & $FFFFFFFF
    comps = avkFormatComponents(fmt)
    If comps = 0
      ProcedureReturn avkFault(#VK_ERROR_FORMAT_NOT_SUPPORTED, "vkCreateGraphicsPipelines was given an unsupported vertex format. Check VK_FORMAT_FEATURE_VERTEX_BUFFER_BIT for the selected device.")
    EndIf
    If comps <> avkShInComp[(vs * #ANVIL_SPV_MAX_ATTRS) + loc] And (avkBackendCaps() & #ANVIL_VK_CAP_VERTEX_COMPONENT_DEFAULTS) = 0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given a vertex attribute whose format has a different number of components from the shader input at the same location (Anvil code -20001, interface mismatch); the selected backend requires matching vertex format and shader input widths.")
    EndIf
    j = *attr\offset & $FFFFFFFF
    encoding = avkVertexEncoding(fmt)
    componentBytes = AnvilVkVertexComponentBytes(encoding)
    If componentBytes > bindingAlignment[bidx]
      bindingAlignment[bidx] = componentBytes
    EndIf
    If (j % componentBytes) <> 0 Or (bindingStride[bidx] % componentBytes) <> 0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "The vertex attribute offset and stride must be aligned to its component width.")
    EndIf
    avkPipeAttrEncoding[base + loc] = encoding
    stride = bindingStride[bidx]
    attrEnd = j + comps * componentBytes
    If stride > 0 And attrEnd > stride And (avkBackendCaps() & #ANVIL_VK_CAP_VERTEX_INDEPENDENT_OFFSET) = 0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given a vertex attribute that runs past the end of one vertex of ITS OWN binding (Anvil code -20001, attribute outside the stride); the stride that has to cover an attribute is the stride of the binding that attribute names, which is not the same number once a pipeline has two bindings.")
    EndIf
    If attrEnd > bindingBytes[bidx] : bindingBytes[bidx] = attrEnd : EndIf
    avkPipeShaderInputComp[base + loc] = avkShInComp[(vs * #ANVIL_SPV_MAX_ATTRS) + loc]
    avkPipeAttrComp[base + loc] = comps
    avkPipeAttrOffset[base + loc] = j
    avkPipeAttrBinding[base + loc] = bidx
    k = k + 1
  Wend
  ; Compact just the bindings a shader reads for the backend draw record.
  For k = 0 To #ANVIL_VK_VERTEX_BINDING_SLOTS-1
    If usedBind & (1 << k)
      compactBinding[k] = liveBindings
      avkPipeBindSlotDelta[bbase + liveBindings] = k - liveBindings
      avkPipeBindStride[bbase + liveBindings] = bindingStride[k]
      avkPipeBindBytes[bbase + liveBindings] = bindingBytes[k]
      avkPipeBindAlignment[bbase + liveBindings] = bindingAlignment[k]
      avkPipeBindRate[bbase + liveBindings] = bindingRate[k]
      liveBindings = liveBindings + 1
    EndIf
  Next
  For k = 0 To n-1
    avkPipeAttrBinding[base + k] = compactBinding[avkPipeAttrBinding[base + k]]
  Next
  avkPipeBindCount[pipe] = liveBindings
  avkPipeAttrCount[pipe] = n
  ProcedureReturn #VK_SUCCESS
EndProcedure

; Validate the registry dynamic-state array before publishing supported state flags.
Procedure.i avkPipeDynamicState(*ds.VkPipelineDynamicStateCreateInfo,*stateMask)
  Define i.i, state.i, bit.i, mask.i
  If *stateMask=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*stateMask,0)
  If *ds=0 : ProcedureReturn #VK_SUCCESS : EndIf
  If *ds\sType<>#VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If *ds\pNext Or *ds\flags : ProcedureReturn #ANVIL_VK_ERR_UNSUPPORTED : EndIf
  If *ds\dynamicStateCount=0 : ProcedureReturn #VK_SUCCESS : EndIf
  If (*ds\dynamicStateCount & $FFFFFFFF)>9 Or *ds\pDynamicStates=0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED,"Missing or oversized Vulkan 1.0 dynamic-state array.")
  EndIf
  For i=0 To *ds\dynamicStateCount-1
    state=PeekL(*ds\pDynamicStates+i*4) & $FFFFFFFF
    If state>#VK_DYNAMIC_STATE_STENCIL_REFERENCE : ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED,"Unknown dynamic state.") : EndIf
    bit=1<<state
    If mask & bit : ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED,"Duplicate dynamic state.") : EndIf
    mask=mask | bit
  Next
  PokeI(*stateMask,mask)
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkViewportOrigin(bits.i)
  Define magnitude.i = avkIntFromF32Bits(bits & $7FFFFFFF)
  ; All usable signed viewport origins are greater than this sentinel.
  If magnitude < 0 : ProcedureReturn -65536 : EndIf
  If bits & $80000000 : ProcedureReturn -magnitude : EndIf
  ProcedureReturn magnitude
EndProcedure

; Quantize finite binary32 values to signed 1/128-pixel units.
; The 24-bit significand requires at most 24 shift bits for rounding.
Procedure.i avkViewportFine(bits.i)
  Define exponent.i = (bits >> 23) & $FF
  Define shift.i, magnitude.i
  If exponent >= 143 : ProcedureReturn -$80000000 : EndIf
  If exponent < 119 : ProcedureReturn 0 : EndIf
  shift = 143 - exponent
  magnitude = (($800000 | (bits & $7FFFFF)) + (1 << (shift - 1))) >> shift
  If bits & $80000000 : ProcedureReturn -magnitude : EndIf
  ProcedureReturn magnitude
EndProcedure

Procedure.i avkReadViewport(*v.VkViewport, *rect.AvkViewportRect)
  Define minOrigin.i = 0
  Define widthBits.i, heightBits.i
  Define minBits.i = PeekL(@*v\minDepth) & $FFFFFFFF
  Define maxBits.i = PeekL(@*v\maxDepth) & $FFFFFFFF
  ; Canonicalize signed zero before the unsigned finite [0,1] check.
  If minBits = $80000000 : minBits = 0 : EndIf
  If maxBits = $80000000 : maxBits = 0 : EndIf
  If minBits > $3F800000 Or maxBits > $3F800000 : ProcedureReturn 0 : EndIf
  *rect\depth = (maxBits << 32) | minBits
  If *rect\depth <> #ANVIL_VK_VIEWPORT_DEPTH_DEFAULT And (avkBackendCaps() & #ANVIL_VK_CAP_VIEWPORT_DEPTH_RANGE) = 0
    ProcedureReturn 0
  EndIf
  If avkBackendCaps() & #ANVIL_VK_CAP_FRACTIONAL_VIEWPORT
    widthBits = PeekL(@*v\width) & $FFFFFFFF
    heightBits = PeekL(@*v\height) & $FFFFFFFF
    If widthBits = 0 Or heightBits = 0 Or widthBits >= $80000000 Or heightBits >= $80000000
      ProcedureReturn 0
    EndIf
    *rect\x = avkViewportFine(PeekL(@*v\x))
    *rect\y = avkViewportFine(PeekL(@*v\y))
    *rect\width = avkViewportFine(widthBits)
    *rect\height = avkViewportFine(heightBits)
    If *rect\width = 0 : *rect\width = 1 : EndIf
    If *rect\height = 0 : *rect\height = 1 : EndIf
    If *rect\x < -32768 * #ANVIL_VK_VIEWPORT_UNITS Or *rect\y < -32768 * #ANVIL_VK_VIEWPORT_UNITS Or *rect\width < 1 Or *rect\height < 1 Or *rect\width > 32767 * #ANVIL_VK_VIEWPORT_UNITS Or *rect\height > 32767 * #ANVIL_VK_VIEWPORT_UNITS
      ProcedureReturn 0
    EndIf
    If avkBackendMoreCaps() & #ANVIL_VK_MORE_WIDE_VIEWPORT
      ProcedureReturn Bool(*rect\x + *rect\width <= 32767 * #ANVIL_VK_VIEWPORT_UNITS And *rect\y + *rect\height <= 32767 * #ANVIL_VK_VIEWPORT_UNITS)
    EndIf
    ProcedureReturn Bool(*rect\x * 2 + *rect\width <= $3FFFFF And *rect\y * 2 + *rect\height <= $3FFFFF)
  EndIf
  If avkBackendCaps() & #ANVIL_VK_CAP_VIEWPORT_OUTSIDE_FRAMEBUFFER
    minOrigin = -32768
  EndIf
  *rect\x = avkViewportOrigin(PeekL(@*v\x))
  *rect\y = avkViewportOrigin(PeekL(@*v\y))
  *rect\width = avkIntFromF32Bits(PeekL(@*v\width))
  *rect\height = avkIntFromF32Bits(PeekL(@*v\height))
  If *rect\width < 1 Or *rect\width > 32767 Or *rect\height < 1 Or *rect\height > 32767
    ProcedureReturn 0
  EndIf
  If *rect\x < minOrigin Or *rect\y < minOrigin Or *rect\x * 256 + *rect\width * 128 > $3FFFFF Or *rect\y * 256 + *rect\height * 128 > $3FFFFF
    ProcedureReturn 0
  EndIf
  ProcedureReturn 1
EndProcedure

; Vulkan ignores the corresponding pointer when viewport or scissor is dynamic.
Procedure.i avkPipeViewport(pipe.i, *vp.VkPipelineViewportStateCreateInfo, dynamicViewport.i, dynamicScissor.i)
  Define rect.AvkViewportRect
  Define *sc.VkRect2D
  If *vp = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given no pViewportState (Anvil code -20001, missing state); a pipeline that rasterises must declare its viewport and scissor.")
  EndIf
  If (*vp\sType & $FFFFFFFF) <> #VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given a VkPipelineViewportStateCreateInfo whose sType is wrong (Anvil code -20001, wrong sType).")
  EndIf
  If (*vp\viewportCount & $FFFFFFFF) <> 1 Or (*vp\scissorCount & $FFFFFFFF) <> 1
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateGraphicsPipelines was given other than exactly one viewport and one scissor (Anvil code -20005, unsupported viewport state); multiple viewports need a capability this device does not report.")
  EndIf
  If dynamicViewport = 0 And *vp\pViewports = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateGraphicsPipelines was given a null pViewports without enabling VK_DYNAMIC_STATE_VIEWPORT (Anvil code -20005, missing static viewport); supply one viewport or make viewport and scissor dynamic.")
  EndIf
  If dynamicScissor = 0 And *vp\pScissors = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateGraphicsPipelines was given a null pScissors without enabling VK_DYNAMIC_STATE_SCISSOR (Anvil code -20005, missing static scissor); supply one scissor or make scissor dynamic.")
  EndIf
  avkPipeViewDepth[pipe] = #ANVIL_VK_VIEWPORT_DEPTH_DEFAULT
  If dynamicViewport <> 0
    avkPipeViewX[pipe] = 0 : avkPipeViewY[pipe] = 0
    avkPipeViewW[pipe] = 1 : avkPipeViewH[pipe] = 1
    If avkBackendCaps() & #ANVIL_VK_CAP_FRACTIONAL_VIEWPORT
      avkPipeViewW[pipe] = #ANVIL_VK_VIEWPORT_UNITS : avkPipeViewH[pipe] = #ANVIL_VK_VIEWPORT_UNITS
    EndIf
  Else
    If avkReadViewport(*vp\pViewports, @rect) = 0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateGraphicsPipelines requires a supported viewport with depth endpoints in [0,1].")
    EndIf
    avkPipeViewX[pipe] = rect\x : avkPipeViewY[pipe] = rect\y
    avkPipeViewW[pipe] = rect\width : avkPipeViewH[pipe] = rect\height
    avkPipeViewDepth[pipe] = rect\depth
  EndIf
  If dynamicScissor = 0
    *sc = *vp\pScissors
    avkPipeScissorX[pipe] = *sc\offset\x : avkPipeScissorY[pipe] = *sc\offset\y
    avkPipeScissorW[pipe] = *sc\extent\width & $FFFFFFFF
    avkPipeScissorH[pipe] = *sc\extent\height & $FFFFFFFF
  Else
    avkPipeScissorX[pipe] = 0 : avkPipeScissorY[pipe] = 0
    avkPipeScissorW[pipe] = 0 : avkPipeScissorH[pipe] = 0
  EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i AnvilVkGraphicsPipelineCreate(device.i, *ci.VkGraphicsPipelineCreateInfo, *out)
  Define d.i
  Define s.i
  Define rc.i
  Define vs.i
  Define fs.i
  Define lay.i
  Define rp.i
  Define k.i
  Define base.i
  Define need.i
  Define mem.i
  Define sampleMask.i
  Define blendMode.i, disabledColor.i, depthCompare.i, depthWrite.i, *raster.VkPipelineRasterizationStateCreateInfo
  Define dynamicViewport.i, dynamicLineWidth.i, dynamicBlend.i, dynamicBias.i, discard.i
  Define dynamicScissor.i, dynamicMask.i, stencil.AnvilVkStencilState
  Define *st.VkPipelineShaderStageCreateInfo
  Define *ia.VkPipelineInputAssemblyStateCreateInfo
  Define build.AnvilVkBackendPipelineBuildInfo

  If *out = 0 Or *ci = 0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  PokeI(*out, #VK_NULL_HANDLE)
  d = avkDevSlot(device)
  If d = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If AnvilVkBackendCanDraw() = 0
    ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "vkCreateGraphicsPipelines was called on a device whose backend executes no graphics pipeline (VkResult -8, VK_ERROR_FEATURE_NOT_PRESENT); the linked backend reports no draw capability, so a pipeline created here could never be submitted. A backend that only clears is not a backend that draws.")
  EndIf
  If (*ci\sType & $FFFFFFFF) <> #VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given a VkGraphicsPipelineCreateInfo whose sType is wrong (Anvil code -20001, wrong sType); it must be VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO.")
  EndIf
  If *ci\pNext <> 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateGraphicsPipelines was given a VkGraphicsPipelineCreateInfo with a pNext chain (Anvil code -20005, no pNext extension is implemented); no pipeline was created.")
  EndIf
  rc=avkPipeCheckRasterization(*ci\pRasterizationState)
  If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
  *raster=*ci\pRasterizationState : discard=Bool(*raster\rasterizerDiscardEnable)
  If discard=0
    rc=avkPipeDynamicState(*ci\pDynamicState,@dynamicMask)
    dynamicViewport=Bool(dynamicMask & (1<<#VK_DYNAMIC_STATE_VIEWPORT))
    dynamicScissor=Bool(dynamicMask & (1<<#VK_DYNAMIC_STATE_SCISSOR))
    dynamicLineWidth=Bool(dynamicMask & (1<<#VK_DYNAMIC_STATE_LINE_WIDTH))
    dynamicBias=Bool(dynamicMask & (1<<#VK_DYNAMIC_STATE_DEPTH_BIAS))
    dynamicBlend=Bool(dynamicMask & (1<<#VK_DYNAMIC_STATE_BLEND_CONSTANTS))
    If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
    If dynamicBias=0 And *raster\depthBiasEnable And (PeekL(@*raster\depthBiasClamp) & $7FFFFFFF)
      ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT,"The device does not support a nonzero depth bias clamp.")
    EndIf
  EndIf
  If *ci\basePipelineHandle <> #VK_NULL_HANDLE Or (*ci\basePipelineIndex & $FFFFFFFF) <> $FFFFFFFF
    If (*ci\basePipelineIndex & $FFFFFFFF) <> 0 Or *ci\basePipelineHandle <> #VK_NULL_HANDLE
      ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateGraphicsPipelines was asked to derive a pipeline from another (Anvil code -20005, pipeline derivatives not implemented); create each pipeline independently.")
    EndIf
  EndIf
  lay = avkLaySlot(*ci\layout)
  rp = avkRpSlot(*ci\renderPass)
  If lay = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "vkCreateGraphicsPipelines was given a stale or foreign VkPipelineLayout (Anvil code -20002, invalid layout handle); create a live layout on this device before building the pipeline.")
  EndIf
  If rp = 0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "vkCreateGraphicsPipelines was given a stale or foreign VkRenderPass (Anvil code -20002, invalid render-pass handle); create a live render pass on this device before building the pipeline.")
  EndIf
  If (*ci\subpass & $FFFFFFFF)>=avkRpSignature[rp]\subpassCount
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS,"Pipeline subpass index exceeds the render pass.")
  EndIf
  If avkLayDev[lay] <> d Or avkRpDev[rp] <> d
    ProcedureReturn avkFault(#ANVIL_VK_ERR_OWNER, "vkCreateGraphicsPipelines was given a pipeline layout or a render pass from a different VkDevice (Anvil code -20003, wrong parent); every object in one pipeline must share a device.")
  EndIf

  ; The two stages, in either order.
  If (avkU32(@*ci\stageCount)<>2 And (discard=0 Or avkU32(@*ci\stageCount)<>1)) Or *ci\pStages=0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "The graphics pipeline requires a vertex stage and permits omission of its fragment stage when rasterizer discard is enabled.")
  EndIf
  vs = 0
  fs = 0
  k = 0
  While k < avkU32(@*ci\stageCount)
    *st = *ci\pStages + (k * SizeOf(VkPipelineShaderStageCreateInfo))
    If (*st\sType & $FFFFFFFF) <> #VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given a VkPipelineShaderStageCreateInfo whose sType is wrong (Anvil code -20001, wrong sType).")
    EndIf
    If *st\pSpecializationInfo <> 0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateGraphicsPipelines was given specialization constants (Anvil code -20005, specialization not implemented); the front end walks the module as it was compiled, so a constant substituted at pipeline creation would never reach the emitted shader.")
    EndIf
    s = avkShSlot(*st\module)
    If s = 0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "vkCreateGraphicsPipelines was given a stale or foreign VkShaderModule (Anvil code -20002, invalid shader-module handle); keep every stage module live through pipeline creation.")
    EndIf
    If avkShDev[s] <> d
      ProcedureReturn avkFault(#ANVIL_VK_ERR_OWNER, "vkCreateGraphicsPipelines was given a shader module from a different VkDevice (Anvil code -20003, wrong parent); every object in one pipeline must share a device.")
    EndIf
    If (*st\stage & $FFFFFFFF) = #VK_SHADER_STAGE_VERTEX_BIT
      If avkShStage[s] <> 0
        ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given a module at the vertex stage whose SPIR-V entry point is not a Vertex entry point (Anvil code -20001, stage mismatch); the stage named in VkPipelineShaderStageCreateInfo must be the module's own execution model.")
      EndIf
      vs = s
    ElseIf (*st\stage & $FFFFFFFF) = #VK_SHADER_STAGE_FRAGMENT_BIT
      If avkShStage[s] <> 4
        ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given a module at the fragment stage whose SPIR-V entry point is not a Fragment entry point (Anvil code -20001, stage mismatch); the stage named in VkPipelineShaderStageCreateInfo must be the module's own execution model.")
      EndIf
      fs = s
    Else
      ProcedureReturn avkFault(#ANVIL_VK_ERR_UNSUPPORTED, "vkCreateGraphicsPipelines was given a shader stage that is neither vertex nor fragment (Anvil code -20005, unsupported stage); geometry, tessellation and compute stages are not implemented.")
    EndIf
    k = k + 1
  Wend
  If vs = 0 Or (discard=0 And fs=0)
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "The graphics pipeline requires one vertex stage and a fragment stage whenever rasterization is enabled.")
  EndIf

  rc = avkPipeCheckInputAssembly(*ci\pInputAssemblyState)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  *ia=*ci\pInputAssemblyState
  Define rasterSamples.i=#VK_SAMPLE_COUNT_1_BIT
  If discard
    ; Rasterization, multisampling, fragment output and depth/stencil state are ignored.
    ; Retain a live sample for the vertex work through draw submission.
    fs=0 : sampleMask=1 : blendMode=#ANVIL_VK_BLEND_DISABLED
  Else
    If avkLineTopology(*ia\topology) And dynamicLineWidth=0
      If avkU32(@*raster\lineWidth)<>$3F800000 : ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "Line pipelines require width 1.0 when wideLines is disabled.") : EndIf
    EndIf
    rc = avkPipeCheckMultisample(*ci\pMultisampleState, avkRpSignature[rp]\samples, @sampleMask)
    If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
    Define *ms.VkPipelineMultisampleStateCreateInfo=*ci\pMultisampleState
    rasterSamples=avkU32(@*ms\rasterizationSamples)
    rc = avkPipeDepthState(*ci\pDepthStencilState,avkRpSignature[rp]\depthFormat,@depthCompare,@depthWrite,@stencil)
    If rc<>#VK_SUCCESS : ProcedureReturn avkFault(rc,"The depth/stencil pipeline state cannot be represented for this subpass.") : EndIf
    rc=#VK_SUCCESS : blendMode=#ANVIL_VK_BLEND_DISABLED
    If avkRpColors[rp]\targets[0]\attachment>=0
      rc = avkPipeCheckColorBlend(*ci\pColorBlendState, @blendMode, @disabledColor, avkRpSignature[rp]\colorTargetCount)
    ElseIf avkRpSignature[rp]\samples=0
      disabledColor=$F
    EndIf
    If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf

    Define attachmentClass.i, outputClass.i, targetIndex.i, targetFormat.i
    For targetIndex = 0 To #ANVIL_VK_MAX_COLOR_TARGETS - 1
      targetFormat = avkRpFormat[rp]
      If targetIndex > 0
        If targetIndex >= avkRpSignature[rp]\colorTargetCount : Break : EndIf
        targetFormat = avkRpSignature[rp]\extraColorFormat[targetIndex - 1]
      EndIf
      ; A target the shader leaves alone takes any type.
      If targetIndex > 0 And (avkShOutMask[fs] & (1 << targetIndex)) = 0 : Continue : EndIf
      attachmentClass = avkIntegerColorClass(targetFormat) : outputClass = avkShIntegerFormat[fs * #ANVIL_VK_MAX_COLOR_TARGETS + targetIndex]
      If outputClass <> 0 Or attachmentClass
        If outputClass <> attachmentClass Or blendMode <> #ANVIL_VK_BLEND_DISABLED
          ProcedureReturn avkFault(#VK_ERROR_FORMAT_NOT_SUPPORTED, "Integer color output requires a matching signed or unsigned attachment and disabled blending.")
        EndIf
      ElseIf blendMode <> #ANVIL_VK_BLEND_DISABLED And avkFloat32Target(targetFormat)
        ProcedureReturn avkFault(#VK_ERROR_FORMAT_NOT_SUPPORTED, "Colors of 32-bit floats have no VK_FORMAT_FEATURE_COLOR_ATTACHMENT_BLEND_BIT; draw into them with blending off.")
      EndIf
    Next

    ; The stage interface. Every input the fragment shader reads must be an
    ; output the vertex shader writes, at the same location and the same width.
    ; The vertex shader may write more: what nobody reads is left out.
    For k = 0 To #ANVIL_SPV_MAX_ATTRS - 1
      If avkShEmpty[fs] Or avkShInComp[(fs * #ANVIL_SPV_MAX_ATTRS) + k] = 0 : Continue : EndIf
      If k >= #ANVIL_SPV_MAX_VARYINGS
        ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "The fragment shader reads an input the vertex shader does not write (Anvil code -20001, interface mismatch).")
      EndIf
      If avkShOutComp[(vs * #ANVIL_SPV_MAX_VARYINGS) + k] <> avkShInComp[(fs * #ANVIL_SPV_MAX_ATTRS) + k]
        ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "A fragment shader input and the vertex shader output at its Location differ in width, or there is no such output (Anvil code -20001, interface mismatch).")
      EndIf
    Next
    Define pushNeeded.i = 0
    While avkShPushNeed[fs] >> pushNeeded : pushNeeded = pushNeeded + 1 : Wend
    If avkShPush[fs] <> 0 And avkLayPushBytesOf(lay,#VK_SHADER_STAGE_FRAGMENT_BIT) < pushNeeded * 4
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given a fragment shader that reads the push-constant block through a pipeline layout that declares no push constant range (Anvil code -20001, layout mismatch); declare a sixteen-byte fragment-stage range at offset zero.")
    EndIf
    If avkShUsesVarying[fs] <> 0 And avkShOutCount[vs] < 1
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given a fragment shader that interpolates a varying its vertex shader never writes (Anvil code -20001, interface mismatch); the vertex stage must write the Location the fragment stage reads.")
    EndIf
    If avkShUniform[fs] And avkLayHasBinding(lay,avkShUniformSet[fs],avkShUniformBinding[fs],#VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER)=0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS,"The pipeline layout lacks the fragment shader's uniform descriptor.")
    EndIf
    If avkShSample[fs] And avkLayHasBinding(lay,avkShSampleSet[fs],avkShSampleBinding[fs],avkShSampleType[fs])=0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS,"The pipeline layout lacks the fragment shader's combined image sampler or uniform texel buffer.")
    EndIf

  EndIf
  s = 1
  While s <= #ANVIL_VK_MAX_PIPELINES And avkPipeLive[s] <> 0 : s = s + 1 : Wend
  If s > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn #VK_ERROR_TOO_MANY_OBJECTS : EndIf

  ; Fill the plan BEFORE the backend is asked to compile it, and mark the
  ; slot live only once the backend has said yes. A half-built pipeline
  ; that a later call could find is worse than no pipeline at all.
  avkPipeDev[s] = d
  avkPipeTakeLayout(s,lay)
  avkPipeSubpass[s] = *ci\subpass & $FFFFFFFF
  avkPipeRp[s] = rp
  avkRenderPassSignatureCopy(@avkPipeSignature[s], @avkRpSignature[rp])
  avkPipeRestart[s] = Bool(*ia\primitiveRestartEnable)
  avkPipeTopology[s] = *ia\topology & $FFFFFFFF
  avkPipeDiscard[s] = discard
  avkCopyStateWords(@stencil,@avkPipeStencil[s],SizeOf(AnvilVkStencilState))
  avkPipeDynamicStencil[s]=dynamicMask & ((1<<#VK_DYNAMIC_STATE_STENCIL_COMPARE_MASK) | (1<<#VK_DYNAMIC_STATE_STENCIL_WRITE_MASK) | (1<<#VK_DYNAMIC_STATE_STENCIL_REFERENCE))
  avkPipeDynamicBias[s]=dynamicBias
  avkPipeDynamicBlend[s] = dynamicBlend
  avkPipeDynamicLineWidth[s] = dynamicLineWidth
  avkPipeDynamicViewport[s] = dynamicViewport
  avkPipeDynamicScissor[s] = dynamicScissor
  avkPipePosAttr[s] = avkShPosAttr[vs]
  avkPipeColourSrc[s] = avkShColourSrc[fs]
  avkPipeColourIdx[s] = avkShColourIdx[fs]
  avkPipeUsesPush[s] = avkShPush[fs] : avkPipePushNeed[s] = avkShPushNeed[fs]
  avkPipeUsesUniform[s] = avkShUniform[fs]
  avkPipeUniformBytes[s]=avkShUniformBytes[fs]
  avkPipeUsesSample[s] = avkShSample[fs]
  avkPipeUsesVarying[s] = avkShUsesVarying[fs]
  avkPipeUniformBinding[s] = avkShUniformBinding[fs]
  avkPipeSampleBinding[s] = avkShSampleBinding[fs]
  avkPipeSampleType[s] = avkShSampleType[fs]
  avkPipeUniformSet[s]=avkShUniformSet[fs] : avkPipeSampleSet[s]=avkShSampleSet[fs]
  avkPipeSampleCoord[s] = avkShSampleCoord[fs]
  avkPipeSampleMask[s] = sampleMask
  avkPipeRasterSamples[s] = rasterSamples
  avkPipeCullMode[s]=*raster\cullMode : avkPipeFrontFace[s]=*raster\frontFace
  ; Vulkan applies face culling to polygons. Line segments have no face.
  If avkLineTopology(*ia\topology) : avkPipeCullMode[s]=#VK_CULL_MODE_NONE : EndIf
  If discard
    avkPipeCullMode[s]=#VK_CULL_MODE_FRONT_AND_BACK : avkPipeFrontFace[s]=#VK_FRONT_FACE_COUNTER_CLOCKWISE
    avkPipeUsesVarying[s]=0 : avkPipeColourSrc[s]=#ANVIL_SPV_COLOUR_IR
  EndIf
  avkPipeDepthBias[s]=Bool(discard=0 And *raster\depthBiasEnable)
  If avkPipeDepthBias[s] And dynamicBias=0
    avkPipeBiasConstant[s]=PeekL(@*raster\depthBiasConstantFactor)
    avkPipeBiasSlope[s]=PeekL(@*raster\depthBiasSlopeFactor)
  EndIf
  avkPipeDepthCompare[s]=depthCompare : avkPipeDepthWrite[s]=depthWrite
  avkPipeDisabledColor[s] = disabledColor
  Define emptyFragment.i
  avkPipeOutMask[s] = 0
  If discard=0 : emptyFragment=avkShEmpty[fs] : avkPipeOutMask[s]=avkShOutMask[fs] : EndIf
  If emptyFragment
    ; The backend's stand-in program feeds the tile buffer. No attachment
    ; may take a color from it.
    avkPipeDisabledColor[s] = #VK_COLOR_COMPONENT_R_BIT | #VK_COLOR_COMPONENT_G_BIT | #VK_COLOR_COMPONENT_B_BIT | #VK_COLOR_COMPONENT_A_BIT
    avkPipeUsesVarying[s]=0 : avkPipeColourSrc[s]=#ANVIL_SPV_COLOUR_IR
  EndIf
  avkPipeBlendMode[s] = blendMode
  If blendMode=#ANVIL_VK_BLEND_EQUATION : avkPipeStoreBlendEquation(s,*ci\pColorBlendState,dynamicBlend) : EndIf
  base = s * #ANVIL_SPV_MAX_VARYINGS
  ; The outputs the fragment shader reads, in Location order without gaps.
  Define kept.i = 0
  avkPipeVaryDrop[s] = 0
  For k = 0 To #ANVIL_SPV_MAX_VARYINGS - 1
    avkPipeVaryComp[base + k] = 0 : avkPipeVarySrc[base + k] = -1
    If avkShOutComp[(vs * #ANVIL_SPV_MAX_VARYINGS) + k] = 0 : Continue : EndIf
    If discard Or emptyFragment Or avkShInComp[(fs * #ANVIL_SPV_MAX_ATTRS) + k] = 0
      avkPipeVaryDrop[s] = avkPipeVaryDrop[s] | (1 << k)
    Else
      avkPipeVaryComp[base + kept] = avkShOutComp[(vs * #ANVIL_SPV_MAX_VARYINGS) + k]
      avkPipeVarySrc[base + kept] = avkShOutSrc[(vs * #ANVIL_SPV_MAX_VARYINGS) + k]
      kept = kept + 1
    EndIf
  Next
  avkPipeVaryCount[s] = kept
  base = s * 4
  k = 0
  While k < 4
    avkPipeConst[base + k] = avkShConst[(fs * 4) + k]
    k = k + 1
  Wend
  base = s * #ANVIL_SPV_MAX_ATTRS
  k = 0
  While k < #ANVIL_SPV_MAX_ATTRS
    avkPipeAttrComp[base + k] = 0
    avkPipeShaderInputComp[base + k] = 0
    avkPipeAttrOffset[base + k] = 0
    avkPipeAttrBinding[base + k] = 0
    k = k + 1
  Wend
  avkPipeBindCount[s] = 0
  base = s * #ANVIL_VK_MAX_BINDINGS
  k = 0
  While k < #ANVIL_VK_MAX_BINDINGS
    avkPipeBindStride[base + k] = 0
    avkPipeBindRate[base + k] = #VK_VERTEX_INPUT_RATE_VERTEX
    k = k + 1
  Wend
  rc = avkPipeVertexInput(s, vs, *ci\pVertexInputState)
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  If discard
    avkPipeViewX[s]=0 : avkPipeViewY[s]=0 : avkPipeViewW[s]=1 : avkPipeViewH[s]=1
    avkPipeViewDepth[s] = #ANVIL_VK_VIEWPORT_DEPTH_DEFAULT
    If avkBackendCaps() & #ANVIL_VK_CAP_FRACTIONAL_VIEWPORT
      avkPipeViewW[s] = #ANVIL_VK_VIEWPORT_UNITS : avkPipeViewH[s] = #ANVIL_VK_VIEWPORT_UNITS
    EndIf
    avkPipeScissorX[s]=0 : avkPipeScissorY[s]=0 : avkPipeScissorW[s]=1 : avkPipeScissorH[s]=1
  Else
    rc = avkPipeViewport(s, *ci\pViewportState, dynamicViewport, dynamicScissor)
    If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  EndIf
  If avkPipePosAttr[s] < 0 Or avkPipePosAttr[s] >= avkPipeAttrCount[s]
    ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkCreateGraphicsPipelines was given a vertex shader whose position attribute is not one of the pipeline's vertex attributes (Anvil code -20001, interface mismatch); the attribute gl_Position is built from must be described in the vertex input state.")
  EndIf

  ; The backend's own memory for this pipeline, out of the same device
  ; heap the application allocates from. It is an internal allocation:
  ; no VkDeviceMemory handle names it and vkFreeMemory cannot reach it.
  need = avkBackendPipelineBytes()
  If need <= 0
    ProcedureReturn avkFault(#VK_ERROR_INITIALIZATION_FAILED, "the graphics backend reported that a pipeline needs no memory at all (VkResult -3, VK_ERROR_INITIALIZATION_FAILED); no pipeline was created. This is a backend defect, not a caller error.")
  EndIf
  rc = avkHeapBind()
  If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  mem = avkInternalAlloc(need)
  If mem <= 0
    ProcedureReturn avkFault(#VK_ERROR_OUT_OF_DEVICE_MEMORY, "vkCreateGraphicsPipelines could not reserve device memory for the compiled shaders and their shader record (VkResult -2, VK_ERROR_OUT_OF_DEVICE_MEMORY); no pipeline was created. Free an allocation, or declare a larger Vulkan window, and create the pipeline before the application's own allocations fill the heap.")
  EndIf
  avkPipeCodeMem[s] = mem
  avkPipeCodeBase[s] = avkHeapBase + avkMemOffset[mem]
  avkPipeCodeBytes[s] = need
  If avkShIr[vs]\valid = 0 Or avkShIrGen[vs] <> avkShGen[vs] Or (discard=0 And (avkShIr[fs]\valid=0 Or avkShIrGen[fs]<>avkShGen[fs]))
    avkInternalFree(mem)
    avkPipeCodeMem[s] = 0
    ProcedureReturn avkFault(#VK_ERROR_INITIALIZATION_FAILED, "vkCreateGraphicsPipelines found that a vertex or fragment module's verified typed IR lifetime ended before backend lowering (VkResult -3, VK_ERROR_INITIALIZATION_FAILED); no pipeline was published.")
  EndIf
  build\pipeline = s
  build\dynamicViewport = dynamicViewport
  build\base = avkPipeCodeBase[s]
  build\bytes = need
  build\vertexIr = @avkShIr[vs]\module
  build\discardRaster=discard : build\emptyFragment=emptyFragment
  If discard=0 : build\fragmentIr = @avkShIr[fs]\module : EndIf
  rc = avkBackendPipelineBuild(@build)
  If rc <> #VK_SUCCESS
    avkInternalFree(mem)
    avkPipeCodeMem[s] = 0
    ProcedureReturn rc
  EndIf
  avkPipeGen[s] = avkNextGen(avkPipeGen[s])
  avkPipeKind[s] = 0
  avkPipeLive[s] = 1
  PokeI(*out, avkToken(#ANVIL_VK_TYPE_PIPELINE, s, avkPipeGen[s]))
  ProcedureReturn #VK_SUCCESS
EndProcedure

; ----------------------------------------------------------------------
;  The plan, as the backend reads it. Every one of these takes the
;  backend's own slot number, which is what avkBackendPipelineBuild was
;  handed, so a stale handle cannot reach one.
; ----------------------------------------------------------------------
Procedure.i AnvilVkPipelineAttrCount(pipe.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn 0 : EndIf
  ProcedureReturn avkPipeAttrCount[pipe]
EndProcedure

Procedure.i AnvilVkPipelineAttrComponents(pipe.i, k.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn 0 : EndIf
  If k < 0 Or k >= #ANVIL_SPV_MAX_ATTRS : ProcedureReturn 0 : EndIf
  ProcedureReturn avkPipeAttrComp[(pipe * #ANVIL_SPV_MAX_ATTRS) + k]
EndProcedure

Procedure.i AnvilVkPipelineAttrEncoding(pipe.i, k.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn -1 : EndIf
  If k < 0 Or k >= #ANVIL_SPV_MAX_ATTRS : ProcedureReturn -1 : EndIf
  ProcedureReturn avkPipeAttrEncoding[(pipe * #ANVIL_SPV_MAX_ATTRS) + k]
EndProcedure

Procedure.i AnvilVkPipelineShaderInputComponents(pipe.i, k.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn 0 : EndIf
  If k < 0 Or k >= #ANVIL_SPV_MAX_ATTRS : ProcedureReturn 0 : EndIf
  ProcedureReturn avkPipeShaderInputComp[(pipe * #ANVIL_SPV_MAX_ATTRS) + k]
EndProcedure

Procedure.i AnvilVkPipelineAttrOffset(pipe.i, k.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn 0 : EndIf
  If k < 0 Or k >= #ANVIL_SPV_MAX_ATTRS : ProcedureReturn 0 : EndIf
  ProcedureReturn avkPipeAttrOffset[(pipe * #ANVIL_SPV_MAX_ATTRS) + k]
EndProcedure

; Which binding attribute k is fetched from, and that binding's stride.
; The two together are what an attribute record needs, and they are read
; per attribute rather than per pipeline because two attributes of one
; pipeline can now come out of two buffers at two strides.
Procedure.i AnvilVkPipelineAttrBinding(pipe.i, k.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn 0 : EndIf
  If k < 0 Or k >= #ANVIL_SPV_MAX_ATTRS : ProcedureReturn 0 : EndIf
  ProcedureReturn avkPipeAttrBinding[(pipe * #ANVIL_SPV_MAX_ATTRS) + k]
EndProcedure

Procedure.i AnvilVkPipelineBindingStride(pipe.i, b.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn 0 : EndIf
  If b < 0 Or b >= #ANVIL_VK_MAX_BINDINGS : ProcedureReturn 0 : EndIf
  ProcedureReturn avkPipeBindStride[(pipe * #ANVIL_VK_MAX_BINDINGS) + b]
EndProcedure

Procedure.i AnvilVkPipelineBindingBytes(pipe.i, b.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn 0 : EndIf
  If b < 0 Or b >= #ANVIL_VK_MAX_BINDINGS : ProcedureReturn 0 : EndIf
  ProcedureReturn avkPipeBindBytes[(pipe * #ANVIL_VK_MAX_BINDINGS) + b]
EndProcedure

Procedure.i AnvilVkPipelineBindingRate(pipe.i, b.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn #VK_VERTEX_INPUT_RATE_VERTEX : EndIf
  If b < 0 Or b >= #ANVIL_VK_MAX_BINDINGS : ProcedureReturn #VK_VERTEX_INPUT_RATE_VERTEX : EndIf
  ProcedureReturn avkPipeBindRate[(pipe * #ANVIL_VK_MAX_BINDINGS) + b]
EndProcedure

Procedure.i AnvilVkPipelinePositionAttr(pipe.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn -1 : EndIf
  ProcedureReturn avkPipePosAttr[pipe]
EndProcedure

Procedure.i AnvilVkPipelineVaryingCount(pipe.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn 0 : EndIf
  ProcedureReturn avkPipeVaryCount[pipe]
EndProcedure

Procedure.i AnvilVkPipelineDroppedVaryings(pipe.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn 0 : EndIf
  ProcedureReturn avkPipeVaryDrop[pipe]
EndProcedure

Procedure.i AnvilVkPipelineVaryingComponents(pipe.i, k.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn 0 : EndIf
  If k < 0 Or k >= #ANVIL_SPV_MAX_VARYINGS : ProcedureReturn 0 : EndIf
  ProcedureReturn avkPipeVaryComp[(pipe * #ANVIL_SPV_MAX_VARYINGS) + k]
EndProcedure

Procedure.i AnvilVkPipelineVaryingSource(pipe.i, k.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn -1 : EndIf
  If k < 0 Or k >= #ANVIL_SPV_MAX_VARYINGS : ProcedureReturn -1 : EndIf
  ProcedureReturn avkPipeVarySrc[(pipe * #ANVIL_SPV_MAX_VARYINGS) + k]
EndProcedure

Procedure.i AnvilVkPipelineColourSource(pipe.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn -1 : EndIf
  ProcedureReturn avkPipeColourSrc[pipe]
EndProcedure

Procedure.i AnvilVkPipelineUsesPushConstants(pipe.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn 0 : EndIf
  ProcedureReturn avkPipeUsesPush[pipe]
EndProcedure

Procedure.i AnvilVkPipelineUsesUniformBuffer(pipe.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn 0 : EndIf
  ProcedureReturn avkPipeUsesUniform[pipe]
EndProcedure

Procedure.i AnvilVkPipelineUniformReadBytes(pipe.i)
  If pipe<1 Or pipe>#ANVIL_VK_MAX_PIPELINES : ProcedureReturn 0 : EndIf
  ProcedureReturn avkPipeUniformBytes[pipe]
EndProcedure

; The color targets of the pipeline's subpass and the Locations it writes.
Procedure.i AnvilVkPipelineTargetCount(pipe.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn 0 : EndIf
  ProcedureReturn avkPipeSignature[pipe]\colorTargetCount
EndProcedure

Procedure.i AnvilVkPipelineTargetFormat(pipe.i, target.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES Or target < 0 Or target >= #ANVIL_VK_MAX_COLOR_TARGETS : ProcedureReturn 0 : EndIf
  If target = 0 : ProcedureReturn avkPipeSignature[pipe]\format : EndIf
  ProcedureReturn avkPipeSignature[pipe]\extraColorFormat[target - 1]
EndProcedure

; Whether the shaders of the pipeline's subpass write red first: one order for
; every target, because one set of blend constants serves them all.
Procedure.i AnvilVkPipelineRedFirst(pipe.i)
  Define i.i
  For i = 0 To AnvilVkPipelineTargetCount(pipe) - 1
    If avkRedFirstTarget(AnvilVkPipelineTargetFormat(pipe, i)) : ProcedureReturn 1 : EndIf
  Next
  ProcedureReturn 0
EndProcedure

Procedure.i AnvilVkPipelineSamples(pipe.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn 1 : EndIf
  ProcedureReturn avkPipeRasterSamples[pipe]
EndProcedure

Procedure.i AnvilVkPipelineOutputMask(pipe.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn 0 : EndIf
  ProcedureReturn avkPipeOutMask[pipe]
EndProcedure

Procedure.i AnvilVkPipelineUsesSampledImage(pipe.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn 0 : EndIf
  ProcedureReturn avkPipeUsesSample[pipe]
EndProcedure

; The fragment shader fetches from a texel buffer instead of sampling an image.
Procedure.i AnvilVkPipelineUsesTexelBuffer(pipe.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn 0 : EndIf
  ProcedureReturn Bool(avkPipeUsesSample[pipe] <> 0 And avkPipeSampleType[pipe] = #VK_DESCRIPTOR_TYPE_UNIFORM_TEXEL_BUFFER)
EndProcedure

Procedure.i AnvilVkPipelineUsesVarying(pipe.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn 0 : EndIf
  ProcedureReturn avkPipeUsesVarying[pipe]
EndProcedure

Procedure.i AnvilVkPipelineSampleBinding(pipe.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn -1 : EndIf
  ProcedureReturn avkPipeSampleBinding[pipe]
EndProcedure

Procedure.i AnvilVkPipelineSampleCoord(pipe.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn -1 : EndIf
  ProcedureReturn avkPipeSampleCoord[pipe]
EndProcedure

Procedure.i AnvilVkPipelineColourConstant(pipe.i, k.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn 0 : EndIf
  If k < 0 Or k > 3 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkPipeConst[(pipe * 4) + k]
EndProcedure

Procedure.i AnvilVkPipelineViewportWidth(pipe.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn 0 : EndIf
  ProcedureReturn avkPipeViewW[pipe]
EndProcedure

Procedure.i AnvilVkPipelineViewportHeight(pipe.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn 0 : EndIf
  ProcedureReturn avkPipeViewH[pipe]
EndProcedure

Procedure.q AnvilVkPipelineViewportDepth(pipe.i)
  ProcedureReturn avkPipeViewDepth[pipe]
EndProcedure

Procedure.i AnvilVkPipelineDynamicViewport(pipe.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn 0 : EndIf
  ProcedureReturn avkPipeDynamicViewport[pipe]
EndProcedure

Procedure.i avkStencilReady(c.i,p.i)
  Define face.i, required.i=avkPipeDynamicStencil[p], faces.i=3
  If avkPipeStencil[p]\enabled=0 Or required=0 : ProcedureReturn 1 : EndIf
  If avkPipeTopology[p]<=#VK_PRIMITIVE_TOPOLOGY_LINE_STRIP
    faces=1
  Else
    faces=faces & (~avkPipeCullMode[p])
  EndIf
  For face=0 To 1
    If (faces & (1<<face)) And (avkCbStencil[c]\defined[face] & required)<>required : ProcedureReturn 0 : EndIf
  Next
  ProcedureReturn 1
EndProcedure

Procedure avkResolveDrawStencil(*draw.AnvilVkBackendDraw,p.i,slot.i)
  Define mask.i=avkPipeDynamicStencil[p], i.i, *face.VkStencilOpState
  avkCopyStateWords(@avkPipeStencil[p],@*draw\stencil,SizeOf(AnvilVkStencilState))
  If *draw\stencil\enabled=0 Or mask=0 : ProcedureReturn : EndIf
  For i=0 To 1
    *face=@*draw\stencil\face[i]
    If mask & (1<<#VK_DYNAMIC_STATE_STENCIL_COMPARE_MASK) : *face\compareMask=avkRecordedDraw[slot]\stencil\compareMask[i] : EndIf
    If mask & (1<<#VK_DYNAMIC_STATE_STENCIL_WRITE_MASK) : *face\writeMask=avkRecordedDraw[slot]\stencil\writeMask[i] : EndIf
    If mask & (1<<#VK_DYNAMIC_STATE_STENCIL_REFERENCE) : *face\reference=avkRecordedDraw[slot]\stencil\reference[i] : EndIf
  Next
EndProcedure

Procedure avkResolveDrawDepthBias(*draw.AnvilVkBackendDraw,pipe.i,slot.i)
  *draw\depthBiasEnable=avkPipeDepthBias[pipe]
  If avkPipeDynamicBias[pipe]
    *draw\depthBiasConstantBits=avkRecordedDraw[slot]\biasConstantBits
    *draw\depthBiasSlopeBits=avkRecordedDraw[slot]\biasSlopeBits
  Else
    *draw\depthBiasConstantBits=avkPipeBiasConstant[pipe]
    *draw\depthBiasSlopeBits=avkPipeBiasSlope[pipe]
  EndIf
EndProcedure

Procedure avkResolveDrawBlend(*draw.AnvilVkBackendDraw,pipe.i,slot.i)
  *draw\blendMode=avkPipeBlendMode[pipe]
  *draw\blendEquation=@avkPipeBlendEquation[pipe]
  If *draw\blendMode<>#ANVIL_VK_BLEND_EQUATION : ProcedureReturn : EndIf
  If avkPipeDynamicBlend[pipe]
    *draw\blendConstants01=avkRecordedDraw[slot]\blendConstants01
    *draw\blendConstants23=avkRecordedDraw[slot]\blendConstants23
  Else
    *draw\blendConstants01=PeekQ(@avkPipeBlendEquation[pipe]\constants[0])
    *draw\blendConstants23=PeekQ(@avkPipeBlendEquation[pipe]\constants[2])
  EndIf
EndProcedure

Procedure.i AnvilVkPipelineBlendMode(pipe.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn #ANVIL_VK_BLEND_DISABLED : EndIf
  ProcedureReturn avkPipeBlendMode[pipe]
EndProcedure

Procedure.i AnvilVkPipelineCodeBytes(pipeline.i)
  Define s.i
  s = avkPipeSlot(pipeline)
  If s = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkPipeCodeBytes[s]
EndProcedure

; vkCmdBeginRenderPass. The attachment's image becomes a reference of
; this command buffer, so the submission retains it and the layout the
; render pass ends in reaches the image when the submission completes.
;
; THE ENTRY LAYOUT IS "ANY" AND THAT IS NOT A SHORTCUT. The attachment's
; initialLayout is VK_IMAGE_LAYOUT_UNDEFINED, which the specification
; defines as "the previous contents may be discarded"; a render pass that
; began that way imposes nothing on the image it is handed, so demanding
; a layout at submit time would refuse a perfectly legal program.
; The tile clear takes a BGRA word for normalized targets. Integer tiles
; take the original integer components in the target's packed representation.
; Natively stored colors give their own texel, eight bytes for the widest.
; A clear color as one texel of its format: the first eight bytes here, the
; rest of a sixteen-byte one from avkRenderAttachmentClearHigh.
Procedure.i avkRenderAttachmentClearHigh(format.i,*value)
  If avkTiledColorTexelBytes(format)=16 : ProcedureReturn PeekQ(*value+8) : EndIf
  ProcedureReturn 0
EndProcedure

; A raster color format's clear stays ARGB8888. The unit that draws into it
; converts both, so a cleared and a drawn color become the same texel.
Procedure.i avkRenderAttachmentClearWord(format.i,*value)
  If avkTiledColorTexelBytes(format) And avkRasterColor(format)=0
    Protected Dim pattern.l[4]
    avkTiledColorPattern(format,*value,@pattern[0])
    If avkTiledColorTexelBytes(format)>=8 : ProcedureReturn PeekQ(@pattern[0]) : EndIf
    ProcedureReturn avkU32(@pattern[0])
  EndIf
  If avkRgba8Integer(format) : ProcedureReturn avkPackRgba8Integer(*value) : EndIf
  If avkR32Integer(format) Or avkFloat32Target(format) : ProcedureReturn avkU32(*value) : EndIf
  Define red.i=avkUnorm8FromF32Bits(avkU32(*value))
  Define green.i=avkUnorm8FromF32Bits(avkU32(*value+4))
  Define blue.i=avkUnorm8FromF32Bits(avkU32(*value+8))
  Define alpha.i=avkUnorm8FromF32Bits(avkU32(*value+12))
  ProcedureReturn (alpha<<24) | (red<<16) | (green<<8) | blue
EndProcedure

Procedure.i avkRecordColorView(c.i,view.i,initial.i,finalLayout.i)
  Define iv.i=avkIvSlot(view),img.i,ref.i
  If iv=0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  img=avkImgSlot(avkIvImage[iv])
  If img=0 Or img<>avkIvImgSlot[iv] Or avkImgBound[img]=0 : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
  ref=avkCbLayerRef(c,avkIvImage[iv],img,avkIvBaseLayer[iv])
  If ref<0 : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
  If initial<>#VK_IMAGE_LAYOUT_UNDEFINED
    If avkRefClaim(c,ref,initial)=0 : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
  EndIf
  avkRefCur[avkRefIndex(c,ref)]=finalLayout
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkRecordColorPass(c.i,rp.i,fb.i,clearCount.i,*values)
  Define i.i,rc.i,count.i=avkFbColorViews[fb]\count,targetCount.i=avkRpSignature[rp]\colorTargetCount
  Define *target.AvkRenderPassColorAttachment
  If avkFbLayers[fb]<>1 : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
  For i=0 To targetCount-1
    *target=@avkRpColors[rp]\targets[i]
    If *target\attachment>=count : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    avkCbColorClears[c]\value[i]=0 : avkCbColorClears[c]\high[i]=0
    If *target\loadOp=#VK_ATTACHMENT_LOAD_OP_CLEAR
      If *values=0 Or clearCount<=*target\attachment : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
      avkCbColorClears[c]\value[i]=avkRenderAttachmentClearWord(*target\format,*values+*target\attachment*16)
      avkCbColorClears[c]\high[i]=avkRenderAttachmentClearHigh(*target\format,*values+*target\attachment*16)
    EndIf
    rc=avkRecordColorView(c,avkFbColorViews[fb]\view[*target\attachment],*target\initialLayout,*target\finalLayout)
    If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
    If *target\resolveAttachment>=0
      If *target\resolveAttachment>=count : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
      If *target\resolveClear And (*values=0 Or clearCount<=*target\resolveAttachment) : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
      rc=avkRecordColorView(c,avkFbColorViews[fb]\view[*target\resolveAttachment],*target\resolveInitialLayout,*target\resolveFinalLayout)
      If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
    EndIf
  Next
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure avkOpenRenderPass(c.i,fb.i,framebuffer.i,renderPass.i)
  avkCbFb[c]=fb : avkCbFbHandle[c]=framebuffer
  avkCbSubpass[c]=0 : avkCbRpHandle[c]=renderPass : avkCbRpActive[c]=1
  avkCbPassDrawStart[c]=avkCbDrawCount[c]
  avkCbPassPreviousDraw[c]=avkCbDrawTail[c]
EndProcedure

Procedure.i avkRecordDepthPass(c.i,rp.i,fb.i,clearCount.i,*values)
  If avkRpSignature[rp]\depthFormat=0 : ProcedureReturn #VK_SUCCESS : EndIf
  Define depthIndex.i=avkRpDepthIndex[rp],view.i=avkPassDepthView(rp,fb),rc.i
  rc=avkFramebufferDepthViewCheck(view,avkFbDev[fb],avkRpSignature[rp]\depthFormat,avkRpSignature[rp]\samples,avkFbW[fb],avkFbH[fb],avkFbLayers[fb])
  If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
  avkCbDepthTarget[c]\format=avkRpSignature[rp]\depthFormat
  avkCbDepthTarget[c]\stencilClear=0 : avkCbDepthTarget[c]\clearBits=0
  avkCbDepthTarget[c]\stencilLoad=Bool(avkRpStencilLoad[rp]=#VK_ATTACHMENT_LOAD_OP_LOAD)
  avkCbDepthTarget[c]\stencilStore=Bool(avkRpStencilStore[rp]=#VK_ATTACHMENT_STORE_OP_STORE)
  If avkRpDepthLoad[rp]=#VK_ATTACHMENT_LOAD_OP_CLEAR Or avkRpStencilLoad[rp]=#VK_ATTACHMENT_LOAD_OP_CLEAR
    If *values=0 Or clearCount<=depthIndex : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    avkCbDepthTarget[c]\clearBits=avkU32(*values+depthIndex*16)
    avkCbDepthTarget[c]\stencilClear=avkU32(*values+depthIndex*16+4) & 255
  EndIf
  rc=avkRecordColorView(c,view,avkRpDepthInitial[rp],avkRpDepthFinal[rp])
  If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
  avkCbDepthTarget[c]\load=Bool(avkRpDepthLoad[rp]=#VK_ATTACHMENT_LOAD_OP_LOAD)
  avkCbDepthTarget[c]\depthOnly=Bool(avkRpColors[rp]\targets[0]\attachment<0)
  avkCbDepthTarget[c]\store=Bool(avkRpDepthStore[rp]=#VK_ATTACHMENT_STORE_OP_STORE)
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure AnvilVkCmdBeginRenderPass(commandBuffer.i, renderPass.i, framebuffer.i, *area.VkRect2D, clearCount.i, *pClearValues)
  Define c.i
  Define rp.i
  Define fb.i
  Define iv.i
  Define img.i
  Define k.i

  c = avkCmdSlot(commandBuffer)
  If c = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkCmdBeginRenderPass was given a VkCommandBuffer handle that is not live (Anvil code -20002, stale or foreign handle); nothing was recorded.")
    ProcedureReturn
  EndIf
  If avkCmdLevel[c]<>#VK_COMMAND_BUFFER_LEVEL_PRIMARY
    avkCbFail(c,#ANVIL_VK_ERR_STATE,"A secondary buffer inherits its render pass from the primary.")
    ProcedureReturn
  EndIf
  If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdBeginRenderPass was called on a command buffer that is not recording (Anvil code -20004, wrong command buffer state); call vkBeginCommandBuffer first.")
    ProcedureReturn
  EndIf
  If avkCbRpActive[c] <> 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdBeginRenderPass was called inside a render pass that is already begun (Anvil code -20004, render pass already open); render passes do not nest, so end the first one with vkCmdEndRenderPass.")
    ProcedureReturn
  EndIf
  rp = avkRpSlot(renderPass)
  fb = avkFbSlot(framebuffer)
  If rp = 0 Or fb = 0
    avkCbFail(c, #ANVIL_VK_ERR_HANDLE, "vkCmdBeginRenderPass was given a VkRenderPass or VkFramebuffer handle that is not live (Anvil code -20002, stale or foreign handle); the command buffer is now invalid and vkEndCommandBuffer will say so.")
    ProcedureReturn
  EndIf
  If avkRenderPassSignatureEqual(@avkFbSignature[fb], @avkRpSignature[rp]) = 0
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdBeginRenderPass was given a framebuffer that was not created for this render pass (Anvil code -20001, incompatible framebuffer); the attachment compatibility descriptions must match, while load/store operations and layouts may differ.")
    ProcedureReturn
  EndIf
  ; The view remains a live dependency. The creation render pass does not:
  ; compatibility was captured when the framebuffer was created.
  If avkIvSlot(avkFbViewHandle[fb]) <> avkFbView[fb]
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdBeginRenderPass was given a framebuffer whose attachment view has since been destroyed or replaced (Anvil code -20004, stale framebuffer dependency); rebuild the framebuffer from current live handles.")
    ProcedureReturn
  EndIf
  If avkRpDev[rp] <> avkPoolDev[avkCmdPool[c]] Or avkFbDev[fb] <> avkPoolDev[avkCmdPool[c]]
    avkCbFail(c, #ANVIL_VK_ERR_OWNER, "vkCmdBeginRenderPass was given a render pass that belongs to a different VkDevice from the command buffer's pool (Anvil code -20003, wrong parent); every object in one command buffer must share one device.")
    ProcedureReturn
  EndIf
  If *area = 0 Or (*area\offset\x & $FFFFFFFF) <> 0 Or (*area\offset\y & $FFFFFFFF) <> 0
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdBeginRenderPass was given a render area that does not start at the framebuffer's origin (Anvil code -20005, unsupported render area); this backend renders whole tiles over the whole render target, so a partial render area would clear and store pixels outside it.")
    ProcedureReturn
  EndIf
  If (*area\extent\width & $FFFFFFFF) <> avkFbW[fb] Or (*area\extent\height & $FFFFFFFF) <> avkFbH[fb]
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdBeginRenderPass was given a render area that is not the whole framebuffer (Anvil code -20005, unsupported render area); see above - the tile geometry covers the whole target.")
    ProcedureReturn
  EndIf
  ; Keep the layouts left by commands before the pass. Later barriers
  ; and render-pass final layouts update the submission's exit state.
  avkCaptureRenderLayouts(c)
  If avkRpSignature[rp]\colorTargetCount>1
    Define rc.i=avkRecordColorPass(c,rp,fb,clearCount,*pClearValues)
    If rc<>#VK_SUCCESS
      avkCbFail(c,rc,"The multiple-color render pass has a stale attachment, incompatible layout or missing clear value.")
      ProcedureReturn
    EndIf
    rc=avkRecordDepthPass(c,rp,fb,clearCount,*pClearValues)
    If rc<>#VK_SUCCESS
      avkCbFail(c,rc,"The render pass has an invalid depth view, initial layout or clear value.")
      ProcedureReturn
    EndIf
    avkOpenRenderPass(c,fb,framebuffer,renderPass)
    ProcedureReturn
  EndIf
  ; Clear values are indexed by attachment. A resolve fills the render
  ; area, so only the multisampled attachment needs a physical load clear.
  If avkRpColors[rp]\targets[0]\resolveAttachment>=0
    If avkFbResolveIndex[fb]<>avkRpColors[rp]\targets[0]\resolveAttachment Or avkIvSlot(avkFbResolveView[fb])=0
      avkCbFail(c,#ANVIL_VK_ERR_HANDLE,"The framebuffer does not provide the resolve attachment view.")
      ProcedureReturn
    EndIf
    If avkRpColors[rp]\targets[0]\resolveClear And (clearCount<=avkRpColors[rp]\targets[0]\resolveAttachment Or *pClearValues=0)
      avkCbFail(c,#ANVIL_VK_ERR_ARGS,"Missing resolve attachment clear value.")
      ProcedureReturn
    EndIf
  EndIf
  If avkRpColors[rp]\targets[0]\attachment>=0 And avkRpColors[rp]\targets[0]\loadOp = #VK_ATTACHMENT_LOAD_OP_CLEAR And (clearCount <= avkRpColors[rp]\targets[0]\attachment Or *pClearValues = 0)
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdBeginRenderPass requires a clear value for attachment zero (Anvil code -20001, missing clear value); supply at least one value and a non-null array for VK_ATTACHMENT_LOAD_OP_CLEAR.")
    ProcedureReturn
  EndIf
  iv = avkFbView[fb]
  img = avkImgSlot(avkIvImage[iv])
  If img = 0 Or img <> avkIvImgSlot[iv] Or avkImgBound[img] = 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdBeginRenderPass was given a framebuffer whose attachment image has no memory bound to it (Anvil code -20004, image not bound); call vkBindImageMemory before recording a render pass against it.")
    ProcedureReturn
  EndIf
  If (avkImgUsage[img] & #VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT) = 0
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdBeginRenderPass reached an attachment image that was not created with VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT (Anvil code -20001, missing usage); framebuffer creation normally owns this refusal, and transfer usage cannot authorize rendering.")
    ProcedureReturn
  EndIf
  Define layer.i
  For layer=0 To avkFbLayers[fb]-1
    k=avkCbLayerRef(c,avkIvImage[iv],img,avkIvBaseLayer[iv]+layer)
    If k<0 : avkCbFail(c,#VK_ERROR_OUT_OF_HOST_MEMORY,"The command buffer cannot retain all framebuffer layers.") : ProcedureReturn : EndIf
    If avkRpColors[rp]\targets[0]\initialLayout<>#VK_IMAGE_LAYOUT_UNDEFINED
      If avkRefClaim(c,k,avkRpColors[rp]\targets[0]\initialLayout)=0 : avkCbFail(c,#ANVIL_VK_ERR_STATE,"An attachment layer disagrees with the render pass initial layout.") : ProcedureReturn : EndIf
    EndIf
    avkRefCur[avkRefIndex(c,k)]=avkRpColors[rp]\targets[0]\finalLayout
  Next
  Define depthRc.i=avkRecordDepthPass(c,rp,fb,clearCount,*pClearValues)
  If depthRc<>#VK_SUCCESS
    avkCbFail(c,depthRc,"The render pass has an invalid depth view, initial layout or clear value.")
    ProcedureReturn
  EndIf
  If *pClearValues And avkRpColors[rp]\targets[0]\attachment>=0 : *pClearValues=*pClearValues+avkRpColors[rp]\targets[0]\attachment*16 : EndIf
  If avkRpColors[rp]\targets[0]\attachment<0 Or avkRpColors[rp]\targets[0]\loadOp <> #VK_ATTACHMENT_LOAD_OP_CLEAR
    avkCbClearWord[c] = 0 : avkCbClearHigh[c] = 0
  Else
    avkCbClearWord[c] = avkRenderAttachmentClearWord(avkRpFormat[rp],*pClearValues)
    avkCbClearHigh[c] = avkRenderAttachmentClearHigh(avkRpFormat[rp],*pClearValues)
  EndIf
  avkCbLoadColor[c] = Bool(avkRpColors[rp]\targets[0]\loadOp = #VK_ATTACHMENT_LOAD_OP_LOAD)
  avkOpenRenderPass(c,fb,framebuffer,renderPass)
EndProcedure

Procedure.i avkFullLayerRect(fb.i,w.i,h.i)
  ProcedureReturn Bool(avkFbLayers[fb]>1 And w=avkFbW[fb] And h=avkFbH[fb])
EndProcedure

Procedure.i AnvilVkPipelinePrimitiveRestart(pipe.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn 0 : EndIf
  ProcedureReturn avkPipeRestart[pipe]
EndProcedure

Procedure.i AnvilVkPipelineTopology(pipe.i)
  If pipe < 1 Or pipe > #ANVIL_VK_MAX_PIPELINES : ProcedureReturn -1 : EndIf
  ProcedureReturn avkPipeTopology[pipe]
EndProcedure

Procedure.i avkAppendInheritedDraws(parent.i,child.i)
  Define rp.i=avkRpSlot(avkCbRpHandle[child]),active.i=avkRpSlot(avkCbRpHandle[parent]),fb.i=avkFbSlot(avkCbFbHandle[parent])
  Define src.i,dst.i,nextFree.i,kind.i,whole.i,aspects.i,pipe.i
  If rp=0 Or active=0 Or fb=0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
  If avkRenderPassSignatureEqual(@avkRpSignature[rp],@avkRpSignature[active])=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If avkCbSubpass[parent]<>avkCbSubpass[child] : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If avkCbFbHandle[child] And avkCbFbHandle[child]<>avkCbFbHandle[parent] : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  src=avkCbOpHead[child]
  While src
    If avkOpKind[src]<>#ANVIL_VK_OP_TIMESTAMP And avkOpKind[src]<>#ANVIL_VK_OP_BEGIN_QUERY And avkOpKind[src]<>#ANVIL_VK_OP_END_QUERY : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
    dst=avkOpAppend(parent,avkOpKind[src])
    If dst=0 : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
    avkCopyRecordedData(@avkQueryOp[dst],@avkQueryOp[src],SizeOf(AnvilVkQueryCommand))
    src=avkOpNext[src]
  Wend
  src=avkCbDrawHead[child]
  While src
    kind=avkRecordedDraw[src]\kind
    whole=0
    If kind=#ANVIL_VK_RENDER_OP_CLEAR_RECT Or kind=#ANVIL_VK_RENDER_OP_CLEAR_DEPTH_RECT
      If avkRecordedDraw[src]\viewportX>avkFbW[fb]-avkRecordedDraw[src]\viewportW Or avkRecordedDraw[src]\viewportY>avkFbH[fb]-avkRecordedDraw[src]\viewportH
        ProcedureReturn #ANVIL_VK_ERR_ARGS
      EndIf
      If avkRecordedDraw[src]\clearBaseLayer>=avkFbLayers[fb] Or avkRecordedDraw[src]\clearLayerCount>avkFbLayers[fb]-avkRecordedDraw[src]\clearBaseLayer : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
      whole=Bool((kind<>#ANVIL_VK_RENDER_OP_CLEAR_RECT Or avkRpSignature[rp]\colorTargetCount<=1) And avkRecordedDraw[src]\clearBaseLayer=0 And avkRecordedDraw[src]\clearLayerCount=avkFbLayers[fb] And avkCbDrawCount[parent]=avkCbPassDrawStart[parent] And avkRecordedDraw[src]\viewportW=avkFbW[fb] And avkRecordedDraw[src]\viewportH=avkFbH[fb])
    EndIf
    If kind=#ANVIL_VK_RENDER_OP_DRAW
      pipe=avkPipeSlot(avkRecordedDraw[src]\pipeline)
      If pipe=0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
      If avkPipeDynamicViewport[pipe] And (avkBackendCaps() & #ANVIL_VK_CAP_VIEWPORT_OUTSIDE_FRAMEBUFFER) = 0 And (avkRecordedDraw[src]\viewportX>avkFbW[fb]-avkRecordedDraw[src]\viewportW Or avkRecordedDraw[src]\viewportY>avkFbH[fb]-avkRecordedDraw[src]\viewportH)
        ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT
      EndIf
    EndIf
    If whole
      If kind=#ANVIL_VK_RENDER_OP_CLEAR_RECT
        avkCbLoadColor[parent]=0 : avkCbClearWord[parent]=avkRecordedDraw[src]\clearValue : avkCbClearHigh[parent]=avkRecordedDraw[src]\clearValueHigh
      Else
        aspects=avkRecordedDraw[src]\pushWord[1]
        If aspects & #VK_IMAGE_ASPECT_DEPTH_BIT : avkCbDepthTarget[parent]\load=0 : avkCbDepthTarget[parent]\clearBits=avkRecordedDraw[src]\pushWord[0] : EndIf
        If aspects & #VK_IMAGE_ASPECT_STENCIL_BIT : avkCbDepthTarget[parent]\stencilLoad=0 : avkCbDepthTarget[parent]\stencilClear=avkRecordedDraw[src]\pushWord[2] : EndIf
      EndIf
    Else
      dst=avkRecordedDrawFreeHead
      If dst<1 Or dst>#ANVIL_VK_OLDER_DRAWS Or avkRecordedDrawFreeCount<1 : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
      nextFree=avkRecordedDraw[dst]\next
      avkCopyRecordedData(@avkRecordedDraw[dst],@avkRecordedDraw[src],SizeOf(AnvilVkRecordedDraw))
      avkRecordedDraw[dst]\next=0
      avkRecordedDrawFreeHead=nextFree : avkRecordedDrawFreeCount=avkRecordedDrawFreeCount-1
      If avkCbDrawCount[parent]=0 : avkCbDrawHead[parent]=dst : Else : avkRecordedDraw[avkCbDrawTail[parent]]\next=dst : EndIf
      avkCbDrawTail[parent]=dst : avkCbDrawCount[parent]=avkCbDrawCount[parent]+1
    EndIf
    src=avkRecordedDraw[src]\next
  Wend
  ProcedureReturn #VK_SUCCESS
EndProcedure

; A whole-target clear before any ordered draw replaces the render-pass load
; clear. Other rectangles enter the same ordered render stream as draws.
Procedure AnvilVkCmdClearAttachments(commandBuffer.i, *attachment.VkClearAttachment, *rect.VkClearRect)
  Define c.i, fb.i, red.i, green.i, blue.i, alpha.i, bgra.i, caps.i
  c = avkCmdSlot(commandBuffer)
  If c = 0
    ProcedureReturn
  EndIf
  If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING Or avkCbRpActive[c] = 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdClearAttachments requires a recording command buffer inside a render pass (Anvil code -20004, wrong command state); no clear was recorded.")
    ProcedureReturn
  EndIf
  If *attachment = 0 Or *rect = 0
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdClearAttachments requires one live colour attachment and rectangle record (Anvil code -20001); no clear was recorded.")
    ProcedureReturn
  EndIf
  fb = avkCbFb[c]
  Define inherited.i=Bool(avkCmdLevel[c]=#VK_COMMAND_BUFFER_LEVEL_SECONDARY)
  Define rp.i=avkRpSlot(avkCbRpHandle[c])
  If rp=0 Or (fb=0 And inherited=0) Or avkCbSecondaryContents[c]
    avkCbFail(c,#ANVIL_VK_ERR_STATE,"An inline attachment clear requires a compatible active render pass.") : ProcedureReturn
  EndIf
  Define baseLayer.i=avkU32(@*rect\baseArrayLayer),layerCount.i=avkU32(@*rect\layerCount),limit.i=#ANVIL_VK_MAX_COLOR_LAYERS
  If fb : limit=avkFbLayers[fb] : EndIf
  If baseLayer>=limit Or layerCount<1 Or layerCount>limit-baseLayer
    avkCbFail(c,#ANVIL_VK_ERR_ARGS,"The attachment clear exceeds the framebuffer layers.") : ProcedureReturn
  EndIf
  If *rect\rect\offset\x < 0 Or *rect\rect\offset\y < 0 Or *rect\rect\extent\width < 1 Or *rect\rect\extent\height < 1 Or (fb And (*rect\rect\offset\x > avkFbW[fb] - *rect\rect\extent\width Or *rect\rect\offset\y > avkFbH[fb] - *rect\rect\extent\height))
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdClearAttachments requires a positive rectangle entirely inside the render area (Anvil code -20001); no clear was recorded.")
    ProcedureReturn
  EndIf
  Define aspects.i=avkU32(@*attachment\aspectMask)
  If aspects & (#VK_IMAGE_ASPECT_DEPTH_BIT | #VK_IMAGE_ASPECT_STENCIL_BIT)
    If baseLayer<>0 Or layerCount<>1 : avkCbFail(c,#ANVIL_VK_ERR_ARGS,"The depth attachment has one layer.") : ProcedureReturn : EndIf
    If aspects & (~avkImageAspect(avkRpSignature[rp]\depthFormat)) : avkCbFail(c,#ANVIL_VK_ERR_ARGS,"The attachment lacks a requested clear aspect.") : ProcedureReturn : EndIf
    If avkRpSignature[rp]\depthFormat=0 : avkCbFail(c,#ANVIL_VK_ERR_ARGS,"No depth attachment in this subpass.") : ProcedureReturn : EndIf
    If inherited=0 And avkCbDrawCount[c]=avkCbPassDrawStart[c] And *rect\rect\offset\x=0 And *rect\rect\offset\y=0 And *rect\rect\extent\width=avkFbW[fb] And *rect\rect\extent\height=avkFbH[fb]
      If aspects & #VK_IMAGE_ASPECT_DEPTH_BIT
        avkCbDepthTarget[c]\load=0 : avkCbDepthTarget[c]\clearBits=avkU32(@*attachment\clearValue[0])
      EndIf
      If aspects & #VK_IMAGE_ASPECT_STENCIL_BIT
        avkCbDepthTarget[c]\stencilLoad=0 : avkCbDepthTarget[c]\stencilClear=avkU32(@*attachment\clearValue[1]) & 255
      EndIf
    ElseIf avkRecordedClearRectAppend(c,#ANVIL_VK_RENDER_OP_CLEAR_DEPTH_RECT,*rect\rect\offset\x,*rect\rect\offset\y,*rect\rect\extent\width,*rect\rect\extent\height,avkU32(@*attachment\clearValue[0]),aspects,avkU32(@*attachment\clearValue[1]),0)<1
      avkCbFail(c,#VK_ERROR_OUT_OF_HOST_MEMORY,"Depth clear rectangle command storage is exhausted.")
    EndIf
    ProcedureReturn
  EndIf
  Define colorAttachment.i=avkU32(@*attachment\colorAttachment)
  Define targetCount.i=avkRpSignature[rp]\colorTargetCount
  If aspects<>#VK_IMAGE_ASPECT_COLOR_BIT Or colorAttachment>=targetCount
    avkCbFail(c,#ANVIL_VK_ERR_ARGS,"The clear must name a color or depth attachment of this subpass.") : ProcedureReturn
  EndIf
  bgra = avkRenderAttachmentClearWord(avkRpColors[rp]\targets[colorAttachment]\format,@*attachment\clearValue[0])
  Define clearHigh.i = avkRenderAttachmentClearHigh(avkRpColors[rp]\targets[colorAttachment]\format,@*attachment\clearValue[0])
  If targetCount=1 And inherited=0 And baseLayer=0 And layerCount=avkFbLayers[fb] And avkCbDrawCount[c]=avkCbPassDrawStart[c] And *rect\rect\offset\x=0 And *rect\rect\offset\y=0 And *rect\rect\extent\width=avkFbW[fb] And *rect\rect\extent\height=avkFbH[fb]
    avkCbClearWord[c] = bgra : avkCbClearHigh[c] = clearHigh
    avkCbLoadColor[c] = 0
    ProcedureReturn
  EndIf
  caps = avkBackendCaps()
  If (caps & (#ANVIL_VK_CAP_DRAW | #ANVIL_VK_CAP_DRAW_LIST | #ANVIL_VK_CAP_CLEAR_ATTACHMENT_RECT)) <> (#ANVIL_VK_CAP_DRAW | #ANVIL_VK_CAP_DRAW_LIST | #ANVIL_VK_CAP_CLEAR_ATTACHMENT_RECT)
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdClearAttachments requires ordered hardware colour-rectangle support (Anvil code -20005); no clear was recorded.")
    ProcedureReturn
  EndIf
  Define slot.i=avkRecordedClearRectAppend(c, #ANVIL_VK_RENDER_OP_CLEAR_RECT, *rect\rect\offset\x, *rect\rect\offset\y, *rect\rect\extent\width, *rect\rect\extent\height, bgra,0,0,colorAttachment)
  If slot<1
    avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "vkCmdClearAttachments exhausted the bounded ordered render-command pool (VkResult -1); reset the invalid command buffer.")
  Else
    avkRecordedDraw[slot]\clearBaseLayer=baseLayer : avkRecordedDraw[slot]\clearLayerCount=layerCount
    avkRecordedDraw[slot]\clearValueHigh=clearHigh
  EndIf
EndProcedure

Procedure AnvilVkCmdBindPipeline(commandBuffer.i, bindPoint.i, pipeline.i)
  Define c.i
  Define p.i
  c = avkCmdSlot(commandBuffer)
  If c = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkCmdBindPipeline was given a VkCommandBuffer handle that is not live (Anvil code -20002, stale or foreign handle); nothing was recorded.")
    ProcedureReturn
  EndIf
  If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdBindPipeline was called on a command buffer that is not recording (Anvil code -20004, wrong command buffer state); call vkBeginCommandBuffer first.")
    ProcedureReturn
  EndIf
  If bindPoint <> #VK_PIPELINE_BIND_POINT_GRAPHICS
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdBindPipeline was given a bind point that is not VK_PIPELINE_BIND_POINT_GRAPHICS (Anvil code -20005, unsupported bind point); there is no compute pipeline in this implementation.")
    ProcedureReturn
  EndIf
  p = avkPipeSlot(pipeline)
  If p = 0
    avkCbFail(c, #ANVIL_VK_ERR_HANDLE, "vkCmdBindPipeline was given a VkPipeline handle that is not live (Anvil code -20002, stale or foreign handle); the command buffer is now invalid and vkEndCommandBuffer will say so.")
    ProcedureReturn
  EndIf
  If avkPipeKind[p] <> 0
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdBindPipeline graphics bind point requires a graphics pipeline.")
    ProcedureReturn
  EndIf
  If avkPipeDev[p] <> avkPoolDev[avkCmdPool[c]]
    avkCbFail(c, #ANVIL_VK_ERR_OWNER, "vkCmdBindPipeline was given a pipeline that belongs to a different VkDevice from the command buffer's pool (Anvil code -20003, wrong parent); every object in one command buffer must share one device.")
    ProcedureReturn
  EndIf
  If avkPipeDiscard[p]=0 And avkPipeSignature[p]\depthFormat=#VK_FORMAT_D24_UNORM_S8_UINT
    avkCbStencil[c]\defined[0]=avkCbStencil[c]\defined[0] & avkPipeDynamicStencil[p]
    avkCbStencil[c]\defined[1]=avkCbStencil[c]\defined[1] & avkPipeDynamicStencil[p]
  EndIf
  If avkPipeDiscard[p]=0 And avkPipeDynamicBias[p]=0 : avkCbBiasSet[c]=0 : EndIf
  If avkPipeDiscard[p]=0 And avkPipeSignature[p]\format<>#VK_FORMAT_UNDEFINED And avkPipeDynamicBlend[p]=0 : avkCbBlendSet[c]=0 : EndIf
  If avkPipeDiscard[p]=0 And avkPipeDynamicLineWidth[p]=0 : avkCbLineWidthSet[c]=0 : EndIf
  avkCbPipe[c] = pipeline
EndProcedure

; Registry-exact dynamic viewport recording for the one bounded viewport.
Procedure AnvilVkCmdSetViewport(commandBuffer.i, firstViewport.i, viewportCount.i, *viewports.VkViewport)
  Define c.i
  Define rect.AvkViewportRect
  c = avkCmdSlot(commandBuffer)
  If c = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkCmdSetViewport was given a VkCommandBuffer handle that is not live (Anvil code -20002, stale or foreign handle); nothing was recorded.")
    ProcedureReturn
  EndIf
  If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdSetViewport was called on a command buffer that is not recording (Anvil code -20004, wrong command buffer state); call vkBeginCommandBuffer first.")
    ProcedureReturn
  EndIf
  If firstViewport <> 0 Or viewportCount <> 1 Or *viewports = 0
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdSetViewport requires firstViewport zero, viewportCount one and one non-null VkViewport (Anvil code -20005, unsupported viewport array); this device exposes one viewport.")
    ProcedureReturn
  EndIf
  If avkReadViewport(*viewports, @rect) = 0
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdSetViewport requires a supported viewport with depth endpoints in [0,1].")
    ProcedureReturn
  EndIf
  avkCbViewportX[c] = rect\x : avkCbViewportY[c] = rect\y
  avkCbViewportW[c] = rect\width : avkCbViewportH[c] = rect\height
  avkCbViewportDepth[c] = rect\depth
  avkCbViewportSet[c] = 1
EndProcedure

; Registry-exact dynamic scissor recording. Bounds belong to the eventual
; framebuffer, which need not be active when this state is set; the target
; backend performs the overflow-safe intersection during atomic preflight.
Procedure AnvilVkCmdSetScissor(commandBuffer.i, firstScissor.i, scissorCount.i, *scissors.VkRect2D)
  Define c.i
  c = avkCmdSlot(commandBuffer)
  If c = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkCmdSetScissor was given a VkCommandBuffer handle that is not live (Anvil code -20002, stale or foreign handle); nothing was recorded.")
    ProcedureReturn
  EndIf
  If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdSetScissor was called on a command buffer that is not recording (Anvil code -20004, wrong command buffer state); call vkBeginCommandBuffer first.")
    ProcedureReturn
  EndIf
  If firstScissor <> 0 Or scissorCount <> 1 Or *scissors = 0
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdSetScissor requires firstScissor zero, scissorCount one and one non-null VkRect2D (Anvil code -20005, unsupported scissor array); this device exposes one viewport and one scissor.")
    ProcedureReturn
  EndIf
  avkCbScissorX[c] = *scissors\offset\x
  avkCbScissorY[c] = *scissors\offset\y
  avkCbScissorW[c] = *scissors\extent\width & $FFFFFFFF
  avkCbScissorH[c] = *scissors\extent\height & $FFFFFFFF
  avkCbScissorSet[c] = 1
EndProcedure

Procedure AnvilVkCmdBindVertexBuffer(commandBuffer.i, binding.i, buffer.i, offset.i)
  Define c.i
  Define b.i
  c = avkCmdSlot(commandBuffer)
  If c = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkCmdBindVertexBuffers was given a VkCommandBuffer handle that is not live (Anvil code -20002, stale or foreign handle); nothing was recorded.")
    ProcedureReturn
  EndIf
  If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdBindVertexBuffers was called on a command buffer that is not recording (Anvil code -20004, wrong command buffer state); call vkBeginCommandBuffer first.")
    ProcedureReturn
  EndIf
  If binding < 0 Or binding >= #ANVIL_VK_VERTEX_BINDING_SLOTS
    avkCbFail(c,#ANVIL_VK_ERR_UNSUPPORTED,"The vertex binding number exceeds the device limit.")
    ProcedureReturn
  EndIf
  b = avkBufSlot(buffer)
  If b = 0
    avkCbFail(c, #ANVIL_VK_ERR_HANDLE, "vkCmdBindVertexBuffers was given a VkBuffer handle that is not live (Anvil code -20002, stale or foreign handle); the command buffer is now invalid and vkEndCommandBuffer will say so.")
    ProcedureReturn
  EndIf
  If avkBufDev[b] <> avkPoolDev[avkCmdPool[c]]
    avkCbFail(c, #ANVIL_VK_ERR_OWNER, "vkCmdBindVertexBuffers was given a buffer that belongs to a different VkDevice from the command buffer's pool (Anvil code -20003, wrong parent); every object in one command buffer must share one device.")
    ProcedureReturn
  EndIf
  If avkBufBound[b] = 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdBindVertexBuffers was given a buffer with no memory bound to it (Anvil code -20004, buffer not bound); call vkBindBufferMemory before binding it as a vertex buffer.")
    ProcedureReturn
  EndIf
  If (avkBufUsage[b] & #VK_BUFFER_USAGE_VERTEX_BUFFER_BIT) = 0
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdBindVertexBuffers was given a buffer that was not created with VK_BUFFER_USAGE_VERTEX_BUFFER_BIT (Anvil code -20001, missing usage); a buffer the vertex fetcher reads must name that usage in VkBufferCreateInfo.")
    ProcedureReturn
  EndIf
  If offset < 0 Or offset >= avkBufSize[b] Or ((offset % 4) <> 0 And (avkBackendCaps() & (#ANVIL_VK_CAP_VERTEX_NORM8 | #ANVIL_VK_CAP_VERTEX_NORM16 | #ANVIL_VK_CAP_VERTEX_FLOAT16)) = 0)
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdBindVertexBuffers was given an offset that is negative, past the end of the buffer or unsupported by the backend (Anvil code -20001, invalid bind offset).")
    ProcedureReturn
  EndIf
  avkCbVtxBuf[(c * #ANVIL_VK_VERTEX_BINDING_SLOTS) + binding] = buffer
  avkCbVtxOffset[(c * #ANVIL_VK_VERTEX_BINDING_SLOTS) + binding] = offset
EndProcedure

; Has every word the pipeline's shader reads been pushed through a layout with
; the same ranges?
Procedure.i avkPushReady(c.i, p.i)
  Define w.i, k.i
  For w = 0 To 3
    k = (c * #ANVIL_VK_PUSH_WORDS + w) * 2
    If (avkPipePushNeed[p] & (1 << w)) And (avkCbPushKey[k] <> avkPipePushKey[p * 2] Or avkCbPushKey[k + 1] <> avkPipePushKey[p * 2 + 1]) : ProcedureReturn 0 : EndIf
  Next
  ProcedureReturn 1
EndProcedure

; The last element only needs enough bytes for the attributes it actually fetches.
; A zero-stride binding addresses those same bytes at every index.
Procedure.i avkVertexBindingFits(pipe.i, binding.i, available.i, records.i)
  Define idx.i, stride.i, extent.i
  If available < 1 : ProcedureReturn 0 : EndIf
  If avkDevRobustBuffers[avkPipeDev[pipe]] : ProcedureReturn 1 : EndIf
  idx = (pipe * #ANVIL_VK_MAX_BINDINGS) + binding
  stride = avkPipeBindStride[idx]
  ; A recorded indirect draw supplies its actual counts at submission.
  If stride > 0 And records = 0 : ProcedureReturn 1 : EndIf
  extent = avkPipeBindBytes[idx]
  If stride > 0 And (avkBackendCaps() & #ANVIL_VK_CAP_VERTEX_INDEPENDENT_OFFSET) = 0
    extent = stride
  EndIf
  If available < extent : ProcedureReturn 0 : EndIf
  If stride = 0 : ProcedureReturn 1 : EndIf
  ProcedureReturn Bool(records - 1 <= (available - extent) / stride)
EndProcedure

Procedure avkRecordDraw(commandBuffer.i, vertexCount.i, instanceCount.i, firstVertex.i, firstInstance.i, indirectBuffer.i, indirectOffset.i)
  Define c.i
  Define p.i
  Define fb.i
  Define b.i
  Define k.i
  Define available.i
  Define records.i
  Define sx.i
  Define sy.i
  Define sw.i
  Define sh.i
  Define depthRange.q
  Define vx.i
  Define vy.i
  Define vw.i
  Define vh.i
  c = avkCmdSlot(commandBuffer)
  If c = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkCmdDraw was given a VkCommandBuffer handle that is not live (Anvil code -20002, stale or foreign handle); nothing was recorded.")
    ProcedureReturn
  EndIf
  If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdDraw was called on a command buffer that is not recording (Anvil code -20004, wrong command buffer state); call vkBeginCommandBuffer first.")
    ProcedureReturn
  EndIf
  If avkCbRpActive[c] = 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdDraw was called outside a render pass (Anvil code -20004, no render pass); a draw belongs between vkCmdBeginRenderPass and vkCmdEndRenderPass, because the render pass is what says where the pixels go.")
    ProcedureReturn
  EndIf
  If vertexCount < 0 Or instanceCount < 0 Or firstInstance < 0
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdDraw was given a negative unsigned vertex, instance, or first-instance argument (Anvil code -20001, invalid argument).")
    ProcedureReturn
  EndIf
  ; A zero-vertex draw generates no work. In particular, it must not use
  ; the backend seam's one real-draw slot and make a following non-empty
  ; draw look like an unsupported second draw.
  If indirectBuffer = 0 And (vertexCount = 0 Or instanceCount = 0)
    ProcedureReturn
  EndIf
  p = avkPipeSlot(avkCbPipe[c])
  If p = 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdDraw was called with no graphics pipeline bound (Anvil code -20004, no pipeline bound); call vkCmdBindPipeline before drawing, because the pipeline is what says which shaders run.")
    ProcedureReturn
  EndIf
  ; EVERY binding the pipeline describes must have a buffer bound to it.
  ; One bound buffer and two bindings is the shape that used to be
  ; impossible to write and is now easy to: the draw would fetch position
  ; from a live buffer and colour from address zero.
  k = 0
  While k < avkPipeBindCount[p]
    If avkBufSlot(avkCbVtxBuf[(c * #ANVIL_VK_VERTEX_BINDING_SLOTS) + avkPipePublicBinding(p,k)]) = 0
      avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdDraw was called with a binding this pipeline reads that has no vertex buffer bound to it (Anvil code -20004, no vertex buffer bound); call vkCmdBindVertexBuffers for every binding in the pipeline's vertex input state, not only for binding zero.")
      ProcedureReturn
    EndIf
    k = k + 1
  Wend
  fb = avkFbSlot(avkCbFbHandle[c])
  Define passSlot.i=avkRpSlot(avkCbRpHandle[c])
  If passSlot=0 Or fb<>avkCbFb[c] Or (fb=0 And avkCmdLevel[c]=#VK_COMMAND_BUFFER_LEVEL_PRIMARY) Or avkCbSecondaryContents[c]
    avkCbFail(c,#ANVIL_VK_ERR_STATE,"The draw requires a compatible inline subpass and live framebuffer binding.")
    ProcedureReturn
  EndIf
  If avkRenderPassSignatureEqual(@avkPipeSignature[p],@avkRpSignature[passSlot])=0 Or avkPipeSubpass[p]<>avkCbSubpass[c]
    avkCbFail(c,#ANVIL_VK_ERR_ARGS,"The graphics pipeline is incompatible with the active render pass.")
    ProcedureReturn
  EndIf
  If instanceCount > $FFFFFFFF Or firstInstance > $FFFFFFFF Or (instanceCount - 1) > ($FFFFFFFF - firstInstance)
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdDraw's instance range exceeds uint32 (Anvil code -20001, invalid instance range).")
    ProcedureReturn
  EndIf
  If firstVertex < 0 Or firstVertex > $FFFFFFFF Or vertexCount > $FFFFFFFF Or (vertexCount - 1) > ($FFFFFFFF - firstVertex)
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdDraw's vertex range exceeds uint32 (Anvil code -20001, invalid vertex range).")
    ProcedureReturn
  EndIf
  If avkStencilReady(c,p)=0 : avkCbFail(c,#ANVIL_VK_ERR_STATE,"Set each required dynamic stencil value before drawing.") : ProcedureReturn : EndIf
  If avkPipeDepthBias[p] And avkPipeDynamicBias[p] And avkCbBiasSet[c]=0
    avkCbFail(c,#ANVIL_VK_ERR_STATE,"Set dynamic depth bias before drawing.") : ProcedureReturn
  EndIf
  If avkPipeDynamicBlend[p] And avkPipeBlendMode[p]=#ANVIL_VK_BLEND_EQUATION And avkPipeBlendEquation[p]\usesConstants And avkCbBlendSet[c]=0
    avkCbFail(c,#ANVIL_VK_ERR_STATE,"A dynamic blend factor requires vkCmdSetBlendConstants before drawing.")
    ProcedureReturn
  EndIf
  If avkPipeDynamicLineWidth[p] And avkCbLineWidthSet[c]=0 And avkLineTopology(avkPipeTopology[p])
    avkCbFail(c,#ANVIL_VK_ERR_STATE,"Set dynamic line width before drawing lines.") : ProcedureReturn
  EndIf
  If avkPipeDynamicViewport[p] <> 0
    If avkCbViewportSet[c] = 0
      avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdDraw used a pipeline with VK_DYNAMIC_STATE_VIEWPORT before vkCmdSetViewport supplied that state (Anvil code -20004, dynamic viewport not set); command-buffer reset deliberately makes dynamic state undefined again.")
      ProcedureReturn
    EndIf
    vx = avkCbViewportX[c] : vy = avkCbViewportY[c]
    vw = avkCbViewportW[c] : vh = avkCbViewportH[c]
    depthRange = avkCbViewportDepth[c]
    If fb And (avkBackendCaps() & #ANVIL_VK_CAP_VIEWPORT_OUTSIDE_FRAMEBUFFER) = 0 And (vx > avkFbW[fb] Or vy > avkFbH[fb] Or vw > (avkFbW[fb] - vx) Or vh > (avkFbH[fb] - vy))
      avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdDraw used a dynamic viewport outside the active framebuffer (Anvil code -20005, unsupported viewport); use a nonnegative whole-pixel rectangle contained by the framebuffer.")
      ProcedureReturn
    EndIf
  Else
    vx = avkPipeViewX[p] : vy = avkPipeViewY[p]
    vw = avkPipeViewW[p] : vh = avkPipeViewH[p]
    depthRange = avkPipeViewDepth[p]
  EndIf
  If avkPipeDynamicScissor[p] <> 0
    If avkCbScissorSet[c] = 0
      avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdDraw used a pipeline with VK_DYNAMIC_STATE_SCISSOR before vkCmdSetScissor supplied that state (Anvil code -20004, dynamic scissor not set); command-buffer reset deliberately makes dynamic state undefined again.")
      ProcedureReturn
    EndIf
    sx = avkCbScissorX[c] : sy = avkCbScissorY[c]
    sw = avkCbScissorW[c] : sh = avkCbScissorH[c]
  Else
    sx = avkPipeScissorX[p] : sy = avkPipeScissorY[p]
    sw = avkPipeScissorW[p] : sh = avkPipeScissorH[p]
  EndIf
  ; Every vertex the draw names must be inside EVERY bound buffer, each
  ; against its own binding's stride. Written as a difference so that an
  ; offset plus a length which wraps cannot pass, the same shape the image
  ; binder uses. Checking only binding zero would let a short colour
  ; buffer be fetched past its end for every vertex after the first few.
  k = 0
  While k < avkPipeBindCount[p]
    b = avkBufSlot(avkCbVtxBuf[(c * #ANVIL_VK_VERTEX_BINDING_SLOTS) + avkPipePublicBinding(p,k)])
    If (avkCbVtxOffset[(c * #ANVIL_VK_VERTEX_BINDING_SLOTS) + avkPipePublicBinding(p,k)] % avkPipeBindAlignment[(p * #ANVIL_VK_MAX_BINDINGS) + k]) <> 0
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "The vertex binding offset is unaligned for its attribute component width.")
      ProcedureReturn
    EndIf
    If avkPipeBindRate[(p * #ANVIL_VK_MAX_BINDINGS) + k] = #VK_VERTEX_INPUT_RATE_INSTANCE
      records = firstInstance + instanceCount
    Else
      records = firstVertex + vertexCount
    EndIf
    available = avkBufSize[b] - avkCbVtxOffset[(c * #ANVIL_VK_VERTEX_BINDING_SLOTS) + avkPipePublicBinding(p,k)]
    If avkVertexBindingFits(p, k, available, records) = 0
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdDraw names data past the end of a bound vertex or instance buffer (Anvil code -20001, input range outside the buffer).")
      ProcedureReturn
    EndIf
    k = k + 1
  Wend
  If avkPipeUsesPush[p] <> 0 And avkPushReady(c, p) = 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdDraw requires the complete fragment push-constant block (Anvil code -20004). Set all four words before drawing with this shader.")
    ProcedureReturn
  EndIf
  ; A UNIFORM COLOUR NEEDS A SET BOUND AND THAT SET'S BINDING WRITTEN.
  ; Three separate ways to arrive with nothing to read, and each is
  ; named: no set bound at all, a set bound through the wrong layout,
  ; and a set whose binding vkUpdateDescriptorSets never filled.
  If avkPipeUsesUniform[p] <> 0
    If avkCbDescSet[avkGraphicsSetSlot(c,avkPipeUniformSet[p])] = 0
      avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdDraw was called with a pipeline whose fragment shader reads a uniform buffer, and no descriptor set was bound (Anvil code -20004, no descriptor set bound); call vkCmdBindDescriptorSets before the draw, because the set is what says which buffer the shader reads.")
      ProcedureReturn
    EndIf
    If avkCbMatchesPipe(c, p) = 0
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdDraw was called with descriptor state whose immutable set and push-range compatibility signature differs from the pipeline's (Anvil code -20001, incompatible layout); rebind through a compatible pipeline layout.")
      ProcedureReturn
    EndIf
    If AnvilVkDescriptorSetAddress(avkCbDescSet[avkGraphicsSetSlot(c,avkPipeUniformSet[p])], avkPipeUniformBinding[p]) = 0
      avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdDraw was called with a descriptor set whose binding has no buffer written into it, or whose buffer has since been destroyed (Anvil code -20004, descriptor not written); call vkUpdateDescriptorSets for the binding the fragment shader's Binding decoration names.")
      ProcedureReturn
    EndIf
    If avkDevRobustBuffers[avkPipeDev[p]] = 0 And AnvilVkDescriptorSetRange(avkCbDescSet[avkGraphicsSetSlot(c,avkPipeUniformSet[p])], avkPipeUniformBinding[p]) < avkPipeUniformBytes[p]
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdDraw was called with a descriptor whose range is shorter than the fragment shader's live uniform reads (Anvil code -20001, range too short).")
      ProcedureReturn
    EndIf
  EndIf
  If avkPipeUsesSample[p] <> 0
    If avkCbDescSet[avkGraphicsSetSlot(c,avkPipeSampleSet[p])] = 0
      avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdDraw was called with a pipeline whose fragment shader samples an image, and no descriptor set was bound (Anvil code -20004, no descriptor set bound); bind the set that owns the combined image sampler before the draw.")
      ProcedureReturn
    EndIf
    If avkCbMatchesPipe(c, p) = 0
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdDraw was called with sampled descriptor state whose immutable set and push-range compatibility signature differs from the pipeline's (Anvil code -20001, incompatible layout); rebind through a compatible pipeline layout.")
      ProcedureReturn
    EndIf
    If avkSampledImageSnapshot(avkCbDescSet[avkGraphicsSetSlot(c,avkPipeSampleSet[p])], avkPipeSampleBinding[p], @avkSampleStage, 0, #ANVIL_VK_SAMPLE_LAYOUT_DEFERRED, 0) = 0
      avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdDraw was called with a combined image sampler that is unwritten, stale, unbound or unsupported (Anvil code -20004, sampled descriptor not ready).")
      ProcedureReturn
    EndIf
  EndIf
  If avkRecordedDrawAppend(c, firstVertex, vertexCount, vx, vy, vw, vh, sx, sy, sw, sh, 0, 0, 0, instanceCount, firstInstance, 0, indirectBuffer, indirectOffset) < 1
    avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "vkCmdDraw exhausted the shared recorded-draw pool (VkResult -1, VK_ERROR_OUT_OF_HOST_MEMORY); no partial draw was linked. Reset or free command buffers that own older draws before recording more.")
    ProcedureReturn
  EndIf
  avkRecordedDraw[avkCbDrawTail[c]]\viewportDepth = depthRange
  If avkPipeUsesPush[p] <> 0 : avkRecordedDraw[avkCbDrawTail[c]]\pushBytes = #ANVIL_VK_PUSH_BYTES : EndIf
EndProcedure

Procedure AnvilVkCmdDraw(commandBuffer.i, vertexCount.i, instanceCount.i, firstVertex.i, firstInstance.i)
  avkRecordDraw(commandBuffer, vertexCount, instanceCount, firstVertex, firstInstance, 0, 0)
EndProcedure

Procedure AnvilVkCmdBindIndexBuffer(commandBuffer.i, buffer.i, offset.i, indexType.i)
  Define c.i
  Define b.i
  Define indexBytes.i
  c = avkCmdSlot(commandBuffer)
  If c = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkCmdBindIndexBuffer was given a VkCommandBuffer handle that is not live (Anvil code -20002, stale or foreign handle); nothing was recorded.")
    ProcedureReturn
  EndIf
  If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdBindIndexBuffer was called on a command buffer that is not recording (Anvil code -20004, wrong command buffer state); call vkBeginCommandBuffer first.")
    ProcedureReturn
  EndIf
  If indexType = #VK_INDEX_TYPE_UINT16
    indexBytes = 2
  ElseIf indexType = #VK_INDEX_TYPE_UINT32
    indexBytes = 4
  Else
    avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdBindIndexBuffer was given an index type other than VK_INDEX_TYPE_UINT16 or VK_INDEX_TYPE_UINT32 (Anvil code -20005, unsupported index type); eight-bit and extension index types are not implemented.")
    ProcedureReturn
  EndIf
  b = avkBufSlot(buffer)
  If b = 0
    avkCbFail(c, #ANVIL_VK_ERR_HANDLE, "vkCmdBindIndexBuffer was given a VkBuffer handle that is not live (Anvil code -20002, stale or foreign handle); no index binding state was changed.")
    ProcedureReturn
  EndIf
  If avkBufDev[b] <> avkPoolDev[avkCmdPool[c]]
    avkCbFail(c, #ANVIL_VK_ERR_OWNER, "vkCmdBindIndexBuffer was given a buffer from a different VkDevice (Anvil code -20003, wrong parent); every object recorded into one command buffer must share one device.")
    ProcedureReturn
  EndIf
  If avkBufBound[b] = 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdBindIndexBuffer was given a buffer with no memory bound (Anvil code -20004, buffer not bound); call vkBindBufferMemory first.")
    ProcedureReturn
  EndIf
  If (avkBufUsage[b] & #VK_BUFFER_USAGE_INDEX_BUFFER_BIT) = 0
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdBindIndexBuffer was given a buffer not created with VK_BUFFER_USAGE_INDEX_BUFFER_BIT (Anvil code -20001, missing usage); recreate it with index-buffer usage.")
    ProcedureReturn
  EndIf
  If offset < 0 Or offset >= avkBufSize[b] Or (offset % indexBytes) <> 0
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdBindIndexBuffer was given an offset outside the buffer or misaligned for its index type (Anvil code -20001, invalid bind offset); UINT16 needs two-byte alignment and UINT32 needs four-byte alignment.")
    ProcedureReturn
  EndIf
  avkCbIndexBuf[c] = buffer
  avkCbIndexOffset[c] = offset
  avkCbIndexType[c] = indexType
EndProcedure

; Indexed draws record the signed base vertex alongside the base instance. Index bytes
; remain application memory: submission preflight re-resolves and scans the
; live uint16/uint32 range before any fence, retain counter or backend job
; changes state.
Procedure avkRecordDrawIndexed(commandBuffer.i, indexCount.i, instanceCount.i, firstIndex.i, vertexOffset.i, firstInstance.i, indirectBuffer.i, indirectOffset.i)
  Define c.i
  Define p.i
  Define fb.i
  Define b.i
  Define k.i
  Define indexBytes.i
  Define available.i
  Define records.i
  Define sx.i
  Define sy.i
  Define sw.i
  Define sh.i
  Define depthRange.q
  Define vx.i
  Define vy.i
  Define vw.i
  Define vh.i
  c = avkCmdSlot(commandBuffer)
  If c = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkCmdDrawIndexed was given a VkCommandBuffer handle that is not live (Anvil code -20002, stale or foreign handle); nothing was recorded.")
    ProcedureReturn
  EndIf
  If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdDrawIndexed was called on a command buffer that is not recording (Anvil code -20004, wrong command buffer state); call vkBeginCommandBuffer first.")
    ProcedureReturn
  EndIf
  If avkCbRpActive[c] = 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdDrawIndexed was called outside a render pass (Anvil code -20004, no render pass); begin a compatible render pass first.")
    ProcedureReturn
  EndIf
  If indexCount < 0 Or instanceCount < 0 Or firstInstance < 0
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdDrawIndexed was given a negative unsigned count or firstInstance (Anvil code -20001, invalid argument).")
    ProcedureReturn
  EndIf
  If indirectBuffer = 0 And (indexCount = 0 Or instanceCount = 0)
    ProcedureReturn
  EndIf
  p = avkPipeSlot(avkCbPipe[c])
  If p = 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdDrawIndexed was called with no graphics pipeline bound (Anvil code -20004, no pipeline bound); call vkCmdBindPipeline first.")
    ProcedureReturn
  EndIf
  k = 0
  While k < avkPipeBindCount[p]
    If avkBufSlot(avkCbVtxBuf[(c * #ANVIL_VK_VERTEX_BINDING_SLOTS) + avkPipePublicBinding(p,k)]) = 0
      avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdDrawIndexed has no live vertex buffer for a binding the pipeline reads (Anvil code -20004, no vertex buffer bound); bind every declared vertex binding.")
      ProcedureReturn
    EndIf
    k = k + 1
  Wend
  fb = avkFbSlot(avkCbFbHandle[c])
  Define passSlot.i=avkRpSlot(avkCbRpHandle[c])
  If passSlot=0 Or fb<>avkCbFb[c] Or (fb=0 And avkCmdLevel[c]=#VK_COMMAND_BUFFER_LEVEL_PRIMARY) Or avkCbSecondaryContents[c]
    avkCbFail(c,#ANVIL_VK_ERR_STATE,"The draw requires a compatible inline subpass and live framebuffer binding.")
    ProcedureReturn
  EndIf
  If avkRenderPassSignatureEqual(@avkPipeSignature[p],@avkRpSignature[passSlot])=0 Or avkPipeSubpass[p]<>avkCbSubpass[c]
    avkCbFail(c,#ANVIL_VK_ERR_ARGS,"The graphics pipeline is incompatible with the active render pass.")
    ProcedureReturn
  EndIf
  If instanceCount > $FFFFFFFF Or firstInstance > $FFFFFFFF Or (instanceCount - 1) > ($FFFFFFFF - firstInstance)
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdDrawIndexed's instance range exceeds uint32 (Anvil code -20001, invalid instance range).")
    ProcedureReturn
  EndIf
  If firstIndex < 0 Or firstIndex > $FFFFFFFF Or indexCount > $FFFFFFFF Or (indexCount - 1) > ($FFFFFFFF - firstIndex)
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdDrawIndexed's index range exceeds uint32 (Anvil code -20001, invalid index range).")
    ProcedureReturn
  EndIf
  b = avkBufSlot(avkCbIndexBuf[c])
  If b = 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdDrawIndexed was called with no live index buffer bound (Anvil code -20004, no index buffer bound); call vkCmdBindIndexBuffer first.")
    ProcedureReturn
  EndIf
  If avkBufDev[b] <> avkPoolDev[avkCmdPool[c]] Or avkBufBound[b] = 0 Or (avkBufUsage[b] & #VK_BUFFER_USAGE_INDEX_BUFFER_BIT) = 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdDrawIndexed found an unbound, wrong-device or non-index-usage buffer in index state (Anvil code -20004, invalid index buffer); bind a live INDEX_BUFFER buffer owned by this device.")
    ProcedureReturn
  EndIf
  If avkCbIndexType[c] = #VK_INDEX_TYPE_UINT16
    indexBytes = 2
  ElseIf avkCbIndexType[c] = #VK_INDEX_TYPE_UINT32
    indexBytes = 4
  Else
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdDrawIndexed found unsupported index type state (Anvil code -20004, invalid index binding); rebind UINT16 or UINT32 indices.")
    ProcedureReturn
  EndIf
  If avkCbIndexOffset[c] < 0 Or avkCbIndexOffset[c] >= avkBufSize[b] Or (avkCbIndexOffset[c] % indexBytes) <> 0
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdDrawIndexed found a misaligned or out-of-range index-buffer bind offset (Anvil code -20001, invalid index range); rebind the buffer at an aligned byte inside it.")
    ProcedureReturn
  EndIf
  available = avkBufSize[b] - avkCbIndexOffset[c]
  If firstIndex > (available / indexBytes) Or indexCount > ((available / indexBytes) - firstIndex)
    avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdDrawIndexed names indices past the bound VkBuffer (Anvil code -20001, index range outside buffer); firstIndex plus indexCount must fit at the selected index width.")
    ProcedureReturn
  EndIf
  k = 0
  While k < avkPipeBindCount[p]
    b = avkBufSlot(avkCbVtxBuf[(c * #ANVIL_VK_VERTEX_BINDING_SLOTS) + avkPipePublicBinding(p,k)])
    If (avkCbVtxOffset[(c * #ANVIL_VK_VERTEX_BINDING_SLOTS) + avkPipePublicBinding(p,k)] % avkPipeBindAlignment[(p * #ANVIL_VK_MAX_BINDINGS) + k]) <> 0
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "The vertex binding offset is unaligned for its attribute component width.")
      ProcedureReturn
    EndIf
    If avkPipeBindRate[(p * #ANVIL_VK_MAX_BINDINGS) + k] = #VK_VERTEX_INPUT_RATE_INSTANCE
      records = firstInstance + instanceCount
      available = avkBufSize[b] - avkCbVtxOffset[(c * #ANVIL_VK_VERTEX_BINDING_SLOTS) + avkPipePublicBinding(p,k)]
      If avkVertexBindingFits(p, k, available, records) = 0
        avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdDrawIndexed names instance data past a bound buffer (Anvil code -20001, input range outside the buffer).")
        ProcedureReturn
      EndIf
    EndIf
    k = k + 1
  Wend
  If avkStencilReady(c,p)=0 : avkCbFail(c,#ANVIL_VK_ERR_STATE,"Set each required dynamic stencil value before drawing.") : ProcedureReturn : EndIf
  If avkPipeDepthBias[p] And avkPipeDynamicBias[p] And avkCbBiasSet[c]=0
    avkCbFail(c,#ANVIL_VK_ERR_STATE,"Set dynamic depth bias before drawing.") : ProcedureReturn
  EndIf
  If avkPipeDynamicBlend[p] And avkPipeBlendMode[p]=#ANVIL_VK_BLEND_EQUATION And avkPipeBlendEquation[p]\usesConstants And avkCbBlendSet[c]=0
    avkCbFail(c,#ANVIL_VK_ERR_STATE,"A dynamic blend factor requires vkCmdSetBlendConstants before drawing.")
    ProcedureReturn
  EndIf
  If avkPipeDynamicLineWidth[p] And avkCbLineWidthSet[c]=0 And avkLineTopology(avkPipeTopology[p])
    avkCbFail(c,#ANVIL_VK_ERR_STATE,"Set dynamic line width before drawing lines.") : ProcedureReturn
  EndIf
  If avkPipeDynamicViewport[p] <> 0
    If avkCbViewportSet[c] = 0
      avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdDrawIndexed used dynamic viewport before vkCmdSetViewport supplied it (Anvil code -20004, dynamic viewport not set); set the viewport first.")
      ProcedureReturn
    EndIf
    vx = avkCbViewportX[c] : vy = avkCbViewportY[c]
    vw = avkCbViewportW[c] : vh = avkCbViewportH[c]
    depthRange = avkCbViewportDepth[c]
    If fb And (avkBackendCaps() & #ANVIL_VK_CAP_VIEWPORT_OUTSIDE_FRAMEBUFFER) = 0 And (vx > avkFbW[fb] Or vy > avkFbH[fb] Or vw > (avkFbW[fb] - vx) Or vh > (avkFbH[fb] - vy))
      avkCbFail(c, #ANVIL_VK_ERR_UNSUPPORTED, "vkCmdDrawIndexed used a dynamic viewport outside the active framebuffer (Anvil code -20005, unsupported viewport); use a nonnegative whole-pixel rectangle contained by the framebuffer.")
      ProcedureReturn
    EndIf
  Else
    vx = avkPipeViewX[p] : vy = avkPipeViewY[p]
    vw = avkPipeViewW[p] : vh = avkPipeViewH[p]
    depthRange = avkPipeViewDepth[p]
  EndIf
  If avkPipeDynamicScissor[p] <> 0
    If avkCbScissorSet[c] = 0
      avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdDrawIndexed used dynamic scissor before vkCmdSetScissor supplied it (Anvil code -20004, dynamic scissor not set); set the scissor first.")
      ProcedureReturn
    EndIf
    sx = avkCbScissorX[c] : sy = avkCbScissorY[c]
    sw = avkCbScissorW[c] : sh = avkCbScissorH[c]
  Else
    sx = avkPipeScissorX[p] : sy = avkPipeScissorY[p]
    sw = avkPipeScissorW[p] : sh = avkPipeScissorH[p]
  EndIf
  If avkPipeUsesPush[p] <> 0 And avkPushReady(c, p) = 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdDrawIndexed is missing the push-constant block its fragment shader reads (Anvil code -20004, push constants not set); set the complete block first.")
    ProcedureReturn
  EndIf
  If avkPipeUsesUniform[p] <> 0
    If avkCbDescSet[avkGraphicsSetSlot(c,avkPipeUniformSet[p])] = 0 Or avkCbMatchesPipe(c, p) = 0 Or AnvilVkDescriptorSetAddress(avkCbDescSet[avkGraphicsSetSlot(c,avkPipeUniformSet[p])], avkPipeUniformBinding[p]) = 0
      avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdDrawIndexed has no compatible written uniform descriptor (Anvil code -20004, descriptor not ready); bind and update the pipeline's set.")
      ProcedureReturn
    EndIf
    If avkDevRobustBuffers[avkPipeDev[p]] = 0 And AnvilVkDescriptorSetRange(avkCbDescSet[avkGraphicsSetSlot(c,avkPipeUniformSet[p])], avkPipeUniformBinding[p]) < avkPipeUniformBytes[p]
      avkCbFail(c, #ANVIL_VK_ERR_ARGS, "vkCmdDrawIndexed has a uniform descriptor shorter than the block its shader reads (Anvil code -20001, range too short); update it with at least sixteen bytes.")
      ProcedureReturn
    EndIf
  EndIf
  If avkPipeUsesSample[p] <> 0
    If avkCbDescSet[avkGraphicsSetSlot(c,avkPipeSampleSet[p])] = 0 Or avkCbMatchesPipe(c, p) = 0 Or avkSampledImageSnapshot(avkCbDescSet[avkGraphicsSetSlot(c,avkPipeSampleSet[p])], avkPipeSampleBinding[p], @avkSampleStage, 0, #ANVIL_VK_SAMPLE_LAYOUT_DEFERRED, 0) = 0
      avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdDrawIndexed has no compatible ready sampled-image descriptor (Anvil code -20004, sampled descriptor not ready).")
      ProcedureReturn
    EndIf
  EndIf
  If avkRecordedDrawAppend(c, firstIndex, indexCount, vx, vy, vw, vh, sx, sy, sw, sh, avkCbIndexBuf[c], avkCbIndexOffset[c], avkCbIndexType[c], instanceCount, firstInstance, vertexOffset, indirectBuffer, indirectOffset) < 1
    avkCbFail(c, #VK_ERROR_OUT_OF_HOST_MEMORY, "vkCmdDrawIndexed exhausted the shared recorded-draw pool (VkResult -1, VK_ERROR_OUT_OF_HOST_MEMORY); no partial draw was linked.")
    ProcedureReturn
  EndIf
  avkRecordedDraw[avkCbDrawTail[c]]\viewportDepth = depthRange
  If avkPipeUsesPush[p] <> 0 : avkRecordedDraw[avkCbDrawTail[c]]\pushBytes = #ANVIL_VK_PUSH_BYTES : EndIf
EndProcedure

Procedure AnvilVkCmdDrawIndexed(commandBuffer.i, indexCount.i, instanceCount.i, firstIndex.i, vertexOffset.i, firstInstance.i)
  avkRecordDrawIndexed(commandBuffer, indexCount, instanceCount, firstIndex, vertexOffset, firstInstance, 0, 0)
EndProcedure

Procedure avkRecordIndirectDraw(commandBuffer.i, buffer.i, offset.i, drawCount.i, indexed.i)
  Define c.i = avkCmdSlot(commandBuffer)
  Define bytes.i = SizeOf(VkDrawIndirectCommand)
  If c = 0 : avkFault(#ANVIL_VK_ERR_HANDLE, "Indirect draw requires a live command buffer.") : ProcedureReturn : EndIf
  If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING Or avkCbRpActive[c] = 0
    avkCbFail(c,#ANVIL_VK_ERR_STATE,"Indirect draws require a recording command buffer inside a render pass.") : ProcedureReturn
  EndIf
  If drawCount < 0 Or drawCount > 1
    avkCbFail(c,#VK_ERROR_FEATURE_NOT_PRESENT,"Indirect draw count exceeds maxDrawIndirectCount.") : ProcedureReturn
  EndIf
  If indexed : bytes = SizeOf(VkDrawIndexedIndirectCommand) : EndIf
  If drawCount = 0
    Define b.i = avkBufSlot(buffer)
    If b = 0 Or avkBufDev[b] <> avkPoolDev[avkCmdPool[c]] Or avkBufBound[b] = 0 Or (avkBufUsage[b] & #VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT) = 0 Or (offset & 3) <> 0
      avkCbFail(c,#ANVIL_VK_ERR_ARGS,"Indirect draw requires a bound INDIRECT_BUFFER and a four-byte-aligned offset.")
    EndIf
    ProcedureReturn
  EndIf
  If (offset & 3) <> 0 Or avkTransferBufferResolve(buffer,avkPoolDev[avkCmdPool[c]],#VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT,offset,bytes,0) = 0
    avkCbFail(c,#ANVIL_VK_ERR_ARGS,"Indirect draw parameters exceed the bound INDIRECT_BUFFER or its offset is unaligned.") : ProcedureReturn
  EndIf
  If indexed
    avkRecordDrawIndexed(commandBuffer,0,0,0,0,0,buffer,offset)
  Else
    avkRecordDraw(commandBuffer,0,0,0,0,buffer,offset)
  EndIf
EndProcedure

; Reuse the same full-image resolve as the explicit transfer command. By
; appending it after the render op, both drawing and clear-only passes
; keep the source samples live until the tile resolve and final layout.
Procedure.i avkRecordAttachmentResolve(c.i,rp.i)
  Protected fb.i=avkCbFb[c], color.i=avkFbView[fb], targetView.i=avkFbResolveView[fb]
  Protected rv.i=avkIvSlot(targetView), source.i, target.i, fromRef.i, toRef.i, layer.i, op.i
  Protected box.VkImageBlit
  If rv=0 Or avkIvSlot(avkFbViewHandle[fb])<>color Or avkFbResolveIndex[fb]<>avkRpColors[rp]\targets[0]\resolveAttachment
    ProcedureReturn #ANVIL_VK_ERR_HANDLE
  EndIf
  source=avkImgSlot(avkIvImage[color]) : target=avkImgSlot(avkIvImage[rv])
  If source=0 Or target=0 Or target<>avkIvImgSlot[rv] Or avkImgBound[target]=0
    ProcedureReturn #ANVIL_VK_ERR_STATE
  EndIf
  box\srcSubresource\aspectMask=#VK_IMAGE_ASPECT_COLOR_BIT : box\srcSubresource\layerCount=1
  box\dstSubresource\aspectMask=#VK_IMAGE_ASPECT_COLOR_BIT : box\dstSubresource\layerCount=1
  box\srcOffsets[1]\x=avkFbW[fb] : box\srcOffsets[1]\y=avkFbH[fb] : box\srcOffsets[1]\z=1
  box\dstOffsets[1]\x=avkFbW[fb] : box\dstOffsets[1]\y=avkFbH[fb] : box\dstOffsets[1]\z=1
  For layer=0 To avkFbLayers[fb]-1
    fromRef=avkCbLayerRef(c,avkIvImage[color],source,avkIvBaseLayer[color]+layer)
    toRef=avkCbLayerRef(c,avkIvImage[rv],target,avkIvBaseLayer[rv]+layer)
    If fromRef<0 Or toRef<0 : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
    If avkRpColors[rp]\targets[0]\resolveInitialLayout<>#VK_IMAGE_LAYOUT_UNDEFINED
      If avkRefClaim(c,toRef,avkRpColors[rp]\targets[0]\resolveInitialLayout)=0 : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
    EndIf
    avkRefCur[avkRefIndex(c,toRef)]=avkRpColors[rp]\targets[0]\resolveFinalLayout
    op=avkOpAppend(c,#ANVIL_VK_OP_RESOLVE_ATTACHMENT)
    If op=0 : ProcedureReturn #VK_ERROR_OUT_OF_HOST_MEMORY : EndIf
    avkOpRef[op]=fromRef : avkOpDstRef[op]=toRef : avkOpResolveView[op]=targetView
    avkOpBlit[op]\filter=#VK_FILTER_LINEAR : avkOpBlit[op]\rawCopy=0
    avkCopyRecordedData(@avkOpBlit[op]\region,@box,SizeOf(VkImageBlit))
  Next
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure AnvilVkCmdEndRenderPass(commandBuffer.i)
  Define c.i
  c = avkCmdSlot(commandBuffer)
  If c = 0
    avkFault(#ANVIL_VK_ERR_HANDLE, "vkCmdEndRenderPass was given a VkCommandBuffer handle that is not live (Anvil code -20002, stale or foreign handle); nothing was recorded.")
    ProcedureReturn
  EndIf
  If avkCmdLevel[c]<>#VK_COMMAND_BUFFER_LEVEL_PRIMARY
    avkCbFail(c,#ANVIL_VK_ERR_STATE,"Only the primary can end the render pass.")
    ProcedureReturn
  EndIf
  If avkCmdState[c] <> #ANVIL_VK_CB_RECORDING
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdEndRenderPass was called on a command buffer that is not recording (Anvil code -20004, wrong command buffer state); call vkBeginCommandBuffer first.")
    ProcedureReturn
  EndIf
  If avkCbRpActive[c] = 0
    avkCbFail(c, #ANVIL_VK_ERR_STATE, "vkCmdEndRenderPass was called outside a render pass (Anvil code -20004, no render pass is open); every vkCmdEndRenderPass matches one vkCmdBeginRenderPass.")
    ProcedureReturn
  EndIf
  If avkCbQueryInPass[c]
    avkCbFail(c,#ANVIL_VK_ERR_STATE,"End the occlusion query before ending this render pass.")
    ProcedureReturn
  EndIf
  Define rp.i=avkRpSlot(avkCbRpHandle[c])
  If rp=0 Or avkCbSubpass[c]+1<>avkRpSignature[rp]\subpassCount
    avkCbFail(c,#ANVIL_VK_ERR_STATE,"vkCmdEndRenderPass requires the final subpass.") : ProcedureReturn
  EndIf
  Define kind.i=#ANVIL_VK_OP_RENDER_CLEAR, drawCount.i=avkCbDrawCount[c]-avkCbPassDrawStart[c]
  If drawCount : kind=#ANVIL_VK_OP_DRAW_PASS : EndIf
  Define op.i=avkOpAppend(c,kind)
  If op=0
    avkCbFail(c,#VK_ERROR_OUT_OF_HOST_MEMORY,"The command pool cannot retain the render pass.")
    ProcedureReturn
  EndIf
  Define *pass.AvkRecordedRenderPass=@avkRecordedPass[op], i.i, previousDraw.i=avkCbPassPreviousDraw[c]
  *pass\framebuffer=avkCbFbHandle[c] : *pass\renderPass=avkCbRpHandle[c]
  *pass\clearWord=avkCbClearWord[c] : *pass\clearHigh=avkCbClearHigh[c] : *pass\loadColor=avkCbLoadColor[c]
  avkCopyRecordedData(@*pass\depth,@avkCbDepthTarget[c],SizeOf(AnvilVkBackendDepthTarget))
  For i=0 To avkRpSignature[rp]\colorTargetCount-1
    *pass\colorClear[i]=avkCbColorClears[c]\value[i] : *pass\colorClearHigh[i]=avkCbColorClears[c]\high[i]
  Next
  *pass\drawCount=drawCount : *pass\drawHead=0 : *pass\drawTail=0
  If drawCount
    *pass\drawHead=avkCbDrawHead[c]
    If previousDraw : *pass\drawHead=avkRecordedDraw[previousDraw]\next : EndIf
    *pass\drawTail=avkCbDrawTail[c]
  EndIf
  *pass\refCount=avkCbRenderRefCount[c]
  For i=0 To *pass\refCount-1
    *pass\layout[i]=avkRefRenderLayout[avkRefIndex(c,i)]
  Next
  If avkRpSignature[rp]\colorTargetCount=1 And avkRpColors[rp]\targets[0]\resolveAttachment>=0
    Define rc.i=avkRecordAttachmentResolve(c,rp)
    If rc<>#VK_SUCCESS
      avkCbFail(c,rc,"The render-pass resolve attachment is stale, incompatible or unavailable.")
      ProcedureReturn
    EndIf
  EndIf
  avkPlacePassQueryResults(c)
  avkCbRpActive[c] = 0
  avkCbRpDone[c]=avkCbRpDone[c]+1
EndProcedure

; ======================================================================
;  THE DRAW, AS THE BACKEND RECEIVES IT
; ======================================================================
; A private four-sample RT0 also has enough storage for its one-sample
; layout. Supply the layout for the actual pipeline before validating the draw.
Procedure.i avkAttachmentlessTargetLayout(img.i,pipe.i,*target.AnvilVkBackendTargetLayout)
  If avkPipeRasterSamples[pipe]=#VK_SAMPLE_COUNT_1_BIT And *target\samples=#VK_SAMPLE_COUNT_4_BIT
    Define plan.AnvilVkBackendImagePlan
    Define rc.i=avkBackendImagePlan(avkImgW[img],avkImgH[img],avkImgFormat[img],avkImgTiling[img],avkImgUsage[img],@plan)
    If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
    If plan\bytes>avkImgLayerBytes[img] : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
    *target\samples=0 : *target\memoryFormat=plan\backendLayout : *target\paddedHeight=plan\paddedHeight
  EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

; ======================================================================
;  CLOSED MULTI-DRAW FLIGHT
; ======================================================================
; A render pass with no primitives still performs its loadOp clear and store.
; Resolve its generation-tagged attachment before acquiring a fence, then
; retain the pass objects for a backend job that may remain outstanding.
Procedure.i avkFramebufferDepthPreflight(*depth.AnvilVkBackendDepthTarget,rp.i,fb.i)
  If avkRpSignature[rp]\depthFormat=0 : ProcedureReturn #VK_SUCCESS : EndIf
  Define view.i=avkPassDepthView(rp,fb),iv.i,img.i,rc.i
  rc=avkFramebufferDepthViewCheck(view,avkFbDev[fb],avkRpSignature[rp]\depthFormat,avkRpSignature[rp]\samples,avkFbW[fb],avkFbH[fb],avkFbLayers[fb])
  If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
  iv=avkIvSlot(view) : img=avkIvImgSlot[iv]
  If avkImgBound[img]=0 Or avkMemSlot(avkImgMemory[img])<>avkImgMemSlot[img] : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
  *depth\base=avkViewAddress(iv)
  If *depth\base=0 : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
  *depth\bytes=avkImgLayerBytes[img] : *depth\pitch=avkImgPitch[img]
  If avkRpSignature[rp]\colorTargetCount<=1
    Define colorView.i=avkFbView[fb],colorImg.i=avkIvImgSlot[colorView],colorBase.i=avkViewAddress(colorView)
    If colorBase And colorBase<*depth\base+*depth\bytes And *depth\base<colorBase+avkImgLayerBytes[colorImg]
      ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT
    EndIf
  EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkPrepareColorSurface(*pass.AvkPreparedRenderPass,*surface.AnvilVkBackendColorSurface,view.i,fb.i,format.i,samples.i)
  Define rc.i,iv.i,img.i,layout.AnvilVkBackendTargetLayout
  rc=avkFramebufferColorViewCheck(view,avkFbDev[fb],format,samples,avkFbW[fb],avkFbH[fb],1)
  If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
  iv=avkIvSlot(view) : img=avkIvImgSlot[iv]
  If avkImgBound[img]=0 Or avkMemSlot(avkImgMemory[img])<>avkImgMemSlot[img] : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
  *surface\base=avkViewAddress(iv)
  If *surface\base=0 : ProcedureReturn #ANVIL_VK_ERR_STATE : EndIf
  avkTargetLayout(img,@layout)
  *surface\bytes=avkImgLayerBytes[img] : *surface\pitch=avkTargetPitch(img)
  *surface\paddedHeight=layout\paddedHeight : *surface\memoryFormat=layout\memoryFormat
  *surface\swapRedBlue=layout\swapRedBlue : *surface\nativeFormat=layout\nativeFormat
  *pass\views[*pass\viewCount]=iv : *pass\viewCount=*pass\viewCount+1
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkColorPassPreflight(op.i,rp.i,fb.i)
  Define i.i,count.i=avkFbColorViews[fb]\count,rc.i
  Define *pass.AvkPreparedRenderPass=@avkPreparedPass[op], *record.AvkRecordedRenderPass=@avkRecordedPass[op]
  Define *target.AvkRenderPassColorAttachment,*dst.AnvilVkBackendColorTarget
  *pass\colorPass\width=avkFbW[fb] : *pass\colorPass\height=avkFbH[fb]
  *pass\colorPass\samples=avkRpSignature[rp]\samples : *pass\colorPass\count=avkRpSignature[rp]\colorTargetCount
  For i=0 To *pass\colorPass\count-1
    *target=@avkRpColors[rp]\targets[i] : *dst=@*pass\colorPass\targets[i]
    If *target\attachment>=count : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
    rc=avkPrepareColorSurface(*pass,@*dst\color,avkFbColorViews[fb]\view[*target\attachment],fb,*target\format,*pass\colorPass\samples)
    If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
    *dst\clearBgra=*record\colorClear[i] : *dst\clearHigh=*record\colorClearHigh[i]
    *dst\load=Bool(*target\loadOp=#VK_ATTACHMENT_LOAD_OP_LOAD)
    *dst\store=Bool(*target\storeOp=#VK_ATTACHMENT_STORE_OP_STORE)
    *dst\resolve\base=0
    If *target\resolveAttachment>=0
      If *target\resolveAttachment>=count : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
      rc=avkPrepareColorSurface(*pass,@*dst\resolve,avkFbColorViews[fb]\view[*target\resolveAttachment],fb,*target\format,#VK_SAMPLE_COUNT_1_BIT)
      If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
    EndIf
  Next
  *pass\colorPass\depth=0
  If avkRpSignature[rp]\depthFormat
    rc=avkFramebufferDepthPreflight(@*pass\depth,rp,fb)
    If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
    *pass\colorPass\depth=@*pass\depth
    *pass\views[*pass\viewCount]=avkIvSlot(avkPassDepthView(rp,fb))
    *pass\viewCount=*pass\viewCount+1
  EndIf
  ProcedureReturn avkBackendColorPassValidate(@*pass\colorPass)
EndProcedure

Procedure.i avkPassAttachmentsPreflight(op.i)
  Define *pass.AvkPreparedRenderPass=@avkPreparedPass[op], *record.AvkRecordedRenderPass=@avkRecordedPass[op]
  Define fb.i=avkFbSlot(*record\framebuffer), rp.i=avkRpSlot(*record\renderPass), iv.i, img.i, rc.i
  If fb=0 Or rp=0
    ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE,"A recorded render pass or framebuffer is unavailable at submission.")
  EndIf
  *pass\framebuffer=fb : *pass\renderPass=rp
  *pass\colorPass\count=0 : *pass\viewCount=0 : *pass\colorView=0 : *pass\colorImage=0
  *pass\list\drawCount=0 : *pass\list\draws=0 : *pass\list\colorPass=0 : *pass\list\validateOnly=0
  *pass\drawFirst=avkFlightDrawCount
  avkCopyRecordedData(@*pass\depth,@*record\depth,SizeOf(AnvilVkBackendDepthTarget))
  If avkRpSignature[rp]\colorTargetCount>1
    rc=avkColorPassPreflight(op,rp,fb)
    If rc<>#VK_SUCCESS : ProcedureReturn avkFault(rc,"Multiple-color render pass attachment validation failed.") : EndIf
    *pass\colorView=*pass\views[0]
    *pass\colorImage=avkIvImgSlot[*pass\colorView]
    *pass\list\colorPass=@*pass\colorPass
    ProcedureReturn #VK_SUCCESS
  EndIf
  iv=avkIvSlot(avkFbViewHandle[fb])
  If iv=0 Or iv<>avkFbView[fb]
    ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE,"A recorded color attachment view is unavailable at submission.")
  EndIf
  img=avkImgSlot(avkIvImage[iv])
  If img=0 Or img<>avkIvImgSlot[iv] Or avkImgBound[img]=0 Or avkImgMemSlot[img]<1
    ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE,"A recorded color attachment image is stale or unbound at submission.")
  EndIf
  rc=avkFramebufferDepthPreflight(@*pass\depth,rp,fb)
  If rc<>#VK_SUCCESS : ProcedureReturn avkFault(rc,"The recorded depth attachment is stale or unbound.") : EndIf
  *pass\colorView=iv : *pass\colorImage=img
  *pass\views[0]=iv : *pass\viewCount=1
  If avkRpSignature[rp]\depthFormat
    *pass\views[1]=avkIvSlot(avkPassDepthView(rp,fb)) : *pass\viewCount=2
  EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkClearPassValidate(*pass.AvkPreparedRenderPass)
  If *pass\colorPass\count>1 : ProcedureReturn #VK_SUCCESS : EndIf
  Define img.i=*pass\colorImage, base.i=avkViewAddress(*pass\colorView), rc.i
  rc=avkTargetSupported(base,avkImgLayerBytes[img],avkImgW[img],avkImgH[img],avkTargetPitch(img),avkImgFormat[img],0)
  If rc<>#VK_SUCCESS : ProcedureReturn avkFault(rc,"The graphics backend cannot clear the recorded render attachment.") : EndIf
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkRenderClearSubmit(op.i)
  Define *pass.AvkPreparedRenderPass=@avkPreparedPass[op], *record.AvkRecordedRenderPass=@avkRecordedPass[op], img.i
  If *pass\colorPass\count>1 : ProcedureReturn avkBackendSubmitColorPass(@*pass\colorPass) : EndIf
  If avkRpColors[*pass\renderPass]\targets[0]\attachment<0 And avkRpSignature[*pass\renderPass]\samples=#VK_SAMPLE_COUNT_1_BIT And avkPackedDepthFormat(avkRpSignature[*pass\renderPass]\depthFormat) And (avkBackendCaps() & #ANVIL_VK_CAP_PACKED_DEPTH_TRANSFER)
    ; The private RT0 is unobservable. Only write stored aspects that did not load.
    Define *targetDepth.AnvilVkBackendDepthTarget=@*pass\depth
    Define packed.AnvilVkBackendPackedCopy, copy.AnvilVkBackendImageCopy
    If *targetDepth\store And *targetDepth\load=0 : packed\aspects=#VK_IMAGE_ASPECT_DEPTH_BIT : EndIf
    If *targetDepth\stencilStore And *targetDepth\stencilLoad=0 : packed\aspects=packed\aspects | #VK_IMAGE_ASPECT_STENCIL_BIT : EndIf
    If packed\aspects=0 : ProcedureReturn #ANVIL_VK_JOB_DONE : EndIf
    If *targetDepth\format=#VK_FORMAT_X8_D24_UNORM_PACK32 : packed\aspects=packed\aspects | #VK_IMAGE_ASPECT_STENCIL_BIT : EndIf
    packed\kind=#ANVIL_VK_PACKED_CLEAR : packed\destinationBase=*targetDepth\base : packed\destinationPitch=*targetDepth\pitch
    packed\width=avkFbW[*pass\framebuffer] : packed\height=avkFbH[*pass\framebuffer]
    packed\depth24=avkUnormFromF32Bits(avkU32(@*targetDepth\clearBits),$FFFFFF) : packed\stencil=*targetDepth\stencilClear
    copy\packed=@packed : ProcedureReturn avkBackendSubmitImageCopy(@copy)
  EndIf
  If avkRpColors[*pass\renderPass]\targets[0]\attachment<0 And avkRpSignature[*pass\renderPass]\samples=#VK_SAMPLE_COUNT_1_BIT And avkRpSignature[*pass\renderPass]\depthFormat=#VK_FORMAT_D16_UNORM
    ; An empty depth-only pass needs no rasterization. LOAD preserves its
    ; contents, and a discarded store has no externally observable result.
    Define *depth.AnvilVkBackendDepthTarget=@*pass\depth
    If *depth\load Or *depth\store=0 : ProcedureReturn #ANVIL_VK_JOB_DONE : EndIf
    Define value.i=avkUnormFromF32Bits(avkU32(@*depth\clearBits),65535)
    ProcedureReturn avkBackendSubmitBufferFill(*depth\base,*depth\bytes,value | (value<<16))
  EndIf
  img = *pass\colorImage
  Define target.AnvilVkBackendTargetLayout
  avkTargetLayout(img,@target) : target\clearHigh=*record\clearHigh
  If avkFbDepthView[*pass\framebuffer] : target\depth=@*pass\depth : EndIf
  ProcedureReturn avkBackendSubmitTargetClear(avkViewAddress(*pass\colorView),avkImgLayerBytes[img], avkImgW[img], avkImgH[img], avkTargetPitch(img), *record\clearWord, *record\loadColor,@target)
EndProcedure

Procedure.i avkDrawSetMatchesPipe(set.i,p.i,setNumber.i)
  Define ds.i=avkDsSlot(set)
  If ds=0 Or setNumber<0 Or setNumber>=avkPipeSetCount[p] : ProcedureReturn 0 : EndIf
  ProcedureReturn Bool(avkDsDev[ds]=avkPipeDev[p] And avkDsSchema[ds]=avkPipeSchema[p*#ANVIL_VK_MAX_BOUND_SETS+setNumber])
EndProcedure

; Close every recorded draw before the submission acquires or commits
; anything. This procedure only writes private staging. Every public lifetime
; counter, fence, semaphore, command state and backend job remains untouched
; until every generation-tagged handle in the list has resolved successfully.
Procedure.i avkDrawListPreflight(c.i,op.i)
  Define *pass.AvkPreparedRenderPass=@avkPreparedPass[op], *record.AvkRecordedRenderPass=@avkRecordedPass[op]
  Define sampleRefs.AnvilVkSampledImageReferences
  Define visited.i, argumentBytes.i, argumentAddress.i
  Define *args.VkDrawIndirectCommand
  Define *indexedArgs.VkDrawIndexedIndirectCommand
  Define count.i
  Define draw.i
  Define slot.i
  Define nextSlot.i
  Define p.i
  Define fb.i
  Define rp.i
  Define iv.i
  Define img.i
  Define mem.i
  Define set.i
  Define ds.i
  Define b.i
  Define ub.i
  Define simg.i
  Define samp.i
  Define siv.i
  Define k.i
  Define idx.i
  Define baseIdx.i
  Define stride.i
  Define bindingMem.i
  Define available.i
  Define indexBytes.i
  Define indexAddress.i
  Define indexCursor.i
  Define indexRemaining.i, indexLimit.i
  Define indexPair.i
  Define indexValue.i, restartIndex.i
  Define maxVertex.i
  Define maxInput.i
  Define indexMem.i
  Define address.i
  Define range.i
  Define image.i
  Define sampler.i
  Define view.i
  Define rc.i

  count=*record\drawCount
  If count<1 Or count>#ANVIL_VK_OLDER_DRAWS-*pass\drawFirst
    ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE,"The recorded draw range exceeds the shared draw pool.")
  EndIf
  Define late.i, lateDraw.i
  If avkLateOp<>op : late=avkPassIsLate(c,op) : EndIf
  *pass\late=late
  fb=*pass\framebuffer : rp=*pass\renderPass
  iv=*pass\colorView : img=*pass\colorImage : image=avkIvImage[iv]
  mem = avkImgMemSlot[img]
  If mem < 1
    ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found no live memory behind the draw-list attachment (Anvil code -20004, attachment memory missing); nothing was submitted.")
  EndIf

  slot=*record\drawHead
  draw=*pass\drawFirst
  visited = 0
  While visited < count
    visited = visited + 1
    If slot < 1 Or slot > #ANVIL_VK_OLDER_DRAWS
      ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found a recorded-draw link outside the bounded pool (Anvil code -20004, corrupt draw list); nothing was submitted.")
    EndIf
    avkFlightDrawSlot[draw]=slot
    nextSlot = avkRecordedDraw[slot]\next
    If visited = count
      If slot<>*record\drawTail
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found a recorded-draw tail or terminal link inconsistent with its count (Anvil code -20004, corrupt draw list); nothing was submitted.")
      EndIf
    ElseIf nextSlot < 1 Or nextSlot > #ANVIL_VK_OLDER_DRAWS
      ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found a truncated recorded-draw chain (Anvil code -20004, corrupt draw list); nothing was submitted.")
    EndIf

    If avkRecordedDraw[slot]\kind = #ANVIL_VK_RENDER_OP_CLEAR_RECT Or avkRecordedDraw[slot]\kind = #ANVIL_VK_RENDER_OP_CLEAR_DEPTH_RECT
      If (avkBackendCaps() & #ANVIL_VK_CAP_CLEAR_ATTACHMENT_RECT) = 0
        ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "vkQueueSubmit found an ordered attachment clear without backend rectangle support (VkResult -8); nothing was submitted.")
      EndIf
      If avkRecordedDraw[slot]\viewportX < 0 Or avkRecordedDraw[slot]\viewportY < 0 Or avkRecordedDraw[slot]\viewportW < 1 Or avkRecordedDraw[slot]\viewportH < 1 Or avkRecordedDraw[slot]\viewportX > avkFbW[fb] - avkRecordedDraw[slot]\viewportW Or avkRecordedDraw[slot]\viewportY > avkFbH[fb] - avkRecordedDraw[slot]\viewportH
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an invalid ordered attachment-clear rectangle (Anvil code -20004); nothing was submitted.")
      EndIf
      avkFlightPipe[draw] = 0 : avkFlightSet[draw] = 0 : avkFlightSampleSet[draw] = 0
      avkFlightTargetImage[draw] = img : avkFlightTargetMem[draw] = mem
      avkFlightUniformBuf[draw] = 0 : avkFlightUniformMem[draw] = 0
      avkFlightIndexBuf[draw] = 0 : avkFlightIndexMem[draw] = 0
      avkFlightSampleImage[draw] = 0 : avkFlightSampleBuf[draw] = 0 : avkFlightSampleMem[draw] = 0
      avkFlightSampler[draw] = 0 : avkFlightSampleView[draw] = 0
      avkFlightDraw[draw]\occlusionCounter = 0
      avkFlightDraw[draw]\kind = avkRecordedDraw[slot]\kind
      avkFlightDraw[draw]\pipeline = 0
      avkFlightDraw[draw]\targetBase = avkViewAddress(iv)
      avkFlightDraw[draw]\targetBytes = avkImgLayerBytes[img]
      avkFlightDraw[draw]\width = avkImgW[img] : avkFlightDraw[draw]\height = avkImgH[img]
      avkFlightDraw[draw]\pitch = avkTargetPitch(img)
      avkTargetLayout(img,@avkFlightDraw[draw]\targetLayout)
      If avkRpSignature[rp]\depthFormat : avkFlightDraw[draw]\targetLayout\depth=@*pass\depth : EndIf
      avkFlightDraw[draw]\clearBgra = *record\clearWord : avkFlightDraw[draw]\targetLayout\clearHigh = *record\clearHigh
      avkFlightDraw[draw]\loadColor = *record\loadColor
      avkFlightDraw[draw]\bindingCount = 0 : avkFlightDraw[draw]\bindings = 0
      avkFlightDraw[draw]\instanceCount = 0 : avkFlightDraw[draw]\firstInstance = 0 : avkFlightDraw[draw]\baseVertex = 0
      avkFlightDraw[draw]\sampleMask = 0 : avkFlightDraw[draw]\sampledImage = 0
      avkFlightDraw[draw]\clearRectX = avkRecordedDraw[slot]\viewportX
      avkFlightDraw[draw]\clearRectY = avkRecordedDraw[slot]\viewportY
      avkFlightDraw[draw]\clearRectW = avkRecordedDraw[slot]\viewportW
      avkFlightDraw[draw]\clearRectH = avkRecordedDraw[slot]\viewportH
      avkFlightDraw[draw]\clearRectBgra = avkRecordedDraw[slot]\clearValue : avkFlightDraw[draw]\clearRectHigh = avkRecordedDraw[slot]\clearValueHigh
      avkFlightDraw[draw]\clearRectAspects=avkRecordedDraw[slot]\pushWord[1]
      avkFlightDraw[draw]\clearRectStencil=avkRecordedDraw[slot]\pushWord[2]
      avkFlightDraw[draw]\clearRectColorAttachment=avkRecordedDraw[slot]\pushWord[3]
      slot = nextSlot : draw = draw + 1
      Continue
    EndIf
    If avkRecordedDraw[slot]\kind <> #ANVIL_VK_RENDER_OP_DRAW
      ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an unknown ordered render operation (Anvil code -20004); nothing was submitted.")
    EndIf

    If avkRecordedDraw[slot]\indirectBuffer <> 0
      argumentBytes = SizeOf(VkDrawIndirectCommand)
      If avkRecordedDraw[slot]\indexBuffer <> 0 : argumentBytes = SizeOf(VkDrawIndexedIndirectCommand) : EndIf
      If avkTransferBufferResolve(avkRecordedDraw[slot]\indirectBuffer,avkFbDev[fb],#VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT,avkRecordedDraw[slot]\indirectOffset,argumentBytes,@argumentAddress) = 0
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE,"The indirect draw buffer or its recorded range is no longer valid.")
      EndIf
      *args = argumentAddress
      avkFlightDraw[draw]\vertexCount = 1 : avkFlightDraw[draw]\instanceCount = 1
      If late = 0
        avkFlightDraw[draw]\vertexCount = *args\vertexCount & $FFFFFFFF
        avkFlightDraw[draw]\instanceCount = *args\instanceCount & $FFFFFFFF
      EndIf
      If avkFlightDraw[draw]\vertexCount = 0 Or avkFlightDraw[draw]\instanceCount = 0
        slot = nextSlot : Continue
      EndIf
      avkFlightDraw[draw]\firstVertex = 0 : avkFlightDraw[draw]\baseVertex = 0 : avkFlightDraw[draw]\firstInstance = 0
      If late = 0
        avkFlightDraw[draw]\firstVertex = *args\firstVertex & $FFFFFFFF
        If avkRecordedDraw[slot]\indexBuffer <> 0
          *indexedArgs = argumentAddress
          avkFlightDraw[draw]\baseVertex = *indexedArgs\vertexOffset
          avkFlightDraw[draw]\firstInstance = *indexedArgs\firstInstance & $FFFFFFFF
        Else
          avkFlightDraw[draw]\firstInstance = *args\firstInstance & $FFFFFFFF
        EndIf
      EndIf
      If avkFlightDraw[draw]\firstInstance <> 0
        ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT,"Nonzero firstInstance requires drawIndirectFirstInstance.")
      EndIf
    Else
      avkFlightDraw[draw]\vertexCount = avkRecordedDraw[slot]\vertexCount
      avkFlightDraw[draw]\firstVertex = avkRecordedDraw[slot]\firstVertex
      avkFlightDraw[draw]\instanceCount = avkRecordedDraw[slot]\instanceCount
      avkFlightDraw[draw]\firstInstance = avkRecordedDraw[slot]\firstInstance
      avkFlightDraw[draw]\baseVertex = avkRecordedDraw[slot]\baseVertex
    EndIf

    p = avkPipeSlot(avkRecordedDraw[slot]\pipeline)
    If p = 0 Or avkPipeDev[p] <> avkFbDev[fb]
      ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found a recorded draw whose pipeline is stale or belongs to another device (Anvil code -20004, stale pipeline); nothing was submitted.")
    EndIf
    If avkRenderPassSignatureEqual(@avkPipeSignature[p], @avkFbSignature[fb]) = 0
      ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found a recorded draw whose pipeline is incompatible with the list's render pass (Anvil code -20004, incompatible render pass); nothing was submitted.")
    EndIf

    Define uniformSet.i=0,sampleSet.i=0
    avkFlightSet[draw]=0 : avkFlightSampleSet[draw]=0
    If avkPipeUsesUniform[p]
      uniformSet=avkRecordedGraphicsSet(slot,avkPipeUniformSet[p])
      If avkDrawSetMatchesPipe(uniformSet,p,avkPipeUniformSet[p])=0
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE,"A recorded draw's uniform descriptor set is stale or incompatible.")
      EndIf
      avkFlightSet[draw]=avkDsSlot(uniformSet)
    EndIf
    If avkPipeUsesSample[p]
      sampleSet=avkRecordedGraphicsSet(slot,avkPipeSampleSet[p])
      If avkDrawSetMatchesPipe(sampleSet,p,avkPipeSampleSet[p])=0
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE,"A recorded draw's sampled descriptor set is stale or incompatible.")
      EndIf
      If sampleSet<>uniformSet : avkFlightSampleSet[draw]=avkDsSlot(sampleSet) : EndIf
    EndIf
    avkFlightPipe[draw]=p
    avkFlightTargetImage[draw] = img
    avkFlightTargetMem[draw] = mem
    avkFlightUniformBuf[draw] = 0
    avkFlightUniformMem[draw] = 0
    avkFlightIndexBuf[draw] = 0
    avkFlightIndexMem[draw] = 0
    avkFlightSampleImage[draw] = 0
    avkFlightSampleBuf[draw] = 0
    avkFlightSampleMem[draw] = 0
    avkFlightSampler[draw] = 0
    avkFlightSampleView[draw] = 0

    avkFlightDraw[draw]\occlusionCounter=0
    If avkRecordedDraw[slot]\queryPool
      Define querySlot.i=avkQuerySlot(avkRecordedDraw[slot]\queryPool,avkFbDev[fb])
      If avkQueryRange(querySlot,avkRecordedDraw[slot]\queryIndex,1)=0 Or avkQueryType[querySlot]<>#VK_QUERY_TYPE_OCCLUSION : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
      avkFlightDraw[draw]\occlusionCounter=avkQueryCounterAddress(querySlot,avkRecordedDraw[slot]\queryIndex)
    EndIf
    avkFlightDraw[draw]\kind = #ANVIL_VK_RENDER_OP_DRAW
    avkFlightDraw[draw]\pipeline = p
    avkFlightDraw[draw]\targetBase = avkViewAddress(iv)
    avkFlightDraw[draw]\targetBytes = avkImgLayerBytes[img]
    avkFlightDraw[draw]\width = avkImgW[img]
    avkFlightDraw[draw]\height = avkImgH[img]
    avkFlightDraw[draw]\pitch = avkTargetPitch(img)
    avkTargetLayout(img,@avkFlightDraw[draw]\targetLayout)
    If avkRpSignature[rp]\samples=0
      rc=avkAttachmentlessTargetLayout(img,p,@avkFlightDraw[draw]\targetLayout)
      If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
    EndIf
    If avkRpSignature[rp]\depthFormat : avkFlightDraw[draw]\targetLayout\depth=@*pass\depth : EndIf
    avkFlightDraw[draw]\clearBgra = *record\clearWord : avkFlightDraw[draw]\targetLayout\clearHigh = *record\clearHigh
    avkFlightDraw[draw]\loadColor = *record\loadColor
    avkFlightDraw[draw]\bindingCount = avkPipeBindCount[p]
    baseIdx = draw * #ANVIL_VK_MAX_BINDINGS
    avkFlightDraw[draw]\bindings = @avkFlightBinding[baseIdx]
    avkFlightDraw[draw]\indexBase = 0
    avkFlightDraw[draw]\indexBytes = 0
    avkFlightDraw[draw]\indexType = 0
    avkFlightDraw[draw]\maxVertex = 0
    avkFlightDraw[draw]\sampleMask = avkPipeSampleMask[p]
    avkFlightDraw[draw]\cullMode = avkPipeCullMode[p] : avkFlightDraw[draw]\frontFace = avkPipeFrontFace[p]
    avkFlightDraw[draw]\depthCompare = avkPipeDepthCompare[p] : avkFlightDraw[draw]\depthWrite = avkPipeDepthWrite[p]
    avkResolveDrawStencil(@avkFlightDraw[draw],p,slot)
    avkResolveDrawDepthBias(@avkFlightDraw[draw],p,slot)
    avkResolveDrawBlend(@avkFlightDraw[draw],p,slot)
    avkFlightDraw[draw]\disabledColorComponents=avkPipeDisabledColor[p]
    avkFlightDraw[draw]\viewportX = avkRecordedDraw[slot]\viewportX
    avkFlightDraw[draw]\viewportY = avkRecordedDraw[slot]\viewportY
    avkFlightDraw[draw]\viewportW = avkRecordedDraw[slot]\viewportW
    avkFlightDraw[draw]\viewportH = avkRecordedDraw[slot]\viewportH
    avkFlightDraw[draw]\viewportDepth = avkRecordedDraw[slot]\viewportDepth
    avkFlightDraw[draw]\scissorX = avkRecordedDraw[slot]\scissorX
    avkFlightDraw[draw]\scissorY = avkRecordedDraw[slot]\scissorY
    avkFlightDraw[draw]\scissorW = avkRecordedDraw[slot]\scissorW
    avkFlightDraw[draw]\scissorH = avkRecordedDraw[slot]\scissorH
    avkFlightDraw[draw]\uniformBase = 0
    avkFlightDraw[draw]\uniformBytes = 0
    avkFlightDraw[draw]\sampledImage = 0
    avkFlightDraw[draw]\clearRectX = 0 : avkFlightDraw[draw]\clearRectY = 0
    avkFlightDraw[draw]\clearRectW = 0 : avkFlightDraw[draw]\clearRectH = 0
    avkFlightDraw[draw]\clearRectBgra = 0 : avkFlightDraw[draw]\clearRectHigh = 0

    lateDraw = Bool(late And (avkRecordedDraw[slot]\indexBuffer Or avkRecordedDraw[slot]\indirectBuffer))
    ; Close indexed input from the live buffer generation. This CPU read is
    ; validation only: pixels and primitives remain exclusively GPU work. It
    ; is repeated for every submission because mapped coherent index bytes may
    ; legally change after command recording.
    If avkRecordedDraw[slot]\indexBuffer <> 0
      b = avkBufSlot(avkRecordedDraw[slot]\indexBuffer)
      If b = 0 Or avkBufDev[b] <> avkPipeDev[p] Or avkBufBound[b] = 0 Or (avkBufUsage[b] & #VK_BUFFER_USAGE_INDEX_BUFFER_BIT) = 0
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found a recorded indexed draw whose index buffer is stale, unbound, wrong-device or lacks INDEX_BUFFER usage (Anvil code -20004, stale index binding); nothing was submitted.")
      EndIf
      If avkRecordedDraw[slot]\indexType = #VK_INDEX_TYPE_UINT16
        indexBytes = 2
      ElseIf avkRecordedDraw[slot]\indexType = #VK_INDEX_TYPE_UINT32
        indexBytes = 4
      Else
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found unsupported recorded index type state (Anvil code -20004, corrupt index binding); nothing was submitted.")
      EndIf
      If avkRecordedDraw[slot]\indexOffset < 0 Or avkRecordedDraw[slot]\indexOffset >= avkBufSize[b] Or (avkRecordedDraw[slot]\indexOffset % indexBytes) <> 0
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found a recorded index bind offset misaligned or outside its live buffer (Anvil code -20004, stale index range); nothing was submitted.")
      EndIf
      available = avkBufSize[b] - avkRecordedDraw[slot]\indexOffset
      If avkFlightDraw[draw]\firstVertex > (available / indexBytes) Or avkFlightDraw[draw]\vertexCount > ((available / indexBytes) - avkFlightDraw[draw]\firstVertex)
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found a recorded index range outside its live buffer (Anvil code -20004, stale index range); nothing was submitted.")
      EndIf
      indexMem = avkBufMemSlot[b]
      indexAddress = avkHeapBase + avkMemOffset[indexMem] + avkBufMemOffset[b] + avkRecordedDraw[slot]\indexOffset
      maxVertex = 0
      indexCursor = indexAddress + (avkFlightDraw[draw]\firstVertex * indexBytes)
      indexRemaining = avkFlightDraw[draw]\vertexCount
      indexLimit = $FFFFFFFF
      If indexBytes = 4 And (avkBackendCaps() & #ANVIL_VK_CAP_INDEX_UINT32_CORE_RANGE)
        indexLimit = #ANVIL_VK_INDEX_UINT32_CORE_MAX
      EndIf
      ; The selected span was checked above. Read two indices per load and
      ; keep the type branch outside the loop; the odd tail reads one element.
      If lateDraw
        ; Its values do not exist yet. avkCloseLatePass() reads them.
        maxVertex = 0
      ElseIf avkFlightDraw[draw]\baseVertex <> 0 Or avkPipeRestart[p]
        restartIndex=-1
        If avkPipeRestart[p]
          restartIndex=$FFFFFFFF : If indexBytes=2 : restartIndex=$FFFF : EndIf
        EndIf
        While indexRemaining > 0
          If indexBytes = 2
            indexValue = PeekU(indexCursor) & $FFFF
          Else
            indexValue = PeekL(indexCursor) & $FFFFFFFF
          EndIf
          If indexValue <> restartIndex
            ; The limit applies to the raw value before adding the base vertex.
            If indexValue > indexLimit
              ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkQueueSubmit found an index above maxDrawIndexedIndexValue.")
            EndIf
            indexValue = indexValue + avkFlightDraw[draw]\baseVertex
            If indexValue < 0 Or indexValue > $FFFFFFFF
              If avkDevRobustBuffers[avkPipeDev[p]] = 0
                ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found an indexed vertex outside the supported vertex range after applying the signed base vertex.")
              EndIf
              indexValue = indexValue & $FFFFFFFF
            EndIf
            If indexValue > maxVertex : maxVertex = indexValue : EndIf
          EndIf
          indexCursor = indexCursor + indexBytes
          indexRemaining = indexRemaining - 1
        Wend
      ElseIf indexBytes = 2
        If (indexCursor & 3) = 0
          While indexRemaining >= 2
            indexPair = PeekL(indexCursor) & $FFFFFFFF
            indexValue = indexPair & $FFFF
            If indexValue > maxVertex : maxVertex = indexValue : EndIf
            indexValue = (indexPair >> 16) & $FFFF
            If indexValue > maxVertex : maxVertex = indexValue : EndIf
            indexCursor = indexCursor + 4
            indexRemaining = indexRemaining - 2
          Wend
        Else
          ; A two-byte-aligned bind may start at byte 2 mod 4.
          While indexRemaining >= 2
            indexValue = PeekU(indexCursor) & $FFFF
            If indexValue > maxVertex : maxVertex = indexValue : EndIf
            indexValue = PeekU(indexCursor + 2) & $FFFF
            If indexValue > maxVertex : maxVertex = indexValue : EndIf
            indexCursor = indexCursor + 4
            indexRemaining = indexRemaining - 2
          Wend
        EndIf
        If indexRemaining <> 0
          indexValue = PeekU(indexCursor) & $FFFF
          If indexValue > maxVertex : maxVertex = indexValue : EndIf
        EndIf
      Else
        ; UINT32 binds require only four-byte alignment. Avoid an unaligned
        ; 64-bit load when the selected first index starts at byte 4 mod 8.
        If (indexCursor & 7) = 0
          While indexRemaining >= 2
            indexPair = PeekI(indexCursor)
            indexValue = indexPair & $FFFFFFFF
            If indexValue > maxVertex : maxVertex = indexValue : EndIf
            indexValue = (indexPair >> 32) & $FFFFFFFF
            If indexValue > maxVertex : maxVertex = indexValue : EndIf
            indexCursor = indexCursor + 8
            indexRemaining = indexRemaining - 2
          Wend
        Else
          While indexRemaining >= 2
            indexValue = PeekL(indexCursor) & $FFFFFFFF
            If indexValue > maxVertex : maxVertex = indexValue : EndIf
            indexValue = PeekL(indexCursor + 4) & $FFFFFFFF
            If indexValue > maxVertex : maxVertex = indexValue : EndIf
            indexCursor = indexCursor + 8
            indexRemaining = indexRemaining - 2
          Wend
        EndIf
        If indexRemaining <> 0
          indexValue = PeekL(indexCursor) & $FFFFFFFF
          If indexValue > maxVertex : maxVertex = indexValue : EndIf
        EndIf
        ; Without a bias or restart the maximum fetched vertex is also
        ; the highest raw index. Check it once after the paired loads.
        If maxVertex > indexLimit
          ProcedureReturn avkFault(#ANVIL_VK_ERR_ARGS, "vkQueueSubmit found an index above maxDrawIndexedIndexValue.")
        EndIf
      EndIf
      avkFlightIndexBuf[draw] = b
      avkFlightIndexMem[draw] = indexMem
      avkFlightDraw[draw]\indexBase = indexAddress
      avkFlightDraw[draw]\indexBytes = available
      avkFlightDraw[draw]\indexType = avkRecordedDraw[slot]\indexType
      avkFlightDraw[draw]\maxVertex = maxVertex
    Else
      If (avkFlightDraw[draw]\vertexCount - 1) > ($FFFFFFFF - avkFlightDraw[draw]\firstVertex)
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found a recorded non-indexed vertex range that overflows uint32 (Anvil code -20004, corrupt vertex range); nothing was submitted.")
      EndIf
      maxVertex = avkFlightDraw[draw]\firstVertex + avkFlightDraw[draw]\vertexCount - 1
      avkFlightDraw[draw]\maxVertex = maxVertex
    EndIf

    k = 0
    While k < avkPipeBindCount[p]
      idx = baseIdx + k
      b = avkBufSlot(avkRecordedDraw[slot]\vertexBuffer[k])
      stride = avkPipeBindStride[(p * #ANVIL_VK_MAX_BINDINGS) + k]
      If b = 0 Or avkBufDev[b] <> avkPipeDev[p] Or avkBufBound[b] = 0
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found a recorded draw whose vertex buffer is stale, unbound or incompatible (Anvil code -20004, stale vertex binding); nothing was submitted.")
      EndIf
      If avkRecordedDraw[slot]\vertexOffset[k] < 0 Or avkRecordedDraw[slot]\vertexOffset[k] > avkBufSize[b]
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found a recorded vertex offset outside its live buffer (Anvil code -20004, stale vertex range); nothing was submitted.")
      EndIf
      available = avkBufSize[b] - avkRecordedDraw[slot]\vertexOffset[k]
      maxInput = maxVertex
      If avkPipeBindRate[(p * #ANVIL_VK_MAX_BINDINGS) + k] = #VK_VERTEX_INPUT_RATE_INSTANCE
        maxInput = avkFlightDraw[draw]\firstInstance + avkFlightDraw[draw]\instanceCount - 1
      EndIf
      If lateDraw = 0 And avkVertexBindingFits(p, k, available, maxInput + 1) = 0
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found a recorded vertex range outside its live buffer (Anvil code -20004, stale vertex range); nothing was submitted.")
      EndIf
      bindingMem = avkBufMemSlot[b]
      avkFlightVertexBuf[idx] = b
      avkFlightVertexMem[idx] = bindingMem
      avkFlightBinding[idx]\base = avkHeapBase + avkMemOffset[bindingMem] + avkBufMemOffset[b] + avkRecordedDraw[slot]\vertexOffset[k]
      avkFlightBinding[idx]\stride = stride
      avkFlightBinding[idx]\availableBytes = 0
      If avkDevRobustBuffers[avkPipeDev[p]] : avkFlightBinding[idx]\availableBytes = available : EndIf
      k = k + 1
    Wend

    If avkPipeUsesPush[p] <> 0
      If avkRecordedDraw[slot]\pushBytes <> #ANVIL_VK_PUSH_BYTES
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found a recorded draw missing the push block its pipeline reads (Anvil code -20004, push state missing); nothing was submitted.")
      EndIf
      k = 0
      While k < 4
        avkFlightPush[(draw * 4) + k] = avkRecordedDraw[slot]\pushWord[k]
        k = k + 1
      Wend
      avkFlightDraw[draw]\pushBase = @avkFlightPush[draw * 4]
      avkFlightDraw[draw]\pushBytes = #ANVIL_VK_PUSH_BYTES
    Else
      avkFlightDraw[draw]\pushBase = 0
      avkFlightDraw[draw]\pushBytes = 0
    EndIf

    If avkPipeUsesUniform[p] <> 0
      address = AnvilVkDescriptorSetAddress(uniformSet, avkPipeUniformBinding[p])
      range = AnvilVkDescriptorSetRange(uniformSet, avkPipeUniformBinding[p])
      ub = avkBufSlot(AnvilVkDescriptorSetBuffer(uniformSet, avkPipeUniformBinding[p]))
      If address = 0 Or range < 1 Or ub = 0 Or avkBufBound[ub] = 0 Or (avkDevRobustBuffers[avkPipeDev[p]]=0 And range<avkPipeUniformBytes[p])
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found a recorded uniform descriptor unwritten or stale (Anvil code -20004, descriptor not ready); nothing was submitted.")
      EndIf
      avkFlightDraw[draw]\uniformBase = address
      avkFlightDraw[draw]\uniformBytes = range
      avkFlightUniformBuf[draw] = ub
      avkFlightUniformMem[draw] = avkBufMemSlot[ub]
    EndIf

    If avkPipeUsesSample[p] <> 0
      If avkSampledImageSnapshot(sampleSet, avkPipeSampleBinding[p], @avkFlightSample[draw], @sampleRefs, c, op) = 0
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit found a recorded sampled descriptor unwritten, stale or in the wrong layout (Anvil code -20004, sampled descriptor not ready); nothing was submitted.")
      EndIf
      image = sampleRefs\image
      sampler = sampleRefs\sampler
      view = sampleRefs\view
      simg = avkImgSlot(image)
      samp = avkSamplerSlot(sampler)
      siv = avkIvSlot(view)
      Define texelBuf.i = avkBufSlot(sampleRefs\buffer)
      If texelBuf = 0 And (simg = 0 Or samp = 0 Or siv = 0)
        ProcedureReturn avkFault(#ANVIL_VK_ERR_STATE, "vkQueueSubmit could not capture every generation behind a sampled descriptor (Anvil code -20004, stale sampled dependency); nothing was submitted.")
      EndIf
      avkFlightDraw[draw]\sampledImage = @avkFlightSample[draw]
      avkFlightSampleImage[draw] = simg
      avkFlightSampleMem[draw] = avkImgMemSlot[simg]
      If texelBuf : avkFlightSampleBuf[draw] = texelBuf : avkFlightSampleMem[draw] = avkBufMemSlot[texelBuf] : EndIf
      avkFlightSampler[draw] = samp
      avkFlightSampleView[draw] = siv
    EndIf

    slot = nextSlot
    draw = draw + 1
  Wend

  If draw=*pass\drawFirst : ProcedureReturn avkClearPassValidate(*pass) : EndIf
  If draw-*pass\drawFirst > 1 And (avkBackendCaps() & #ANVIL_VK_CAP_DRAW_LIST) = 0
    ProcedureReturn avkFault(#VK_ERROR_FEATURE_NOT_PRESENT, "vkQueueSubmit contains more than one draw but the active graphics backend does not advertise an atomic draw-list transaction (VkResult -8, VK_ERROR_FEATURE_NOT_PRESENT); nothing was submitted. The backend must consume one closed list with one frame begin and end.")
  EndIf
  rc = avkTargetSupported(avkFlightDraw[*pass\drawFirst]\targetBase, avkFlightDraw[*pass\drawFirst]\targetBytes, avkFlightDraw[*pass\drawFirst]\width, avkFlightDraw[*pass\drawFirst]\height, avkFlightDraw[*pass\drawFirst]\pitch, avkFlightDraw[*pass\drawFirst]\targetLayout\nativeFormat,1)
  If rc <> #VK_SUCCESS
    ProcedureReturn avkFault(rc, "the graphics backend cannot render the closed draw list into this attachment (VkResult or Anvil code in AnvilVkFaultCode(); nothing was submitted).")
  EndIf
  avkFlightDrawCount = draw
  *pass\list\drawCount=draw-*pass\drawFirst
  *pass\list\draws=@avkFlightDraw[*pass\drawFirst]
  avkFlightDrawPreparedCb = c
  ProcedureReturn #ANVIL_VK_OK
EndProcedure

Procedure.i avkLedgerStep(count.i,delta.i)
  count=count+delta
  If count<0 : ProcedureReturn 0 : EndIf
  ProcedureReturn count
EndProcedure

Procedure avkLedgerBuffer(b.i,mem.i,delta.i)
  If b<1 : ProcedureReturn : EndIf
  avkBufInFlight[b]=avkLedgerStep(avkBufInFlight[b],delta)
  avkMemInFlight[mem]=avkLedgerStep(avkMemInFlight[mem],delta)
EndProcedure

; Count the captured slots of closed draws in or out.
Procedure avkDrawLedger(first.i,count.i,delta.i)
  Define draw.i, k.i, idx.i, s.i
  For draw=first To first+count-1
    s=avkFlightPipe[draw] : If s>0 : avkPipeInFlight[s]=avkLedgerStep(avkPipeInFlight[s],delta) : EndIf
    s=avkFlightSet[draw] : If s>0 : avkDsInFlight[s]=avkLedgerStep(avkDsInFlight[s],delta) : EndIf
    s=avkFlightSampleSet[draw] : If s>0 : avkDsInFlight[s]=avkLedgerStep(avkDsInFlight[s],delta) : EndIf
    For k=0 To avkFlightDraw[draw]\bindingCount-1
      idx=draw*#ANVIL_VK_MAX_BINDINGS+k
      avkLedgerBuffer(avkFlightVertexBuf[idx],avkFlightVertexMem[idx],delta)
    Next
    avkLedgerBuffer(avkFlightIndexBuf[draw],avkFlightIndexMem[draw],delta)
    avkLedgerBuffer(avkFlightUniformBuf[draw],avkFlightUniformMem[draw],delta)
    avkLedgerBuffer(avkFlightSampleBuf[draw],avkFlightSampleMem[draw],delta)
    s=avkFlightSampleImage[draw]
    If s>0
      avkImgInFlight[s]=avkLedgerStep(avkImgInFlight[s],delta)
      avkMemInFlight[avkFlightSampleMem[draw]]=avkLedgerStep(avkMemInFlight[avkFlightSampleMem[draw]],delta)
    EndIf
    s=avkFlightSampler[draw] : If s>0 : avkSampInFlight[s]=avkLedgerStep(avkSampInFlight[s],delta) : EndIf
    s=avkFlightSampleView[draw] : If s>0 : avkIvInFlight[s]=avkLedgerStep(avkIvInFlight[s],delta) : EndIf
  Next
EndProcedure

; Draws that own nothing, so that counting them changes nothing.
Procedure avkDrawLedgerForget(first.i,count.i)
  Define draw.i
  For draw=first To first+count-1
    avkFlightPipe[draw]=0 : avkFlightSet[draw]=0 : avkFlightSampleSet[draw]=0
    avkFlightDraw[draw]\bindingCount=0
    avkFlightIndexBuf[draw]=0 : avkFlightUniformBuf[draw]=0 : avkFlightSampleBuf[draw]=0
    avkFlightSampleImage[draw]=0 : avkFlightSampler[draw]=0 : avkFlightSampleView[draw]=0
  Next
EndProcedure

Procedure.i avkDrawListSubmit(*pass.AvkPreparedRenderPass)
  If *pass\list\drawCount<1 : ProcedureReturn -1 : EndIf
  If *pass\list\validateOnly=0
    avkCopyRecordedData(@avkFlightDrawList,@*pass\list,SizeOf(AnvilVkBackendDrawList))
  EndIf
  If (avkBackendCaps() & #ANVIL_VK_CAP_DRAW_LIST)<>0
    ProcedureReturn avkBackendSubmitDraw(@*pass\list)
  EndIf
  If *pass\list\drawCount<>1 : ProcedureReturn -1 : EndIf
  ProcedureReturn avkBackendSubmitDraw(*pass\list\draws)
EndProcedure

Procedure.i avkValidateLayerPass(*pass.AvkPreparedRenderPass)
  Protected fb.i=*pass\framebuffer, first.i=*pass\drawFirst, n.i=*pass\list\drawCount
  Protected iv.i=avkFbView[fb],img.i=avkIvImgSlot[iv],base.i=avkViewAddress(iv)
  Protected layer.i,draw.i,slot.i,rc.i
  For layer=0 To avkFbLayers[fb]-1
    rc=avkTargetSupported(base+layer*avkImgLayerStride[img],avkImgLayerBytes[img],avkImgW[img],avkImgH[img],avkTargetPitch(img),avkImgFormat[img],0)
    If rc<>#VK_SUCCESS : ProcedureReturn avkBackendRefuseBeforeLaunch(rc) : EndIf
  Next
  ; All layers share geometry and alignment. Geometry fetches target the
  ; first layer, and rectangle records have no buffers, textures or pipeline.
  avkLayerList\drawCount=1 : avkLayerList\draws=@avkLayerDraw : avkLayerList\validateOnly=1
  For draw=first To first+n-1
    avkCopyRecordedData(@avkLayerDraw,@avkFlightDraw[draw],SizeOf(AnvilVkBackendDraw))
    If avkLayerDraw\kind=#ANVIL_VK_RENDER_OP_CLEAR_RECT
      slot=avkFlightDrawSlot[draw]
      If avkFullLayerRect(fb,avkLayerDraw\clearRectW,avkLayerDraw\clearRectH) : Continue : EndIf
      avkLayerDraw\targetBase=base+avkRecordedDraw[slot]\clearBaseLayer*avkImgLayerStride[img]
    EndIf
    rc=avkBackendSubmitDraw(@avkLayerList)
    If rc<>#ANVIL_VK_JOB_DONE : Break : EndIf
  Next
  avkLayerList\validateOnly=0
  ProcedureReturn rc
EndProcedure

; Complete backend admission checks before a preceding transfer can write.
Procedure.i avkRenderDrawsValidate(*pass.AvkPreparedRenderPass)
  Protected rc.i
  avkBackendRefusalCode=0
  If avkFbLayers[*pass\framebuffer]>1
    rc=avkValidateLayerPass(*pass)
  Else
    *pass\list\validateOnly=1
    rc=avkDrawListSubmit(*pass)
    *pass\list\validateOnly=0
  EndIf
  If rc=#ANVIL_VK_JOB_DONE : ProcedureReturn #VK_SUCCESS : EndIf
  If rc=#ANVIL_VK_JOB_REFUSED : ProcedureReturn avkBackendRefusalCode : EndIf
  ProcedureReturn #VK_ERROR_INITIALIZATION_FAILED
EndProcedure

; The address of the record the last draw was submitted with. A gate
; compares its bytes against an expectation it builds independently, so
; it is readable and it is never written from outside this file.
Procedure.i AnvilVkLastDrawRecord()
  ProcedureReturn @avkFlightDraw[0]
EndProcedure

Procedure.i AnvilVkLastDrawList()
  ProcedureReturn @avkFlightDrawList
EndProcedure

CompilerEndIf
