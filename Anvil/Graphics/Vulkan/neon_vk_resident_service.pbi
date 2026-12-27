; SPDX-License-Identifier: MIT
; Shared resident Neon service protocol, extracted from the Pi 4 console.
; Owns context/font epochs, request validation, target/sprite scopes and
; dispatch onto the existing public Neon Vulkan ports. No device registers.
; The composition supplies AvsSurfaceStart (0 success), Stop (1 success),
; Present (0 success), PresentError, RetireReady (1 safe) and Flags. Start publishes logical W/H;
; Present publishes optional copy timing components. Close retires all targets
; before the board retires/reset its Chrome owner, then releases font bytes.
XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_service_targets.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_service_caret.pbi"
XIncludeFile "Anvil/Graphics/Vulkan/neon_vk_resident_state.pbi"

; May this request read from `lo` to `hi`? The memory has to be the program's. Where the program's core has asked that
; itself, before it handed the request over, the answer came with it: the monitor's map is that core's to ask.
Procedure.i avsMay(lo.i, hi.i)
  If avsLent = 0
    CompilerIf Defined(ANVIL_LEVEL0, #PB_Constant)
    If gSvcJudged <> 0 : ProcedureReturn SvcJudgedMay(lo, hi) : EndIf
    CompilerEndIf
    ProcedureReturn InPayload(lo, hi)
  EndIf
  ProcedureReturn Bool(lo >= avsLentLo And hi <= avsLentHi And lo <= hi)
EndProcedure

Procedure.i avsRestoreFont()
  If avsPreviousFont<0
    If AnvilTrueTypeSlotDeselect()=0 : ProcedureReturn #NEON_SERVICE_ERR_PROVIDER : EndIf
    ProcedureReturn 0
  EndIf
  If AnvilTrueTypeSlotBytes(avsPreviousFont)<1 Or AnvilTrueTypeSlotGeneration(avsPreviousFont)<>avsPreviousFontGeneration
    ProcedureReturn #NEON_SERVICE_ERR_STALE
  EndIf
  If AnvilTrueTypeSlotSelect(avsPreviousFont)=0 : ProcedureReturn #NEON_SERVICE_ERR_PROVIDER : EndIf
  ProcedureReturn 0
EndProcedure

Procedure.i avsCloseNow()
  Define i.i
  Define rc.i
  avsReady = 0
  If avsContext = 0 : ProcedureReturn 0 : EndIf
  ; A frame that is still on its way is waited for and not shown: the display goes back to its owner.
  ; Finished, it stands ready to be shown, and a target that is closed below refuses while a frame of the
  ; window's stands so (a program that had used a mirror could not close the screen with its last frame on its
  ; way, 2026-12-26). It will not be shown, so it is taken off.
  CompilerIf Defined(AVS_OVERLAP, #PB_Constant)
  If avsAsked <> 0 : avsAllShown() : EndIf       ; the display has been asked to show it: until it has, its memory is in use
  NeonVkChromeFinishOther()                      ; and the frame before one that is still being recorded
  CompilerEndIf
  If avsPending <> 0
    avsPending = 0 : NeonVkChromeFinish()
    If NeonVkChromePresentPending() <> 0 : NeonVkChromePresentConsume() : EndIf
  EndIf
  ; Nor may one be on its way that was given up after two seconds (avsStep): it has as long again.
  If NeonVkChromeFramePending() <> 0
    NeonVkChromeFinish()
    If NeonVkChromePresentPending() <> 0 : NeonVkChromePresentConsume() : EndIf
  EndIf
  If NeonVkChromeFramePending() <> 0 Or NeonVkChromeOtherPending() <> 0
    avsError = #NEON_SERVICE_ERR_PROVIDER : ProcedureReturn avsError
  EndIf
  avsLater = 0
  CompilerIf Defined(NEON_VK_GLASS, #PB_Constant)
  ; A program that ended between the first request for a glass and the frame's Begin left a recording open that no
  ; target knows of, with the chrome's size lent to the glass. It is given up here, or the targets below would not close.
  If NeonVkChromePrelude()<>0 : NeonVkChromeAbort() : avsBatch=0 : EndIf
  CompilerEndIf
  ; Refuse before touching target allocations as well as Chrome resources.
  ; A foreign bus-master owner may still name any of their backing storage.
  If AvsSurfaceRetireReady()<>1
    avsError=#NEON_SERVICE_ERR_PROVIDER : ProcedureReturn avsError
  EndIf
  rc=NeonVkTargetsClose(avsContext)
  If rc<>0 : avsError=rc : ProcedureReturn rc : EndIf
  If AvsSurfaceStop() = 0
    avsError = AvsSurfacePresentError() : ProcedureReturn avsError
  EndIf
  ; GPU/device retirement precedes font-byte retirement. A failed restore or
  ; release retains the context and all not-yet-released generation tokens.
  rc=avsRestoreFont()
  If rc<>0 : avsError=rc : ProcedureReturn rc : EndIf
  For i=0 To #NEON_SERVICE_MAX_FONT_ASSETS-1
    If avsOwnedFont[i]<>0
      If AnvilFontReleaseMemory(i,avsOwnedFont[i])=0 : avsError=#NEON_SERVICE_ERR_STALE : ProcedureReturn avsError : EndIf
      avsOwnedFont[i]=0
    EndIf
  Next
  NeonVkPortSpriteFrameRetired()
  For i=0 To #NEON_SERVICE_MAX_SPRITES-1 : avsSpriteHandle[i]=0 : Next
  avsBatch=0
  avsParticleReady=0 : avsParticleCount=0
  For i=0 To #NEON_SERVICE_MAX_PICTURES-1 : avsPicture[i]=0 : Next      ; they have gone with the chrome
  avsContext = 0 : avsFrame = 0 : avsFontCount = 0 : avsError = 0
  ProcedureReturn 0
EndProcedure

; WHAT CANNOT BE CLOSED IS STOPPED. A frame that does not end, a device that is lost, a change of targets that failed half way with
; the memory full: none of them can be taken down in order, because each step asks for one before it that never comes. Where the
; board can stop its graphics unit for certain (#AVS_HALT, AvsSurfaceHalt), it does that first; then nothing reads or writes the
; memory any more, everything the program had is given back without asking, and the monitor's own renderer is built anew,
; as after every program. Without that the board had to start again. For every program, at any level.
Procedure.i avsClose()
  Define rc.i
  rc = avsCloseNow()
  CompilerIf Defined(AVS_HALT, #PB_Constant)
  If rc <> 0 And avsContext <> 0
    If AvsSurfaceHalt() <> 0
      avsPending = 0 : avsAsked = 0
      NeonVkTargetsForget()
      rc = avsCloseNow()
    EndIf
  EndIf
  CompilerEndIf
  If rc = 0 : NeonVkChromeFillLimit(0) : EndIf
  ProcedureReturn rc
EndProcedure

Procedure.i VulkanNeonServiceReset()
  ProcedureReturn avsClose()
EndProcedure

Procedure.i avsRecord(request.i, bytes.i, expected.i)
  If bytes <> expected : ProcedureReturn 0 : EndIf
  If expected = 0 : ProcedureReturn Bool(request = 0) : EndIf
  ProcedureReturn Bool(request <> 0 And (request & 7) = 0)
EndProcedure

; Reject NaN/infinity before conversion to coordinates or packed channels.
Procedure.i avsFloats(request.i,count.i)
  ProcedureReturn NeonServiceFloatsValid(request,count)
EndProcedure

Procedure.i avsFontIndex(font.i)
  Define index.i
  If font >= 0 And font <= 3 : ProcedureReturn 0 : EndIf
  If (font >> 16) <> avsContext : ProcedureReturn -1 : EndIf
  index = font & $FFFF
  If index < 1 Or index > avsFontCount : ProcedureReturn -1 : EndIf
  ProcedureReturn index
EndProcedure

Procedure.i avsFontBytesRequest(op.i,request.i,bytes.i)
  Define *load.NeonServiceFontLoadRequest,*unload.NeonServiceFontUnloadRequest
  Define slot.i,index.i,generation.i,rc.i
  If avsFrame<>0 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
  If op=#NEON_SERVICE_FONT_LOAD
    If avsRecord(request,bytes,SizeOf(NeonServiceFontLoadRequest))=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    *load=request
    If *load\data<1 Or *load\bytes<1 Or *load\bytes>#NEON_SERVICE_MAX_FONT_BYTES Or *load\role<0 Or *load\role>3 Or *load\pixels<1 Or *load\pixels>512
      ProcedureReturn #NEON_SERVICE_ERR_ARGS
    EndIf
    If *load\data+*load\bytes-1<*load\data : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    If avsMay(*load\data,*load\data+*load\bytes-1)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    If avsFontCount>=32 : ProcedureReturn #NEON_SERVICE_ERR_CAPACITY : EndIf
    slot=0
    While slot<#NEON_SERVICE_MAX_FONT_ASSETS
      If avsOwnedFont[slot]=0 And AnvilTrueTypeSlotBytes(slot)=0 : Break : EndIf
      slot=slot+1
    Wend
    If slot>=#NEON_SERVICE_MAX_FONT_ASSETS : ProcedureReturn #NEON_SERVICE_ERR_CAPACITY : EndIf
    generation=AnvilFontLoadMemory(slot,*load\data,*load\bytes)
    If generation<1 : ProcedureReturn #NEON_SERVICE_ERR_FORMAT : EndIf
    avsOwnedFont[slot]=generation
    rc=NeonVkPortFontBind(@avsFont[avsFontCount],slot,*load\role,*load\pixels)
    If rc<>0
      If AnvilFontReleaseMemory(slot,generation)<>0 : avsOwnedFont[slot]=0 : EndIf
      ProcedureReturn rc
    EndIf
    avsFontCount=avsFontCount+1
    ProcedureReturn (avsContext << 16) | avsFontCount
  EndIf
  If op=#NEON_SERVICE_FONT_UNLOAD
    If avsRecord(request,bytes,SizeOf(NeonServiceFontUnloadRequest))=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    *unload=request : index=avsFontIndex(*unload\font)
    If index<1 : ProcedureReturn #NEON_SERVICE_ERR_STALE : EndIf
    slot=avsFont[index-1]\slot : generation=avsFont[index-1]\generation
    If slot<0 Or slot>=#NEON_SERVICE_MAX_FONT_ASSETS : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
    If avsOwnedFont[slot]=0 Or avsOwnedFont[slot]<>generation : ProcedureReturn #NEON_SERVICE_ERR_STALE : EndIf
    If AnvilTrueTypeSlotSelected()=slot
      rc=avsRestoreFont() : If rc<>0 : ProcedureReturn rc : EndIf
    EndIf
    If AnvilFontReleaseMemory(slot,generation)=0 : ProcedureReturn #NEON_SERVICE_ERR_STALE : EndIf
    avsOwnedFont[slot]=0 : ProcedureReturn 0
  EndIf
  ProcedureReturn #NEON_SERVICE_ERR_ARGS
EndProcedure

Procedure.i avsMeasure(font.i, text.i, height.i)
  Define index.i, measured.i
  Define width.f
  index = avsFontIndex(font)
  If index < 0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
  If height <> 0
    If index = 0
      measured = NeonVkChromeMeasureLineHeight(font)
    Else
      measured = NeonVkPortFontLineHeight(@avsFont[index - 1])
    EndIf
    If measured < 0 : ProcedureReturn measured : EndIf
    ProcedureReturn measured * 65536
  EndIf
  If text = 0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
  If index = 0
    width = NeonVkPortTextWidth(font, text, 1)
  Else
    width = NeonVkPortFontTextWidth(@avsFont[index - 1], text, 1)
  EndIf
  If width < 0.0 Or width > 1000000.0 : ProcedureReturn #NEON_SERVICE_ERR_PROVIDER : EndIf
  ProcedureReturn MathFToInt(width * 65536.0)
EndProcedure

Procedure.i avsSpriteIndex(handle.i)
  Define i.i
  If handle<1 : ProcedureReturn -1 : EndIf
  For i=0 To #NEON_SERVICE_MAX_SPRITES-1
    If avsSpriteHandle[i]=handle : ProcedureReturn i : EndIf
  Next
  ProcedureReturn -1
EndProcedure

Procedure.i avsSpriteRequest(op.i,request.i,bytes.i)
  Define *limits.NeonServiceSpriteLimits,*upload.NeonServiceSpriteUploadRequest
  Define *handle.NeonServiceSpriteHandleRequest,*draw.NeonServiceSpriteDrawRequest
  Define *camera.NeonServiceCameraRequest,*batch.NeonServiceSpriteBatchRequest
  Define candidate.NeonVkPortSpriteRef,index.i,rc.i,needed.i
  Select op
    Case #NEON_SERVICE_SPRITE_LIMITS
      If avsRecord(request,bytes,SizeOf(NeonServiceSpriteLimits))=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      *limits=request : *limits\slots=#NEON_SERVICE_MAX_SPRITES
      *limits\maxDimension=#NEON_SERVICE_MAX_SPRITE_DIM : *limits\maxUploadBytes=#NEON_SERVICE_MAX_SPRITE_BYTES
      *limits\maxBatch=#NEON_SERVICE_MAX_SPRITE_BATCH
      ProcedureReturn 0
    Case #NEON_SERVICE_SPRITE_UPLOAD
      If avsFrame<>0 Or avsBatch<>0 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
      If avsRecord(request,bytes,SizeOf(NeonServiceSpriteUploadRequest))=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      *upload=request
      If *upload\slot<1 Or *upload\slot>#NEON_SERVICE_MAX_SPRITES Or *upload\pixels<1 Or *upload\width<1 Or *upload\height<1 Or *upload\width>#NEON_SERVICE_MAX_SPRITE_DIM Or *upload\height>#NEON_SERVICE_MAX_SPRITE_DIM Or (*upload\bgra<>0 And *upload\bgra<>1)
        ProcedureReturn #NEON_SERVICE_ERR_ARGS
      EndIf
      If NeonVkTargetsOwnsSprite(*upload\slot)<>0 : ProcedureReturn #NEON_SERVICE_ERR_BUSY : EndIf
      needed=*upload\width * *upload\height * 4
      If *upload\sourceBytes<needed Or *upload\pixels+needed-1<*upload\pixels : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      If avsMay(*upload\pixels,*upload\pixels+needed-1)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      If avsSpriteClock=$7FFFFFFFFFFFFFFF : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
      rc=NeonVkPortSpriteUpload(@candidate,*upload\slot,*upload\pixels,*upload\width,*upload\height,*upload\bgra)
      If rc<>0 : ProcedureReturn rc : EndIf
      index=*upload\slot-1
      avsSprite[index]\id=candidate\id : avsSprite[index]\width=candidate\width
      avsSprite[index]\height=candidate\height : avsSprite[index]\generation=candidate\generation
      avsSpriteClock=avsSpriteClock+1 : avsSpriteHandle[index]=avsSpriteClock
      ProcedureReturn avsSpriteClock
    Case #NEON_SERVICE_SPRITE_CLEAR
      If avsFrame<>0 Or avsBatch<>0 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
      If avsRecord(request,bytes,SizeOf(NeonServiceSpriteHandleRequest))=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      *handle=request : index=avsSpriteIndex(*handle\handle)
      If index<0 : ProcedureReturn #NEON_SERVICE_ERR_STALE : EndIf
      rc=NeonVkPortSpriteClear(@avsSprite[index])
      If rc=0 : avsSpriteHandle[index]=0 : EndIf
      ProcedureReturn rc
    Case #NEON_SERVICE_SPRITE_DRAW
      If avsFrame<>1 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
      If avsRecord(request,bytes,SizeOf(NeonServiceSpriteDrawRequest))=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      *draw=request
      If avsFloats(request+8,8)=0 Or avsFloats(request+48,4)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      If (*draw\scaled<>0 And *draw\scaled<>1) Or (*draw\ignoreCamera<>0 And *draw\ignoreCamera<>1) : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      index=avsSpriteIndex(*draw\handle)
      If index<0 : ProcedureReturn #NEON_SERVICE_ERR_STALE : EndIf
      ProcedureReturn NeonVkPortSprite(@avsSprite[index],*draw\x,*draw\y,*draw\angle,*draw\scale,*draw\r,*draw\g,*draw\b,*draw\a,*draw\scaled,*draw\srcX,*draw\srcY,*draw\srcW,*draw\srcH,*draw\ignoreCamera)
    Case #NEON_SERVICE_CAMERA
      If avsFrame=2 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
      If avsRecord(request,bytes,SizeOf(NeonServiceCameraRequest))=0 Or avsFloats(request,3)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      *camera=request
      If *camera\reserved<>0 Or *camera\zoom<=0.0 Or *camera\zoom>16.0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      ProcedureReturn NeonVkPortCamera(*camera\x,*camera\y,*camera\zoom)
    Case #NEON_SERVICE_SPRITE_BATCH_BEGIN
      If avsFrame<>1 Or avsBatch<>0 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
      If avsRecord(request,bytes,SizeOf(NeonServiceSpriteHandleRequest))=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      *handle=request : index=avsSpriteIndex(*handle\handle)
      If index<0 : ProcedureReturn #NEON_SERVICE_ERR_STALE : EndIf
      rc=NeonVkPortSpriteBatchBegin(@avsSprite[index])
      If rc=0 : avsBatch=1 : EndIf
      ProcedureReturn rc
    Case #NEON_SERVICE_SPRITE_BATCH_ADD
      If avsFrame<>1 Or avsBatch<>1 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
      If avsRecord(request,bytes,SizeOf(NeonServiceSpriteBatchRequest))=0 Or avsFloats(request,9)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      *batch=request
      If *batch\reserved<>0 Or (*batch\ignoreCamera<>0 And *batch\ignoreCamera<>1) : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      ProcedureReturn NeonVkPortSpriteBatchAdd(*batch\x,*batch\y,*batch\w,*batch\h,*batch\angle,*batch\r,*batch\g,*batch\b,*batch\a,*batch\ignoreCamera)
    Case #NEON_SERVICE_SPRITE_BATCH_END
      If avsFrame<>1 Or avsBatch<>1 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
      If avsRecord(request,bytes,0)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      rc=NeonVkPortSpriteBatchEnd()
      If rc=0 : avsBatch=0 : Else : avsFrame=2 : EndIf
      ProcedureReturn rc
  EndSelect
  ProcedureReturn #NEON_SERVICE_ERR_ARGS
EndProcedure

; Optional mapped drawing reuses the resident port and its single GPU owner.
Procedure.i avsMappingRequest(op.i,request.i,bytes.i)
  Define *canvas.NeonServiceCanvasRequest,*clip.NeonServiceScissorRequest
  Define *box.NeonServiceMappedBoxRequest,*poly.NeonServiceMappedPolygonRequest
  Define *text.NeonServiceMappedTextRequest,*lines.NeonServiceStaticLinesRequest
  Define index.i,rc.i,count.i,needed.i
  If op=#NEON_SERVICE_CANVAS
    If avsFrame<>0 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
    If avsRecord(request,bytes,16)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    *canvas=request
    If *canvas\width<1 Or *canvas\height<1 Or *canvas\width>8192 Or *canvas\height>8192 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    rc=NeonVkTargetsBoundWidth() : count=NeonVkTargetsBoundHeight()
    If rc=0 : rc=avsLogicalW : count=avsLogicalH : EndIf
    rc=NeonVkPortCanvas(*canvas\width,*canvas\height,rc,count)
    If rc=0 : avsParticleReady=0 : EndIf
    ProcedureReturn rc
  EndIf
  If avsFrame<>1 Or avsBatch<>0 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
  Select op
    Case #NEON_SERVICE_SCISSOR_SET
      If avsRecord(request,bytes,16)=0 Or avsFloats(request,4)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      *clip=request
      rc=NeonVkPortScissorSet(*clip\x,*clip\y,*clip\w,*clip\h)
      If rc=0 : rc=NeonVkChromeError() : EndIf
    Case #NEON_SERVICE_SCISSOR_CLEAR
      If avsRecord(request,bytes,0)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      rc=NeonVkPortScissorClear()
      If rc=0 : rc=NeonVkChromeError() : EndIf
    Case #NEON_SERVICE_BOX_MAPPED
      If avsRecord(request,bytes,48)=0 Or avsFloats(request,8)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      *box=request
      If (*box\scaled<>0 And *box\scaled<>1) Or (*box\ignoreCamera<>0 And *box\ignoreCamera<>1) : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      rc=NeonVkPortBox(*box\x,*box\y,*box\w,*box\h,*box\r,*box\g,*box\b,*box\a,*box\scaled,*box\ignoreCamera)
    Case #NEON_SERVICE_POLYGON_MAPPED
      If avsRecord(request,bytes,64)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      If avsFloats(request,4)=0 Or avsFloats(request+24,4)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      *poly=request
      If (*poly\scaled<>0 And *poly\scaled<>1) Or (*poly\ignoreCamera<>0 And *poly\ignoreCamera<>1) Or (*poly\solid<>0 And *poly\solid<>1) : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      rc=NeonVkPortPolygon(*poly\x,*poly\y,*poly\rx,*poly\ry,*poly\sides,*poly\r,*poly\g,*poly\b,*poly\a,*poly\solid,*poly\scaled,*poly\ignoreCamera)
    Case #NEON_SERVICE_TEXT_MAPPED
      If avsRecord(request,bytes,56)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      If avsFloats(request+8,2)=0 Or avsFloats(request+24,4)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      *text=request : index=avsFontIndex(*text\font)
      If index<0 Or *text\text=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      If (*text\scaled<>0 And *text\scaled<>1) Or (*text\ignoreCamera<>0 And *text\ignoreCamera<>1) : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      If index=0
        rc=NeonVkPortText(*text\font,*text\x,*text\y,*text\text,*text\r,*text\g,*text\b,*text\a,*text\scaled,*text\ignoreCamera)
      Else
        rc=NeonVkPortFontText(@avsFont[index-1],*text\x,*text\y,*text\text,*text\r,*text\g,*text\b,*text\a,*text\scaled,*text\ignoreCamera)
      EndIf
    Case #NEON_SERVICE_STATIC_LINES
      If avsRecord(request,bytes,48)=0 Or avsFloats(request+24,4)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      *lines=request
      If *lines\vertexCount<0 Or *lines\vertexCount>#NEON_SERVICE_MAX_STATIC_LINE_VERTICES Or *lines\limitVertices<0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      needed=*lines\vertexCount*8
      If *lines\sourceBytes<needed : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      If needed>0
        If *lines\data<1 Or (*lines\data & 3)<>0 Or *lines\data+needed-1<*lines\data : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
        If avsMay(*lines\data,*lines\data+needed-1)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
        If NeonServiceFloatListValid(*lines\data,*lines\vertexCount*2)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      EndIf
      rc=NeonVkPortStaticLines(*lines\data,*lines\vertexCount,*lines\r,*lines\g,*lines\b,*lines\a,*lines\limitVertices)
    Default
      ProcedureReturn #NEON_SERVICE_ERR_ARGS
  EndSelect
  ProcedureReturn rc
EndProcedure

CompilerIf Defined(NEON_VK_SHAPES, #PB_Constant)
Procedure.i avsShapesRequest(request.i,bytes.i)
  Protected *shapes.NeonServiceShapesRequest,needed.i
  If avsFrame<>1 Or avsBatch<>0 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
  If avsRecord(request,bytes,SizeOf(NeonServiceShapesRequest))=0 Or avsFloats(request+24,2)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
  *shapes=request : needed=*shapes\count*#NEON_SERVICE_SHAPE_BYTES
  If *shapes\count<0 Or *shapes\count>#NEON_SERVICE_MAX_SHAPES Or *shapes\sourceBytes<needed Or *shapes\canvasW<1.0 Or *shapes\canvasH<1.0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
  If needed=0 : ProcedureReturn 0 : EndIf
  If *shapes\data<1 Or (*shapes\data & 7)<>0 Or *shapes\data+needed-1<*shapes\data : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
  If avsMay(*shapes\data,*shapes\data+needed-1)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
  ProcedureReturn NeonVkShapesDraw(*shapes\data,*shapes\count,*shapes\canvasW,*shapes\canvasH)
EndProcedure
CompilerEndIf

CompilerIf Defined(NEON_VK_GLASS, #PB_Constant)
; GLASS AND PICTURES (neon_vk_glass.pbi). avsFrame is 1 while what is behind a glass is drawn, as in a frame, and 3
; between that and the frame's Begin: the recording is open, and nothing that wants it closed is answered.
Procedure.i avsPictureIndex(handle.i)
  Define i.i
  If handle<1 : ProcedureReturn -1 : EndIf
  For i=0 To #NEON_SERVICE_MAX_PICTURES-1 : If avsPicture[i]=handle : ProcedureReturn i : EndIf : Next
  ProcedureReturn -1
EndProcedure
Procedure.i avsGlassRequest(op.i,request.i,bytes.i)
  Define *begin.NeonServiceGlassBeginRequest,*blur.NeonServiceGlassBlurRequest,*draw.NeonServiceGlassDrawRequest
  Define *load.NeonServicePictureLoadRequest,*handle.NeonServiceSpriteHandleRequest,*picture.NeonServicePictureDrawRequest
  Define rc.i,i.i,needed.i
  Select op
    Case #NEON_SERVICE_GLASS_BEGIN
      If avsFrame<>0 And avsFrame<>3 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
      If avsRecord(request,bytes,SizeOf(NeonServiceGlassBeginRequest))=0 Or avsFloats(request+24,3)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      *begin=request
      If *begin\scale<>1 And *begin\scale<>2 And *begin\scale<>4 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      If *begin\width<*begin\scale Or *begin\height<*begin\scale Or *begin\width>#NEON_SERVICE_TARGET_DIMENSION Or *begin\height>#NEON_SERVICE_TARGET_DIMENSION : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      If *begin\width % *begin\scale Or *begin\height % *begin\scale : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      If avsFrame=0
        rc=1
        CompilerIf Defined(AVS_OVERLAP, #PB_Constant)
        If avsPending<>0 And avsAsked=0 And NeonVkTargetsBound()=0      ; as for #NEON_SERVICE_BEGIN: the chip still draws the frame before
          rc=NeonVkChromeOpenOver()
          If rc<>0 : rc=avsChipFree() : If rc<>0 : ProcedureReturn rc : EndIf : rc=1 : EndIf
        EndIf
        CompilerEndIf
        If rc<>0 : rc=NeonVkChromeOpen() : If rc<>0 : ProcedureReturn rc : EndIf : EndIf
      EndIf
      rc=NeonVkGlassBegin(*begin\width,*begin\height,*begin\scale,*begin\r,*begin\g,*begin\b)
      If rc=0 : avsFrame=1 : Else : avsFrame=2 : EndIf
      ProcedureReturn rc
    Case #NEON_SERVICE_GLASS_END
      If avsFrame<>1 Or NeonVkGlassCapturing()=0 Or avsBatch<>0 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
      If avsRecord(request,bytes,0)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      rc=NeonVkGlassEnd()
      If rc=0 : avsFrame=3 : Else : avsFrame=2 : EndIf
      ProcedureReturn rc
    Case #NEON_SERVICE_GLASS_BLUR
      If avsFrame<>3 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
      If avsRecord(request,bytes,SizeOf(NeonServiceGlassBlurRequest))=0 Or avsFloats(request+48,1)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      *blur=request
      If *blur\slot<0 Or *blur\slot>=#NEON_SERVICE_MAX_GLASS Or *blur\x<0 Or *blur\y<0 Or *blur\w<1 Or *blur\h<1 Or (*blur\work<>1 And *blur\work<>2 And *blur\work<>4) Or *blur\sigma<=0.0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      If *blur\x>#NEON_SERVICE_TARGET_DIMENSION Or *blur\y>#NEON_SERVICE_TARGET_DIMENSION Or *blur\w>#NEON_SERVICE_TARGET_DIMENSION Or *blur\h>#NEON_SERVICE_TARGET_DIMENSION : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      ProcedureReturn NeonVkGlassBlur(*blur\slot,*blur\x,*blur\y,*blur\w,*blur\h,*blur\work,*blur\sigma)
    Case #NEON_SERVICE_GLASS_DRAW
      If avsFrame<>1 Or avsBatch<>0 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
      If avsRecord(request,bytes,SizeOf(NeonServiceGlassDrawRequest))=0 Or avsFloats(request+8,38)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      *draw=request
      If *draw\slot<0 Or *draw\slot>=#NEON_SERVICE_MAX_GLASS Or *draw\canvasW<1.0 Or *draw\canvasH<1.0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      ProcedureReturn NeonVkGlassDraw(@*draw\shape[0],*draw\slot,*draw\x,*draw\y,*draw\w,*draw\h,*draw\canvasW,*draw\canvasH)
    Case #NEON_SERVICE_PICTURE_LOAD
      If avsFrame<>0 Or NeonVkTargetsBound()<>0 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
      If avsRecord(request,bytes,SizeOf(NeonServicePictureLoadRequest))=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      *load=request
      If *load\pixels<1 Or *load\width<1 Or *load\height<1 Or *load\width>#NEON_SERVICE_MAX_PICTURE_DIM Or *load\height>#NEON_SERVICE_MAX_PICTURE_DIM Or (*load\bgra<>0 And *load\bgra<>1) : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      needed=*load\width * *load\height * 4
      If *load\sourceBytes<needed Or *load\pixels+needed-1<*load\pixels : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      If avsMay(*load\pixels,*load\pixels+needed-1)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      While i<#NEON_SERVICE_MAX_PICTURES And avsPicture[i]<>0 : i=i+1 : Wend
      If i=#NEON_SERVICE_MAX_PICTURES Or avsPictureClock>=$7FFFFFFF : ProcedureReturn #NEON_SERVICE_ERR_CAPACITY : EndIf
      rc=NeonVkPictureLoad(i,*load\pixels,*load\width,*load\height,*load\bgra)
      If rc>0 : rc=#NEON_SERVICE_ERR_PROVIDER : EndIf
      If rc<>0 : ProcedureReturn rc : EndIf
      avsPictureClock=avsPictureClock+1 : avsPicture[i]=avsPictureClock
      ProcedureReturn avsPictureClock
    Case #NEON_SERVICE_PICTURE_FREE
      If avsFrame<>0 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
      If avsRecord(request,bytes,SizeOf(NeonServiceSpriteHandleRequest))=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      *handle=request : i=avsPictureIndex(*handle\handle) : If i<0 : ProcedureReturn #NEON_SERVICE_ERR_STALE : EndIf
      rc=NeonVkPictureFree(i) : If rc=0 : avsPicture[i]=0 : EndIf
      ProcedureReturn rc
    Case #NEON_SERVICE_PICTURE_DRAW
      If avsFrame<>1 Or avsBatch<>0 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
      If avsRecord(request,bytes,SizeOf(NeonServicePictureDrawRequest))=0 Or avsFloats(request+8,34)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      *picture=request : i=avsPictureIndex(*picture\handle) : If i<0 : ProcedureReturn #NEON_SERVICE_ERR_STALE : EndIf
      If *picture\canvasW<1.0 Or *picture\canvasH<1.0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      ProcedureReturn NeonVkPictureDraw(@*picture\shape[0],i,*picture\canvasW,*picture\canvasH)
  EndSelect
  ProcedureReturn #NEON_SERVICE_ERR_ARGS
EndProcedure
; A target's picture that lies behind a glass: the rectangle is in the canvas's units, the capture's texels are larger.
Global avsFlip.NeonServiceTargetFlipRequest
Procedure.i avsFlipSmall(request.i,bytes.i)
  Define *from.NeonServiceTargetFlipRequest=request,scale.i=NeonVkGlassScale(),i.i
  If scale=1 Or avsRecord(request,bytes,SizeOf(NeonServiceTargetFlipRequest))=0 : ProcedureReturn request : EndIf
  For i=0 To SizeOf(NeonServiceTargetFlipRequest)-8 Step 8 : PokeI(@avsFlip+i,PeekI(request+i)) : Next
  avsFlip\x=*from\x/scale : avsFlip\y=*from\y/scale
  avsFlip\w=(*from\w+scale-1)/scale : avsFlip\h=(*from\h+scale-1)/scale
  ProcedureReturn @avsFlip
EndProcedure
; Is a recording open whose frame has not begun? The canvas a target belongs to knows nothing of it.
Procedure.i avsGlassOpen()
  ProcedureReturn NeonVkChromePrelude()
EndProcedure
; Each a whole word, so whichever core answers may read them.
Procedure.i avsGlassInfo(context.i,*info.NeonServiceGlassInfo,bytes.i)
  Define unit.i=TickHz()/1000000
  If context=0 Or context<>avsContext : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
  If avsRecord(*info,bytes,SizeOf(NeonServiceGlassInfo))=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
  If unit<1 : unit=1 : EndIf
  *info\panels=nvgLast[0] : *info\captures=nvgLast[1] : *info\passes=nvgLast[2] : *info\micros=avsGlassLast/unit
  *info\panelsAll=nvgAll[0] : *info\capturesAll=nvgAll[1] : *info\passesAll=nvgAll[2] : *info\microsAll=avsGlassAll/unit
  *info\pictures=nvgPictures
  ProcedureReturn 0
EndProcedure
CompilerEndIf

Procedure avsEndProfile(start.i,afterGpu.i,result.i)
  Define finish.i,total.i,gpu.i,other.i
  finish=Ticks() : total=finish-start : gpu=afterGpu-start
  other=total-gpu-avsCopyDmaTicks-avsCopyCleanTicks-avsCopyPublishTicks
  avsEndFrames=avsEndFrames+1
  If result<>0 : avsEndFailed=avsEndFailed+1 : EndIf
  avsEndTotal[0]=avsEndTotal[0]+gpu
  avsEndTotal[1]=avsEndTotal[1]+avsCopyDmaTicks
  avsEndTotal[2]=avsEndTotal[2]+avsCopyCleanTicks
  avsEndTotal[3]=avsEndTotal[3]+avsCopyPublishTicks
  avsEndTotal[4]=avsEndTotal[4]+other
  avsEndTotal[5]=avsEndTotal[5]+total
  If avsEndFrames=1 Or total>avsEndWorst[5]
    avsEndWorstFrame=avsEndFrames : avsEndWorstRc=result
    avsEndWorst[0]=gpu : avsEndWorst[1]=avsCopyDmaTicks
    avsEndWorst[2]=avsCopyCleanTicks : avsEndWorst[3]=avsCopyPublishTicks
    avsEndWorst[4]=other : avsEndWorst[5]=total
  EndIf
EndProcedure

; A FRAME THAT IS SHOWN LATER (2026-12-25). Where the board's chrome hands a frame to the graphics chip without
; waiting for it (NeonVkChromeFramePending says so after End) and the program has asked for it
; (#NEON_SERVICE_LATER_SET: Anvil/Hal/neon_service_api.pbi says what it takes on with that), #NEON_SERVICE_END
; returns as soon as the frame is submitted, and the program builds its next frame while the chip draws this
; one. Until then a program stood still for as long as the chip drew, 6 to 9 milliseconds of a frame on the
; Raspberry Pi 4.
; The frame is finished and shown by the next request that needs the chip or the frame's memory, which is
; every request but the measuring of text. When the finishing or the showing fails, that request answers with
; the failure and the frame is in the state of a failed End; the End itself had answered 0.
Procedure.i avsShowPending()
  Define rc.i, start.i, after.i
  If avsPending = 0 : ProcedureReturn 0 : EndIf
  avsPending = 0
  avsCopyDmaTicks=0 : avsCopyCleanTicks=0 : avsCopyPublishTicks=0
  start = Ticks()
  rc = NeonVkChromeFinish()
  after = Ticks()
  If rc = 0 : rc = AvsSurfacePresent() : EndIf
  If rc <> 0 : avsFrame = 2 : EndIf
  avsEndProfile(start - avsPendingTicks, after, rc)
  avsError = rc
  ProcedureReturn rc
EndProcedure

CompilerIf Defined(AVS_OVERLAP, #PB_Constant)
; THE SAME WITHOUT STANDING STILL, for the drawing core. The frame on its way goes through two waits, for the graphics
; chip and then for the panel, and between two looks at them this core records the next frame.
;   avsStep       one look. 1 nothing is on its way, 0 still, less than 0 it failed: then it is as in avsShowPending
;   avsChipFree   waits until the chip has done it. The panel may still have to take it
;   avsAllShown   waits until the panel has it. Before anything is drawn into the window again: until then the
;                 memory the next frame is drawn into is on the panel
; The waits answer the program's questions about texts meanwhile (drawMeasureServe): they may be asked at any time.
Procedure.i avsStepFailed(rc.i)
  avsPending = 0 : avsAsked = 0
  avsFrame = 2
  avsEndProfile(avsPendingAt - avsPendingTicks, Ticks(), rc)
  If rc > 0 : rc = #NEON_SERVICE_ERR_PROVIDER : EndIf
  avsError = rc
  ProcedureReturn rc
EndProcedure
Procedure.i avsStep()
  Define rc.i
  If avsPending = 0 : ProcedureReturn 1 : EndIf
  If avsAsked = 0
    rc = NeonVkChromeFramePoll()
    If rc = 0
      If Ticks() - avsPendingAt < TickHz() * 2 : ProcedureReturn 0 : EndIf      ; as long as #NEON_VK_CHROME_WAIT_NS
      ProcedureReturn avsStepFailed(#NEON_SERVICE_ERR_PROVIDER)
    EndIf
    If rc < 0 : ProcedureReturn avsStepFailed(rc) : EndIf
    avsFenceAt = Ticks()
    avsCopyDmaTicks=0 : avsCopyCleanTicks=0 : avsCopyPublishTicks=0
    rc = NeonVkChromeFramePublish()
    If rc = 0 : rc = AvsSurfaceShowAsk() : EndIf
    If rc <> 0 : ProcedureReturn avsStepFailed(rc) : EndIf
    avsAsked = 1
  EndIf
  rc = AvsSurfaceShowDone()
  If rc = 0 : ProcedureReturn 0 : EndIf
  If rc < 0 : ProcedureReturn avsStepFailed(rc) : EndIf
  avsPending = 0 : avsAsked = 0
  avsEndProfile(avsPendingAt - avsPendingTicks, avsFenceAt, 0)
  ; Told from here and not after the request that waited for it: behind this wait an End still has the next frame to hand
  ; to the chip, 3.4 ms of a heavy one. A program that was let go then in one frame and at the refresh in the next had
  ; loops of 13.3 and 20.0 ms in turn (2026-12-26).
  If avsOverlap <> 0 : drawPanelTook() : EndIf
  ProcedureReturn 1
EndProcedure
Procedure.i avsWaitFor(panel.i)
  Define rc.i, t0.i
  If avsPending = 0 : ProcedureReturn 0 : EndIf
  t0 = Ticks()
  While avsPending <> 0 And (panel <> 0 Or avsAsked = 0)
    rc = avsStep()
    If rc < 0 : Break : EndIf
    rc = 0
    drawMeasureServe()
  Wend
  avsWaitTicks = avsWaitTicks + Ticks() - t0
  ProcedureReturn rc
EndProcedure
Procedure.i avsChipFree()
  ProcedureReturn avsWaitFor(0)
EndProcedure
Procedure.i avsAllShown()
  ProcedureReturn avsWaitFor(1)
EndProcedure

; Has the text of this #NEON_SERVICE_PREPARE all its letters already?
Procedure.i avsWarm(request.i, bytes.i)
  Define *measure.NeonServiceMeasureRequest, index.i
  If avsFrame <> 0 Or avsRecord(request, bytes, SizeOf(NeonServiceMeasureRequest)) = 0 : ProcedureReturn 0 : EndIf
  *measure = request : index = avsFontIndex(*measure\font)
  If index < 1 Or *measure\text = 0 : ProcedureReturn 0 : EndIf
  ProcedureReturn NeonVkPortFontIsWarm(@avsFont[index - 1], *measure\text)
EndProcedure

; How far the frame on its way has to be before this request: 0, or why it failed.
Procedure.i avsMakeWay(op.i)
  Select op
    Case #NEON_SERVICE_SHOW, #NEON_SERVICE_LATER_SET : ProcedureReturn avsAllShown()
    Case #NEON_SERVICE_END
      If NeonVkTargetsBound() = 0 : ProcedureReturn avsAllShown() : EndIf
      ProcedureReturn avsChipFree()
    Case #NEON_SERVICE_TARGET_BIND
      If avsFrame <> 0 : ProcedureReturn avsAllShown() : EndIf              ; it hands over what the window has so far
      ProcedureReturn avsChipFree()
    Case #NEON_SERVICE_BEGIN, #NEON_SERVICE_GLASS_BEGIN
      If avsFrame = 0 And NeonVkTargetsBound() = 0 And NeonVkChromeOverlapReady() <> 0 : ProcedureReturn 0 : EndIf
      If avsFrame = 3 And NeonVkChromeDrawCount() <= #NVC_OVERLAP_DRAWS : ProcedureReturn 0 : EndIf      ; its recording is open: the glass came first
      ProcedureReturn avsChipFree()
    Case #NEON_SERVICE_ABORT, #NEON_SERVICE_CAMERA : ProcedureReturn 0
  EndSelect
  ; A request inside a frame goes into the frame's own memory. A frame of very many draws takes the tables of both.
  If (avsFrame = 1 Or avsFrame = 3) And NeonVkChromeDrawCount() <= #NVC_OVERLAP_DRAWS : ProcedureReturn 0 : EndIf
  ProcedureReturn avsChipFree()
EndProcedure
CompilerEndIf

; WORK OF THE PROCESSOR ALONE: how wide and how high a text is, and where its caret stands. Nothing of it needs the
; graphics chip or a frame's memory, so it is answered with a frame on its way.
Procedure.i avsMeasures(op.i)
  If op = #NEON_SERVICE_WIDTH Or op = #NEON_SERVICE_HEIGHT : ProcedureReturn 1 : EndIf
  ProcedureReturn Bool(op >= #NEON_SERVICE_FONT_CARET_POINT And op <= #NEON_SERVICE_FONT_TEXT_COLUMN)
EndProcedure
Procedure.i avsMeasureRequest(op.i, request.i, bytes.i)
  Define *measure.NeonServiceMeasureRequest, *caret.NeonServiceFontCaretRequest, index.i, rc.i
  If avsFrame=2 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
  If op = #NEON_SERVICE_WIDTH Or op = #NEON_SERVICE_HEIGHT
    If avsRecord(request, bytes, 16) = 0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    *measure = request
    If avsFontIndex(*measure\font) < 0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    ProcedureReturn avsMeasure(*measure\font, *measure\text, Bool(op = #NEON_SERVICE_HEIGHT))
  EndIf
  If avsRecord(request,bytes,SizeOf(NeonServiceFontCaretRequest))=0 Or NeonByteSpan(request,bytes)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
  If avsMay(request,request+bytes-1)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
  *caret=request : index=avsFontIndex(*caret\font)
  If index<0 : ProcedureReturn #NEON_SERVICE_ERR_STALE : EndIf
  If *caret\textBytes<1 Or *caret\textBytes>4096 Or NeonByteSpan(*caret\text,*caret\textBytes)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
  If avsMay(*caret\text,*caret\text+*caret\textBytes-1)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
  If index=0
    rc=NeonVkServiceCaret(op,0,*caret,bytes)
  Else
    rc=NeonVkServiceCaret(op,@avsFont[index-1],*caret,bytes)
  EndIf
  If rc>0 : rc=#NEON_SERVICE_ERR_PROVIDER : EndIf
  avsError=rc : ProcedureReturn rc
EndProcedure

; For whoever is about to read the picture on the display: the newest frame a program has ended is on it.
Procedure VulkanNeonServiceSettle()
  If avsPending <> 0 And avsReady <> 0 : avsShowPending() : EndIf
EndProcedure

Procedure.i avsDispatch(op.i, context.i, request.i, bytes.i)
  Define *api.NeonServiceApi, *surface.NeonServiceSurface
  Define *box.NeonServiceBoxRequest, *text.NeonServiceTextRequest
  Define *measure.NeonServiceMeasureRequest, *polygon.NeonServicePolygonRequest
  Define *font.NeonServiceFontRequest, index.i, rc.i, pixels.i
  Define *spacing.NeonServiceFontAdvanceRequest
  Define *snap.NeonServiceFontSnapRequest
  Define *controls.NeonServiceFontControlsRequest
  Define *derive.NeonServiceFontDeriveRequest
  Define endStart.i,endAfterGpu.i,profileIndex.i,parentFrame.i
  Define *particleLimits.NeonServiceParticleLimits,*particlePrepare.NeonServiceParticlePrepareRequest,needed.i
  If op = #NEON_SERVICE_QUERY
    If context <> 0 Or avsRecord(request, bytes, SizeOf(NeonServiceApi)) = 0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    *api = request
    *api\magic = #NEON_SERVICE_MAGIC : *api\major = #NEON_SERVICE_MAJOR : *api\minor = #NEON_SERVICE_GLASS_MINOR
    *api\bytes = SizeOf(NeonServiceApi) : *api\flags = AvsSurfaceFlags()
    *api\maxFonts = 32 : *api\dispatch = @GraphicsServiceCall
    ProcedureReturn 0
  EndIf
  If op = #NEON_SERVICE_OPEN
    If context <> 0 Or avsRecord(request, bytes, SizeOf(NeonServiceSurface)) = 0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    If avsContext <> 0 : ProcedureReturn #NEON_SERVICE_ERR_BUSY : EndIf
    ; Nobody has the screen: nothing of an earlier number is left, so both counts may begin again.
    If avsEpoch >= $7FFFFFFF : avsEpoch = 0 : EndIf
    If avsPictureClock >= $3FFFFFFF : avsPictureClock = 0 : EndIf
    avsEpoch = avsEpoch + 1 : avsContext = avsEpoch
    avsReady = 0 : avsFrame = 0 : avsFontCount = 0 : avsLater = 0 : avsPending = 0
    avsEndFrames=0 : avsEndFailed=0 : avsEndWorstFrame=0 : avsEndWorstRc=0
    For profileIndex=0 To 5 : avsEndTotal[profileIndex]=0 : avsEndWorst[profileIndex]=0 : Next
    avsParticleReady=0 : avsParticleCount=0
    avsPreviousFont=AnvilTrueTypeSlotSelected()
    avsPreviousFontGeneration=AnvilTrueTypeSlotGeneration(avsPreviousFont)
    *surface = request
    *surface\bytes = SizeOf(NeonServiceSurface) : *surface\logicalW = 0 : *surface\logicalH = 0
    *surface\flags = 0 : *surface\maxFonts = 0
    rc=NeonVkTargetsOpen(avsContext)
    If rc=0 : rc=AvsSurfaceStart() : EndIf
    If rc = 0 : rc = NeonVkPortCanvas(avsLogicalW, avsLogicalH, avsLogicalW, avsLogicalH) : EndIf
    avsGlassTicks = 0 : avsGlassLast = 0 : avsGlassAll = 0
    CompilerIf Defined(NEON_VK_GLASS, #PB_Constant)
    NeonVkGlassCountNew()
    CompilerEndIf
    If rc = 0
      avsReady = 1 : avsError = 0
      ; A program at level 0 may not hold the graphics unit for long: a frame is 0.4 s of its work at the most.
      needed = 0
      CompilerIf Defined(ANVIL_LEVEL0, #PB_Constant)
      If gSvcJudged <> 0 : needed = avsLogicalW * avsLogicalH * #NVC_FILL_SHAPE * #NEON_SERVICE_FILL_SCREENS : EndIf
      CompilerEndIf
      NeonVkChromeFillLimit(needed)
      *surface\logicalW = avsLogicalW : *surface\logicalH = avsLogicalH
      *surface\flags = AvsSurfaceFlags() : *surface\maxFonts = 32
    Else
      avsError = rc
    EndIf
    ; Even failed startup returns ownership: invalid surface forces checked
    ; Close in the client. A refused Close must retain this context.
    ProcedureReturn avsContext
  EndIf
  If context = 0 Or context <> avsContext : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
  If op = #NEON_SERVICE_CLOSE
    If avsRecord(request, bytes, 0) = 0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    ProcedureReturn avsClose()
  EndIf
  If op = #NEON_SERVICE_ERROR
    If avsRecord(request, bytes, 0) = 0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    ProcedureReturn avsError
  EndIf
  If avsReady = 0 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
  ; Measuring text is work of the processor alone. Everything else needs the frame that is on its way finished, or on
  ; the drawing core as far as avsMakeWay says.
  If avsMeasures(op) <> 0 : ProcedureReturn avsMeasureRequest(op, request, bytes) : EndIf
  If avsPending <> 0
    rc = 0
    CompilerIf Defined(AVS_OVERLAP, #PB_Constant)
    If avsOverlap <> 0
      If op = #NEON_SERVICE_PREPARE
        If avsWarm(request, bytes) <> 0 : avsError = 0 : ProcedureReturn 0 : EndIf
      EndIf
      rc = avsMakeWay(op)
    Else
      rc = avsShowPending()
    EndIf
    CompilerElse
    rc = avsShowPending()
    CompilerEndIf
    If rc <> 0 : ProcedureReturn rc : EndIf
  EndIf
  If op = #NEON_SERVICE_LATER_SET Or op = #NEON_SERVICE_SHOW
    If (AvsSurfaceFlags() & #NEON_SERVICE_LATER) = 0 : ProcedureReturn #NEON_SERVICE_ERR_ABI : EndIf
    If avsFrame <> 0 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
    If op = #NEON_SERVICE_SHOW                               ; the frame on its way was shown just above
      If avsRecord(request, bytes, 0) = 0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      ProcedureReturn 0
    EndIf
    If avsRecord(request, bytes, 8) = 0 Or avsMay(request, request + 7) = 0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    If PeekI(request) <> 0 And PeekI(request) <> 1 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    avsLater = PeekI(request)
    avsError = 0 : ProcedureReturn 0
  EndIf
  If op>=#NEON_SERVICE_GLASS_BEGIN And op<=#NEON_SERVICE_PICTURE_DRAW
    rc=#NEON_SERVICE_ERR_ABI
    CompilerIf Defined(NEON_VK_GLASS, #PB_Constant)
    rc=avsGlassRequest(op,request,bytes)
    If op=#NEON_SERVICE_PICTURE_LOAD And rc>0 : avsError=0 : ProcedureReturn rc : EndIf
    CompilerEndIf
    If rc>0 : rc=#NEON_SERVICE_ERR_PROVIDER : EndIf
    avsError=rc : ProcedureReturn rc
  EndIf
  CompilerIf Defined(NEON_VK_GLASS, #PB_Constant)
  If NeonVkGlassCapturing()<>0
    ; What is drawn belongs to a picture of its own: no frame ends here, no target changes, and the CRT's pass covers a window.
    If op=#NEON_SERVICE_END Or op=#NEON_SERVICE_TARGET_BIND Or op=#NEON_SERVICE_TARGET_RETRO_DRAW Or op=#NEON_SERVICE_CAMERA : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
    If op=#NEON_SERVICE_TARGET_DRAW_FLIPPED : request=avsFlipSmall(request,bytes) : EndIf
  EndIf
  If op=#NEON_SERVICE_ABORT And avsGlassOpen()<>0
    If avsRecord(request,bytes,0)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    rc=NeonVkChromeAbort()
    If rc=0 : NeonVkPortSpriteFrameRetired() : avsBatch=0 : avsFrame=0 : Else : avsFrame=2 : EndIf
    If rc>0 : rc=#NEON_SERVICE_ERR_PROVIDER : EndIf
    avsError=rc : ProcedureReturn rc
  EndIf
  CompilerEndIf
  If op=#NEON_SERVICE_TARGET_DRAW_FLIPPED And (AvsSurfaceFlags() & #NEON_SERVICE_TARGET_FLIP)=0 : ProcedureReturn #NEON_SERVICE_ERR_ABI : EndIf
  If (op>=#NEON_SERVICE_TARGET_CREATE And op<=#NEON_SERVICE_TARGET_LIMITS) Or op=#NEON_SERVICE_TARGET_RETRO_PREPARE Or op=#NEON_SERVICE_TARGET_RETRO_DRAW Or op=#NEON_SERVICE_TARGET_DRAW_FLIPPED
    If (op=#NEON_SERVICE_TARGET_BIND Or op=#NEON_SERVICE_TARGET_UNBIND) And avsBatch<>0 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
    parentFrame=NeonVkTargetsParentFrame()
    rc=NeonVkTargetsDispatch(op,context,request,bytes,avsFrame)
    If rc=0 And op=#NEON_SERVICE_TARGET_BIND : avsFrame=0 : EndIf
    If rc=0 And op=#NEON_SERVICE_TARGET_UNBIND : avsFrame=parentFrame : EndIf
    If op=#NEON_SERVICE_TARGET_BIND Or op=#NEON_SERVICE_TARGET_UNBIND : avsParticleReady=0 : EndIf
    If rc<0 And NeonVkTargetsFailed()<>0 : avsReady=0 : EndIf
    If op=#NEON_SERVICE_TARGET_CREATE And rc>0 : avsError=0 : ProcedureReturn rc : EndIf
    If rc>0 : rc=#NEON_SERVICE_ERR_PROVIDER : EndIf
    avsError=rc : ProcedureReturn rc
  EndIf
  If op=#NEON_SERVICE_FONT_DERIVE_CREATE
    If avsFrame<>0 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
    If avsRecord(request,bytes,SizeOf(NeonServiceFontDeriveRequest))=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    *derive=request : index=avsFontIndex(*derive\font)
    If index<1 Or *derive\role<0 Or *derive\role>3 Or *derive\pixels<1 Or *derive\pixels>512 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    If avsFontCount>=32 : ProcedureReturn #NEON_SERVICE_ERR_CAPACITY : EndIf
    rc=NeonVkPortFontDerive(@avsFont[avsFontCount],@avsFont[index-1],*derive\role,*derive\pixels)
    If rc<>0 : avsError=rc : ProcedureReturn rc : EndIf
    avsFontCount=avsFontCount+1 : avsError=0
    ProcedureReturn (avsContext << 16) | avsFontCount
  EndIf
  If op=#NEON_SERVICE_FONT_CONTROLS_SET
    If avsFrame<>0 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
    If avsRecord(request,bytes,SizeOf(NeonServiceFontControlsRequest))=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    *controls=request : index=avsFontIndex(*controls\font)
    If index<1 Or *controls\mode<0 Or *controls\mode>2 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    rc=NeonVkPortFontSetControlMode(@avsFont[index-1],*controls\mode)
    If rc>0 : rc=#NEON_SERVICE_ERR_PROVIDER : EndIf
    avsError=rc : ProcedureReturn rc
  EndIf
  If op=#NEON_SERVICE_FONT_SNAP_SET
    If avsFrame<>0 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
    If avsRecord(request,bytes,SizeOf(NeonServiceFontSnapRequest))=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    *snap=request : index=avsFontIndex(*snap\font)
    If index<1 Or *snap\enabled<0 Or *snap\enabled>1 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    rc=NeonVkPortFontSetSnapToPixel(@avsFont[index-1],*snap\enabled)
    If rc>0 : rc=#NEON_SERVICE_ERR_PROVIDER : EndIf
    avsError=rc : ProcedureReturn rc
  EndIf
  If op=#NEON_SERVICE_FONT_ADVANCE
    If avsFrame<>0 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
    If avsRecord(request,bytes,SizeOf(NeonServiceFontAdvanceRequest))=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    *spacing=request : index=avsFontIndex(*spacing\font)
    If index<1 Or *spacing\advanceQ16<0 Or *spacing\advanceQ16>536870912 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    rc=NeonVkPortFontSetFixedAdvanceQ16(@avsFont[index-1],*spacing\advanceQ16)
    If rc>0 : rc=#NEON_SERVICE_ERR_PROVIDER : EndIf
    avsError=rc : ProcedureReturn rc
  EndIf
  If op=#NEON_SERVICE_SHAPES_DRAW
    rc=#NEON_SERVICE_ERR_PROVIDER
    CompilerIf Defined(NEON_VK_SHAPES, #PB_Constant)
    rc=avsShapesRequest(request,bytes)
    CompilerEndIf
    If rc>0 : rc=#NEON_SERVICE_ERR_PROVIDER : EndIf
    avsError=rc : ProcedureReturn rc
  EndIf
  If op>=#NEON_SERVICE_CANVAS And op<=#NEON_SERVICE_STATIC_LINES
    rc=avsMappingRequest(op,request,bytes)
    If rc>0 : rc=#NEON_SERVICE_ERR_PROVIDER : EndIf
    avsError=rc : ProcedureReturn rc
  EndIf
  If op>=#NEON_SERVICE_PARTICLE_LIMITS And op<=#NEON_SERVICE_PARTICLE_DRAW
    If (AvsSurfaceFlags() & #NEON_SERVICE_PARTICLES)=0 : ProcedureReturn #NEON_SERVICE_ERR_PROVIDER : EndIf
  EndIf
  If op=#NEON_SERVICE_PARTICLE_LIMITS
    If avsRecord(request,bytes,SizeOf(NeonServiceParticleLimits))=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    *particleLimits=request : *particleLimits\maxCount=#NEON_SERVICE_MAX_PARTICLES
    *particleLimits\recordBytes=#NEON_SERVICE_PARTICLE_RECORD_BYTES : *particleLimits\coordinateFractionBits=8
    avsError=0 : ProcedureReturn 0
  EndIf
  If op=#NEON_SERVICE_PARTICLE_PREPARE
    If avsFrame<>0 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
    avsParticleReady=0
    If avsRecord(request,bytes,SizeOf(NeonServiceParticlePrepareRequest))=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    *particlePrepare=request
    If *particlePrepare\count<0 Or *particlePrepare\count>#NEON_SERVICE_MAX_PARTICLES Or *particlePrepare\sourceBytes<0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    needed=*particlePrepare\count*#NEON_SERVICE_PARTICLE_RECORD_BYTES
    If *particlePrepare\sourceBytes<needed : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    If needed>0
      If *particlePrepare\data<1 Or (*particlePrepare\data & 3)<>0 Or *particlePrepare\data+needed-1<*particlePrepare\data : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      If avsMay(*particlePrepare\data,*particlePrepare\data+needed-1)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    EndIf
    avsParticleCameraX=NeonVkPortCameraX() : avsParticleCameraY=NeonVkPortCameraY() : avsParticleCameraZoom=NeonVkPortCameraZoom()
    rc=NeonVkChromeParticlesPrepareFloat32(*particlePrepare\data,*particlePrepare\count,avsParticleCameraX,avsParticleCameraY,avsParticleCameraZoom)
    If rc=0 : avsParticleReady=1 : avsParticleCount=*particlePrepare\count : EndIf
    avsError=rc : ProcedureReturn rc
  EndIf
  If op=#NEON_SERVICE_PARTICLE_DRAW
    If avsFrame<>1 Or avsBatch<>0 Or avsParticleReady=0 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
    If avsRecord(request,bytes,0)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    If NeonVkPortCameraX()<>avsParticleCameraX Or NeonVkPortCameraY()<>avsParticleCameraY Or NeonVkPortCameraZoom()<>avsParticleCameraZoom : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
    rc=0
    If avsParticleCount>0 : rc=NeonVkChromeParticlesDrawPrepared() : EndIf
    avsError=rc : ProcedureReturn rc
  EndIf
  If op=#NEON_SERVICE_FONT_LOAD Or op=#NEON_SERVICE_FONT_UNLOAD
    rc=avsFontBytesRequest(op,request,bytes)
    If op=#NEON_SERVICE_FONT_LOAD And rc>0 : avsError=0 : ProcedureReturn rc : EndIf
    If rc>0 : rc=#NEON_SERVICE_ERR_PROVIDER : EndIf
    avsError=rc : ProcedureReturn rc
  EndIf
  If op>=#NEON_SERVICE_SPRITE_LIMITS And op<=#NEON_SERVICE_SPRITE_BATCH_END
    rc=avsSpriteRequest(op,request,bytes)
    If op=#NEON_SERVICE_SPRITE_UPLOAD And rc>0 : avsError=0 : ProcedureReturn rc : EndIf
    If rc>0 : rc=#NEON_SERVICE_ERR_PROVIDER : EndIf
    avsError=rc : ProcedureReturn rc
  EndIf
  If op = #NEON_SERVICE_PREPARE
    If avsFrame = 2 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
    If avsRecord(request, bytes, 16) = 0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    *measure = request
    index = avsFontIndex(*measure\font)
    If index < 0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
    If avsFrame <> 0 Or *measure\text = 0 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
    If index = 0
      ; Raster cache keys use the face's pixel size, not its line-box spacing.
      pixels = NeonVkChromeFontPixelHeight(*measure\font)
      If pixels < 1 Or NeonVkChromeMeasureLineHeight(*measure\font) < 1 : ProcedureReturn #NEON_SERVICE_ERR_PROVIDER : EndIf
      rc = NeonVkChromeWarmTrueTypeText(pixels, *measure\text)
      If rc >= 0 : rc = 0 : EndIf
    Else
      rc = NeonVkPortFontWarm(@avsFont[index - 1], *measure\text)
    EndIf
    If rc > 0 : rc = #NEON_SERVICE_ERR_PROVIDER : EndIf
    avsError = rc : ProcedureReturn rc
  EndIf
  Select op
    Case #NEON_SERVICE_TARGET_BEGIN_LOAD
      If avsFrame<>0 Or NeonVkTargetsBound()=0 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
      If avsRecord(request,bytes,0)=0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      rc=NeonVkTargetsFrameBeginLoad()
      If rc=0 : avsFrame=1 : EndIf
    Case #NEON_SERVICE_BEGIN
      If avsFrame <> 0 And avsFrame <> 3 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
      If avsRecord(request, bytes, 16) = 0 Or avsFloats(request, 4) = 0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      If NeonVkTargetsBound()<>0 : rc=NeonVkTargetsFrameBegin(request)
      Else
        CompilerIf Defined(AVS_OVERLAP, #PB_Constant)
        If avsPending <> 0 And avsAsked = 0 And avsFrame = 0      ; the chip draws the frame before: avsMakeWay has let this one begin
          rc = NeonVkChromeBeginOver(request)
          If rc <> 0                             ; no memory for a second one: one after the other, then
            rc = avsChipFree() : If rc <> 0 : ProcedureReturn rc : EndIf
            rc = NeonVkChromeBegin(request)
          EndIf
        Else
          rc = NeonVkChromeBegin(request)
        EndIf
        CompilerElse
        rc=NeonVkChromeBegin(request)
        CompilerEndIf
      EndIf
      If rc = 0 : avsFrame = 1 : EndIf
    Case #NEON_SERVICE_END
      If avsFrame <> 1 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
      If avsBatch<>0 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
      If avsRecord(request, bytes, 0) = 0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      If NeonVkTargetsBound()<>0
        endStart=Ticks()
        rc=NeonVkTargetsFrameEnd()
        avsCopyDmaTicks=0 : avsCopyCleanTicks=0 : avsCopyPublishTicks=0
        If rc=0 : avsFrame=0 : Else : avsFrame=2 : EndIf
        avsEndProfile(endStart,Ticks(),rc)
        avsError=rc : ProcedureReturn rc
      EndIf
      avsFrame = 2
      avsCopyDmaTicks=0 : avsCopyCleanTicks=0 : avsCopyPublishTicks=0
      endStart=Ticks()
      rc = NeonVkChromeEnd()
      If rc = 0 And NeonVkChromeFramePending() <> 0           ; the chip draws it
        If avsLater <> 0                                      ; and the program goes on: shown by avsShowPending
          avsPending = 1 : avsPendingTicks = Ticks() - endStart : avsLaterFrames = avsLaterFrames + 1
          avsAsked = 0 : avsPendingAt = endStart + avsPendingTicks
          CompilerIf Defined(AVS_OVERLAP, #PB_Constant)
          AvsSurfaceHanded()
          CompilerEndIf
          avsFrame = 0 : avsError = 0
          ProcedureReturn 0
        EndIf
        rc = NeonVkChromeFinish()
      EndIf
      endAfterGpu=Ticks()
      If rc = 0
        rc = AvsSurfacePresent()
        If rc = 0 : avsFrame = 0 : EndIf
      EndIf
      avsEndProfile(endStart,endAfterGpu,rc)
    Case #NEON_SERVICE_ABORT
      If avsFrame = 0 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
      If avsRecord(request, bytes, 0) = 0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      If NeonVkTargetsBound()<>0 : rc=NeonVkTargetsFrameAbort()
      Else : rc=NeonVkChromeAbort() : EndIf
      If rc = 0
        NeonVkPortSpriteFrameRetired() : avsBatch=0 : avsFrame=0
      Else
        avsFrame=2
      EndIf
    Case #NEON_SERVICE_FONT_REGISTER
      If avsFrame <> 0 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
      If avsRecord(request, bytes, 24) = 0 Or avsFontCount >= 32 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      *font = request
      rc = NeonVkPortFontBind(@avsFont[avsFontCount], *font\slot, *font\role, *font\pixels)
      If rc <> 0 : ProcedureReturn rc : EndIf
      avsFontCount = avsFontCount + 1
      ProcedureReturn (avsContext << 16) | avsFontCount
    Case #NEON_SERVICE_BOX
      If avsFrame <> 1 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
      If avsRecord(request, bytes, 32) = 0 Or avsFloats(request, 8) = 0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      *box = request
      rc = NeonVkPortBox(*box\x, *box\y, *box\w, *box\h, *box\r, *box\g, *box\b, *box\a, 1, 1)
    Case #NEON_SERVICE_TEXT
      If avsFrame <> 1 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
      If avsRecord(request, bytes, 40) = 0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      If avsFloats(request + 8, 2) = 0 Or avsFloats(request + 24, 4) = 0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      *text = request : index = avsFontIndex(*text\font)
      If index < 0 Or *text\text = 0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      If index = 0
        rc = NeonVkPortText(*text\font, *text\x, *text\y, *text\text, *text\r, *text\g, *text\b, *text\a, 1, 1)
      Else
        rc = NeonVkPortFontText(@avsFont[index - 1], *text\x, *text\y, *text\text, *text\r, *text\g, *text\b, *text\a, 1, 1)
      EndIf
    Case #NEON_SERVICE_POLYGON
      If avsFrame <> 1 : ProcedureReturn #NEON_SERVICE_ERR_STATE : EndIf
      If avsRecord(request, bytes, 48) = 0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      If avsFloats(request, 4) = 0 Or avsFloats(request + 24, 4) = 0 : ProcedureReturn #NEON_SERVICE_ERR_ARGS : EndIf
      *polygon = request
      rc = NeonVkPortPolygon(*polygon\x, *polygon\y, *polygon\rx, *polygon\ry, *polygon\sides, *polygon\r, *polygon\g, *polygon\b, *polygon\a, *polygon\solid, 1, 1)
    Default
      ProcedureReturn #NEON_SERVICE_ERR_ARGS
  EndSelect
  If rc > 0 : rc = #NEON_SERVICE_ERR_PROVIDER : EndIf
  avsError = rc
  ProcedureReturn rc
EndProcedure

Procedure avsNoteRefused(op.i, rc.i)
  If avsRefused = 0 : avsRefusedOp = op : avsRefusedRc = rc : avsRefusedFrame = avsEndFrames + 1 : EndIf
  avsRefused = avsRefused + 1
EndProcedure
; Every request of a program comes through here. One that is refused is counted, and the first since the
; program opened the screen is kept for vkstat (AnvilVkResidentEndReport). The UI kit's gallery stopped after
; 83 minutes with -21201 and nothing said that it was a run of shapes, on which frame (2026-12-26).
Procedure.i VulkanNeonServiceDispatch(op.i, context.i, request.i, bytes.i)
  Define rc.i, over.i
  If op = #NEON_SERVICE_OPEN : avsRefused = 0 : avsRefusedOp = 0 : avsRefusedRc = 0 : avsRefusedFrame = 0 : EndIf
  CompilerIf Defined(NEON_VK_GLASS, #PB_Constant)
  If op = #NEON_SERVICE_GLASS_INFO : ProcedureReturn avsGlassInfo(context, request, bytes) : EndIf
  ; The time glass takes: its requests, everything that is drawn for it, and at the end of the frame its passes.
  Define t0.i, waited.i, passes.i
  If (op >= #NEON_SERVICE_GLASS_BEGIN And op <= #NEON_SERVICE_GLASS_DRAW) Or NeonVkGlassCapturing() <> 0 : t0 = Ticks() : waited = avsWaitTicks : EndIf
  If op = #NEON_SERVICE_END : passes = avkEarlierUs : EndIf
  CompilerEndIf
  ; A frame that fills too much: the request that went over says so, and so does every one after it until the frame is
  ; aborted, its end too. It never comes to the graphics unit.
  over = Bool(op <> #NEON_SERVICE_QUERY And op <> #NEON_SERVICE_OPEN And op <> #NEON_SERVICE_CLOSE And op <> #NEON_SERVICE_ERROR And op <> #NEON_SERVICE_ABORT And avsMeasures(op) = 0)
  If over <> 0 And NeonVkChromeFillOver() <> 0
    rc = #NEON_SERVICE_ERR_FILL
  Else
    rc = avsDispatch(op, context, request, bytes)
    If rc = 0 And over <> 0 And NeonVkChromeFillOver() <> 0 : rc = #NEON_SERVICE_ERR_FILL : EndIf
  EndIf
  If rc = #NEON_SERVICE_ERR_FILL : avsError = rc : EndIf
  CompilerIf Defined(NEON_VK_GLASS, #PB_Constant)
  If t0 <> 0 : avsGlassTicks = avsGlassTicks + Ticks() - t0 - (avsWaitTicks - waited) : EndIf
  If op = #NEON_SERVICE_END
    avsGlassTicks = avsGlassTicks + (avkEarlierUs - passes) * (TickHz() / 1000000)
    If NeonVkTargetsBound() = 0
      avsGlassLast = avsGlassTicks : avsGlassAll = avsGlassAll + avsGlassTicks : avsGlassTicks = 0
      NeonVkGlassFrameDone()
    EndIf
  EndIf
  CompilerEndIf
  If rc < 0 And op <> #NEON_SERVICE_QUERY And op <> #NEON_SERVICE_ERROR : avsNoteRefused(op, rc) : EndIf
  ProcedureReturn rc
EndProcedure

