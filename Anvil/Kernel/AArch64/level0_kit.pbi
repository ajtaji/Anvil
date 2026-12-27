; SPDX-License-Identifier: MIT
; ======================================================================
;  level0_kit.pbi - THE UI KIT'S TWO SERVICES FOR A PROGRAM AT EXCEPTION LEVEL 0: graphics and input.
;
;  A program of the kit asks for its screen through SvcNeonGraphics (slot 38) and for touch, keys and mouse through
;  SvcNativeInput (39). QUERY answers with a procedure to call from then on; at level 0 that is a stub in the
;  service page, an svc with a number of its own, and this file is what it comes to.
;
;  WHERE THE WALL IS. The drawing core (RaspberryPi4/Board/draw_core.pi4) takes its requests from a ring, and the ring
;  stays the monitor's: a level-0 program cannot see it, neither its requests nor its two counts. Each request is one svc.
;  It is judged here, on the program's core, while the program stands still, and then goes the way it goes for every
;  other program: core 0 copies it, with what it points at, into the ring. So the drawing core reads nothing a
;  program can change behind its back, and what it is given has been looked at once and does not change after that.
;  A ring the program writes itself would save the svc and nothing else - the bytes have to be judged and copied
;  all the same, by a core the program does not wait for - and would make every word of it hostile. A frame of the
;  kit has one request a text and one a run of shapes; docs/design/rings_a64.md has what they cost.
;
;  WHAT IS JUDGED HERE
;    the request          one of the row's below, with a record of exactly its size
;    the record           read once, into the monitor's memory. What is judged is the copy
;    a text               copied too, 4095 bytes at most, and to its end inside the program's memory
;    shapes, lines, pixels  the whole range is the program's, for the count it names. They are read from there, by core 0 into
;                         the ring, or, when they are too large for it, by the drawing core while core 0 waits
;    a shape's numbers    none that is no number and none beyond 2^30: the corners of a cut shape are products of two or three
;    an answer            goes to memory the program may write. The one address an answer has is replaced
;  WHAT IS JUDGED BEHIND IT, by the service for every program alike (neon_vk_resident_service.pbi): that a font, target, picture or glass
;  is one this program has now; sizes, scales, rectangles and slots; the order of the requests; floats of every other
;  record, 1,000,000 at most. It answers with a number, and the program goes on.
;
;  WHAT ENDS THE PROGRAM is what no library writes: memory that is not its own, a request there is none of, a record of another size,
;  a count beyond the service's. The drawing core never hears of it. A request that is not for level 0 answers
;  #NEON_SERVICE_ERR_ABI, as on an Anvil that does not have it, and its feature is not in the answer to QUERY.
;
;  Include after level0_own.pbi, neon_service_api.pbi and input_service.pbi. The board supplies Level0BadRequest().
; ======================================================================
#L0_KIT_GRAPHICS = 4000                ; the numbers of the two svc
#L0_KIT_INPUT    = 4001
#L0_KIT_RECORD   = 256                 ; more than any record has
#L0_KIT_TEXT     = 4096
#L0_KIT_OPS      = 66                  ; #NEON_SERVICE_QUERY to #NEON_SERVICE_GLASS_INFO

; What a request has beside its record.
#L0K_ONLY   = 1                        ; nothing
#L0K_TEXT   = 2                        ; a text; its field in the record
#L0K_SHAPES = 3
#L0K_LINES  = 4
#L0K_PIXELS = 5
#L0K_BACK   = 16                       ; and the record comes back

; The features of the kit, and of drawing with the same calls. Not at level 0: sprites and their camera, particles, a target
; drawn as a sprite or through the CRT, fonts from a program's own bytes, the caret's places.
#L0_KIT_FLAGS = #NEON_SERVICE_VULKAN | #NEON_SERVICE_FONT_REFS | #NEON_SERVICE_MAPPING | #NEON_SERVICE_FONT_SPACING | #NEON_SERVICE_FONT_SNAP | #NEON_SERVICE_FONT_CONTROLS | #NEON_SERVICE_FONT_DERIVE | #NEON_SERVICE_TARGETS | #NEON_SERVICE_TARGET_CONTINUATION | #NEON_SERVICE_TARGET_LOAD | #NEON_SERVICE_SHAPES | #NEON_SERVICE_LATER | #NEON_SERVICE_TARGET_FLIP | #NEON_SERVICE_DRAWING | #NEON_SERVICE_GLASS | #NEON_SERVICE_PICTURES

Declare Level0BadRequest(slot.i, op.i, *words, got.i, most.i)      ; ends the program, and does not come back
Global Dim l0_kitKind.a[#L0_KIT_OPS]
Global Dim l0_kitBytes.w[#L0_KIT_OPS]
Global Dim l0_kitField.a[#L0_KIT_OPS]
Global Dim l0_kitRecord.i[#L0_KIT_RECORD / 8]
Global Dim l0_kitText.a[#L0_KIT_TEXT]
; What the judging came to, for the line behind the program's end: requests, ended frames, ticks of core 0.
; (l0_kitN, l0_kitFrames and l0_kitTicks of level0_own.pbi)
Global l0_kitReady.i, l0_kitCall.i     ; the first of the two stubs, as the program calls it

Procedure l0KitRow(op.i, kind.i, bytes.i, field.i)
  l0_kitKind[op] = kind : l0_kitBytes[op] = bytes : l0_kitField[op] = field
EndProcedure
Procedure l0KitRows()
  l0KitRow(#NEON_SERVICE_QUERY, #L0K_ONLY | #L0K_BACK, SizeOf(NeonServiceApi), 0)
  l0KitRow(#NEON_SERVICE_OPEN, #L0K_ONLY | #L0K_BACK, SizeOf(NeonServiceSurface), 0)
  l0KitRow(#NEON_SERVICE_CLOSE, #L0K_ONLY, 0, 0)
  l0KitRow(#NEON_SERVICE_BEGIN, #L0K_ONLY, SizeOf(NeonServiceColour), 0)
  l0KitRow(#NEON_SERVICE_END, #L0K_ONLY, 0, 0)
  l0KitRow(#NEON_SERVICE_ABORT, #L0K_ONLY, 0, 0)
  l0KitRow(#NEON_SERVICE_BOX, #L0K_ONLY, SizeOf(NeonServiceBoxRequest), 0)
  l0KitRow(#NEON_SERVICE_TEXT, #L0K_TEXT, SizeOf(NeonServiceTextRequest), 16)
  l0KitRow(#NEON_SERVICE_WIDTH, #L0K_TEXT, SizeOf(NeonServiceMeasureRequest), 8)
  l0KitRow(#NEON_SERVICE_HEIGHT, #L0K_TEXT, SizeOf(NeonServiceMeasureRequest), 8)
  l0KitRow(#NEON_SERVICE_POLYGON, #L0K_ONLY, SizeOf(NeonServicePolygonRequest), 0)
  l0KitRow(#NEON_SERVICE_PREPARE, #L0K_TEXT, SizeOf(NeonServiceMeasureRequest), 8)
  l0KitRow(#NEON_SERVICE_FONT_REGISTER, #L0K_ONLY, SizeOf(NeonServiceFontRequest), 0)
  l0KitRow(#NEON_SERVICE_ERROR, #L0K_ONLY, 0, 0)
  l0KitRow(#NEON_SERVICE_CANVAS, #L0K_ONLY, SizeOf(NeonServiceCanvasRequest), 0)
  l0KitRow(#NEON_SERVICE_SCISSOR_SET, #L0K_ONLY, SizeOf(NeonServiceScissorRequest), 0)
  l0KitRow(#NEON_SERVICE_SCISSOR_CLEAR, #L0K_ONLY, 0, 0)
  l0KitRow(#NEON_SERVICE_BOX_MAPPED, #L0K_ONLY, SizeOf(NeonServiceMappedBoxRequest), 0)
  l0KitRow(#NEON_SERVICE_POLYGON_MAPPED, #L0K_ONLY, SizeOf(NeonServiceMappedPolygonRequest), 0)
  l0KitRow(#NEON_SERVICE_TEXT_MAPPED, #L0K_TEXT, SizeOf(NeonServiceMappedTextRequest), 16)
  l0KitRow(#NEON_SERVICE_STATIC_LINES, #L0K_LINES, SizeOf(NeonServiceStaticLinesRequest), 0)
  l0KitRow(#NEON_SERVICE_FONT_ADVANCE, #L0K_ONLY, SizeOf(NeonServiceFontAdvanceRequest), 0)
  l0KitRow(#NEON_SERVICE_FONT_SNAP_SET, #L0K_ONLY, SizeOf(NeonServiceFontSnapRequest), 0)
  l0KitRow(#NEON_SERVICE_FONT_CONTROLS_SET, #L0K_ONLY, SizeOf(NeonServiceFontControlsRequest), 0)
  l0KitRow(#NEON_SERVICE_FONT_DERIVE_CREATE, #L0K_ONLY, SizeOf(NeonServiceFontDeriveRequest), 0)
  l0KitRow(#NEON_SERVICE_TARGET_CREATE, #L0K_ONLY, SizeOf(NeonServiceTargetCreateRequest), 0)
  l0KitRow(#NEON_SERVICE_TARGET_RESIZE, #L0K_ONLY, SizeOf(NeonServiceTargetResizeRequest), 0)
  l0KitRow(#NEON_SERVICE_TARGET_FREE, #L0K_ONLY, SizeOf(NeonServiceSpriteHandleRequest), 0)
  l0KitRow(#NEON_SERVICE_TARGET_BIND, #L0K_ONLY | #L0K_BACK, SizeOf(NeonServiceTargetBindRequest), 0)
  l0KitRow(#NEON_SERVICE_TARGET_UNBIND, #L0K_ONLY, SizeOf(NeonServiceSpriteHandleRequest), 0)
  l0KitRow(#NEON_SERVICE_TARGET_LIMITS, #L0K_ONLY | #L0K_BACK, SizeOf(NeonServiceTargetLimits), 0)
  l0KitRow(#NEON_SERVICE_TARGET_BEGIN_LOAD, #L0K_ONLY, 0, 0)
  l0KitRow(#NEON_SERVICE_SHAPES_DRAW, #L0K_SHAPES, SizeOf(NeonServiceShapesRequest), 0)
  l0KitRow(#NEON_SERVICE_LATER_SET, #L0K_ONLY, 8, 0)
  l0KitRow(#NEON_SERVICE_SHOW, #L0K_ONLY, 0, 0)
  l0KitRow(#NEON_SERVICE_TARGET_DRAW_FLIPPED, #L0K_ONLY, SizeOf(NeonServiceTargetFlipRequest), 0)
  l0KitRow(#NEON_SERVICE_DRAWING_INFO, #L0K_ONLY | #L0K_BACK, SizeOf(NeonServiceDrawingInfo), 0)
  l0KitRow(#NEON_SERVICE_FRAME_STEP, #L0K_ONLY, 0, 0)
  l0KitRow(#NEON_SERVICE_GLASS_BEGIN, #L0K_ONLY, SizeOf(NeonServiceGlassBeginRequest), 0)
  l0KitRow(#NEON_SERVICE_GLASS_END, #L0K_ONLY, 0, 0)
  l0KitRow(#NEON_SERVICE_GLASS_BLUR, #L0K_ONLY, SizeOf(NeonServiceGlassBlurRequest), 0)
  l0KitRow(#NEON_SERVICE_GLASS_DRAW, #L0K_ONLY, SizeOf(NeonServiceGlassDrawRequest), 0)
  l0KitRow(#NEON_SERVICE_PICTURE_LOAD, #L0K_PIXELS, SizeOf(NeonServicePictureLoadRequest), 0)
  l0KitRow(#NEON_SERVICE_PICTURE_FREE, #L0K_ONLY, SizeOf(NeonServiceSpriteHandleRequest), 0)
  l0KitRow(#NEON_SERVICE_PICTURE_DRAW, #L0K_ONLY, SizeOf(NeonServicePictureDrawRequest), 0)
  l0KitRow(#NEON_SERVICE_GLASS_INFO, #L0K_ONLY | #L0K_BACK, SizeOf(NeonServiceGlassInfo), 0)
  l0_kitReady = 1
EndProcedure

; Memory of the program's that a request names, all of it, or the program ends.
Procedure.i l0KitMemory(slot.i, p.i, bytes.i, writes.i)
  Define *at
  *at = Level0Where(p, bytes, writes)
  If *at = 0 : Level0BadPointer(slot, 2, p, bytes, writes) : EndIf
  ProcedureReturn *at
EndProcedure
; The record into l0_kitRecord. It stands on eight bytes, as the service asks; the caller has said so.
Procedure l0KitTake(slot.i, request.i, bytes.i, writes.i)
  Define i.i, *at
  *at = l0KitMemory(slot, request, bytes, writes)
  For i = 0 To bytes / 8 - 1 : l0_kitRecord[i] = PeekI(*at + i * 8) : Next
EndProcedure
Procedure l0KitGive(request.i, bytes.i)
  Define i.i, *at
  *at = Level0Where(request, bytes, 1) : If *at = 0 : ProcedureReturn : EndIf
  For i = 0 To bytes / 8 - 1 : PokeI(*at + i * 8, l0_kitRecord[i]) : Next
EndProcedure
; The text a record names, copied. 0: it is longer than the service takes.
Procedure.i l0KitTextOf(slot.i, p.i)
  Define *from, i.i, c.i, most.i
  *from = l0KitMemory(slot, p, 1, 0)
  most = #L0_KIT_TEXT : If l0_room < most : most = l0_room : EndIf
  While i < most
    c = PeekA(*from + i)
    l0_kitText[i] = c
    If c = 0 : ProcedureReturn 1 : EndIf
    i = i + 1
  Wend
  If most < #L0_KIT_TEXT : Level0BadPointer(slot, 2, p, most + 1, 0) : EndIf
  ProcedureReturn 0
EndProcedure
; Two numbers of a shape at a time: is each a number, and none beyond 2^30? The exponents say both.
Procedure.i l0KitNumbers(*at, bytes.i)
  Define v.i, *last
  *last = *at + bytes
  While *at < *last
    v = PeekI(*at)
    If (v & $7F800000) > $4E000000 Or ((v >> 32) & $7F800000) > $4E000000 : ProcedureReturn 0 : EndIf
    *at = *at + 8
  Wend
  ProcedureReturn 1
EndProcedure
; What a list of so many pieces of so many bytes points at. 1, or 0: the service refuses it by its own rules and reads nothing.
; The record's address, its first word, becomes the one the monitor finds it at - for a list in the service page or the page of
; answers that is another than the program's - and the block is the one thing this request may read besides its record.
Procedure.i l0KitList(slot.i, op.i, *words, count.i, most.i, bytes.i, data_.i, said.i)
  If count < 0 Or count > most : Level0BadRequest(slot, op, *words, count, most) : EndIf
  If count = 0 : ProcedureReturn 1 : EndIf
  If said < count * bytes : ProcedureReturn 0 : EndIf
  l0_kitRecord[0] = l0KitMemory(slot, data_, count * bytes, 0)
  gSvcBlockLo = l0_kitRecord[0] : gSvcBlockHi = gSvcBlockLo + count * bytes - 1
  ProcedureReturn 1
EndProcedure

Procedure.i l0KitGraphics(op.i, context.i, request.i, bytes.i)
  Define slot.i = #NEON_SERVICE_SLOT, kind.i, rc.i, w.i, h.i, record.i, back.i, t0.i = Ticks()
  If l0_kitReady = 0 : l0KitRows() : EndIf
  If op < 0 Or op >= #L0_KIT_OPS : Level0BadRequest(slot, op, "there is none of that number", op, #L0_KIT_OPS - 1) : EndIf
  kind = l0_kitKind[op] & 15 : back = l0_kitKind[op] & #L0K_BACK
  If kind = 0
    l0_refused = l0_refused + 1 : l0_refusedLast = slot
    gSvcDetail = "that drawing request is not for a program at exception level 0 in this monitor"
    ProcedureReturn #NEON_SERVICE_ERR_ABI
  EndIf
  If GraphicsServiceAvailable() = 0 : gSvcDetail = "this Anvil has no resident Neon graphics provider" : ProcedureReturn #SVC_ENOSYS : EndIf
  If bytes <> l0_kitBytes[op] : Level0BadRequest(slot, op, "its record has the wrong size", bytes, l0_kitBytes[op]) : EndIf
  If bytes > 0
    If request = 0 Or (request & 7) <> 0 : gSvcDetail = "no record, or one that does not stand on eight bytes" : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    l0KitTake(slot, request, bytes, back)
    record = @l0_kitRecord[0]
  Else
    record = request                   ; nothing reads it; one that is not 0 is refused
  EndIf
  SvcJudgedNone()
  rc = 1
  Select kind
    Case #L0K_TEXT
      If l0_kitRecord[l0_kitField[op] / 8] <> 0
        rc = l0KitTextOf(slot, l0_kitRecord[l0_kitField[op] / 8])
        l0_kitRecord[l0_kitField[op] / 8] = @l0_kitText[0]
        gSvcBlockLo = @l0_kitText[0] : gSvcBlockHi = gSvcBlockLo + #L0_KIT_TEXT - 1
      EndIf
    Case #L0K_SHAPES
      rc = l0KitList(slot, op, "shapes in one list", l0_kitRecord[2], #NEON_SERVICE_MAX_SHAPES, #NEON_SERVICE_SHAPE_BYTES, l0_kitRecord[0], l0_kitRecord[1])
      If rc <> 0 And l0_kitRecord[2] > 0 And (l0_kitRecord[0] & 7) = 0 : rc = l0KitNumbers(l0_kitRecord[0], l0_kitRecord[2] * #NEON_SERVICE_SHAPE_BYTES) : EndIf
    Case #L0K_LINES
      rc = l0KitList(slot, op, "points in one list of lines", l0_kitRecord[2], #NEON_SERVICE_MAX_STATIC_LINE_VERTICES, 8, l0_kitRecord[0], l0_kitRecord[1])
    Case #L0K_PIXELS
      w = l0_kitRecord[2] : h = l0_kitRecord[3]
      If w < 1 Or w > #NEON_SERVICE_MAX_PICTURE_DIM : Level0BadRequest(slot, op, "a picture so many pixels wide", w, #NEON_SERVICE_MAX_PICTURE_DIM) : EndIf
      If h < 1 Or h > #NEON_SERVICE_MAX_PICTURE_DIM : Level0BadRequest(slot, op, "a picture so many pixels high", h, #NEON_SERVICE_MAX_PICTURE_DIM) : EndIf
      rc = l0KitList(slot, op, "pixels", w * h, #NEON_SERVICE_MAX_PICTURE_DIM * #NEON_SERVICE_MAX_PICTURE_DIM, 4, l0_kitRecord[0], l0_kitRecord[1])
  EndSelect
  If rc = 0 : gSvcDetail = "a text of more than 4095 bytes, a list longer than the bytes it says it has, or a shape with a number that is none" : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
  l0_kitTicks = l0_kitTicks + Ticks() - t0 : l0_kitN = l0_kitN + 1
  If op = #NEON_SERVICE_END : l0_kitFrames = l0_kitFrames + 1 : EndIf
  SvcJudgedRecord(@l0_kitRecord[0], #L0_KIT_RECORD)
  rc = SvcNeonGraphics(op, context, record, bytes)
  SvcJudgedNone()
  If rc = #NEON_SERVICE_ERR_FILL
    If l0_kitFullNow = 0 : l0_kitFull = l0_kitFull + 1 : l0_kitFullNow = 1 : EndIf      ; one frame
    gSvcDetail = "this frame fills more than 64 times the screen with shapes. It is not shown: abort it and draw less"
  EndIf
  If op = #NEON_SERVICE_ABORT Or op = #NEON_SERVICE_CLOSE : l0_kitFullNow = 0 : EndIf
  If back <> 0 And rc >= 0
    If op = #NEON_SERVICE_QUERY
      l0_kitRecord[3] = l0_kitRecord[3] & #L0_KIT_FLAGS                  ; NeonServiceApi: flags, and dispatch
      l0_kitRecord[5] = l0_kitCall
    ElseIf op = #NEON_SERVICE_OPEN
      l0_kitRecord[3] = l0_kitRecord[3] & #L0_KIT_FLAGS                  ; NeonServiceSurface: flags
    EndIf
    l0KitGive(request, bytes)
  EndIf
  ProcedureReturn rc
EndProcedure

Procedure.i l0KitInput(op.i, context.i, request.i, bytes.i)
  Define slot.i = #NUI_SERVICE_SLOT, want.i, rc.i, record.i
  If op < #NUI_QUERY Or op > #NUI_CLOSE : Level0BadRequest(slot, op, "there is none of that number", op, #NUI_CLOSE) : EndIf
  Select op
    Case #NUI_QUERY : want = SizeOf(NativeInputApi)
    Case #NUI_OPEN  : want = SizeOf(NativeInputOpenRequest)
    Case #NUI_POLL  : want = SizeOf(NativeInputEvent)
  EndSelect
  If bytes <> want : Level0BadRequest(slot, op, "its record has the wrong size", bytes, want) : EndIf
  record = request
  If want > 0
    If request = 0 Or (request & 7) <> 0 : gSvcDetail = "no record, or one that does not stand on eight bytes" : ProcedureReturn #NUI_ERR_ARGS : EndIf
    l0KitTake(slot, request, want, 1)
    record = @l0_kitRecord[0]
  EndIf
  SvcJudgedNone()
  SvcJudgedRecord(@l0_kitRecord[0], #L0_KIT_RECORD)
  rc = SvcNativeInput(op, context, record, bytes)
  SvcJudgedNone()
  Level0Over()                         ; Ctrl+Alt+Del, or the console's `stop now`
  If want > 0 And rc >= 0
    If op = #NUI_QUERY : l0_kitRecord[3] = l0_kitCall + 8 : EndIf        ; NativeInputApi: dispatch
    l0KitGive(request, want)
  EndIf
  ProcedureReturn rc
EndProcedure
