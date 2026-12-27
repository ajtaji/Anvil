; SPDX-License-Identifier: MIT
; ======================================================================
;  A LIST OF CURVED SHAPES IN ONE DRAW
; ======================================================================
;  Rounded rectangles, borders, shadows, rings, arcs, thick lines: the drawing
;  under the Neon Arcade Display Engine's Flutter-style kit, OpenGL there and
;  Vulkan here (Shaders/neon_shapes.vert and .frag). The engine draws each
;  shape by itself and hands its numbers over as uniforms; here they are an
;  instance's, so a run of shapes of one kind is one draw.
;
;  A BIG SHAPE IS DRAWN IN PIECES. The program of a rounded fill, a border or a
;  shadow works out the distance to the shape's edge for every pixel, and on the
;  Raspberry Pi 4 that costs 5.7 to 6.3 ns a pixel where a plain color costs
;  1.1 (two full-screen shapes a frame, 2026-12-25). But only the rim needs
;  it: further in, a fill is its color and nothing else, a shadow is its
;  darkest, and a border is nothing at all. So such a shape is cut into its
;  four corners and four edges, drawn with its own program, and up to three
;  rectangles of plain inside, drawn with the box's - or, for a border, not
;  drawn. The picture is the same to the bit: the cuts lie where the shape's
;  own program gives exactly the plain color. A shadow's inside is left out
;  where the shape drawn right after it hides it for certain.
;
;  AND THE PIECES GO INTO AS FEW DRAWS AS THE ORDER OF PAINTING ALLOWS. A change
;  of program between two draws costs about 25 microseconds on the Raspberry
;  Pi 4, 14 of them in the driver and 11 in the graphics unit (400 draws a
;  frame, 2026-12-25) - more than most pieces cost to paint. Two pieces that do
;  not touch may be drawn in either order, so a piece joins the earliest draw
;  of its program that does not come before a piece it lies on. What lies on
;  what is asked of a grid of 32 pixels: pieces in one cell count as touching.
;
;  Included after the chrome's float adapters (neon_vk_port.pbi): the program
;  has EnableFloatingPoint. What a frame draws goes into one buffer in the
;  order it comes, and stays there until the frame is over.
; ----------------------------------------------------------------------
#NEON_VK_SHAPES = 1                    ; the resident service offers them
#NVS_MAX = 32768                       ; pieces a frame
#NVS_MOST = 20                         ; of one shape: eight for its rim, and three of plain inside, each around what is hidden
Global nvsLayout.i, nvsBuffer.i, nvsMemory.i, nvsMapped.i, nvsDevice.i, nvsPass.i
Global nvsOtherBuffer.i, nvsOtherMemory.i, nvsOtherMapped.i    ; the buffer of the frame before, while the graphics unit draws it (nvcSetsSwap)
Global nvsUsed.i, nvsFrame.i           ; shapes in the buffer, of the frame with this number

XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_shapes_spirv.pbi"
#NVS_BOX = 13                          ; the kind that is one color all over
#NVS_OPAQUE = #NVS_KINDS * 2           ; and that kind without blending: a color that hides what is under it
#NVS_PROGRAMS = #NVS_KINDS * 2 + 1
#NVS_WORTH = 1024.0                    ; pixels of plain inside from which a shape is cut
; What the frame before the last held, for vkstat: pieces and pixels for each program, the clipped ones behind the plain.
Global Dim nvsSeenCount.i[#NVS_PROGRAMS], Dim nvsSeenArea.i[#NVS_PROGRAMS], Dim nvsNowCount.i[#NVS_PROGRAMS], Dim nvsNowArea.i[#NVS_PROGRAMS]
Global nvsSeenDraws.i, nvsNowDraws.i, nvsSeenShapes.i, nvsNowShapes.i, nvsSeenHidden.i, nvsNowHidden.i
Global Dim nvsPipelines.i[#NVS_PROGRAMS]                       ; made when the first piece for a program comes
#NVS_STAGE = 4096                                              ; pieces that are put in order together
#NVS_DRAWS = 256                                               ; and the draws they may make
#NVS_CELL = 32                                                 ; pixels a cell of the grid that says what lies on what
#NVS_GRID = 64                                                 ; cells across and down, at most
Global Dim nvsStage.a[#NVS_STAGE * #NEON_SERVICE_SHAPE_BYTES]  ; the pieces as they come
Global Dim nvsPiece.a[#NVS_STAGE]                              ; the program each of them is drawn with
Global Dim nvsDrawOf.a[#NVS_STAGE]                             ; and the draw it joined
Global Dim nvsDrawWhat.a[#NVS_DRAWS], Dim nvsDrawCount.i[#NVS_DRAWS], Dim nvsDrawAt.i[#NVS_DRAWS], nvsDraws.i
Global Dim nvsCell.w[#NVS_GRID * #NVS_GRID], nvsCellsX.i, nvsCellsY.i   ; the last draw that painted in a cell, one more than its number
Global nvsOut.i                                                ; pieces staged for the list that is being drawn
; Runs of shapes refused for a number that is none (a NaN, an infinity): how many, and of the last of them
; which shape of the run and which of its 32 numbers (from 0, as they lie in the record).
Global nvsNoneRuns.i, nvsNoneShape.i, nvsNoneNumber.i, nvsNoneOf.i
Global nvsFull.i                                               ; the buffer of the frame is full
; The shape that is being cut: where its own coordinates lie on the canvas, the cuts across and down, pixels a canvas unit.
Global nvsX.f, nvsY.f, nvsKX.f, nvsKY.f, nvsL.f, nvsT.f, nvsPxX.f, nvsPxY.f
Global Dim nvsU.f[6], Dim nvsV.f[8]
Global nvsWideX.f = 1.0, nvsWideY.f = 1.0                      ; how many times the target is as wide and as high as what is drawn into it (neon_vk_glass.pbi)
Global Dim nvsPlace.f[8]                                       ; the canvas to the clip's -1 to 1, the panel's rotation in it: the vertex shader's push constants
Global Dim nvsCover.f[12], nvsCovers.i                         ; what the next shape hides for certain: rectangles on the canvas

Procedure NeonVkShapesSwap()
  Swap nvsBuffer, nvsOtherBuffer
  Swap nvsMemory, nvsOtherMemory
  Swap nvsMapped, nvsOtherMapped
EndProcedure
Procedure nvsBufferRelease()
  If nvsMapped : vkUnmapMemory(nvsDevice, nvsMemory) : EndIf
  If nvsBuffer : vkDestroyBuffer(nvsDevice, nvsBuffer, 0) : EndIf
  If nvsMemory : vkFreeMemory(nvsDevice, nvsMemory, 0) : EndIf
  nvsBuffer = 0 : nvsMemory = 0 : nvsMapped = 0
EndProcedure
Procedure NeonVkShapesRelease()
  Define k.i
  If nvsDevice <> 0 And nvsDevice = nvcDevice
    For k = 0 To #NVS_PROGRAMS - 1 : If nvsPipelines[k] : vkDestroyPipeline(nvsDevice, nvsPipelines[k], 0) : EndIf : Next
    If nvsLayout : vkDestroyPipelineLayout(nvsDevice, nvsLayout, 0) : EndIf
    nvsBufferRelease()
    NeonVkShapesSwap() : nvsBufferRelease()
  EndIf
  For k = 0 To #NVS_PROGRAMS - 1 : nvsPipelines[k] = 0 : Next
  nvsLayout = 0 : nvsBuffer = 0 : nvsMemory = 0 : nvsMapped = 0 : nvsDevice = 0 : nvsPass = 0 : nvsUsed = 0
  nvsOtherBuffer = 0 : nvsOtherMemory = 0 : nvsOtherMapped = 0
EndProcedure

; The kind of the shape at *at, as WHAT in the shader has them; the clipped ones follow.
Structure nvsFloat
  f.f
EndStructure
; A shape as the service takes it: 128 bytes (neon_service_api.pbi).
Structure nvsShape
  x.f : y.f : w.f : h.f                ; its quad on the canvas
  l.f : t.f : r.f : b.f                ; the shape's own coordinates at the quad's left, top, right and bottom
  rTR.f : rBR.f : rTL.f : rBL.f        ; the corners' radii
  colorA.f[4] : colorB.f[4] : extra.f[4]
  clip.f[4]
  hx.f : hy.f : clipRadius.f : kind.f  ; half its width and height, the clip's radius, the engine's number for its kind
EndStructure

; For vkstat: what the last whole frame of shapes held, a line a program.
Procedure NeonVkShapesReport()
  Define k.i, n.i, area.i
  For k = 0 To #NVS_PROGRAMS - 1
    n = n + nvsSeenCount[k] : area = area + nvsSeenArea[k]
  Next
  Print("Draw states since the last look: ") : PrintDec(avkStatesMade) : Print(" made ready, ") : PrintDec(avkStatesKept) : PrintN(" found ready")
  CompilerIf Defined(ANVIL_CORES, #PB_Constant)
  If UartOnConsoleCore() = 0             ; beside a program the counts are another core's: read, not begun anew
    avkStatesMade = 0 : avkStatesKept = 0
  EndIf
  CompilerElse
  avkStatesMade = 0 : avkStatesKept = 0
  CompilerEndIf
  If nvsNoneRuns > 0
    Print("Runs of shapes refused for a number that is none: ") : PrintDec(nvsNoneRuns) : Print("; in the last, shape ") : PrintDec(nvsNoneShape)
    Print(" of ") : PrintDec(nvsNoneOf) : Print(", its number ") : PrintDec(nvsNoneNumber) : PrintN(" of 0 to 31")
  EndIf
  Print("Shapes of the frame before the last: ") : PrintDec(nvsSeenShapes) : Print(" in ") : PrintDec(n) : Print(" pieces and ")
  PrintDec(nvsSeenDraws) : Print(" draws, ") : PrintDec(area / 1000) : Print(" thousand pixels; ")
  PrintDec(nvsSeenHidden / 1000) : PrintN(" thousand more were hidden and left out")
  For k = 0 To #NVS_PROGRAMS - 1
    If nvsSeenCount[k] > 0
      If k = #NVS_OPAQUE
        Print("  plain, hiding what is under it")
      Else
        Print("  kind ") : PrintDec(k % #NVS_KINDS)
        If k >= #NVS_KINDS : Print(" clipped") : EndIf
      EndIf
      Print(": ") : PrintDec(nvsSeenCount[k]) : Print(" pieces, ") : PrintDec(nvsSeenArea[k] / 1000) : PrintN(" thousand pixels")
    EndIf
  Next
EndProcedure

Procedure.i nvsWhat(*at)
  Define kind.i = PeekL(*at + 124) & $FFFFFFFF, what.i, thick.i = PeekL(*at + 80)
  Select kind                                                   ; the engine's numbers, as floats
    Case 0                                                      ; 0: a border when it has a thickness
      If thick > 0 : what = 1
      ElseIf PeekQ(*at + 48) <> PeekQ(*at + 64) Or PeekQ(*at + 56) <> PeekQ(*at + 72) : what = 2 : EndIf
    Case $3F800000 : what = 3                                   ; 1: shadow
    Case $40000000                                              ; 2: a disc, a ring or an arc
      what = 4 : If thick > 0 : what = 6 : If PeekL(*at + 88) >= $40C8F5C3 : what = 5 : EndIf : EndIf      ; from 6.28 on
    Case $40400000 : what = 7                                   ; 3: ripple
    Case $40800000 : what = 8                                   ; 4: line
    Case $40E00000 : what = 9                                   ; 7: color picker
    Case $41000000 : what = 10                                  ; 8: shimmer
    Case $41300000 : what = 11                                  ; 11: slice
    Case $41400000 : what = 12                                  ; 12: area
    Case $41500000 : what = 13                                  ; 13: box
  EndSelect
  If PeekL(*at + 120) >= 0 : what = what + #NVS_KINDS : EndIf      ; a radius of the clip, or less than nothing
  ProcedureReturn what
EndProcedure

; A pipeline whose instances are shapes, with the fragment shader at *code.
Procedure.i nvsPipelineOf(*code, bytes.i, layout.i, blend.i, *out)
  Define smci.VkShaderModuleCreateInfo, Dim stages.VkPipelineShaderStageCreateInfo[2], bind.VkVertexInputBindingDescription, Dim attrs.VkVertexInputAttributeDescription[8]
  Define vi.VkPipelineVertexInputStateCreateInfo, ia.VkPipelineInputAssemblyStateCreateInfo, vpstate.VkPipelineViewportStateCreateInfo, rs.VkPipelineRasterizationStateCreateInfo
  Define ms.VkPipelineMultisampleStateCreateInfo, cba.VkPipelineColorBlendAttachmentState, cb.VkPipelineColorBlendStateCreateInfo, dyn.VkPipelineDynamicStateCreateInfo, Dim dynStates.l[2]
  Define gp.VkGraphicsPipelineCreateInfo, vs.i, fs.i, rc.i, k.i
  smci\sType = #VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO
  smci\pCode = ?nvsVertex : smci\codeSize = #NVS_VERTEX_BYTES : rc = vkCreateShaderModule(nvcDevice, @smci, 0, @vs)
  If rc = #VK_SUCCESS : smci\pCode = *code : smci\codeSize = bytes : rc = vkCreateShaderModule(nvcDevice, @smci, 0, @fs) : EndIf
  If rc = #VK_SUCCESS
    For k = 0 To 1 : stages[k]\sType = #VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO : stages[k]\pName = "main" : Next
    stages[0]\stage = #VK_SHADER_STAGE_VERTEX_BIT : stages[0]\module = vs : stages[1]\stage = #VK_SHADER_STAGE_FRAGMENT_BIT : stages[1]\module = fs
    bind\stride = #NEON_SERVICE_SHAPE_BYTES : bind\inputRate = #VK_VERTEX_INPUT_RATE_INSTANCE
    For k = 0 To 7 : attrs[k]\location = k : attrs[k]\format = #VK_FORMAT_R32G32B32A32_SFLOAT : attrs[k]\offset = k * 16 : Next
    vi\sType = #VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO : vi\vertexBindingDescriptionCount = 1 : vi\pVertexBindingDescriptions = @bind : vi\vertexAttributeDescriptionCount = 8 : vi\pVertexAttributeDescriptions = @attrs[0]
    ia\sType = #VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO : ia\topology = #VK_PRIMITIVE_TOPOLOGY_TRIANGLE_STRIP
    vpstate\sType = #VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO : vpstate\viewportCount = 1 : vpstate\scissorCount = 1
    dynStates[0] = #VK_DYNAMIC_STATE_VIEWPORT : dynStates[1] = #VK_DYNAMIC_STATE_SCISSOR
    dyn\sType = #VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO : dyn\dynamicStateCount = 2 : dyn\pDynamicStates = @dynStates[0]
    rs\sType = #VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO : rs\polygonMode = #VK_POLYGON_MODE_FILL : rs\cullMode = #VK_CULL_MODE_NONE : rs\frontFace = #VK_FRONT_FACE_COUNTER_CLOCKWISE : rs\lineWidth = 1.0
    ms\sType = #VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO : ms\rasterizationSamples = #VK_SAMPLE_COUNT_1_BIT
    cba\blendEnable = #VK_TRUE : If blend = 0 : cba\blendEnable = #VK_FALSE : EndIf
    cba\srcColorBlendFactor = #VK_BLEND_FACTOR_SRC_ALPHA : cba\dstColorBlendFactor = #VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA : cba\colorBlendOp = #VK_BLEND_OP_ADD
    cba\srcAlphaBlendFactor = #VK_BLEND_FACTOR_ONE : cba\dstAlphaBlendFactor = #VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA : cba\alphaBlendOp = #VK_BLEND_OP_ADD
    cba\colorWriteMask = #VK_COLOR_COMPONENT_R_BIT | #VK_COLOR_COMPONENT_G_BIT | #VK_COLOR_COMPONENT_B_BIT | #VK_COLOR_COMPONENT_A_BIT
    cb\sType = #VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO : cb\attachmentCount = 1 : cb\pAttachments = @cba
    gp\sType = #VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO : gp\stageCount = 2 : gp\pStages = @stages[0] : gp\pVertexInputState = @vi : gp\pInputAssemblyState = @ia : gp\pViewportState = @vpstate
    gp\pRasterizationState = @rs : gp\pMultisampleState = @ms : gp\pColorBlendState = @cb : gp\pDynamicState = @dyn : gp\layout = layout : gp\renderPass = nvcRenderPass : gp\basePipelineIndex = -1
    rc = vkCreateGraphicsPipelines(nvcDevice, 0, 1, @gp, 0, *out)
  EndIf
  If vs : vkDestroyShaderModule(nvcDevice, vs, 0) : EndIf
  If fs : vkDestroyShaderModule(nvcDevice, fs, 0) : EndIf
  ProcedureReturn rc
EndProcedure
Procedure.i nvsMakePipeline(what.i)
  Define k.i = what
  If what = #NVS_OPAQUE : k = #NVS_BOX : EndIf
  ProcedureReturn nvsPipelineOf(?nvsFragments + PeekL(?nvsTable + k * 8), PeekL(?nvsTable + k * 8 + 4), nvsLayout, Bool(what <> #NVS_OPAQUE), @nvsPipelines[what])
EndProcedure

Procedure.i nvsBufferMake()
  Define rc.i
  rc = nvcBufferCreate(#NVS_MAX * #NEON_SERVICE_SHAPE_BYTES, #VK_BUFFER_USAGE_VERTEX_BUFFER_BIT, @nvsBuffer, @nvsMemory)
  If rc = 0 : rc = vkMapMemory(nvsDevice, nvsMemory, 0, #VK_WHOLE_SIZE, 0, @nvsMapped) : EndIf
  ProcedureReturn rc
EndProcedure
; The set in hand gets a buffer when the other set has one (TWO FRAMES IN HAND, neon_vk_chrome.pbi). The pipelines are
; the same for both.
Procedure.i NeonVkShapesSecond()
  Define rc.i
  If nvsOtherMapped = 0 Or nvsMapped <> 0 : ProcedureReturn 0 : EndIf
  rc = nvsBufferMake()
  If rc <> 0 : nvsBufferRelease() : EndIf
  ProcedureReturn rc
EndProcedure
; Made at the first list, for the device and the pass of that moment.
Procedure.i nvsReady()
  Define rc.i, pcr.VkPushConstantRange, plci.VkPipelineLayoutCreateInfo
  If nvsDevice = nvcDevice And nvsPass = nvcRenderPass And nvsLayout <> 0
    If nvsMapped <> 0 : ProcedureReturn 0 : EndIf
    rc = nvsBufferMake()
    If rc <> 0 : nvsBufferRelease() : EndIf
    ProcedureReturn rc
  EndIf
  nvcShapesGone = @NeonVkShapesRelease : nvcShapesSwap = @NeonVkShapesSwap : nvcShapesSecond = @NeonVkShapesSecond
  NeonVkShapesRelease() : nvsDevice = nvcDevice : nvsPass = nvcRenderPass
  rc = nvsBufferMake()
  If rc = 0
    pcr\stageFlags = #VK_SHADER_STAGE_VERTEX_BIT : pcr\size = 32
    plci\sType = #VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO : plci\pushConstantRangeCount = 1 : plci\pPushConstantRanges = @pcr
    rc = vkCreatePipelineLayout(nvsDevice, @plci, 0, @nvsLayout)
  EndIf
  If rc <> 0 : NeonVkShapesRelease() : EndIf
  ProcedureReturn rc
EndProcedure

Procedure.f nvsLess(a.f, b.f)
  If a < b : ProcedureReturn a : EndIf
  ProcedureReturn b
EndProcedure
Procedure.f nvsMore(a.f, b.f)
  If a > b : ProcedureReturn a : EndIf
  ProcedureReturn b
EndProcedure
Procedure.f nvsWithin(v.f, low.f, high.f)
  If v < low : ProcedureReturn low : EndIf
  If v > high : ProcedureReturn high : EndIf
  ProcedureReturn v
EndProcedure
Procedure nvsPut(*at, v.f)
  Define *p.nvsFloat = *at
  *p\f = v
EndProcedure

; How far inside its edge a fill is not yet its plain color: the shape's program softens the edge over
; max(fwidth(d), 0.5), and a distance changes by no more than a unit a unit, across and down.
Procedure.f nvsSoft(*rec.nvsShape)
  Define w.f = *rec\w, h.f = *rec\h, du.f, dv.f
  If w <= 0.0 Or h <= 0.0 Or nvsPxX <= 0.0 Or nvsPxY <= 0.0 : ProcedureReturn 1000000.0 : EndIf
  du = (*rec\r - *rec\l) / (w * nvsPxX) : If du < 0.0 : du = 0.0 - du : EndIf
  dv = (*rec\b - *rec\t) / (h * nvsPxY) : If dv < 0.0 : dv = 0.0 - dv : EndIf
  ProcedureReturn nvsMore(2.0 * nvsMore(du, dv), 0.5) + 0.25
EndProcedure

; Is it a number, and one that sums and products of a few of its like stay numbers? Not: none, endless, or beyond 2^30.
Procedure.i nvsSane(v.f)
  ProcedureReturn Bool((MathBitsOf(v) & $7F800000) <= $4E000000)
EndProcedure
; How many of the canvas's units one of the shape's own is, for a shape that can be cut: from a millionth to a million.
Procedure.i nvsSaneScale(v.f)
  If v < 0.0 : v = 0.0 - v : EndIf
  If nvsSane(v) = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn Bool(v >= 0.000001 And v <= 1000000.0)
EndProcedure

; The cuts of the shape at *rec, in its own coordinates: it is plain from `inner` inside its edge on, and
; nothing of it shows further than `outer` outside (less than nothing: as far as its quad goes).
; 0: it cannot be cut - its corners reach into each other, or its numbers are not a box's.
Procedure.i nvsCut(*rec.nvsShape, inner.f, outer.f)
  Define w.f, h.f, l.f, t.f, r.f, b.f, hx.f, hy.f, rTR.f, rBR.f, rTL.f, rBL.f, cL.f, cR.f, u0.f, u1.f, v0.f, v1.f
  nvsX = *rec\x : nvsY = *rec\y : w = *rec\w : h = *rec\h
  l = *rec\l : t = *rec\t : r = *rec\r : b = *rec\b
  If w <= 0.0 Or h <= 0.0 Or l = r Or t = b : ProcedureReturn 0 : EndIf
  nvsL = l : nvsT = t : nvsKX = w / (r - l) : nvsKY = h / (b - t)
  ; Every corner of a piece is a product with these two. A shape whose own coordinates are next to nothing across, or beyond
  ; all measure, would give corners that are no numbers: it is drawn whole, with the numbers it came with.
  If nvsSaneScale(nvsKX) = 0 Or nvsSaneScale(nvsKY) = 0 Or nvsSane(inner) = 0 Or nvsSane(outer) = 0 : ProcedureReturn 0 : EndIf
  If nvsSane(nvsX) = 0 Or nvsSane(nvsY) = 0 Or nvsSane(w) = 0 Or nvsSane(h) = 0 Or nvsSane(l) = 0 Or nvsSane(r) = 0 Or nvsSane(t) = 0 Or nvsSane(b) = 0 : ProcedureReturn 0 : EndIf
  hx = *rec\hx : hy = *rec\hy
  rTR = *rec\rTR : rBR = *rec\rBR : rTL = *rec\rTL : rBL = *rec\rBL
  If hx <= 0.0 Or hy <= 0.0 Or rTR < 0.0 Or rBR < 0.0 Or rTL < 0.0 Or rBL < 0.0 Or inner < 0.0 : ProcedureReturn 0 : EndIf
  cL = nvsMore(nvsMore(rTL, rBL), inner) : cR = nvsMore(nvsMore(rTR, rBR), inner)
  If hx - cR < cL - hx Or hy - inner < inner - hy : ProcedureReturn 0 : EndIf
  If hy - nvsMore(rBL, inner) < nvsMore(rTL, inner) - hy Or hy - nvsMore(rBR, inner) < nvsMore(rTR, inner) - hy : ProcedureReturn 0 : EndIf
  u0 = nvsLess(l, r) : u1 = nvsMore(l, r) : v0 = nvsLess(t, b) : v1 = nvsMore(t, b)
  If outer >= 0.0
    u0 = nvsMore(u0, 0.0 - hx - outer) : u1 = nvsLess(u1, hx + outer) : v0 = nvsMore(v0, 0.0 - hy - outer) : v1 = nvsLess(v1, hy + outer)
    If u1 <= u0 Or v1 <= v0 : ProcedureReturn 0 : EndIf
  EndIf
  nvsU[0] = u0 : nvsU[5] = u1
  nvsU[1] = nvsWithin(inner - hx, u0, u1) : nvsU[2] = nvsWithin(cL - hx, u0, u1)
  nvsU[3] = nvsWithin(hx - cR, u0, u1) : nvsU[4] = nvsWithin(hx - inner, u0, u1)
  nvsV[0] = v0 : nvsV[3] = v1
  nvsV[1] = nvsWithin(inner - hy, v0, v1) : nvsV[2] = nvsWithin(hy - inner, v0, v1)
  nvsV[4] = nvsWithin(nvsMore(rTL, inner) - hy, v0, v1) : nvsV[5] = nvsWithin(hy - nvsMore(rBL, inner), v0, v1)
  nvsV[6] = nvsWithin(nvsMore(rTR, inner) - hy, v0, v1) : nvsV[7] = nvsWithin(hy - nvsMore(rBR, inner), v0, v1)
  ProcedureReturn 1
EndProcedure

; A rectangle of the shape that is being cut, on the canvas: left, top, right, bottom at *out.
Procedure nvsOnCanvas(u0.f, v0.f, u1.f, v1.f, *out)
  Define xa.f = nvsX + (u0 - nvsL) * nvsKX, xb.f = nvsX + (u1 - nvsL) * nvsKX
  Define ya.f = nvsY + (v0 - nvsT) * nvsKY, yb.f = nvsY + (v1 - nvsT) * nvsKY
  nvsPut(*out, nvsLess(xa, xb)) : nvsPut(*out + 4, nvsLess(ya, yb)) : nvsPut(*out + 8, nvsMore(xa, xb)) : nvsPut(*out + 12, nvsMore(ya, yb))
EndProcedure

; A piece of the shape at *rec, from u0, v0 to u1, v1 of its own coordinates, written to *into.
Procedure nvsPieceAt(*rec.nvsShape, *into.nvsShape, u0.f, v0.f, u1.f, v1.f)
  Define k.i, xa.f, xb.f, ya.f, yb.f, w.f, h.f
  For k = 0 To 15 : PokeQ(*into + k * 8, PeekQ(*rec + k * 8)) : Next
  xa = nvsX + (u0 - nvsL) * nvsKX : xb = nvsX + (u1 - nvsL) * nvsKX
  ya = nvsY + (v0 - nvsT) * nvsKY : yb = nvsY + (v1 - nvsT) * nvsKY
  If xa <= xb
    w = xb - xa : *into\x = xa : *into\w = w : *into\l = u0 : *into\r = u1
  Else
    w = xa - xb : *into\x = xb : *into\w = w : *into\l = u1 : *into\r = u0
  EndIf
  If ya <= yb
    h = yb - ya : *into\y = ya : *into\h = h : *into\t = v0 : *into\b = v1
  Else
    h = ya - yb : *into\y = yb : *into\h = h : *into\t = v1 : *into\b = v0
  EndIf
EndProcedure
; The same onto the stage, for the program `what`. The caller has seen to the room.
Procedure nvsPieceOut(*rec.nvsShape, what.i, u0.f, v0.f, u1.f, v1.f)
  Define *into.nvsShape
  If u1 <= u0 Or v1 <= v0 Or nvsOut >= #NVS_STAGE : ProcedureReturn : EndIf
  *into = @nvsStage[nvsOut * #NEON_SERVICE_SHAPE_BYTES]
  nvsPieceAt(*rec, *into, u0, v0, u1, v1)
  nvsPiece[nvsOut] = what : nvsOut = nvsOut + 1
  nvsNowCount[what] = nvsNowCount[what] + 1 : nvsNowArea[what] = nvsNowArea[what] + Int(*into\w * *into\h * nvsPxX * nvsPxY)
EndProcedure

; The shape at *rec as it came, in one piece.
Procedure nvsWholeOut(*rec.nvsShape, what.i)
  Define *into, k.i
  If nvsOut >= #NVS_STAGE : ProcedureReturn : EndIf
  *into = @nvsStage[nvsOut * #NEON_SERVICE_SHAPE_BYTES]
  For k = 0 To 15 : PokeQ(*into + k * 8, PeekQ(*rec + k * 8)) : Next
  nvsPiece[nvsOut] = what : nvsOut = nvsOut + 1
  nvsNowCount[what] = nvsNowCount[what] + 1
  nvsNowArea[what] = nvsNowArea[what] + Int(*rec\w * *rec\h * nvsPxX * nvsPxY)
EndProcedure

; A plain rectangle of the inside. What the next shape hides for certain is cut out of it: the rest is up to
; four rectangles around the hidden one - above it, below it, and to its left and right.
Procedure nvsPlainOut(*rec.nvsShape, what.i, u0.f, v0.f, u1.f, v1.f)
  Define a0.f, a1.f, b0.f, b1.f, cu0.f, cu1.f, cv0.f, cv1.f
  If u1 <= u0 Or v1 <= v0 : ProcedureReturn : EndIf
  If nvsCovers > 0
    ; the hidden rectangle in this shape's own coordinates
    a0 = nvsL + (nvsCover[0] - nvsX) / nvsKX : a1 = nvsL + (nvsCover[2] - nvsX) / nvsKX
    b0 = nvsT + (nvsCover[1] - nvsY) / nvsKY : b1 = nvsT + (nvsCover[3] - nvsY) / nvsKY
    cu0 = nvsMore(nvsLess(a0, a1), u0) : cu1 = nvsLess(nvsMore(a0, a1), u1)
    cv0 = nvsMore(nvsLess(b0, b1), v0) : cv1 = nvsLess(nvsMore(b0, b1), v1)
    If cu1 > cu0 And cv1 > cv0
      nvsNowHidden = nvsNowHidden + Int((cu1 - cu0) * (cv1 - cv0) * nvsKX * nvsKY * nvsPxX * nvsPxY)
      nvsPieceOut(*rec, what, u0, v0, u1, cv0)                    ; above
      nvsPieceOut(*rec, what, u0, cv1, u1, v1)                    ; below
      nvsPieceOut(*rec, what, u0, cv0, cu0, cv1)                  ; left
      nvsPieceOut(*rec, what, cu1, cv0, u1, cv1)                  ; right
      ProcedureReturn
    EndIf
  EndIf
  nvsPieceOut(*rec, what, u0, v0, u1, v1)
EndProcedure

; What the shape at *rec hides for certain: a box of one color that lets nothing through, all of it, or
; the middle of the plain inside of such a fill. Left in nvsCover for the shadow that is drawn before it.
Procedure nvsCoverOf(*rec.nvsShape)
  Define what.i = nvsWhat(*rec)
  nvsCovers = 0
  If what >= #NVS_KINDS Or PeekL(*rec + 60) < $3F800000 : ProcedureReturn : EndIf      ; clipped, or it lets through
  If what = #NVS_BOX
    nvsCover[0] = *rec\x : nvsCover[1] = *rec\y
    nvsCover[2] = nvsCover[0] + *rec\w : nvsCover[3] = nvsCover[1] + *rec\h : nvsCovers = 1
  ElseIf what = 0
    If nvsCut(*rec, nvsSoft(*rec), -1.0)
      nvsOnCanvas(nvsU[2], nvsV[1], nvsU[3], nvsV[2], @nvsCover[0])        ; its middle column, top to bottom: the bulk of it
      nvsCovers = 1
    EndIf
  EndIf
EndProcedure

; A place in pixels as a whole number, whatever it was: far outside is far outside.
Procedure.i nvsPixel(v.f)
  ProcedureReturn Int(nvsWithin(v, -1000000.0, 1000000.0))
EndProcedure

; The staged pieces into draws, into the frame's buffer, and drawn. The state for them is bound already.
; A lot is as many pieces as #NVS_DRAWS draws take; what is left begins the next lot, behind it.
Procedure.i nvsFlush()
  Define k.i, j.i, from.i, what.i, x0.i, y0.i, x1.i, y1.i, cx.i, cy.i, *at.nvsShape, *into, q.i, rc.i, start.i, stop.i
  If nvsOut = 0 : ProcedureReturn 0 : EndIf
  If nvsUsed + nvsOut > #NVS_MAX : nvsFull = 1 : nvsOut = 0 : ProcedureReturn #NEON_VK_CHROME_ERR_CAPACITY : EndIf
  While start < nvsOut
    For k = 0 To #NVS_GRID * nvsCellsY - 1 : nvsCell[k] = 0 : Next
    nvsDraws = 0 : stop = nvsOut
    For k = start To nvsOut - 1
      *at = @nvsStage[k * #NEON_SERVICE_SHAPE_BYTES] : what = nvsPiece[k]
      ; the cells it paints in: its quad in pixels, a pixel wider all round for the soft edge of a neighbour
      x0 = nvsPixel(*at\x * nvsPxX) - 1 : y0 = nvsPixel(*at\y * nvsPxY) - 1
      x1 = nvsPixel((*at\x + *at\w) * nvsPxX) + 1 : y1 = nvsPixel((*at\y + *at\h) * nvsPxY) + 1
      If nvcFillMost
        q = #NVC_FILL_SHAPE : If what = #NVS_BOX Or what = #NVS_OPAQUE : q = 1 : EndIf
        nvcFill(x0, y0, x1, y1, q)
      EndIf
      If x0 < 0 : x0 = 0 : EndIf : If y0 < 0 : y0 = 0 : EndIf
      x0 = x0 / #NVS_CELL : y0 = y0 / #NVS_CELL : x1 = x1 / #NVS_CELL : y1 = y1 / #NVS_CELL
      If x1 >= nvsCellsX : x1 = nvsCellsX - 1 : EndIf : If y1 >= nvsCellsY : y1 = nvsCellsY - 1 : EndIf
      from = 0
      For cy = y0 To y1
        For cx = x0 To x1
          If nvsCell[cy * #NVS_GRID + cx] > from : from = nvsCell[cy * #NVS_GRID + cx] : EndIf
        Next
      Next
      ; the earliest draw of its program that is not before what it lies on (from: one more than that draw)
      j = from - 1 : If j < 0 : j = 0 : EndIf
      While j < nvsDraws And nvsDrawWhat[j] <> what : j = j + 1 : Wend
      If j >= nvsDraws
        If nvsDraws >= #NVS_DRAWS : stop = k : Break : EndIf    ; no room for another draw: the lot ends in front of this piece
        nvsDrawWhat[nvsDraws] = what : nvsDrawCount[nvsDraws] = 0 : j = nvsDraws : nvsDraws = nvsDraws + 1
      EndIf
      nvsDrawOf[k] = j : nvsDrawCount[j] = nvsDrawCount[j] + 1
      For cy = y0 To y1
        For cx = x0 To x1
          If nvsCell[cy * #NVS_GRID + cx] < j + 1 : nvsCell[cy * #NVS_GRID + cx] = j + 1 : EndIf
        Next
      Next
    Next
    ; where each draw's pieces begin in the buffer, and the pieces to their places, in the order they came
    q = nvsUsed
    For j = 0 To nvsDraws - 1 : nvsDrawAt[j] = q : q = q + nvsDrawCount[j] : Next
    For k = start To stop - 1
      j = nvsDrawOf[k] : *at = @nvsStage[k * #NEON_SERVICE_SHAPE_BYTES] : *into = nvsMapped + nvsDrawAt[j] * #NEON_SERVICE_SHAPE_BYTES
      For q = 0 To 15 : PokeQ(*into + q * 8, PeekQ(*at + q * 8)) : Next
      nvsDrawAt[j] = nvsDrawAt[j] + 1
    Next
    q = nvsUsed
    For j = 0 To nvsDraws - 1
      what = nvsDrawWhat[j]
      If nvsPipelines[what] = 0 : rc = nvsMakePipeline(what) : If rc <> 0 : nvsUsed = nvsUsed + stop - start : nvsOut = 0 : ProcedureReturn rc : EndIf : EndIf      ; the draws before it keep their pieces
      vkCmdBindPipeline(nvcCommand, #VK_PIPELINE_BIND_POINT_GRAPHICS, nvsPipelines[what])
      vkCmdDraw(nvcCommand, 4, nvsDrawCount[j], 0, q)
      nvcDrawCount = nvcDrawCount + 1 : nvsNowDraws = nvsNowDraws + 1 : q = q + nvsDrawCount[j]
    Next
    nvsUsed = nvsUsed + stop - start : start = stop
  Wend
  nvsOut = 0
  ProcedureReturn 0
EndProcedure

; The first of a frame's shapes finds the buffer empty.
Procedure nvsFrameNew()
  Define k.i
  If nvsFrame = nvcFrameNumber : ProcedureReturn : EndIf
  nvsFrame = nvcFrameNumber : nvsUsed = 0
  For k = 0 To #NVS_PROGRAMS - 1
    nvsSeenCount[k] = nvsNowCount[k] : nvsSeenArea[k] = nvsNowArea[k] : nvsNowCount[k] = 0 : nvsNowArea[k] = 0
  Next
  nvsSeenDraws = nvsNowDraws : nvsNowDraws = 0 : nvsSeenShapes = nvsNowShapes : nvsNowShapes = 0
  nvsSeenHidden = nvsNowHidden : nvsNowHidden = 0
EndProcedure

; What draws of shapes on a canvas canvasW by canvasH need, with the pipelines of `layout`; nvsStateBack behind them.
Procedure.i nvsStateFor(canvasW.f, canvasH.f, layout.i)
  Define rc.i, k.i, buffer.i, offset.q, sx.f, sy.f
  sx = 2.0 / (canvasW * nvsWideX) : sy = 2.0 / (canvasH * nvsWideY)      ; to -1 .. 1, then turned as the panel is
  nvsPxX = sx * nvcWidth * 0.5 : nvsPxY = sy * nvcHeight * 0.5
  nvsCellsX = (nvcWidth + #NVS_CELL - 1) / #NVS_CELL : nvsCellsY = (nvcHeight + #NVS_CELL - 1) / #NVS_CELL
  ; the chrome's state for the clip; its color and picture are not ours
  rc = nvcDrawState(0, 0, nvcPipelineLayout) : If rc <> 0 : ProcedureReturn rc : EndIf
  For k = 0 To 7 : nvsPlace[k] = 0.0 : Next
  Select nvcRotation
    Case 90  : nvsPlace[1] = 0.0 - sy : nvsPlace[2] = 1.0 : nvsPlace[4] = sx : nvsPlace[6] = -1.0
    Case 180 : nvsPlace[0] = 0.0 - sx : nvsPlace[2] = 1.0 : nvsPlace[5] = 0.0 - sy : nvsPlace[6] = 1.0
    Case 270 : nvsPlace[1] = sy : nvsPlace[2] = -1.0 : nvsPlace[4] = 0.0 - sx : nvsPlace[6] = 1.0
    Default  : nvsPlace[0] = sx : nvsPlace[2] = -1.0 : nvsPlace[5] = sy : nvsPlace[6] = -1.0
  EndSelect
  buffer = nvsBuffer : offset = 0
  vkCmdBindVertexBuffers(nvcCommand, 0, 1, @buffer, @offset)
  vkCmdPushConstants(nvcCommand, layout, #VK_SHADER_STAGE_VERTEX_BIT, 0, 32, @nvsPlace[0])
  ProcedureReturn 0
EndProcedure
Procedure nvsStateBack()
  Define buffer.i = nvcVertexBuffer, offset.q
  vkCmdBindVertexBuffers(nvcCommand, 0, 1, @buffer, @offset)
  vkCmdBindPipeline(nvcCommand, #VK_PIPELINE_BIND_POINT_GRAPHICS, nvcPipeline)
  nvcStateTintValid = 0 : nvcStateSetValid = 0                 ; the other layout ends both
EndProcedure

; count shapes at *data, on a canvas canvasW by canvasH that fills the frame.
Procedure.i NeonVkShapesDraw(*data, count.i, canvasW.f, canvasH.f)
  Define rc.i, k.i, first.i, what.i, base.i, flat.i, cut.i, *rec.nvsShape, two.q, bad.i, none.i, blur.f
  If nvcInFrame = 0 Or canvasW <= 0.0 Or canvasH <= 0.0 : ProcedureReturn #NEON_VK_CHROME_ERR_STATE : EndIf
  If count <= 0 : ProcedureReturn 0 : EndIf
  rc = nvsReady() : If rc <> 0 : ProcedureReturn rc : EndIf
  nvsFrameNew()
  If nvsUsed + count > #NVS_MAX : ProcedureReturn #NEON_VK_CHROME_ERR_CAPACITY : EndIf
  If nvcWidth < 1 Or nvcHeight < 1 Or nvcWidth > #NVS_GRID * #NVS_CELL Or nvcHeight > #NVS_GRID * #NVS_CELL : ProcedureReturn #NEON_VK_CHROME_ERR_STATE : EndIf
  For k = 0 To count * #NEON_SERVICE_SHAPE_BYTES / 8 - 1        ; two numbers at a time; one that is none is refused, not drawn
    two = PeekQ(*data + k * 8)
    If (two & $7F800000) = $7F800000 Or ((two >> 32) & $7F800000) = $7F800000
      If bad = 0 : none = k * 2 : If (two & $7F800000) <> $7F800000 : none = none + 1 : EndIf : EndIf
      bad = 1
    EndIf
  Next
  If bad
    nvsNoneRuns = nvsNoneRuns + 1 : nvsNoneShape = none / 32 : nvsNoneNumber = none % 32 : nvsNoneOf = count
    ProcedureReturn #NEON_VK_CHROME_ERR_ARGS
  EndIf
  rc = nvsStateFor(canvasW, canvasH, nvsLayout) : If rc <> 0 : ProcedureReturn rc : EndIf
  ; every shape is staged, the big ones in pieces, in the order of the list; a full stage is drawn and begun again
  nvsOut = 0 : nvsFull = 0 : nvsNowShapes = nvsNowShapes + count
  For k = 0 To count - 1
    *rec = *data + k * #NEON_SERVICE_SHAPE_BYTES
    what = nvsWhat(*rec) : base = what % #NVS_KINDS : flat = #NVS_BOX + what - base : cut = 0 : nvsCovers = 0
    If nvsOut + #NVS_MOST > #NVS_STAGE : rc = nvsFlush() : If rc <> 0 : Break : EndIf : EndIf
    If nvsUsed + nvsOut + #NVS_MOST + count - k <= #NVS_MAX
      Select base
        Case 0
          cut = nvsCut(*rec, nvsSoft(*rec), -1.0)
          If what < #NVS_KINDS And PeekL(*rec + 60) >= $3F800000 : flat = #NVS_OPAQUE : EndIf
        Case 1
          cut = nvsCut(*rec, *rec\extra[0] + nvsSoft(*rec), -1.0)
        Case 3
          ; darkest from 0.35 of the blur inside its edge on, nothing from 1.9 of it outside: the numbers of the shader
          blur = nvsMore(*rec\extra[0], 1.0)
          If k + 1 < count
            If PeekQ(*rec + 96) = PeekQ(*rec + 224) And PeekQ(*rec + 104) = PeekQ(*rec + 232) And PeekL(*rec + 120) = PeekL(*rec + 248)
              nvsCoverOf(*rec + #NEON_SERVICE_SHAPE_BYTES)
            EndIf
          EndIf
          cut = nvsCut(*rec, blur * 0.35 + 0.01, blur * 1.9 + 0.01)
      EndSelect
      If cut
        If (nvsU[3] - nvsU[2]) * (nvsV[2] - nvsV[1]) * nvsKX * nvsKY * nvsPxX * nvsPxY < #NVS_WORTH And (nvsU[2] - nvsU[3]) * (nvsV[2] - nvsV[1]) * nvsKX * nvsKY * nvsPxX * nvsPxY < #NVS_WORTH : cut = 0 : EndIf
      EndIf
    EndIf
    If cut = 0
      If nvsUsed + nvsOut >= #NVS_MAX : rc = #NEON_VK_CHROME_ERR_CAPACITY : Break : EndIf
      nvsWholeOut(*rec, what)
    Else
      If base <> 1                                              ; the plain inside; a border has none
        nvsPlainOut(*rec, flat, nvsU[2], nvsV[1], nvsU[3], nvsV[2])
        nvsPlainOut(*rec, flat, nvsU[1], nvsV[4], nvsU[2], nvsV[5])
        nvsPlainOut(*rec, flat, nvsU[3], nvsV[6], nvsU[4], nvsV[7])
      EndIf
      nvsPieceOut(*rec, what, nvsU[0], nvsV[0], nvsU[2], nvsV[4])      ; the corners
      nvsPieceOut(*rec, what, nvsU[0], nvsV[5], nvsU[2], nvsV[3])
      nvsPieceOut(*rec, what, nvsU[3], nvsV[0], nvsU[5], nvsV[6])
      nvsPieceOut(*rec, what, nvsU[3], nvsV[7], nvsU[5], nvsV[3])
      nvsPieceOut(*rec, what, nvsU[2], nvsV[0], nvsU[3], nvsV[1])      ; the edges: top, bottom, left, right
      nvsPieceOut(*rec, what, nvsU[2], nvsV[2], nvsU[3], nvsV[3])
      nvsPieceOut(*rec, what, nvsU[0], nvsV[4], nvsU[1], nvsV[5])
      nvsPieceOut(*rec, what, nvsU[4], nvsV[6], nvsU[5], nvsV[7])
    EndIf
  Next
  If rc = 0 : rc = nvsFlush() : EndIf
  nvsOut = 0
  nvsStateBack()                                                ; also when it failed: the frame goes on with the chrome's state
  ProcedureReturn rc
EndProcedure
