; Render passes at submission: checks, memory for uniform words and records, and
; the calls that hand one job a subpass to the backend.
; SPDX-License-Identifier: MIT

; ----------------------------------------------------------------------
;  THE DRIVER'S OWN CLEARS: a rectangle over the whole target, cut by the
;  scissor. One pipeline for every kind of target, made when first needed.
; ----------------------------------------------------------------------
#ANVIL_VK_CLEAR_PIPELINES = 48
Global Dim avkClearKey.i[#ANVIL_VK_CLEAR_PIPELINES + 1]
Global Dim avkClearPipe.i[#ANVIL_VK_CLEAR_PIPELINES + 1]
Global Dim avkClearUsed.i[#ANVIL_VK_CLEAR_PIPELINES + 1]                 ; the job that asked for it last
Global avkPassJob.i                                                    ; counts jobs
; format: what attachment `at` has, 0 for a depth or stencil clear. aspects as bits.
; own is 0 for a clear, else a picture's; mask the components it writes.
Procedure.i avkOwnPipeline(d.i, format.i, at.i, depthFormat.i, aspects.i, samples.i, own.i, mask.i)
  Define *gp_s.AvkGraphicsPipeline
  Define key.i = format | (at << 12) | (depthFormat << 16) | (aspects << 28) | (samples << 32) | (mask << 36) | (d << 40) | (own << 48), k.i, s.i, n.i, rc.i, *g.AnvilVkGraphics, info.AnvilVkFormatInfo
  For k = 1 To #ANVIL_VK_CLEAR_PIPELINES : If avkClearKey[k] = key And avkGpOf(avkClearPipe[k]) : avkClearUsed[k] = avkPassJob : ProcedureReturn avkGpOf(avkClearPipe[k]) : EndIf : Next
  s = avkGpNew(d, @rc) : *gp_s = avkGpAt[s] : If s = 0 : ProcedureReturn 0 : EndIf
  *g = @*gp_s\g
  *g\fixed\topology = #VK_PRIMITIVE_TOPOLOGY_TRIANGLE_STRIP : *g\samples = samples : *g\sampleMask = -1 : *g\lineWidth = $3F800000 : *g\depthFormat = depthFormat
  If format
    *g\colors = at + 1 : *g\format[at] = format : *g\outputs = 1 << at : *g\blend[at]\colorWriteMask = mask
  Else
    If aspects & #VK_IMAGE_ASPECT_DEPTH_BIT : *g\fixed\depthTest = 1 : *g\fixed\depthWrite = 1 : *g\fixed\depthCompare = #VK_COMPARE_OP_ALWAYS : EndIf
    If aspects & #VK_IMAGE_ASPECT_STENCIL_BIT
      *g\fixed\stencilTest = 1
      For k = 0 To 7 : *g\fixed\ops[k] = #VK_STENCIL_OP_REPLACE : Next : *g\fixed\ops[3] = #VK_COMPARE_OP_ALWAYS : *g\fixed\ops[7] = #VK_COMPARE_OP_ALWAYS
    EndIf
  EndIf
  If own = 0 : avkBackendFormatInfo(format, @info) : own = 1 + Bool(info\flags & #ANVIL_VK_FORMAT_RAW) : EndIf
  rc = avkGpBuild(s, 0, 0, -1, own, at) : If rc <> #VK_SUCCESS : ProcedureReturn 0 : EndIf
  ; The one that was not asked for the longest gives way. A job has room for all of its own.
  n = 1 : For k = 2 To #ANVIL_VK_CLEAR_PIPELINES : If avkClearUsed[k] < avkClearUsed[n] : n = k : EndIf : Next
  k = avkGpOf(avkClearPipe[n]) : If k : avkGpDrop(k) : EndIf
  avkClearKey[n] = key : avkClearUsed[n] = avkPassJob : avkClearPipe[n] = avkGpName(s)
  ProcedureReturn s
EndProcedure

; ----------------------------------------------------------------------
;  CHECKS AND MEMORY
; ----------------------------------------------------------------------
Procedure.i avkStateBytes(g.i)
  Define *gp_g.AvkGraphicsPipeline = avkGpAt[g]
  Define k.i, bytes.i = 256 + 64, *p.AnvilVkComputeProgram
  For k = 0 To 2 : *p = @*gp_g\program[k] : bytes = bytes + ((*p\words * 4 + 31) & ~31) + *p\records * 32 + *p\threadBytes : Next
  ProcedureReturn bytes + 64 + (#ANVIL_VK_MAX_VERTEX_ATTRIBUTES + 1) * 16
EndProcedure
Procedure.i avkStateCheck(d.i, n.i)
  Define *gp_run.AvkGraphicsPipeline
  Define *s.AnvilVkDrawState = @avkSnap[n], g.i = avkGpOf(*s\bind\pipeline), run.i, k.i, rc.i, b.i
  Define *gp_g.AvkGraphicsPipeline = avkGpAt[g]
  If g = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "A recorded draw names a graphics pipeline that is no longer live.") : EndIf
  run = avkGpFor(g, *s) : *gp_run = avkGpAt[run] : If run = 0 : ProcedureReturn avkFaultCode : EndIf
  For k = 0 To 2
    rc = avkProgramCheck(d, @*gp_run\program[k], @*s\bind, @avkPipeSchema[(#ANVIL_VK_MAX_PIPELINES + g) * #ANVIL_VK_MAX_BOUND_SETS]) : If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  Next
  For k = 0 To #ANVIL_VK_MAX_VERTEX_ATTRIBUTES - 1
    If *gp_g\g\info[1]\attribute[k]
      b = avkBufSlot(*s\vertexBuffer[*gp_g\g\attribute[k]\binding])
      If b = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "A recorded draw names a vertex buffer that is gone.") : EndIf
      If avkBufBound[b] = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "A recorded draw names a vertex buffer without memory.") : EndIf
    EndIf
  Next
  ProcedureReturn #VK_SUCCESS
EndProcedure

; What a clear of an attachment needs: its pipeline, 0 when there is nothing to clear.
Procedure.i avkClearFor(d.i, p.i, *sub.AvkPassSub, aspects.i, at.i)
  Define *a.AvkPassAttachment
  If aspects & #VK_IMAGE_ASPECT_COLOR_BIT
    If at >= *sub\colors : ProcedureReturn 0 : EndIf
    If *sub\color[at] < 0 : ProcedureReturn 0 : EndIf
    *a = avkPassAttachmentAt(p, *sub\color[at]) : ProcedureReturn avkOwnPipeline(d, *a\format, at, 0, 0, *a\samples, 0, 15)
  EndIf
  If *sub\depth < 0 : ProcedureReturn 0 : EndIf
  *a = avkPassAttachmentAt(p, *sub\depth) : aspects = aspects & avkImageAspect(*a\format) : If aspects = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn avkOwnPipeline(d, 0, 0, *a\format, aspects, *a\samples, 0, 15)
EndProcedure
Procedure.i avkPassPartial(op.i, f.i)
  ProcedureReturn Bool(avkDraw[op]\x Or avkDraw[op]\y Or avkDraw[op]\w <> avkFrames[f]\width Or avkDraw[op]\h <> avkFrames[f]\height)
EndProcedure

Global avkPassParts.i                        ; of a subpass a barrier divides: 1 behind another part, 2 before another
Declare.i avkPassTargets(op.i, p.i, f.i, sub.i, *job.AnvilVkBackendPass)
Declare.i avkPassLater(d.i, op.i, p.i, *sub.AvkPassSub, *bytes)
Procedure.i avkPassCheck(d.i, op.i, *bytes)
  Define *gp_g.AvkGraphicsPipeline
  Define p.i = avkPassOf(avkDraw[op]\pass), f.i = avkFrameOf(avkDraw[op]\framebuffer), k.i, o.i, which.i, g.i, last.i, rc.i, now.i, most.i, iv.i, img.i, *sub.AvkPassSub, *a.AvkPassAttachment, job.AnvilVkBackendPass, clears.i, colors.i, aspects.i, each.i
  If p = 0 Or f = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "A recorded render pass names a render pass or framebuffer that is no longer live.") : EndIf
  For k = 0 To avkFrames[f]\views - 1
    iv = avkIvSlot(avkOpView(op, k)) : If iv : img = avkImgSlot(avkIvImage[iv]) : Else : img = 0 : EndIf
    If img = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "An attachment of a recorded render pass is gone.") : EndIf
    If avkImgBound[img] = 0 : ProcedureReturn avkFault(#ANVIL_VK_ERR_HANDLE, "An attachment of a recorded render pass has no memory.") : EndIf
  Next
  o = avkOpNext[op] : now = 512 : avkPassParts = 0
  Repeat
    *sub = avkPassSubAt(p, which)
    If now = 512 : If avkPassLater(d, op, p, *sub, @most) = 0 : ProcedureReturn avkFaultCode : EndIf : *sub = avkPassSubAt(p, which) : EndIf
    If now = 512
      ; The clears the pass will do with draws, and a copy of the clear values.
      now = now + avkPasses[p]\attachments * 16 + 16 : clears = avkPassTargets(op, p, f, which, @job) : colors = *sub\colors
      For k = 0 To colors
        aspects = Bool(clears & (1 << k)) * #VK_IMAGE_ASPECT_COLOR_BIT : If k = colors : aspects = (clears >> colors) << 1 : EndIf
        If aspects : g = avkClearFor(d, p, avkPassSubAt(p, which), aspects, k) : *gp_g = avkGpAt[g] : If g : now = now + avkStateBytes(g) : EndIf : EndIf
      Next
      *sub = avkPassSubAt(p, which)
    EndIf
    Select avkOpKind[o]
      Case #ANVIL_VK_OP_DRAW
        If avkDraw[o]\state <> last
          last = avkDraw[o]\state : rc = avkStateCheck(d, last) : If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
          g = avkGpFor(avkGpOf(avkSnap[last]\bind\pipeline), @avkSnap[last]) : *gp_g = avkGpAt[g] : now = now + avkStateBytes(g)
          each = 0 : If *gp_g\program[0]\everyDraw | *gp_g\program[1]\everyDraw : each = avkStateBytes(g) : EndIf
        EndIf
        now = now + each * avkDraw[o]\draws
      Case #ANVIL_VK_OP_CLEAR_RECT
        If (avkDraw[o]\count & #VK_IMAGE_ASPECT_COLOR_BIT) Or *sub\depth >= 0
          g = avkClearFor(d, p, *sub, avkDraw[o]\count, avkDraw[o]\first) : *gp_g = avkGpAt[g] : If g : now = now + avkStateBytes(g) : last = 0 : EndIf
        EndIf
      Case #ANVIL_VK_OP_NEXT, #ANVIL_VK_OP_PASS_END : If now > most : most = now : EndIf : now = 512 : last = 0 : which = which + 1 - avkDraw[o]\own
    EndSelect
    If avkOpKind[o] = #ANVIL_VK_OP_PASS_END : Break : EndIf
    o = avkOpNext[o]
  Until o = 0
  PokeI(*bytes, most)
  ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure avkGraphicsRefs(op.i, delta.i)
  Define *gp_n.AvkGraphicsPipeline
  Define k.i, n.i, iv.i, *s.AnvilVkDrawState
  Select avkOpKind[op]
    Case #ANVIL_VK_OP_PASS
      n = avkPassOf(avkDraw[op]\pass) : If n : avkPasses[n]\inFlight = avkPasses[n]\inFlight + delta : EndIf
      n = avkFrameOf(avkDraw[op]\framebuffer) : If n = 0 : ProcedureReturn : EndIf
      avkFrames[n]\inFlight = avkFrames[n]\inFlight + delta
      For k = 0 To avkFrames[n]\views - 1 : iv = avkIvSlot(avkOpView(op, k)) : If iv : avkIvInFlight[iv] = avkIvInFlight[iv] + delta : avkWorkImageRefs(avkIvImage[iv], delta) : EndIf : Next
    Case #ANVIL_VK_OP_DRAW
      *s = @avkSnap[avkDraw[op]\state] : n = avkGpOf(*s\bind\pipeline) : *gp_n = avkGpAt[n] : If n : *gp_n\inFlight = *gp_n\inFlight + delta : EndIf
      For k = 0 To #ANVIL_VK_MAX_BOUND_SETS - 1 : If *s\bind\sets[k] : avkBatchDescriptorRefs(*s\bind\sets[k], delta) : EndIf : Next
      For k = 0 To #ANVIL_VK_MAX_VERTEX_BINDINGS - 1 : avkBatchBufferRefs(*s\vertexBuffer[k], delta) : Next
      avkBatchBufferRefs(*s\indexBuffer, delta) : avkBatchBufferRefs(avkDraw[op]\buffer, delta)
  EndSelect
EndProcedure

; ----------------------------------------------------------------------
;  RUNNING
; ----------------------------------------------------------------------
Global avkPassSubNow.i                     ; the subpass of the running pass that comes next
Global avkPassLayerNow.i                   ; and the layer or view of it, each a job of its own
Global avkPassTop.i                        ; free memory of the job
Global avkPassZero.i                       ; zeros, and a place for lost writes behind them
Global avkPassStored.i                     ; the job changes memory from its shaders
Global avkReady.AnvilVkDrawMemory          ; what was made for the state in hand
Global avkPassOwn.i                        ; the bindings of a picture

Procedure.i avkTake(bytes.i, align.i)
  Define at.i = (avkPassTop + align - 1) & ~(align - 1)
  avkPassTop = at + bytes
  ProcedureReturn at
EndProcedure

; Uniform words, records and buffer addresses of a state, in the job's memory.
Global avkDrawFirst.i, avkDrawNumber.i       ; what gl_BaseVertex and gl_DrawID say of the draw being made ready
Procedure.i avkStateReady(d.i, gp.i, *s.AnvilVkDrawState)
  Define *gp_gp.AvkGraphicsPipeline = avkGpAt[gp]
  Define k.i, rc.i, push.i, *p.AnvilVkComputeProgram, *g.AnvilVkGraphics = @*gp_gp\g, b.i, Dim view.f[8], Dim flat.f[8], unit.f, *place, low.f, high.f, *port.AnvilVkFloats = @*s\viewport[0]
  push = avkTake(256, 16) : For k = 0 To #ANVIL_VK_PUSH_WORDS - 1 : PokeL(push + k * 4, *s\bind\push[k]) : Next : For k = #ANVIL_VK_PUSH_WORDS * 4 To 248 Step 8 : PokeQ(push + k, 0) : Next
  low = *port\v[4] : high = *port\v[5]
  view[0] = *port\v[2] * 128.0 : view[1] = *port\v[3] * 128.0 : view[2] = high - low : view[3] = low : view[4] = 0.0 : PokeL(@view[5], avkPassLayerNow) : PokeL(@flat[5], avkPassLayerNow) : PokeL(@view[6], avkDrawFirst) : PokeL(@view[7], avkDrawNumber)       ; gl_ViewIndex
  If *g\flatDepth
    ; The vertices keep the depth they have. The fragment shader gets the real range,
    ; and the bias with it: units of the depth buffer, and the slope's factor.
    view[2] = 1.0 : view[3] = 0.0 : flat[0] = view[0] : flat[1] = view[1] : flat[2] = high - low : flat[3] = low : flat[4] = 0.0
    If *s\fixed\biasOn
      *port = @*s\bias[0] : unit = 1.0 / 16777216.0 : If *g\depthFormat = #VK_FORMAT_D16_UNORM : unit = 1.0 / 65536.0 : EndIf
      flat[3] = low + *port\v[0] * unit : flat[4] = *port\v[2] * (high - low)
    EndIf
  EndIf
  For k = 0 To 2
    *place = @view[0] : If k = 2 And *g\flatDepth : *place = @flat[0] : EndIf
    *p = @*gp_gp\program[k]
    avkReady\uniforms[k] = avkTake(*p\words * 4, 16)
    rc = avkFillWords(d, *p, @*s\bind, avkPassOwn, @*s\bind\push[0], 0, *place, avkReady\uniforms[k], push, avkPassZero, 0, avkTake(*p\threadBytes, 16), avkTake(*p\records * 32, 32))
    If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
    If *g\info[k]\stores : avkPassStored = 1 : EndIf
  Next
  For k = 0 To #ANVIL_VK_MAX_VERTEX_BINDINGS - 1
    avkReady\vertexBase[k] = 0 : avkReady\vertexBytes[k] = 0
    If *s\vertexBuffer[k]
      b = avkBufSlot(*s\vertexBuffer[k])
      If b
        avkReady\vertexBase[k] = AnvilVkBufferAddress(*s\vertexBuffer[k]) + *s\vertexOffset[k] : avkReady\vertexBytes[k] = avkBufSize[b] - *s\vertexOffset[k]
        If *s\vertexSize[k] And *s\vertexSize[k] < avkReady\vertexBytes[k] : avkReady\vertexBytes[k] = *s\vertexSize[k] : EndIf
      EndIf
    EndIf
  Next
  For k = 0 To #ANVIL_VK_MAX_VERTEX_ATTRIBUTES - 1
    If *g\info[1]\attribute[k] : b = *g\attribute[k]\binding : avkRunSpan(avkReady\vertexBase[b], avkReady\vertexBytes[b]) : EndIf
  Next
  avkReady\record = avkTake(64 + (#ANVIL_VK_MAX_VERTEX_ATTRIBUTES + 1) * 16, 32)
  avkReady\made = 0
  ProcedureReturn avkBackendPassState(*g, *s, @avkReady)
EndProcedure

; WHAT WAS MADE READY FOR A SNAPSHOT STAYS READY FOR THE JOB. Its uniform words and its shader record lie in
; the job's memory until the job is over, and nothing in them depends on the draw - unless a program reads
; the draw's own numbers (everyDraw), and then it is made ready for each draw as before. A draw that comes
; back to a snapshot the job has seen names the same record again; only the state packets are written anew.
Global Dim avkSnapJob.i[#ANVIL_VK_MAX_DRAW_STATES + 1], Dim avkSnapGp.i[#ANVIL_VK_MAX_DRAW_STATES + 1], Dim avkSnapLayer.i[#ANVIL_VK_MAX_DRAW_STATES + 1]
Global Dim avkSnapWords.i[(#ANVIL_VK_MAX_DRAW_STATES + 1) * 5]             ; the three uniform streams, the record, its attributes
Global avkStatesMade.i, avkStatesKept.i                                    ; how often a state was made ready, and how often one was at hand
Procedure.i avkStateFor(d.i, g.i, n.i, *s.AnvilVkDrawState)
  Define *gp_g.AvkGraphicsPipeline = avkGpAt[g], rc.i, k.i
  If avkSnapJob[n] = avkPassJob And avkSnapGp[n] = g And avkSnapLayer[n] = avkPassLayerNow
    For k = 0 To 2 : avkReady\uniforms[k] = avkSnapWords[n * 5 + k] : Next
    avkReady\record = avkSnapWords[n * 5 + 3] : avkReady\made = avkSnapWords[n * 5 + 4]
    avkStatesKept = avkStatesKept + 1
    rc = avkBackendPassState(@*gp_g\g, *s, @avkReady)
    avkSnapWords[n * 5 + 4] = avkReady\made
    ProcedureReturn rc
  EndIf
  avkStatesMade = avkStatesMade + 1
  rc = avkStateReady(d, g, *s)
  If rc = #VK_SUCCESS
    avkSnapJob[n] = avkPassJob : avkSnapGp[n] = g : avkSnapLayer[n] = avkPassLayerNow
    For k = 0 To 2 : avkSnapWords[n * 5 + k] = avkReady\uniforms[k] : Next
    avkSnapWords[n * 5 + 3] = avkReady\record : avkSnapWords[n * 5 + 4] = avkReady\made
  EndIf
  ProcedureReturn rc
EndProcedure

Procedure.i avkPassDraw(d.i, op.i, *last)
  Define *gp_g.AvkGraphicsPipeline
  Define n.i = avkDraw[op]\state, *s.AnvilVkDrawState = @avkSnap[n], rc.i, at.i, b.i, g.i, draw.AnvilVkBackendVertices, args.i, many.i = 1, k.i, each.i, list.i
  g = avkGpFor(avkGpOf(*s\bind\pipeline), *s) : *gp_g = avkGpAt[g] : each = *gp_g\program[0]\everyDraw | *gp_g\program[1]\everyDraw
  If each = 0 And PeekI(*last) <> n : rc = avkStateFor(d, g, n, *s) : PokeI(*last, n) : If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf : EndIf
  draw\count = avkDraw[op]\count : draw\instances = avkDraw[op]\instances : draw\first = avkDraw[op]\first : draw\vertexOffset = avkDraw[op]\vertexOffset : draw\firstInstance = avkDraw[op]\firstInstance
  If avkDraw[op]\list : list = avkDrawListAt(avkDraw[op]\list, 0) : many = avkDraw[op]\draws : EndIf
  If avkDraw[op]\buffer
    ; What a command before this pass wrote, so it is read only now.
    avkTransferBufferResolve(avkDraw[op]\buffer, d, #VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT, avkDraw[op]\offset, 16 + 4 * avkDraw[op]\indexed, @args) : many = avkDraw[op]\draws
    If avkDraw[op]\counter
      avkTransferBufferResolve(avkDraw[op]\counter, d, #VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT, avkDraw[op]\counterAt, 4, @b) : k = PeekL(b) & $FFFFFFFF : If k < many : many = k : EndIf
    EndIf
  EndIf
  If avkDraw[op]\indexed
    b = avkBufSlot(*s\indexBuffer) : If b = 0 : ProcedureReturn #ANVIL_VK_ERR_HANDLE : EndIf
    draw\indexBase = AnvilVkBufferAddress(*s\indexBuffer) + *s\indexOffset : draw\indexBytes = avkBufSize[b] - *s\indexOffset : draw\indexType = *s\indexType
    avkRunSpan(draw\indexBase, draw\indexBytes)
  EndIf
  For k = 1 To many
    If list
      draw\count = PeekL(list) & $FFFFFFFF : draw\instances = PeekL(list + 4) & $FFFFFFFF : draw\first = PeekL(list + 8) & $FFFFFFFF : draw\vertexOffset = PeekL(list + 12) : draw\firstInstance = PeekL(list + 16) & $FFFFFFFF
      list = list + #ANVIL_VK_DRAW_WORDS
    EndIf
    If args
      draw\count = PeekL(args) & $FFFFFFFF : draw\instances = PeekL(args + 4) & $FFFFFFFF : draw\first = PeekL(args + 8) & $FFFFFFFF
      If avkDraw[op]\indexed : draw\vertexOffset = PeekL(args + 12) : draw\firstInstance = PeekL(args + 16) & $FFFFFFFF : Else : draw\firstInstance = PeekL(args + 12) & $FFFFFFFF : EndIf
      args = args + avkDraw[op]\stride
    EndIf
    If each And draw\count And draw\instances
      avkDrawFirst = draw\first : If avkDraw[op]\indexed : avkDrawFirst = draw\vertexOffset : EndIf : avkDrawNumber = (k - 1) * Bool(args)          ; separate draws all have number 0
      rc = avkStateReady(d, g, *s) : PokeI(*last, 0) : If rc <> #VK_SUCCESS : Break : EndIf
    EndIf
    If draw\count And draw\instances : rc = avkBackendPassVertices(@*gp_g\g, @draw) : If rc <> #VK_SUCCESS : Break : EndIf : EndIf
  Next
  ProcedureReturn rc
EndProcedure

; A rectangle of an attachment by a draw. *value is a VkClearValue.
Global avkClearState.AnvilVkDrawState
Procedure.i avkPassClear(d.i, p.i, f.i, *sub.AvkPassSub, aspects.i, at.i, x.i, y.i, w.i, h.i, *value)
  Define g.i = avkClearFor(d, p, *sub, aspects, at), k.i, rc.i, draw.AnvilVkBackendVertices, one.f = 1.0, size.f
  Define *gp_g.AvkGraphicsPipeline = avkGpAt[g]
  If g = 0 : ProcedureReturn #VK_SUCCESS : EndIf
  For k = 0 To SizeOf(AnvilVkDrawState) - 8 Step 8 : PokeI(@avkClearState + k, 0) : Next
  size = avkFrames[f]\width : avkClearState\viewport[2] = PeekL(@size) : size = avkFrames[f]\height : avkClearState\viewport[3] = PeekL(@size) : avkClearState\viewport[5] = PeekL(@one)
  avkClearState\scissor[0] = x : avkClearState\scissor[1] = y : avkClearState\scissor[2] = w : avkClearState\scissor[3] = h : avkClearState\lineWidth = PeekL(@one)
  If aspects & #VK_IMAGE_ASPECT_COLOR_BIT
    For k = 0 To 3 : avkClearState\bind\push[k] = PeekL(*value + k * 4) : Next : avkBackendClearColor(*gp_g\g\format[at], @avkClearState\bind\push[0])
  Else
    avkClearState\bind\push[4] = PeekL(*value)
    For k = 0 To 1 : avkClearState\stencil[k * 3] = 255 : avkClearState\stencil[k * 3 + 1] = 255 : avkClearState\stencil[k * 3 + 2] = PeekL(*value + 4) & 255 : Next
  EndIf
  avkFixedState(@avkClearState\fixed, @*gp_g\g\fixed, 0)
  rc = avkStateReady(d, g, @avkClearState) : If rc <> #VK_SUCCESS : ProcedureReturn rc : EndIf
  draw\count = 4 : draw\instances = 1
  ProcedureReturn avkBackendPassVertices(@*gp_g\g, @draw)
EndProcedure

; View k of the pass as a surface of the job, the layer in hand.
Procedure avkPassSurface(op.i, k.i, *s.AnvilVkBackendSurface)
  Define iv.i = avkIvSlot(avkOpView(op, k)), img.i = avkImgSlot(avkIvImage[iv]), at.AnvilVkSurface
  avkSurfaceOf(avkIvImage[iv], avkIvBaseMip[iv], @at)
  *s\base = at\base + (avkIvBaseLayer[iv] + avkPassLayerNow) * at\stride : *s\format = avkIvFormat[iv] : *s\layout = at\layout : *s\pitch = at\pitch : *s\height = at\height
  *s\shared = Bool(avkImgTiling[img] = #VK_IMAGE_TILING_LINEAR)
  *s\bytes = avkImgMipPlan[avkMipIndex(img, avkIvBaseMip[iv])]\bytes
EndProcedure

; Does the driver resolve a color format itself? The tile buffer has no average of
; 32-bit floats.
Procedure.i avkPassAverages(format.i)
  Define info.AnvilVkFormatInfo
  avkBackendFormatInfo(format, @info)
  ProcedureReturn Bool((info\flags & #ANVIL_VK_FORMAT_RAW) And (info\flags & (#ANVIL_VK_FORMAT_SINT | #ANVIL_VK_FORMAT_UINT)) = 0)
EndProcedure
Declare.i avkPassAverage(d.i, op.i, from.i, into.i, aspects.i, *bytes)
; The resolves of a subpass that are left; with *bytes only what memory they need.
Procedure.i avkPassLater(d.i, op.i, p.i, *sub.AvkPassSub, *bytes)
  Define k.i, *a.AvkPassAttachment, own.AvkPassSub, partial.i = avkPassPartial(op, avkFrameOf(avkDraw[op]\framebuffer))
  avkCopyRecordedData(@own, *sub, SizeOf(AvkPassSub))
  ; A tile is stored whole. Where the pass has only a part of it, a draw resolves.
  If partial And own\depth >= 0 And own\depthResolve >= 0 And own\resolved : If avkPassAverage(d, op, own\depth, own\depthResolve, own\resolved, *bytes) = 0 : ProcedureReturn 0 : EndIf : EndIf
  For k = 0 To own\colors - 1
    If own\color[k] < 0 Or own\resolve[k] < 0 : Continue : EndIf
    *a = avkPassAttachmentAt(p, own\color[k])
    If partial Or avkPassAverages(*a\format) : If avkPassAverage(d, op, own\color[k], own\resolve[k], 0, *bytes) = 0 : ProcedureReturn 0 : EndIf : EndIf
  Next
  ProcedureReturn 1
EndProcedure

; Fill the job for subpass sub. Which attachments need a clear by a draw first comes back.
Procedure.i avkPassTargets(op.i, p.i, f.i, which.i, *job.AnvilVkBackendPass)
  Define *sub.AvkPassSub = avkPassSubAt(p, which), *a.AvkPassAttachment, *s.AnvilVkBackendSurface, k.i, at.i, clears.i, partial.i = avkPassPartial(op, f), values.i, n.i, load.i, store.i, aspects.i, before.i, after.i, view.i = -1
  If *sub\views : view = avkPassLayerNow : EndIf
  For k = 0 To SizeOf(AnvilVkBackendPass) - 8 Step 8 : PokeI(*job + k, 0) : Next
  *job\width = avkFrames[f]\width : *job\height = avkFrames[f]\height : *job\samples = 1 : *job\colors = *sub\colors
  *job\x = avkDraw[op]\x : *job\y = avkDraw[op]\y : *job\w = avkDraw[op]\w : *job\h = avkDraw[op]\h
  If avkDraw[op]\clears : values = avkHostAddress(avkDraw[op]\clears) : EndIf
  For k = 0 To *sub\colors
    at = *sub\depth : *s = @*job\depth : If k < *sub\colors : at = *sub\color[k] : *s = @*job\color[k] : EndIf
    If at < 0 : Continue : EndIf
    *a = avkPassAttachmentAt(p, at) : avkPassSurface(op, at, *s) : *job\samples = *a\samples
    avkCopyRecordedData(@*s\clear[0], values + at * 16, 16)
    aspects = 1 : If k = *sub\colors : aspects = avkImageAspect(*a\format) >> 1 : EndIf        ; bit 0 color or depth, bit 1 stencil
    before = avkPassElsewhere(p, at, which, view, 0) | (avkPassParts & 1) : after = avkPassElsewhere(p, at, which, view, 1) | (avkPassParts & 2)
    For n = 0 To 1
      If (aspects & (1 << n)) = 0 : Continue : EndIf
      load = *a\load : store = *a\store : If n : load = *a\stencilLoad : store = *a\stencilStore : EndIf
      If before : *s\load = *s\load | (1 << n)
      ElseIf load = #VK_ATTACHMENT_LOAD_OP_LOAD : *s\load = *s\load | (1 << n)
      ElseIf load = #VK_ATTACHMENT_LOAD_OP_CLEAR
        *job\needed = 1 : If partial : *s\load = *s\load | (1 << n) : clears = clears | (1 << (k + n)) : EndIf
      ElseIf partial : *s\load = *s\load | (1 << n) : EndIf
      If after Or store = #VK_ATTACHMENT_STORE_OP_STORE Or partial : *s\store = *s\store | (1 << n) : EndIf
    Next
    ; One part of a depth and stencil texel loaded and the other cleared: the tile
    ; buffer cannot do both, so a draw does the clear.
    If aspects = 3 And *s\load And *s\load <> 3 And before = 0
      load = *a\load : If *s\load = 1 : load = *a\stencilLoad : EndIf
      If load = #VK_ATTACHMENT_LOAD_OP_CLEAR : clears = clears | ((3 - *s\load) << k) : *s\load = 3 : EndIf
    EndIf
    If k < *sub\colors
      If *sub\resolve[k] >= 0 And (avkPassParts & 2) = 0
        *job\needed = 1
        If partial Or avkPassAverages(*a\format) : *s\store = 1 : *job\wait = 1 : Else : avkPassSurface(op, *sub\resolve[k], @*job\resolve[k]) : EndIf
      EndIf
    EndIf
  Next
  ; Only sample 0 of depth and stencil can be handed on, which is all that is offered.
  If *sub\depth >= 0 And *sub\depthResolve >= 0 And *sub\resolved And (avkPassParts & 2) = 0
    *job\needed = 1
    If partial : *job\depth\store = *job\depth\store | *sub\resolved : *job\wait = 1
    Else : avkPassSurface(op, *sub\depthResolve, @*job\depthResolve) : *job\depthResolve\store = *sub\resolved : EndIf
  EndIf
  ProcedureReturn clears
EndProcedure

; Begin the flight's working memory: zeros, and everything else behind them.
Procedure avkPassMemory()
  Define k.i
  avkPassJob = avkPassJob + 1
  avkPassZero = avkInternalBase(avkFlightComputeScratch) : For k = 0 To 504 Step 8 : PokeQ(avkPassZero + k, 0) : Next : avkPassTop = avkPassZero + 512
EndProcedure

; On to the next layer, or to the next subpass, or to the start for another pass.
Procedure avkPassGoOn(layer.i, more.i)
  If layer = 0 : avkPassSubNow = avkPassSubNow + 1 : EndIf
  avkPassLayerNow = layer : If more = 0 : avkPassSubNow = 0 : EndIf
EndProcedure
; A subpass without any attachment has as many samples as the pipelines that draw in it, which agree.
Procedure.i avkPassBareSamples(*sub.AvkPassSub, o.i)
  Define k.i, *gp_g.AvkGraphicsPipeline
  If *sub\depth >= 0 : ProcedureReturn 0 : EndIf
  For k = 0 To *sub\colors - 1 : If *sub\color[k] >= 0 : ProcedureReturn 0 : EndIf : Next
  While avkOpKind[o] <> #ANVIL_VK_OP_NEXT And avkOpKind[o] <> #ANVIL_VK_OP_PASS_END
    If avkOpKind[o] = #ANVIL_VK_OP_DRAW : *gp_g = avkGpAt[avkGpOf(avkSnap[avkDraw[o]\state]\bind\pipeline)] : ProcedureReturn *gp_g\g\samples : EndIf
    o = avkOpNext[o]
  Wend
  ProcedureReturn 0
EndProcedure
Global avkEarlierPasses.i, avkEarlierUs.i   ; render passes that another of the same recording followed, and the microseconds until each was done
; One layer of a subpass as a job. *more says whether another follows.
Procedure.i avkFlightPass(d.i, op.i, *more)
  Define p.i = avkPassOf(avkDraw[op]\pass), f.i = avkFrameOf(avkDraw[op]\framebuffer), o.i = avkOpNext[op], k.i, rc.i, last.i, draws.i, clears.i, first.i, job.AnvilVkBackendPass, *sub.AvkPassSub, values.i, at.i, own.AvkPassSub, idle.i, place.i, coming.i, which.i, parts.i, open.i, whole.i = avkFlightQuery, counting.i, earlier.i
  While k < avkPassSubNow
    Select avkOpKind[o]
      Case #ANVIL_VK_OP_NEXT : k = k + 1 : parts = avkDraw[o]\own : which = which + 1 - parts
      Case #ANVIL_VK_OP_BEGIN_QUERY : open = o
      Case #ANVIL_VK_OP_END_QUERY : open = 0
    EndSelect
    o = avkOpNext[o]
  Wend
  ; A pipeline made on the way moves what the host store has: the pass works on copies.
  avkCopyRecordedData(@own, avkPassSubAt(p, which), SizeOf(AvkPassSub)) : *sub = @own
  ; Without views everything is drawn into the first layer; the others are only
  ; loaded, cleared, resolved and stored.
  If own\views : While (own\views & (1 << avkPassLayerNow)) = 0 : avkPassLayerNow = avkPassLayerNow + 1 : Wend
    For k = 0 To avkPassLayerNow - 1 : place = place + Bool(own\views & (1 << k)) : Next
  Else : idle = Bool(avkPassLayerNow) : EndIf
  first = o : While avkOpKind[o] <> #ANVIL_VK_OP_NEXT And avkOpKind[o] <> #ANVIL_VK_OP_PASS_END : draws = draws + 1 : If avkOpKind[o] = #ANVIL_VK_OP_DRAW : draws = draws + avkDraw[o]\draws / 4 : EndIf : If avkOpKind[o] = #ANVIL_VK_OP_BEGIN_QUERY : job\uncounted = 1 : EndIf : o = avkOpNext[o] : Wend
  If avkOpKind[o] = #ANVIL_VK_OP_NEXT : If avkDraw[o]\own : parts = parts | 2 : EndIf : EndIf
  avkPassParts = parts : k = job\uncounted : clears = avkPassTargets(op, p, f, which, @job) : job\uncounted = Bool(k Or open Or whole)
  k = avkPassBareSamples(*sub, first) : If k : job\samples = k : EndIf
  ; Another render pass comes later in this recording: this one is waited for here, also where a pass is otherwise left
  ; to the chip (avkV3dAsync). So when vkQueueSubmit returns only the last one is on its way, and the lists of all of
  ; them have been written from the recording, not at some later look at a fence.
  If avkOpKind[o] = #ANVIL_VK_OP_PASS_END
    k = avkOpNext[o] : While k And avkOpKind[k] <> #ANVIL_VK_OP_PASS : k = avkOpNext[k] : Wend
    If k : job\wait = 1 : avkEarlierPasses = avkEarlierPasses + 1 : earlier = avkBackendTicksUs() + 1 : EndIf
  EndIf
  k = avkPassLayerNow + 1 : If own\views : If own\views >> k = 0 : k = 0 : EndIf : ElseIf k >= avkFrames[f]\layers : k = 0 : EndIf : coming = k
  k = Bool(coming Or avkOpKind[o] = #ANVIL_VK_OP_NEXT) : PokeI(*more, k)
  If draws = 0 And job\needed = 0 : avkPassGoOn(coming, k) : ProcedureReturn #ANVIL_VK_JOB_DONE : EndIf
  If idle : job\uncounted = 0 : EndIf
  avkPassMemory() : If job\uncounted : job\uncounted = avkPassZero + 256 : EndIf
  avkRunRanges = 0 : avkPassStored = 0 : job\draws = draws + 8
  If avkDraw[op]\clears : values = avkTake(avkPasses[p]\attachments * 16, 16) : avkCopyRecordedData(values, avkHostAddress(avkDraw[op]\clears), avkPasses[p]\attachments * 16) : EndIf
  avkFlightBackendAttempted = 1
  rc = avkBackendPassOpen(@job)
  If clears And rc = #VK_SUCCESS
    For k = 0 To *sub\colors - 1
      If clears & (1 << k) : rc = avkPassClear(d, p, f, *sub, #VK_IMAGE_ASPECT_COLOR_BIT, k, job\x, job\y, job\w, job\h, values + *sub\color[k] * 16) : EndIf
      If rc <> #VK_SUCCESS : Break : EndIf
    Next
    k = clears >> *sub\colors : If k And rc = #VK_SUCCESS : rc = avkPassClear(d, p, f, *sub, k << 1, 0, job\x, job\y, job\w, job\h, values + *sub\depth * 16) : EndIf
  EndIf
  If open And idle = 0 And rc = #VK_SUCCESS : at = avkQuerySlot(avkQueryOp[open]\pool, d) : counting = avkQueryCounterAddress(at, avkQueryOp[open]\first + place) : avkBackendPassCounter(counting) : EndIf
  If whole And idle = 0 And rc = #VK_SUCCESS : at = avkQuerySlot(avkQueryOp[whole]\pool, d) : counting = avkQueryCounterAddress(at, avkQueryOp[whole]\first) : avkBackendPassCounter(counting) : EndIf
  o = first
  While rc = #VK_SUCCESS And avkOpKind[o] <> #ANVIL_VK_OP_NEXT And avkOpKind[o] <> #ANVIL_VK_OP_PASS_END
    Select avkOpKind[o]
      Case #ANVIL_VK_OP_DRAW : If idle = 0 : rc = avkPassDraw(d, o, @last) : EndIf
      Case #ANVIL_VK_OP_CLEAR_RECT                          ; a query does not count what a clear covers
        If avkDraw[o]\w > 0 And avkDraw[o]\h > 0 And (own\views Or (avkPassLayerNow >= avkDraw[o]\indexed And avkPassLayerNow < avkDraw[o]\indexed + avkDraw[o]\instances)) : If counting : avkBackendPassCounter(0) : EndIf : rc = avkPassClear(d, p, f, *sub, avkDraw[o]\count, avkDraw[o]\first, avkDraw[o]\x, avkDraw[o]\y, avkDraw[o]\w, avkDraw[o]\h, @avkDraw[o]\value[0]) : last = 0 : If counting : avkBackendPassCounter(counting) : EndIf : EndIf
      Case #ANVIL_VK_OP_BEGIN_QUERY
        If idle = 0 : rc = avkBeginCounter(o, d, place) : at = avkQuerySlot(avkQueryOp[o]\pool, d) : counting = avkQueryCounterAddress(at, avkQueryOp[o]\first + place) : avkBackendPassCounter(counting) : EndIf
      Case #ANVIL_VK_OP_END_QUERY : If idle = 0 : counting = 0 : avkBackendPassCounter(0) : avkQueryOp[o]\count = place + 1 : EndIf
      Case #ANVIL_VK_OP_TIMESTAMP : If idle = 0 : avkQueryOp[o]\count = place + 1 : EndIf
    EndSelect
    o = avkOpNext[o]
  Wend
  If rc = #VK_SUCCESS
    avkRunSpan(avkPassZero, avkPassTop - avkPassZero)
    rc = avkBackendPassClose(@avkRunRange[0], avkRunRanges, avkPassStored)
    If earlier : avkEarlierUs = avkEarlierUs + avkBackendTicksUs() + 1 - earlier : EndIf
    If rc = #ANVIL_VK_JOB_DONE And (parts & 2) = 0 : If avkPassLater(d, op, p, *sub, 0) = 0 : rc = -1 : EndIf : EndIf
    If rc = #ANVIL_VK_JOB_DONE Or rc = #ANVIL_VK_JOB_PENDING : avkPassGoOn(coming, PeekI(*more)) : ProcedureReturn rc : EndIf
    avkPassSubNow = 0 : avkPassLayerNow = 0
    ProcedureReturn -1
  EndIf
  avkBackendPassDrop() : avkPassSubNow = 0 : avkPassLayerNow = 0
  avkFault(#VK_ERROR_DEVICE_LOST, "A render pass could not be put together: a descriptor or buffer of one of its draws is gone, or the device memory is full.")
  ProcedureReturn -1
EndProcedure
